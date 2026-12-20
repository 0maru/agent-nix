#!/usr/bin/env bash
# Administrator's installation pass. No sign-in, VPN enrolment or app launch.
set -euo pipefail
die() { printf 'mac: %s\n' "$*" >&2; exit 1; }
usage() { die 'usage: mac.sh plan|apply|check [--after-xcode]'; }
[[ $# == 1 || ( $# == 2 && $2 == --after-xcode ) ]] || usage
case "$1" in plan|apply|check) mode=$1 ;; *) usage ;; esac

prefix=/opt/homebrew
bin="$prefix/bin"
clt=/Library/Developer/CommandLineTools
apps=/Applications
brew="$bin/brew"
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$bin"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_UPGRADE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1
if [[ "$mode" != plan ]]; then
  [[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || die 'Appleシリコンの Mac が必要です。'
  [[ "$(id -u)" != 0 ]] || die 'root では実行できません。'
fi

# Homebrew's installer can switch xcode-select if it has to install CLT.
# Prepare CLT separately so a pre-existing Xcode selection is left intact.
ensure_developer_tools() {
  if [[ -x "$clt/usr/bin/git" ]]; then return; fi
  if [[ -x "$brew" ]] && xcode-select -p >/dev/null 2>&1 && xcrun --find git >/dev/null 2>&1; then
    return
  fi
  [[ "$mode" == apply ]] || die 'Xcode Command Line Tools が必要です。'
  xcode-select --install || die 'Xcode Command Line Tools を手動で導入してください。'
  die 'Apple のダイアログでインストールを完了してから admin apply を再実行してください。'
}

install_homebrew() (
  local work
  local rev=6e00322e1cb8d4a9f048a35857771ab8a3f4eb00
  local brew_sha=1a3e980f037257256f665a6dd3a67091d6f760e62459ea73c1bbd2e454c6530b
  [[ ! -e "$prefix" && ! -L "$prefix" ]] || die "既存の $prefix を手動で確認してください。"
  [[ -t 0 ]] || die 'Homebrew の初回導入は管理者が対話端末で実行してください。'
  work=$(mktemp -d /private/tmp/agent-nix-brew.XXXXXXXX)
  trap 'rm -f "$work/install.sh"; rmdir "$work"' EXIT
  curl -q --fail --show-error --silent --location --proto '=https' --proto-redir '=https' \
    --output "$work/install.sh" "https://raw.githubusercontent.com/Homebrew/install/$rev/install.sh"
  printf '%s  %s\n' "$brew_sha" "$work/install.sh" | shasum -a 256 -c - ||
    die 'Homebrew インストーラーの SHA-256 が一致しません。'
  INTERACTIVE=1 /bin/bash "$work/install.sh"
)

# Check artifacts first, including standalone and App Store installations.
# If Homebrew records a package with no usable artifact, leave repair to its owner.
present() {
  if [[ "$1" == *.app ]]; then
    [[ -d "$1" && -f "$1/Contents/Info.plist" ]]
  else
    [[ -f "$1" && -x "$1" ]]
  fi
}
ensure_package() {
  local kind=$1 token=$2 target=$3
  if present "$target"; then printf 'keep %s\n' "$target"; return; fi
  [[ ! -e "$target" && ! -L "$target" ]] || die "既存の $target を手動で確認してください。"
  printf 'brew install %s %s\n' "$kind" "$token"
  [[ "$mode" != plan ]] || return 0
  [[ "$mode" == apply ]] || die "$target が見つかりません。"
  if "$brew" list "$kind" "$token" >/dev/null 2>&1; then
    die "$token は登録済みですが $target がありません。配置を確認してください。"
  fi
  "$brew" install "$kind" "$token"
  present "$target" || die "$target が見つかりません。"
}

verify_rex() {
  local app=$1
  [[ -d "$app" && ! -L "$app" ]] || die 'Rex.app を確認できません。'
  [[ "$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")" == com.superlogical.rex ]] ||
    die 'Rex の Bundle ID が一致しません。'
  codesign --verify --deep --strict -R='anchor apple generic and identifier "com.superlogical.rex"' "$app" ||
    die 'Rex の署名検証に失敗しました。'
  spctl --assess --type execute "$app" || die 'Gatekeeper が Rex を承認しませんでした。'
}

# Keep the staging area on the destination volume. Never recurse into the mount.
install_rex() (
  local work stage='' mounted=no
  local url='https://dl.superlogical.com/public/rex-app/stable/Rex-1.0.1-2429.dmg'
  local sha='e565863659465119fcdc2e21950b0a252445d8897adab23e090ad527d1c80ca3'
  work=$(mktemp -d /private/tmp/agent-nix-rex.XXXXXXXX)
  cleanup() {
    if [[ -n "$stage" ]]; then rm -rf "$stage"; fi
    if [[ "$mounted" == yes ]] && ! hdiutil detach "$work/mnt" >/dev/null; then
      die "マウントを解除できません。hdiutil detach $work/mnt を確認してください。"
    fi
    rm -f "$work/Rex.dmg"
    if [[ -d "$work/mnt" ]]; then rmdir "$work/mnt"; fi
    rmdir "$work"
  }
  trap cleanup EXIT
  trap 'exit 1' INT TERM HUP
  curl -q --fail --show-error --silent --location --proto '=https' --proto-redir '=https' \
    --output "$work/Rex.dmg" "$url"
  printf '%s  %s\n' "$sha" "$work/Rex.dmg" | shasum -a 256 -c - || die 'Rex DMG の SHA-256 が一致しません。'
  mkdir "$work/mnt"
  hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$work/mnt" "$work/Rex.dmg" >/dev/null
  mounted=yes
  verify_rex "$work/mnt/Rex.app"
  stage=$(mktemp -d "$apps/.agent-nix-rex.XXXXXXXX")
  ditto "$work/mnt/Rex.app" "$stage/Rex.app"
  verify_rex "$stage/Rex.app"
  [[ ! -e "$apps/Rex.app" && ! -L "$apps/Rex.app" ]] || die '既存の Rex.app は変更しません。'
  mv -n "$stage/Rex.app" "$apps/"
  [[ ! -e "$stage/Rex.app" ]] || die 'Rex.app を配置できませんでした。'
)

if [[ "${2:-}" == --after-xcode ]]; then
  export DEVELOPER_DIR="$apps/Xcode.app/Contents/Developer"
  ensure_package --formula swiftlint "$bin/swiftlint"
  exit 0
fi

if [[ "$mode" == plan ]]; then
  printf '%s\n' 'Xcode Command Line Tools と Homebrew を確認し、未導入の場合は管理者の承認後に導入します。'
else
  ensure_developer_tools
  if [[ ! -x "$brew" && "$mode" == apply ]]; then install_homebrew; fi
  [[ -x "$brew" ]] || die "Homebrew が $bin に見つかりません。"
fi
ensure_package --formula mas "$bin/mas"
ensure_package --formula jq "$bin/jq"
ensure_package --cask google-chrome "$apps/Google Chrome.app"
ensure_package --cask orbstack "$apps/OrbStack.app"
ensure_package --cask claude "$apps/Claude.app"
ensure_package --cask chatgpt "$apps/ChatGPT.app"
ensure_package --cask tailscale-app "$apps/Tailscale.app"
ensure_package --cask 1password "$apps/1Password.app"
ensure_package --cask 1password-cli "$bin/op"

if [[ -e "$apps/Rex.app" || -L "$apps/Rex.app" ]]; then
  printf 'keep %s\n' "$apps/Rex.app"
  if [[ "$mode" != plan ]]; then verify_rex "$apps/Rex.app"; fi
elif [[ "$mode" == plan ]]; then
  printf '%s\n' 'Rex.app 1.0.1 を公式 DMG から検証後に導入します。'
elif [[ "$mode" == apply ]]; then
  install_rex
else
  die 'Rex.app が見つかりません。'
fi
