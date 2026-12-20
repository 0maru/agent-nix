#!/usr/bin/env bash
set -euo pipefail
src=$(cd "$(dirname "$0")/.." && pwd)/scripts/mac.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export tmp
cd "$tmp"
mkdir bin apps work
: > calls
cat > installer <<'INSTALL'
set -eu
[[ "$INTERACTIVE" == 1 ]]
echo bootstrap >> calls
mkdir -p homebrew/bin
cp fixture homebrew/bin/brew
INSTALL
# Use an isolated copy so that no real installer or downloader can run.
sed -e 's|^prefix=/opt/homebrew$|prefix="$tmp/homebrew"|' \
    -e 's|^clt=/Library/Developer/CommandLineTools$|clt="$tmp/clt"|' \
    -e 's|^apps=/Applications$|apps="$tmp/apps"|' \
    -e 's|^export PATH=.*|export PATH="$tmp/bin:$bin:$PATH"|' \
    -e 's|/private/tmp/agent-nix-|"$tmp/work"/agent-nix-|' \
    -e 's/-t 0/-f tty/' \
    -e "s/^  local brew_sha=.*/  local brew_sha='$(shasum -a 256 installer | cut -d' ' -f1)'/" \
    -e "s/^  local sha=.*/  local sha='$(printf test | shasum -a 256 | cut -d' ' -f1)'/" "$src" > test.sh
! grep -Eq '/opt/homebrew|/Library/Developer|/Applications|/private/tmp|^export PATH="/' test.sh || exit 1
cat > fixture <<'MOCK'
#!/usr/bin/env bash
set -eu
tool=${0##*/}
printf '%s %s\n' "$tool" "$*" >> calls
case "$tool $*" in
  'uname -s') echo Darwin ;;
  'uname -m') echo arm64 ;;
  'id -u') echo 501 ;;
  'xcode-select --install') exit 0 ;;
  'xcode-select -p'|'xcrun --find git') [[ -f xcode-ready ]] ;;
  'brew list '*) exit 1 ;;
  'brew install '*)
    [[ "$HOMEBREW_NO_INSTALL_UPGRADE" == 1 ]]
    case "$2 $3" in
      '--formula mas'|'--formula jq') cp fixture "homebrew/bin/$3" ;;
      '--formula swiftlint')
        [[ "$DEVELOPER_DIR" == "$tmp/apps/Xcode.app/Contents/Developer" ]]
        cp fixture homebrew/bin/swiftlint ;;
      '--cask 1password-cli') cp fixture homebrew/bin/op ;;
      '--cask google-chrome') app='Google Chrome' ;;
      '--cask orbstack') app=OrbStack ;;
      '--cask claude') app=Claude ;;
      '--cask chatgpt') app=ChatGPT ;;
      '--cask tailscale-app') app=Tailscale ;;
      '--cask 1password') app=1Password ;;
      *) exit 1 ;;
    esac
    if [[ -n "${app:-}" ]]; then mkdir -p "apps/$app.app/Contents"; touch "apps/$app.app/Contents/Info.plist"; fi ;;
  'curl '*)
    while [[ "$1" != --output ]]; do shift; done
    if [[ "$3" == https://raw.githubusercontent.com/Homebrew/install/*/install.sh ]]; then
      cp installer "$2"
      if [[ -f bad-installer ]]; then echo '# damaged' >> "$2"; fi
      exit 0
    fi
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
for tool in uname id xcode-select xcrun curl hdiutil plutil codesign spctl ditto; do ln -s ../fixture "bin/$tool"; done
run() { bash test.sh "$@" >output 2>&1 || { cat output >&2; exit 1; }; }
reject() { if bash test.sh "$@" >output 2>&1; then echo "unexpected success: $*" >&2; exit 1; fi; }
run plan
grep -q 'brew install --cask claude' output
run plan --after-xcode
grep -q 'brew install --formula swiftlint' output
reject invalid
reject apply --invalid
[[ ! -s calls ]]
reject check
! grep -Eq '^brew install|^curl|^xcode-select --install' calls || exit 1
reject apply
grep -q '^xcode-select --install' calls
mkdir -p clt/usr/bin
cp fixture clt/usr/bin/git
reject apply
touch tty
mkdir homebrew
reject apply
rmdir homebrew
reject check
! grep -q '^curl' calls || exit 1
touch bad-installer
reject apply
[[ ! -e homebrew && -z "$(ls -A work)" ]]
grep -q 'SHA-256' output
rm bad-installer
touch damaged
reject apply
[[ -x homebrew/bin/brew && ! -e homebrew/bin/swiftlint ]]
! grep -q '^hdiutil attach' calls || exit 1
rm damaged
for marker in unsigned wrong-id rejected; do
  touch "$marker"
  reject apply
  [[ ! -d apps/Rex.app && -z "$(ls -A work)" ]]
  rm "$marker"
done
run apply
reject check --after-xcode
run apply --after-xcode
[[ -x homebrew/bin/swiftlint && -d 'apps/Google Chrome.app' && -d apps/OrbStack.app && -d apps/Claude.app ]]
[[ -f apps/Rex.app/Contents/Info.plist && -z "$(ls -A work)" ]]
[[ $(grep -c '^hdiutil detach' calls) == 4 && $(grep -c '^brew install' calls) == 10 ]]
[[ $(grep -c '^bootstrap' calls) == 1 ]]
: >calls
rm clt/usr/bin/git
touch xcode-ready apps/Tailscale.app/Contents/keep
run apply
run check
run apply --after-xcode
run check --after-xcode
[[ -f apps/Tailscale.app/Contents/keep ]]
touch wrong-id
reject apply
[[ -d apps/Rex.app ]]
! grep -Eq '^brew install|^curl|^ditto|^xcode-select --install' calls || exit 1
echo 'mac: offline tests passed'
