#!/usr/bin/env bash
set -euo pipefail
src=$(cd "$(dirname "$0")/.." && pwd)/scripts/mac.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export tmp
cd "$tmp"
mkdir bin apps work
: > calls
# Use an isolated copy so that no real installer or downloader can run.
sed -e 's|^bin=/opt/homebrew/bin$|bin="$tmp/bin"|' \
    -e 's|^apps=/Applications$|apps="$tmp/apps"|' \
    -e 's|^export PATH=.*|export PATH="$bin:$PATH"|' \
    -e 's|/private/tmp/agent-nix-rex.XXXXXXXX|"$tmp/work/agent-nix-rex.XXXXXXXX"|' \
    -e "s/^  local sha=.*/  local sha='$(printf test | shasum -a 256 | cut -d' ' -f1)'/" "$src" > test.sh
! grep -Eq '/opt/homebrew|/Applications|/private/tmp|^export PATH="/' test.sh || exit 1
cat > fixture <<'MOCK'
#!/usr/bin/env bash
set -eu
tool=${0##*/}
printf '%s %s\n' "$tool" "$*" >> calls
case "$tool $*" in
  'uname -s') echo Darwin ;;
  'uname -m') echo arm64 ;;
  'id -u') echo 501 ;;
  'brew list '*) exit 1 ;;
  'brew install '*)
    [[ "$HOMEBREW_NO_INSTALL_UPGRADE" == 1 ]]
    case "$2 $3" in
      '--formula mas'|'--formula jq') cp fixture "bin/$3" ;;
      '--cask 1password-cli') cp fixture bin/op ;;
      '--cask chatgpt') app=ChatGPT ;;
      '--cask tailscale-app') app=Tailscale ;;
      '--cask 1password') app=1Password ;;
      *) exit 1 ;;
    esac
    if [[ -n "${app:-}" ]]; then mkdir -p "apps/$app.app/Contents"; touch "apps/$app.app/Contents/Info.plist"; fi ;;
  'curl '*)
    while [[ "$1" != --output ]]; do shift; done
    [[ "$3" == https://dl.superlogical.com/public/rex-app/stable/Rex-1.0.1-2429.dmg ]]
    if [[ -f damaged ]]; then printf wrong > "$2"; else printf test > "$2"; fi ;;
  'hdiutil attach '*)
    [[ "$*" == *'-readonly -nobrowse -noautoopen -mountpoint '* ]]
    mkdir -p "$6/Rex.app/Contents"
    touch "$6/Rex.app/Contents/Info.plist" ;;
  'hdiutil detach '*) [[ "$2" == "$tmp"/work/*/mnt ]]; rm -rf "$2/Rex.app" ;;
  'plutil -extract CFBundleIdentifier '*) if [[ -f wrong-id ]]; then echo other; else echo com.superlogical.rex; fi ;;
  'codesign --verify '*) [[ ! -f unsigned ]] ;;
  'spctl --assess '*) [[ ! -f rejected ]] ;;
  'ditto '*) cp -R "$1" "$2" ;;
  *) echo "Unexpected call: $tool $*" >&2; exit 1 ;;
esac
MOCK
chmod +x fixture
for tool in uname id brew curl hdiutil plutil codesign spctl ditto; do ln -s ../fixture "bin/$tool"; done
run() { bash test.sh "$@" >output 2>&1 || { cat output >&2; exit 1; }; }
reject() { if bash test.sh "$@" >output 2>&1; then echo "unexpected success: $*" >&2; exit 1; fi; }
run plan
reject invalid
[[ ! -s calls ]]
reject check
! grep -Eq '^brew install|^curl' calls || exit 1
touch damaged
reject apply
! grep -q '^hdiutil attach' calls || exit 1
rm damaged
for marker in unsigned wrong-id rejected; do
  touch "$marker"
  reject apply
  [[ ! -d apps/Rex.app && -z "$(ls -A work)" ]]
  rm "$marker"
done
run apply
[[ -f apps/Rex.app/Contents/Info.plist && -z "$(ls -A work)" ]]
[[ $(grep -c '^hdiutil detach' calls) == 4 && $(grep -c '^brew install' calls) == 6 ]]
: >calls
touch apps/Tailscale.app/Contents/keep
run apply
run check
[[ -f apps/Tailscale.app/Contents/keep ]]
touch wrong-id
reject apply
[[ -d apps/Rex.app ]]
! grep -Eq '^brew install|^curl|^ditto' calls || exit 1
echo 'mac: offline tests passed'
