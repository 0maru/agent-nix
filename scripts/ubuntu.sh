#!/usr/bin/env bash
# Ubuntu 24.04 administrator step. No sign-in, service enrollment or group changes.
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
fail() { printf 'Ubuntu: %s\n' "$*" >&2; exit 1; }
usage='usage: ubuntu.sh plan|apply|check [--headless|--desktop|--desktop-with-1password]'
(( $# == 1 || $# == 2 )) || fail "$usage"
mode=$1
base=(ca-certificates curl gpg unzip)
# Flutter archives, Go's cgo, and native Python dependencies. Git comes from Home Manager.
packages=(tailscale 1password-cli xz-utils zip libglu1-mesa build-essential pkg-config
  libssl-dev libffi-dev zlib1g-dev libsqlite3-dev libbz2-dev liblzma-dev libreadline-dev)
# Android Emulator and headless Chromium share the X11 and audio libraries.
packages+=(libpulse0 libgl1 libegl1 libx11-6 libx11-xcb1 libxcb1 libxcb-cursor0
  libxkbcommon-x11-0 libxrender1 libxi6 libxrandr2 libxcomposite1 libxcursor1
  libxtst6 libasound2t64 libnss3 libvulkan1 libatk-bridge2.0-0t64 libatk1.0-0t64
  libatspi2.0-0t64 libcairo2 libcups2t64 libdbus-1-3 libdrm2 libgbm1 libglib2.0-0t64
  libnspr4 libpango-1.0-0 libxdamage1 libxext6 libxfixes3 libxkbcommon0
  libfontconfig1 libfreetype6 fonts-liberation fonts-noto-cjk fonts-noto-color-emoji)
desktop=false
if (( $# == 1 )); then
  # Detect installed sessions even when provisioning remotely over SSH.
  for session in /usr/share/{xsessions,wayland-sessions}/*.desktop; do
    if [[ -f $session ]]; then desktop=true; break; fi
  done
else
  case "$2" in
    --headless) ;;
    --desktop) desktop=true ;;
    --desktop-with-1password) desktop=true; packages+=(1password) ;;
    *) fail "$usage" ;;
  esac
fi
case "$mode" in
  plan)
    printf 'Ubuntu 24.04 amd64 / apt (sudo): %s\n' "${base[*]} ${packages[*]}"
    if [[ $desktop == true ]]; then
      printf 'ChatGPT Desktop (公式 .deb)\n'
    else
      printf 'GUI アプリは追加しません。\n'
    fi
    exit 0 ;;
  apply|check) ;;
  *) fail "$usage" ;;
esac
[[ $EUID != 0 ]] || fail 'root ではなく管理用ユーザーとして実行してください。'
# shellcheck source=/dev/null
. /etc/os-release
[[ $ID == ubuntu && $VERSION_ID == 24.04 && $(uname -m) == x86_64 &&
   $(dpkg --print-architecture) == amd64 ]] || fail 'Ubuntu 24.04 x86_64 が必要です。'

tskey=/usr/share/keyrings/tailscale-archive-keyring.gpg
opkey=/usr/share/keyrings/1password-archive-keyring.gpg
policy=/etc/debsig/policies/AC2D62742012EA22/1password.pol
sigkey=/usr/share/debsig/keyrings/AC2D62742012EA22/debsig.gpg
tslist=/etc/apt/sources.list.d/tailscale.list
oplist=/etc/apt/sources.list.d/1password.list
tsline="deb [signed-by=$tskey] https://pkgs.tailscale.com/stable/ubuntu noble main"
opline="deb [arch=amd64 signed-by=$opkey] https://downloads.1password.com/linux/debian/amd64 stable main"
ts_sha=3e03dacf222698c60b8e2f990b809ca1b3e104de127767864284e6c228f1fb39
op_sha=f39e7dd9dedc581ced85732832f217e0de5860a3b80279b5af4bc7c6d8157bae
dearmored_sha=ecd06dc2e2e94e4e9d7cffef9f5376d3a87df19067986f7ac60139ab245a6bf0
pol_sha=c0c148807d8dc588750a9cc512c7243ed10a9cfd5519a5a6f0a038ad66a19c39

verify() { printf '%s  %s\n' "$1" "$2" | sha256sum --check --status || fail "SHA-256 不一致: $2"; }
# Respect existing configurations, including Deb822 .sources and official comments.
for file in /etc/apt/sources.list /etc/apt/sources.list.d/*.{list,sources}; do
  [[ -e $file ]] || continue
  lines=$(sed '/^[[:space:]]*#/d; /^[[:space:]]*$/d' "$file")
  case "$file" in
    "$tslist") [[ $lines == "$tsline" ]] || fail "既存設定を確認してください: $file" ;;
    "$oplist") [[ $lines == "$opline" ]] || fail "既存設定を確認してください: $file" ;;
    *) if [[ $lines == *pkgs.tailscale.com* || $lines == *downloads.1password.com* ]]; then
         fail "別ファイルに登録済みです: $file"
       fi ;;
  esac
done
missing=false
for file in "$tskey" "$opkey" "$sigkey" "$policy" "$tslist" "$oplist"; do
  [[ ! -L $file ]] || fail "シンボリックリンクを拒否しました: $file"
  if [[ -e $file || $mode == check ]]; then
    [[ -s $file && -f $file ]] || fail "設定が不完全です: $file"
  else
    missing=true
  fi
done
for file in "$opkey" "$sigkey"; do
  if [[ -e $file ]]; then verify "$dearmored_sha" "$file"; fi
done
if [[ -e $tskey ]]; then verify "$ts_sha" "$tskey"; fi
if [[ -e $policy ]]; then verify "$pol_sha" "$policy"; fi

installed() {
  local pkg
  for pkg in "$@"; do
    [[ $(dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null) == installed ]] || return 1
  done
}
refresh() { sudo apt-get -o APT::Update::Error-Mode=any update; }
install_packages() { sudo apt-get install -y --no-remove --no-upgrade --no-install-recommends "$@"; }
tmp=''
cleanup() { if [[ -n $tmp ]]; then rm -rf "$tmp"; fi; }
trap cleanup EXIT
fetch() {
  curl -q -fsSL --proto '=https' --proto-redir '=https' -o "$tmp/$1" "$2"
  verify "$3" "$tmp/$1"
}
if [[ $mode == apply && $missing == true ]]; then
  if ! installed "${base[@]}"; then
    refresh
    install_packages "${base[@]}"
  fi
  tmp=$(mktemp -d)
  fetch ts.gpg https://pkgs.tailscale.com/stable/ubuntu/noble.noarmor.gpg "$ts_sha"
  fetch op.asc https://downloads.1password.com/linux/keys/1password.asc "$op_sha"
  fetch op.pol https://downloads.1password.com/linux/debian/debsig/1password.pol "$pol_sha"
  gpg --no-options --batch --dearmor --output "$tmp/op.gpg" "$tmp/op.asc"
  verify "$dearmored_sha" "$tmp/op.gpg"
  printf '%s\n' "$tsline" > "$tmp/ts.list"
  printf '%s\n' "$opline" > "$tmp/op.list"
  add_file() { if [[ ! -e $2 ]]; then sudo install -D -m 0644 "$tmp/$1" "$2"; fi; }
  add_file ts.gpg "$tskey"
  add_file op.gpg "$opkey"
  add_file op.gpg "$sigkey"
  add_file op.pol "$policy"
  add_file ts.list "$tslist"
  add_file op.list "$oplist"
fi
if [[ $mode == apply ]] && ! installed "${base[@]}" "${packages[@]}"; then
  refresh
  install_packages "${base[@]}" "${packages[@]}"
fi
if [[ $desktop == true ]]; then
  if [[ $mode == apply ]] && ! installed chatgpt; then
    [[ -n $tmp ]] || tmp=$(mktemp -d)
    fetch chatgpt.deb \
      https://persistent.oaistatic.com/codex-app-prod/linux/deb/pool/main/c/chatgpt/chatgpt_26.1215.41732_amd64.deb \
      35f490c7ccc48228f34078d1f226149cd768b306c2015d8e0538b11101041ba1
    install_packages "$tmp/chatgpt.deb"
  fi
  packages+=(chatgpt)
fi
for pkg in "${base[@]}" "${packages[@]}"; do
  [[ $(dpkg-query -W -f='${db:Status-Status}' "$pkg") == installed ]] || fail "未導入: $pkg"
done
printf 'Ubuntu: インストールを確認しました。サービスの認証は別途行ってください。\n'
