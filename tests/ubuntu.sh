#!/usr/bin/env bash
# Offline Ubuntu fixture. Replace the filesystem root and all privileged commands.
set -euo pipefail
src="$(cd "$(dirname "$0")/.." && pwd)/scripts/ubuntu.sh"
sandbox=$(mktemp -d)
export sandbox
trap 'rm -rf "$sandbox"' EXIT
cd "$sandbox"
mkdir -p bin etc/apt/sources.list.d
printf 'ID=ubuntu\nVERSION_ID=24.04\n' > etc/os-release
: > packages
: > actions
sed -e 's|^export PATH=.*|export PATH="$sandbox/bin:$PATH"|' \
  -e 's|/usr/share/|$sandbox/usr/share/|g' -e 's|/etc/|$sandbox/etc/|g' "$src" > setup
grep -Fq 'export PATH="$sandbox/bin:$PATH"' setup
! grep -E '[ =]/(etc|usr/share)/' setup || exit 1

cat > bin/mock <<'MOCK'
#!/usr/bin/env bash
set -eu
case "${0##*/}" in
  uname) echo x86_64 ;;
  dpkg) echo amd64 ;;
  dpkg-query) grep -Fx "$3" packages >/dev/null && echo installed ;;
  sudo)
    echo "$*" >> actions
    case "$1" in
      apt-get)
        if [[ $2 == install ]]; then
          for word in "$@"; do
            if [[ $word == */chatgpt.deb ]]; then word=chatgpt; fi
            echo "$word" >> packages
          done
        fi ;;
      install)
        [[ $6 == "$sandbox"/* && ! -e $6 ]]
        mkdir -p "$(dirname "$6")"
        cp "$5" "$6" ;;
      *) exit 1 ;;
    esac ;;
  curl)
    [[ $7 == -o && $9 == https://* ]]
    echo "$9" > "$8" ;;
  gpg) cp "$6" "$5" ;;
  sha256sum)
    read -r hash file
    [[ ${bad_hash:-no} == no && ${#hash} == 64 && -s $file ]] || exit 1
    grep -q '^https://' "$file" ;;
  *) exit 1 ;;
esac
MOCK
chmod +x bin/mock
for tool in uname dpkg dpkg-query sudo curl gpg sha256sum; do ln -s mock "bin/$tool"; done

run() { bash setup "$@" >output 2>&1 || { cat output >&2; exit 1; }; }
reject() { if bash setup "$@" >output 2>&1; then echo "unexpected success: $*" >&2; exit 1; fi; }
run plan
! grep -q 'ChatGPT Desktop' output || exit 1
run plan --desktop
grep -q 'ChatGPT Desktop' output
! grep -Eq '(^| )1password( |$)' output || exit 1
reject check
reject apply --unexpected
reject apply --headless --desktop
list=etc/apt/sources.list.d
echo 'URIs: https://pkgs.tailscale.com/stable/ubuntu' > "$list/existing.sources"
reject apply
[[ ! -s actions ]]
rm "$list/existing.sources"
bad_hash=yes reject apply
[[ ! -e usr && ! -e $list/tailscale.list ]]
run apply
grep -q 'signed-by=' "$list/tailscale.list"
grep -q 'signed-by=' "$list/1password.list"
for pkg in tailscale 1password-cli libglu1-mesa xz-utils zip build-essential \
  libgbm1 libatk-bridge2.0-0t64 libcups2t64 libglib2.0-0t64 fonts-noto-cjk; do
  grep -Fxq "$pkg" packages
done
! grep -Exq "1password|chatgpt" packages || exit 1
: > actions
run apply
run check
reject check --desktop
mkdir -p usr/share/wayland-sessions usr/share/xsessions
touch usr/share/wayland-sessions/ubuntu.desktop
run plan
grep -q 'ChatGPT Desktop' output
reject check
run check --headless
run apply --headless
[[ ! -s actions ]]
bad_hash=yes reject apply
! grep -Fxq chatgpt packages || exit 1
run apply
run check
grep -Fxq chatgpt packages
! grep -Fxq 1password packages || exit 1
mv usr/share/wayland-sessions/ubuntu.desktop usr/share/xsessions/
run plan
grep -q 'ChatGPT Desktop' output
rm usr/share/xsessions/ubuntu.desktop
: > actions
run apply --desktop
run check --desktop
reject check --desktop-with-1password
[[ ! -s actions ]]
run apply --desktop-with-1password
run check --desktop-with-1password
grep -Fxq 1password packages
: > actions
run apply --desktop-with-1password
[[ ! -s actions ]]
echo 'unrelated' > "$list/1password.list"
reject apply
grep -Fxq unrelated "$list/1password.list"
echo 'ubuntu: offline tests passed'
