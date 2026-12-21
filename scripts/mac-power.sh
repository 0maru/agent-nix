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
if grep -Fxq autorestartatconnect <<< "$capabilities"; then
  ensure_setting autorestartatconnect 1
else
  printf '%s\n' 'この Mac では pmset で電源接続時の自動起動を設定できないため、起動設定を変更しません。' >&2
fi
