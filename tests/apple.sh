#!/usr/bin/env bash
# Offline fixtures only. Redirect every system path before invoking the copy.
set -euo pipefail
src=$(cd "$(dirname "$0")/.." && pwd)/scripts/apple.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export tmp
export PATH="$tmp:$PATH"
cd "$tmp"
: > calls
sed -e 's|^app=/Applications/Xcode.app$|app="$tmp/Xcode.app"|' \
    -e 's|/usr/bin/xcrun|"$tmp/xcrun"|g' -e 's|/usr/bin/codesign|"$tmp/codesign"|g' \
    -e 's|/usr/bin/sudo|"$tmp/sudo"|g' -e 's/-t 0/-f "$tmp\/terminal"/' "$src" > test.sh
! grep -E '^app=/|/usr/bin/(xcrun|codesign|sudo)' test.sh || exit 1
cat > fixture <<'MOCK'
#!/usr/bin/env bash
set -eu
cmd=${0##*/}
echo "$cmd $*" >> calls
case "$cmd $*" in
  "uname -s") echo Darwin ;;
  "uname -m") echo arm64 ;;
  "id -u") echo 501 ;;
  "mas install 497799835")
    [[ ! -f signed-out ]] || exit 1
    mkdir -p "$DEVELOPER_DIR/usr/bin"
    ln -s "$tmp/fixture" "$DEVELOPER_DIR/usr/bin/xcodebuild" ;;
  "codesign --verify "*)
    # Pin the grouping so both signing paths require Xcode's identifier.
    requirement='-R=identifier "com.apple.dt.Xcode" and (anchor apple or (anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9]))'
    [[ $# == 3 && $2 == "$requirement" && $3 == "$tmp/Xcode.app" && ! -f unsigned ]] ;;
  "sudo "*) "$@" ;;
  "xcodebuild -version") echo 'Xcode test' ;;
  "xcodebuild -checkFirstLaunchStatus") [[ -f ready ]] ;;
  "xcodebuild -license") [[ -f approved ]] ;;
  "xcodebuild -runFirstLaunch") touch ready ;;
  "xcodebuild -downloadPlatform iOS") touch installed ;;
  "xcrun simctl runtime scan-and-mount")
    [[ ! -f scan-fails ]] || exit 1
    if [[ -f unmounted ]]; then mv unmounted installed; fi
    if [[ -f fail-recheck ]]; then touch broken; fi ;;
  "xcrun simctl list runtimes -j")
    [[ ! -f broken ]] || exit 1
    if [[ -f installed ]]; then
      printf '%s\n' '{"runtimes":[
        {"isAvailable":true,"version":"18.10","identifier":"com.apple.CoreSimulator.SimRuntime.iOS-18-10",
         "supportedDeviceTypes":[{"identifier":"com.apple.CoreSimulator.SimDeviceType.iPhone-16"}]},
        {"isAvailable":true,"version":"18.9","identifier":"com.apple.CoreSimulator.SimRuntime.iOS-18-9"}]}'
    else
      printf '%s\n' '{"runtimes":[
        {"isAvailable":true,"version":"26","identifier":"com.apple.CoreSimulator.SimRuntime.watchOS-26"},
        {"isAvailable":false,"version":"26","identifier":"com.apple.CoreSimulator.SimRuntime.iOS-26"}]}'
    fi ;;
  "xcrun simctl list devices -j")
    if [[ -f created ]]; then
      echo '{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-18-10":[{"isAvailable":true,"deviceTypeIdentifier":"com.apple.CoreSimulator.SimDeviceType.iPhone-16","udid":"test-udid"}]}}'
    else
      echo '{"devices":{}}'
    fi ;;
  "xcrun simctl create agent-nix iPhone com.apple.CoreSimulator.SimDeviceType.iPhone-16 com.apple.CoreSimulator.SimRuntime.iOS-18-10")
    touch created
    echo test-udid ;;
  *) echo "unexpected: $cmd $*" >&2; exit 1 ;;
esac
MOCK
chmod +x fixture
for tool in id uname mas sudo codesign xcrun; do ln -s fixture "$tool"; done

run() { bash test.sh "$@" >output 2>&1 || { cat output >&2; exit 1; }; }
reject() { if bash test.sh "$@" >output 2>&1; then cat calls output >&2; echo "unexpected success at line ${BASH_LINENO[0]}: $*" >&2; exit 1; fi; }
run plan
grep -q 'scan-and-mount' output
reject unknown
[[ ! -s calls ]]
reject check
[[ ! -e Xcode.app ]]
touch signed-out
reject apply
grep -q 'App Store' output
rm signed-out
reject apply  # no terminal
[[ -d Xcode.app && ! -f ready ]]
touch terminal unsigned
reject apply
grep -q 'Xcode の署名' output
! grep -q '^sudo ' calls || exit 1
rm unsigned
reject apply  # license declined
grep -q '^xcodebuild -license$' calls
[[ ! -f ready ]]
touch approved broken
reject apply  # failed simctl must not start a download
[[ -f ready && ! -f installed ]]
rm broken
reject check
reject check-device
reject device
! grep -Eq '^xcrun simctl runtime scan-and-mount|^xcodebuild -downloadPlatform' calls || exit 1
run apply
grep -q 'iOS-18-10' output
run check
run apply
[[ ! -f created ]]
reject check-device
run device
run check-device
run device
grep -q 'test-udid' output
[[ $(grep -c '^xcrun simctl runtime scan-and-mount' calls) == 1 ]]
[[ $(grep -c '^mas ' calls) == 2 && $(grep -c '^xcodebuild -downloadPlatform iOS' calls) == 1 ]]
[[ $(grep -c '^xcrun simctl create ' calls) == 1 && $(grep -c '^xcodebuild -runFirstLaunch' calls) == 1 ]]

# An unmounted image should be rediscovered without another download.
: > calls
mv installed unmounted
run apply
grep -q 'iOS-18-10' output
[[ $(grep -c '^xcrun simctl runtime scan-and-mount' calls) == 1 ]]

# Neither a failed scan nor a failed recheck is evidence of a missing runtime.
rm installed
touch scan-fails
reject apply
grep -q '再スキャンに失敗' output
rm scan-fails
touch fail-recheck
reject apply
grep -q 'ランタイムを列挙できません' output
! grep -q '^xcodebuild -downloadPlatform' calls || exit 1
echo 'apple: offline tests passed'
