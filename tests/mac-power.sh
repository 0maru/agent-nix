#!/usr/bin/env bash
# Replace both privileged and read-only commands before exercising apply.
set -euo pipefail
src=$(cd "$(dirname "$0")/.." && pwd)/scripts/mac-power.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export tmp
cd "$tmp"
# Expand $tmp when the isolated script runs.
# shellcheck disable=SC2016
sed -e 's|^export PATH=.*|export PATH="$tmp:/usr/bin:/bin" LC_ALL=C|' \
    -e 's|/usr/bin/pmset|"$tmp/pmset"|g' -e 's|/usr/bin/sudo|"$tmp/sudo"|g' "$src" > test.sh
! grep -Eq '/usr/bin/(pmset|sudo)|^export PATH=/' test.sh || exit 1
cat > fixture <<'MOCK'
#!/bin/bash
set -eu
cmd=${0##*/}
echo "$cmd $*" >> calls
case "$cmd $*" in
  'uname -s') echo Darwin ;;
  'uname -m') echo arm64 ;;
  'id -un') echo admin ;;
  'pmset -g cap')
    [[ ! -f broken ]] || exit 1
    printf 'Capabilities for AC Power:\n sleep\n displaysleep\n autorestart\n'
    if [[ ! -f legacy ]]; then echo ' autorestartatconnect'; fi
    printf 'Capabilities for UPS Power:\n autorestartatconnect\n' ;;
  'pmset -g custom')
    printf 'Battery Power:\n sleep 0\nAC Power:\n displaysleep 0\n disksleep 0\n autorestart 1\n'
    if [[ ! -f missing ]]; then printf ' sleep                %s\n' "$(cat timer)"; fi
    printf ' autorestartatconnect %s\nUPS Power:\n sleep 7\n' "$(cat boot)" ;;
  "sudo $tmp/pmset -c sleep 0")
    [[ ! -f denied ]] || exit 1
    echo 0 > timer ;;
  "sudo $tmp/pmset -c autorestartatconnect 1")
    [[ ! -f legacy ]] || exit 1
    if [[ ! -f ignored ]]; then echo 1 > boot; fi ;;
  *) echo "unexpected: $cmd $*" >&2; exit 1 ;;
esac
MOCK
chmod +x fixture
for tool in uname id pmset sudo; do ln -s fixture "$tool"; done
run() { bash test.sh "$@" >output 2>&1 || { cat output calls >&2; exit 1; }; }
reject() { if bash test.sh "$@" >output 2>&1; then echo "unexpected success: $*" >&2; exit 1; fi; }

: > calls
echo 10 > timer
echo 0 > boot
run plan
grep -q '自動スリープ' output
[[ ! -s calls ]]
reject check
for marker in broken missing; do
  touch "$marker"
  reject apply
  rm "$marker"
done
! grep -q '^sudo ' calls || exit 1
run apply
run check
run apply
[[ $(grep -c '^sudo ' calls) == 2 ]]
[[ $(cat timer) == 0 && $(cat boot) == 1 ]]

# An older desktop may expose a saved key but only support power-failure recovery.
: > calls
touch legacy
echo 10 > timer
echo 0 > boot
run apply
grep -q '起動設定を変更しません' output
run check
[[ $(grep -c '^sudo ' calls) == 1 && $(cat boot) == 0 ]]
rm legacy

# Check must catch an unset startup flag. A successful no-op write must also fail.
: > calls
reject check
! grep -q '^sudo ' calls || exit 1
touch ignored
reject apply
grep -q '反映されません' output
echo 10 > timer
touch denied
reject apply
grep -q '変更できません' output
echo 'mac-power: offline tests passed'
