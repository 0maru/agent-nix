#!/usr/bin/env bash
# Exercise both ABIs without downloading tools, accepting licenses, or starting a VM.
set -euo pipefail
script="$(cd "$(dirname "$0")"/.. && pwd)/scripts/android.sh"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
export PATH="$temp/bin:$PATH"
unset ANDROID_HOME ANDROID_USER_HOME ANDROID_AVD_HOME ANDROID_SDK_ROOT
mkdir "$temp/bin"

cat > "$temp/bin/uname" <<'MOCK'
#!/usr/bin/env bash
case "$1" in
  -s) echo "$os" ;;
  -m) echo "$arch" ;;
  *) exit 1 ;;
esac
MOCK
cat > "$temp/bin/sdkmanager" <<'MOCK'
#!/usr/bin/env bash
set -eu
echo sdkmanager >> "$HOME/changes"
[[ $1 == "--sdk_root=$ANDROID_HOME" && $2 == --install && $3 == platform-tools &&
   $4 == emulator && $5 == 'platforms;android-35' &&
   $6 == "system-images;android-35;google_apis;$abi" && $# -eq 6 ]]
# SDK Manager can exit successfully even after a user declined a license.
[[ ${decline:-} != yes ]] || exit 0
cd "$ANDROID_HOME"
mkdir -p platform-tools emulator platforms/android-35 "system-images/android-35/google_apis/$abi"
echo jar > platforms/android-35/android.jar
echo image > "system-images/android-35/google_apis/$abi/system.img"
printf '#!/bin/bash\n[[ $1 == version ]]\n' > platform-tools/adb
cat > emulator/emulator <<'EMULATOR'
#!/usr/bin/env bash
case "$1" in
  -list-avds) echo agent_api35 ;;
  -accel-check) [[ ${no_accel:-} != yes ]] ;;
  *) exit 1 ;;
esac
EMULATOR
chmod +x platform-tools/adb emulator/emulator
MOCK
cat > "$temp/bin/avdmanager" <<'MOCK'
#!/usr/bin/env bash
set -eu
echo avdmanager >> "$HOME/changes"
[[ $1 == create && $2 == avd && $3 == -n && $4 == agent_api35 &&
   $5 == -k && $6 == "system-images;android-35;google_apis;$abi" &&
   $7 == -p && $8 == "$ANDROID_AVD_HOME/agent_api35.avd" && $# -eq 8 ]]
read -r answer
[[ $answer == no ]]
mkdir "$8"
echo "path=$8" > "$ANDROID_AVD_HOME/$4.ini"
echo "image.sysdir.1=system-images/android-35/google_apis/$abi/" > "$8/config.ini"
MOCK
printf '#!/bin/bash\nexit 0\n' > "$temp/bin/java"
chmod +x "$temp"/bin/*

must_fail() {
  if bash "$script" "$@" >"$temp/failure" 2>&1; then
    echo "unexpected success: $*" >&2
    exit 1
  fi
}
export os arch abi
for os in Darwin Linux; do
  case "$os" in
    Darwin) arch=arm64; abi=arm64-v8a ;;
    Linux) arch=x86_64; abi=x86_64 ;;
  esac
  export HOME="$temp/test home $os"
  mkdir "$HOME"
  bash "$script" plan >/dev/null
  must_fail check
  [[ -z $(ls -A "$HOME") ]]
  bash "$script" apply >/dev/null
  bash "$script" apply >/dev/null
  bash "$script" check >/dev/null
  no_accel=yes must_fail check
  config="$HOME/.android/avd/agent_api35.avd/config.ini"
  echo other > "$config"
  must_fail apply
  [[ $(cat "$config") == other ]]
  [[ $(cat "$HOME/changes") == $'sdkmanager\navdmanager' ]]
done

export HOME="$temp/denied"
mkdir "$HOME"
ANDROID_HOME="$HOME/../outside" must_fail apply
ln -s "$temp" "$HOME/redirect"
ANDROID_HOME="$HOME/redirect/sdk" must_fail apply
arch=unsupported must_fail apply
decline=yes must_fail apply
[[ $(cat "$HOME/changes") == sdkmanager && ! -e $HOME/.android/avd ]]
echo 'Android tests passed.'
