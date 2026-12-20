#!/usr/bin/env bash
# Prepare Android Build-Tools and an Emulator without booting it.
set -euo pipefail

fail() { printf 'Android: %s\n' "$*" >&2; exit 1; }
case "${1:-}" in
  plan|apply|check) mode=$1 ;;
  *) fail 'usage: android.sh plan|apply|check' ;;
esac
[[ $# -eq 1 ]] || fail 'usage: android.sh plan|apply|check'
[[ $EUID -ne 0 ]] || fail '管理者権限を外し、対象ユーザーで実行してください。'
case "$(uname -s)/$(uname -m)" in
  Darwin/arm64) abi=arm64-v8a ;;
  Linux/x86_64) abi=x86_64 ;;
  *) fail 'Apple Silicon macOS と x86_64 Linux が対象です。' ;;
esac

export ANDROID_HOME="${ANDROID_HOME:-$HOME/.local/share/agent-nix/android-sdk}"
export ANDROID_USER_HOME="${ANDROID_USER_HOME:-$HOME/.android}"
export ANDROID_AVD_HOME="${ANDROID_AVD_HOME:-$ANDROID_USER_HOME/avd}"
# Some older tools also inspect this deprecated variable.
export ANDROID_SDK_ROOT="$ANDROID_HOME"

name=agent_api35
sysdir="system-images/android-35/google_apis/$abi"
image="system-images;android-35;google_apis;$abi"
avd="$ANDROID_AVD_HOME/$name.avd"
ini="$ANDROID_AVD_HOME/$name.ini"
emulator="$ANDROID_HOME/emulator/emulator"
build_version=35.0.0
build_tools="$ANDROID_HOME/build-tools/$build_version"

# Fail before mkdir or sdkmanager if any destination could escape the user's home.
[[ $HOME == /* && $HOME != / && -d $HOME ]] || fail 'HOME が不正です。'
for dir in "$ANDROID_HOME" "$ANDROID_USER_HOME" "$ANDROID_AVD_HOME" "$build_tools"; do
  [[ $dir == "$HOME"/* && $dir/ != */../* ]] || fail "HOME 配下を指定してください: $dir"
  while [[ $dir != "$HOME" ]]; do
    [[ ! -L $dir ]] || fail "保存先がシンボリックリンクです: $dir"
    dir=${dir%/*}
  done
done

# Match both the AVD registration and its actual image. Never overwrite an AVD.
matches_avd() {
  [[ -f $ini && -f $avd/config.ini && ! -L $ini && ! -L $avd && ! -L $avd/config.ini ]] &&
    grep -Fx "path=$avd" "$ini" >/dev/null &&
    grep -Ex "image[.]sysdir[.]1[[:space:]]*=[[:space:]]*$sysdir/?[[:space:]]*" "$avd/config.ini" >/dev/null
}
create=true
if [[ -e $ini || -L $ini || -e $avd || -L $avd ]]; then
  matches_avd || fail "$name に別の構成または不完全なファイルがあります。既存の AVD は変更しません。"
  create=false
fi

missing_packages() {
  missing=()
  [[ -x $ANDROID_HOME/platform-tools/adb ]] || missing+=(platform-tools)
  [[ -x $emulator ]] || missing+=(emulator)
  [[ -s $ANDROID_HOME/platforms/android-35/android.jar ]] || missing+=('platforms;android-35')
  [[ -x $build_tools/aapt2 && -x $build_tools/apksigner && -x $build_tools/zipalign ]] ||
    missing+=("build-tools;$build_version")
  [[ -s $ANDROID_HOME/$sysdir/system.img ]] || missing+=("$image")
}
missing_packages
printf 'Android SDK: %s\nBuild-Tools: %s\nAVD: %s (%s)\n' "$ANDROID_HOME" "$build_version" "$name" "$image"
if (( ${#missing[@]} )); then
  printf '未導入: %s\n' "${missing[@]}"
fi
if [[ $mode == plan ]]; then
  if [[ $create == true ]]; then printf 'AVD を新規作成します。\n'; else printf '既存の AVD を使用します。\n'; fi
  exit 0
fi

for cmd in java sdkmanager avdmanager; do
  command -v "$cmd" >/dev/null || fail "$cmd が PATH にありません。"
done
if [[ $mode == apply && ${#missing[@]} -gt 0 ]]; then
  mkdir -p "$ANDROID_HOME" "$ANDROID_USER_HOME"
  printf 'ライセンスが提示されたら内容を確認し、対話形式で判断してください。\n'
  sdkmanager --sdk_root="$ANDROID_HOME" --install "${missing[@]}"
  missing_packages
fi
(( ${#missing[@]} == 0 )) || fail 'SDK が未導入です。ライセンスと接続を確認して apply を実行してください。'

if [[ $mode == apply && $create == true ]]; then
  mkdir -p "$ANDROID_AVD_HOME"
  # Decline the custom hardware profile prompt, not a license agreement.
  avdmanager create avd -n "$name" -k "$image" -p "$avd" <<< 'no'
fi
matches_avd || fail 'AVD が未作成、または指定したイメージと一致しません。'
if [[ $mode == check ]]; then
  "$ANDROID_HOME/platform-tools/adb" version
  "$build_tools/aapt2" version
  "$build_tools/apksigner" version
  "$emulator" -list-avds | grep -Fx "$name" >/dev/null || fail 'エミュレータが AVD を認識しません。'
  "$emulator" -accel-check || fail 'ハードウェア仮想化とアクセス権限を確認してください。'
fi
printf 'Android: %s の構成を確認しました。\n' "$name"
