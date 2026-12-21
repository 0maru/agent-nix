#!/usr/bin/env bash
# Run this from the reviewed checkout owned by the respective user.
set -euo pipefail
usage() {
  cat >&2 <<'HELP'
bash setup.sh admin plan|apply|check [--headless|--desktop|--desktop-with-1password]  # Ubuntu flags
bash setup.sh agent plan|apply|check [minimal|frontend|mobile]
HELP
  exit 2
}
die() { printf 'agent-nix: %s\n' "$*" >&2; exit 1; }
[[ $# -ge 2 && $# -le 3 ]] || usage
role=$1
mode=$2
case "$mode" in plan|apply|check) ;; *) usage ;; esac
cd "$(dirname "$0")"
case "$(uname -s)/$(uname -m)" in
  Darwin/arm64) system=aarch64-darwin; expected_home=/Users/agent ;;
  Linux/x86_64) system=x86_64-linux; expected_home=/home/agent ;;
  *) die 'Appleシリコンの macOS または x86_64 Linux が必要です。' ;;
esac
if [[ $mode != plan ]]; then
  [[ $EUID != 0 ]] || die 'スクリプト全体を sudo で実行しないでください。'
fi
if [[ $role == admin ]]; then
  if [[ $mode != plan && $(id -un) == agent ]]; then
    die 'OS の変更は別の管理者アカウントで実行してください。'
  fi
  if [[ $system == aarch64-darwin ]]; then
    [[ $# == 2 ]] || usage
    export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
    /bin/bash scripts/mac-power.sh "$mode"
    /bin/bash scripts/mac.sh "$mode"
    /bin/bash scripts/apple.sh "$mode"
    /bin/bash scripts/mac.sh "$mode" --after-xcode
  else
    shift 2
    /bin/bash scripts/ubuntu.sh "$mode" "$@"
  fi
  # Ubuntu installs curl, CA certificates and xz in the OS step above.
  /bin/bash scripts/install-nix.sh "$mode"
  exit 0
fi
[[ $role == agent ]] || usage
profile=${3-mobile}
case "$profile" in minimal|frontend|mobile) ;; *) usage ;; esac
name="$profile-$system"
printf 'Home Manager: %s (%s)\n' "$name" "$expected_home"
if [[ $mode == plan ]]; then
  bash scripts/profile.sh plan "$profile"
  if [[ $profile == mobile ]]; then
    printf 'JDK 21, Android SDK Platform 35, Build-Tools 35.0.0, adb, Emulator, Google APIs API 35, AVD agent_api35\n'
    if [[ $system == aarch64-darwin ]]; then printf 'iOS Simulator の iPhone を確認・作成\n'; fi
  fi
  exit 0
fi
[[ $(id -un) == agent && $HOME == "$expected_home" ]] || die "専用ユーザー agent と $expected_home が必要です。"
export USER=agent
if [[ $mode == apply ]]; then
  # The current shell may predate the system-wide Nix installation.
  export PATH="$PATH:/nix/var/nix/profiles/default/bin"
  command -v nix >/dev/null || die 'Nix が見つかりません。管理者が bash setup.sh admin apply を実行してください。'
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  bash scripts/nix.sh build "$name" --out-link "$tmp/generation"
  "$tmp/generation/activate"
fi

bin=$HOME/.nix-profile/bin
[[ -x "$bin/home-manager" ]] || bin=$HOME/.local/state/nix/profiles/profile/bin
export PATH="$bin:$PATH"
bash scripts/profile.sh "$mode" "$profile" "$bin"
if [[ $profile == mobile ]]; then
  export ANDROID_HOME="$HOME/.local/share/agent-nix/android-sdk"
  unset JAVA_HOME ANDROID_SDK_ROOT ANDROID_AVD_HOME ANDROID_USER_HOME
  export PATH="$ANDROID_HOME/cmdline-tools/20.0/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
  bash scripts/android-tools.sh "$mode"
  bash scripts/android.sh "$mode"
  if [[ $system == aarch64-darwin ]]; then
    if [[ $mode == apply ]]; then bash scripts/apple.sh device; else bash scripts/apple.sh check-device; fi
  fi
fi
