#!/usr/bin/env bash
# SDK Manager needs a writable installation next to its platform packages.
set -euo pipefail
die() { printf 'Android CLI: %s\n' "$*" >&2; exit 1; }
[[ $# == 1 && ( $1 == plan || $1 == apply || $1 == check ) ]] || die 'usage: android-tools.sh plan|apply|check'
[[ $EUID != 0 && $HOME == /* && $HOME != / ]] || die '専用ユーザーが必要です。'
case "$(uname -s)/$(uname -m)" in
  Darwin/arm64) os=mac; sha=ed304c5ede3718541e4f978e4ae870a4d853db74af6c16d920588d48523b9dee ;;
  Linux/x86_64) os=linux; sha=04453066b540409d975c676d781da1477479dde3761310f1a7eb92a1dfb15af7 ;;
  *) die '未対応のプラットフォームです。' ;;
esac
tools=$HOME/.local/share/agent-nix/android-sdk/cmdline-tools
target=$tools/20.0
dir=$target
while [[ $dir != "$HOME" ]]; do
  [[ ! -L $dir ]] || die "保存先にシンボリックリンクがあります: $dir"
  dir=${dir%/*}
done
valid() {
  [[ -x $1/bin/sdkmanager && -x $1/bin/avdmanager ]] &&
    grep -Fxq 'Pkg.Revision=20.0' "$1/source.properties"
}
if [[ -e $target ]]; then
  valid "$target" || die "既存の $target を確認してください。"
  printf 'Android CLI tools 20.0: 導入済み\n'
  exit 0
fi
[[ $1 != check ]] || die '未導入です。'
url="https://dl.google.com/android/repository/commandlinetools-$os-14742923_latest.zip"
printf 'Android CLI tools 20.0: %s\n' "$url"
[[ $1 == apply ]] || exit 0
printf '%s\n' 'Android SDK の利用規約を確認してください https://developer.android.com/studio#terms'
read -r -p '同意してダウンロードする場合は yes と入力してください: ' reply || die '対話での確認が必要です。'
[[ $reply == yes ]] || die 'インストールを中止しました。'
mkdir -p "$tools"
tmp=$(mktemp -d "$tools/.install.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
curl -q -fsSL --proto '=https' --proto-redir '=https' -o "$tmp/cli.zip" "$url"
if [[ $os == mac ]]; then
  printf '%s  %s\n' "$sha" "$tmp/cli.zip" | shasum -a 256 -c -
else
  printf '%s  %s\n' "$sha" "$tmp/cli.zip" | sha256sum -c -
fi
unzip -q "$tmp/cli.zip" -d "$tmp"
valid "$tmp/cmdline-tools" || die '期待した CLI tools がありません。'
[[ ! -e $target && ! -L $target ]] || die '保存先が変更されました。'
mv "$tmp/cmdline-tools" "$target"
