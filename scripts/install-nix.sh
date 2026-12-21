#!/usr/bin/env bash
# Shared administrator step for macOS and Ubuntu. Never run the whole installer as root.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/nix/var/nix/profiles/default/bin:/usr/local/bin:/opt/homebrew/bin
die() { printf 'Nix: %s\n' "$*" >&2; exit 1; }
[[ $# == 1 ]] || die 'usage: install-nix.sh plan|apply|check'
case "$1" in
  plan)
    printf '%s\n' 'Nix のマルチユーザー構成を確認し、未導入なら管理者の承認後に公式インストーラーを --daemon で実行します。'
    exit 0 ;;
  apply|check) ;;
  *) die 'usage: install-nix.sh plan|apply|check' ;;
esac
[[ $EUID != 0 && $(id -un) != agent ]] || die '専用ユーザーとは別の管理者で実行してください。'

if ! command -v nix >/dev/null; then
  [[ $1 == apply ]] || die 'Nix が見つかりません。管理者が bash setup.sh admin apply を実行してください。'
  # The upstream installer can replace configuration or offer to remove an existing volume.
  for path in /nix /etc/nix/nix.conf; do
    [[ ! -e "$path" && ! -L "$path" ]] || die "$path が存在します。既存の Nix の構成を確認してください。"
  done
  if [[ $(uname -s) == Darwin ]]; then
    volumes=$(diskutil apfs list) || die 'APFS ボリュームを確認できません。'
    [[ $volumes != *'Nix Store'* ]] || die '既存の Nix Store ボリュームのマウントを確認してください。'
  elif [[ ! -d /run/systemd/system ]]; then
    die 'Ubuntu での Nix デーモンの自動設定には systemd が必要です。'
  fi

  # Without a terminal the installer assumes consent to every prompt.
  [[ -t 0 ]] || die 'Nix の初回導入は管理者の対話端末で実行してください。'
  unset NIX_INSTALLER_YES NIX_BECOME NIX_EXTRA_CONF
  url=https://releases.nixos.org/nix/nix-2.36.1/install
  sha=70747cfedea7aa9306e0aed7344736d95602c7c85578a2d4b5f23e9a3f1bcd36
  tmp=$(mktemp -d)
  trap 'rm -f "$tmp/install"; rmdir "$tmp"' EXIT
  curl -q -fsSL --proto '=https' --proto-redir '=https' -o "$tmp/install" "$url" ||
    die '公式インストーラーを取得できませんでした。'
  if command -v sha256sum >/dev/null; then
    checksum=(sha256sum)
  else
    checksum=(shasum -a 256)
  fi
  printf '%s  %s\n' "$sha" "$tmp/install" | "${checksum[@]}" -c - ||
    die '公式インストーラーの SHA-256 が一致しません。'
  printf '%s\n' 'Nix をマルチユーザー構成で導入します。変更内容を確認し、必要な sudo 操作を承認してください。'
  /bin/sh "$tmp/install" --daemon --no-channel-add || die 'Nix の導入を完了できませんでした。'
fi

# Ubuntu 24.04's nix-bin still calls "store info" by its original name, "store ping".
command -v nix >/dev/null || die '導入後に Nix が見つかりません。'
NIX_REMOTE=daemon nix --extra-experimental-features nix-command store info --json >/dev/null 2>&1 ||
  NIX_REMOTE=daemon nix --extra-experimental-features nix-command store ping >/dev/null ||
  die 'Nix デーモンに接続できません。既存のマルチユーザー構成とサービスの状態を確認してください。'
nix --version
