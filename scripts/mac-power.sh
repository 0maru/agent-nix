#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
die() { printf 'mac-power: %s\n' "$*" >&2; exit 1; }
[[ $# == 1 ]] || die 'usage: mac-power.sh plan|apply|check'
mode=$1
case "$mode" in
  plan)
    printf '%s\n' 'Mac の電源接続中は本体の自動スリープを無効にし、対応機種では電源接続時に常に起動するよう設定します。'
    exit 0 ;;
  apply|check) ;;
  *) die 'usage: mac-power.sh plan|apply|check' ;;
esac
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || die 'Appleシリコンの Mac が必要です。'
[[ $EUID != 0 && $(id -un) != agent ]] || die '専用ユーザーとは別の管理者で実行してください。'

# Read the saved AC profile even when running on battery. Live values can
# include temporary sleep assertions and do not represent the saved timer.
ac_profile() {
  /usr/bin/pmset -g "$1" | awk '
    /:[[:space:]]*$/ { ac = /^[[:space:]]*(Capabilities for )?AC Power:[[:space:]]*$/; next }
    ac && NF == 1 { print $1 }
    ac && NF >= 2 { print $1, $2 }'
}

# Even "pmset -g cap" lists this flag on some older Macs (e.g. Mac14,12).
# Match Apple's supported models only: https://support.apple.com/125517
supports_start_on_connect() {
  local version major minor model
  grep -Fxq autorestartatconnect <<< "$capabilities" || return 1
  version=$(sw_vers -productVersion) || return 1
  IFS=. read -r major minor _ <<< "$version"
  [[ $major =~ ^[0-9]+$ && $minor =~ ^[0-9]+$ ]] || return 1
  (( major > 26 || (major == 26 && minor >= 5) )) || return 1

  model=$(sysctl -n hw.model) || return 1
  case "$model" in
    Mac16,10|Mac16,11|Mac17,16|Mac18,5) return 0 ;; # Mac mini
    Mac15,14|Mac16,9|Mac17,14|Mac17,15) return 0 ;; # Mac Studio
    Mac16,2|Mac16,3|Mac18,3|Mac18,4) return 0 ;; # iMac
    *) return 1 ;;
  esac
}

ensure_setting() {
  local key=$1 target=$2
  if ! grep -Fxq "$key $target" <<< "$settings"; then
    [[ $mode == apply ]] || die "AC Power の $key は $target に設定されていません。"
    /usr/bin/sudo /usr/bin/pmset -c "$key" "$target" || die "$key を変更できませんでした。"
    settings=$(ac_profile custom) || die '電源設定を再取得できませんでした。'
    grep -Fxq "$key $target" <<< "$settings" || die "AC Power に $key $target が反映されませんでした。"
  fi
  printf 'AC Power: %s %s\n' "$key" "$target"
}

capabilities=$(ac_profile cap) || die '電源管理の対応状況を取得できませんでした。'
grep -Fxq sleep <<< "$capabilities" || die 'AC Power のスリープ設定に対応していません。'
settings=$(ac_profile custom) || die '電源設定を取得できませんでした。'
grep -Eq '^sleep [0-9]+$' <<< "$settings" || die 'AC Power のスリープ設定を確認できません。'
ensure_setting sleep 0
# "autorestart" only covers recovery from a power failure.
if supports_start_on_connect; then
  ensure_setting autorestartatconnect 1
else
  printf '%s\n' 'この Mac では電源接続時の自動起動への対応を確認できないため、起動設定を変更しません。' >&2
fi
