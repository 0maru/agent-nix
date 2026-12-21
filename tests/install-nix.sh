#!/usr/bin/env bash
# Run setup.sh with isolated system paths, offline OS steps and a fake Nix installer.
set -euo pipefail
src=$(cd "$(dirname "$0")/.." && pwd)
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
export sandbox HOME="$sandbox/home" TMPDIR="$sandbox/tmp"
cd "$sandbox"
mkdir -p bin scripts tmp home etc/nix
for tool in bash cp dirname ln mkdir mktemp rm rmdir shasum; do
  ln -s "$(command -v "$tool")" "bin/$tool"
done
for step in mac-power mac apple ubuntu profile; do
  cat > "scripts/$step.sh" <<'MOCK'
echo "$0 $*" >> calls
MOCK
done
cat > scripts/nix.sh <<'MOCK'
set -eu
[[ $1 == build && $3 == --out-link ]]
nix --version
mkdir "$4"
ln -s /usr/bin/true "$4/activate"
MOCK
cat > installer <<'MOCK'
set -eu
echo "install $*" >> calls
test "$*" = '--daemon --no-channel-add'
test -z "${NIX_INSTALLER_YES:-}"
if test -f decline; then exit 1; fi
if test -f incomplete; then exit 0; fi
mkdir -p nix/var/nix/profiles/default/bin
cp fixture nix/var/nix/profiles/default/bin/nix
MOCK
cat > fixture <<'MOCK'
#!/bin/bash
set -eu
cmd=${0##*/}
echo "$cmd $*" >> calls
case "$cmd $*" in
  "uname -s") echo "$os" ;;
  "uname -m") if [[ $os == Darwin ]]; then echo arm64; else echo x86_64; fi ;;
  "id -un") echo "$account" ;;
  "diskutil apfs list") if [[ -f volume ]]; then echo 'Name: Nix Store'; fi ;;
  "curl "*)
    [[ $9 == https://releases.nixos.org/nix/nix-*/install && $7 == -o && $8 == "$TMPDIR"/*/install ]]
    cp installer "$8"
    if [[ -f damaged ]]; then echo '# damaged' >> "$8"; fi ;;
  "nix --extra-experimental-features nix-command store info --json")
    [[ $NIX_REMOTE == daemon && ! -f offline && ! -f legacy ]] ;;
  "nix --extra-experimental-features nix-command store ping")
    [[ $NIX_REMOTE == daemon && ! -f offline && -f legacy ]] ;;
  "nix --version") echo 'nix (Nix) test' ;;
  *) echo "unexpected: $cmd $*" >&2; exit 1 ;;
esac
MOCK
chmod +x fixture
for tool in uname id curl diskutil; do ln -s ../fixture "bin/$tool"; done
# Expand the variables in the isolated copy, not while generating it.
# shellcheck disable=SC2016
sed -e 's|^    export PATH=.*|    export PATH="$sandbox/bin"|' \
    -e 's|:/nix/var/|:$sandbox/nix/var/|' \
    -e 's|expected_home=/Users/agent|expected_home=$HOME|' "$src/setup.sh" > setup.sh
# shellcheck disable=SC2016
sed -e 's|^export PATH=.*|export PATH="$sandbox/bin:$sandbox/nix/var/nix/profiles/default/bin"|' \
    -e 's|in /nix /etc/nix/nix.conf|in nix etc/nix/nix.conf|' \
    -e 's|/run/systemd/system|run/systemd/system|' -e 's/-t 0/-f terminal/' \
    -e "s/^  sha=.*/  sha=$(shasum -a 256 installer | cut -d' ' -f1)/" \
    "$src/scripts/install-nix.sh" > scripts/install-nix.sh
! grep -E 'export PATH=/|:/nix/|in /nix|/run/systemd/system' setup.sh scripts/install-nix.sh || exit 1
setup() { PATH="$sandbox/bin" /bin/bash setup.sh "$@" >output 2>&1; }
run() { setup "$@" || { cat output calls >&2; exit 1; }; }
reject() { if setup "$@"; then echo "unexpected success: $*" >&2; exit 1; fi; }

export os=Darwin account=admin
run admin plan
grep -q '^scripts/mac-power.sh plan$' calls
grep -q 'マルチユーザー' output
reject admin check
reject admin apply  # no interactive terminal
touch terminal volume
reject admin apply
rm volume
mkdir nix
reject admin apply
rmdir nix
touch etc/nix/nix.conf
reject admin apply
rm etc/nix/nix.conf
account=agent reject agent apply minimal
grep -q 'admin apply' output
! grep -Eq '^(curl|install|nix) ' calls || exit 1

touch damaged
reject admin apply
grep -q 'SHA-256' output
! grep -q '^install ' calls || exit 1
rm damaged
for marker in decline incomplete; do
  touch "$marker"
  reject admin apply
  rm "$marker"
done
: > calls
NIX_INSTALLER_YES=1 run admin apply
grep -q '^scripts/mac-power.sh apply$' calls
run admin check
grep -q '^scripts/mac-power.sh check$' calls
run admin apply
touch offline
reject admin check
reject admin apply
rm offline
account=agent run agent apply minimal
grep -q '^scripts/profile.sh apply minimal' calls
[[ $(grep -c '^curl ' calls) == 1 && $(grep -c '^install ' calls) == 1 ]]
[[ -z "$(ls -A tmp)" ]]

mv nix mac-nix
export os=Linux
: > calls
reject admin apply --headless
! grep -q '^curl ' calls || exit 1
mkdir -p run/systemd/system
if command -v sha256sum >/dev/null; then ln -s "$(command -v sha256sum)" bin/sha256sum; fi
run admin apply --headless
touch legacy
run admin check --headless
grep -q 'store ping$' calls
grep -q '^scripts/ubuntu.sh apply --headless$' calls
! grep -q '^scripts/mac-power.sh ' calls || exit 1
[[ $(grep -c '^install ' calls) == 1 ]]
echo 'Nix: offline tests passed'
