#!/usr/bin/env bash
# Install the shared Xcode toolchain as an administrator. Simulator devices
# belong to the invoking user, so create them separately with "device".
set -euo pipefail

die() { printf 'apple: %s\n' "$*" >&2; exit 1; }

[[ $# == 1 ]] || die 'usage: apple.sh plan|apply|check|device|check-device'
case "$1" in
  plan)
    printf '%s\n' \
      '管理者: 未導入なら mas install 497799835 で Xcode を取得します。' \
      '初期設定時は対話でライセンスを確認し、sudo で必要なコンポーネントを導入します。' \
      'iOS Simulator ランタイムが見つからない場合は scan-and-mount で再確認し、利用できるものがなければダウンロードします。' \
      '利用者: device で使用可能な iPhone を確認し、必要な場合だけ作成します。'
    exit 0 ;;
  apply|check|device|check-device) ;;
  *) die 'usage: apple.sh plan|apply|check|device|check-device' ;;
esac

[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || die 'Appleシリコンの Mac が必要です。'
[[ "$(id -u)" != 0 ]] || die 'root では実行できません。'
command -v jq >/dev/null || die 'jq が必要です。'
app=/Applications/Xcode.app
# Keep other projects' xcode-select setting intact.
export DEVELOPER_DIR="$app/Contents/Developer"
build="$DEVELOPER_DIR/usr/bin/xcodebuild"

if [[ "$1" == apply && ! -e "$app" && ! -L "$app" ]]; then
  command -v mas >/dev/null || die 'brew install mas を実行してください。'
  printf '%s\n' 'App Store から Xcode をインストールします。管理者権限を求められる場合があります。'
  mas install 497799835 || die 'App Store にサインインし、Xcode を「入手」してから再実行してください。'
fi
[[ -x "$build" ]] || die '正しい Xcode.app が /Applications にありません。管理者が既存の配置を確認してください。'
if ! "$build" -checkFirstLaunchStatus; then
  [[ "$1" == apply && -t 0 ]] || die '管理者が対話端末から apple.sh apply を実行してください。'
  # Xcode installed by mas uses the Mac App Store signing certificate (Apple TN3127).
  xcode_id='identifier "com.apple.dt.Xcode"'
  app_store='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9]'
  /usr/bin/codesign --verify -R="$xcode_id and (anchor apple or ($app_store))" "$app" ||
    die 'Xcode の署名を確認できません。'
  printf '%s\n' 'ライセンスの確認と初期セットアップを sudo で実行します。内容を読んで判断してください。'
  /usr/bin/sudo "$build" -license || die 'ライセンスの確認を完了できませんでした。'
  /usr/bin/sudo "$build" -runFirstLaunch || die '初期セットアップに失敗しました。'
  "$build" -checkFirstLaunchStatus || die 'Xcode の初期セットアップが未完了です。'
fi
"$build" -version

# Distinguish a failed CoreSimulator query from an empty list. Do not
# download a multi-GB runtime just because the service is unreachable.
refresh_ios_runtime() {
  runtime=$(/usr/bin/xcrun simctl list runtimes -j | jq -r '
    [.runtimes[] | select(.isAvailable == true and
      (.identifier | startswith("com.apple.CoreSimulator.SimRuntime.iOS-")))]
    | sort_by(.version | split(".") | map(tonumber))
    | last | .identifier // empty') || die 'iOS ランタイムを列挙できません。'
}
refresh_ios_runtime
if [[ -z "$runtime" && "$1" == apply ]]; then
  # An installed image may not be mounted yet. Downloading it again can fail as a duplicate.
  /usr/bin/xcrun simctl runtime scan-and-mount || die 'Simulator ランタイムの再スキャンに失敗しました。'
  refresh_ios_runtime
  if [[ -z "$runtime" ]]; then
    "$build" -downloadPlatform iOS || die 'ランタイムを取得できませんでした。'
    refresh_ios_runtime
  fi
fi
[[ -n "$runtime" ]] || die '利用可能な iOS ランタイムがありません。Xcode の設定でコンポーネントを確認してください。'
printf 'iOS Simulator: %s\n' "$runtime"
[[ "$1" == device || "$1" == check-device ]] || exit 0

# Work in this user's simulator set. Never erase, boot or replace a device.
iphone=$(/usr/bin/xcrun simctl list devices -j | jq -r --arg runtime "$runtime" '
  [.devices[$runtime][]? | select(.isAvailable == true and
    ((.deviceTypeIdentifier // "") | startswith("com.apple.CoreSimulator.SimDeviceType.iPhone-")))]
  | first | .udid // empty')
if [[ -z "$iphone" ]]; then
  [[ $1 == device ]] || die 'iPhone Simulator が未作成です。'
  model=$(/usr/bin/xcrun simctl list runtimes -j | jq -r --arg runtime "$runtime" '
    [.runtimes[] | select(.identifier == $runtime) | .supportedDeviceTypes[]?.identifier
      | select(startswith("com.apple.CoreSimulator.SimDeviceType.iPhone-"))]
    | first // empty')
  [[ -n "$model" ]] || die '対応する iPhone の機種を取得できません。Xcode で iPhone を作成してください。'
  iphone=$(/usr/bin/xcrun simctl create 'agent-nix iPhone' "$model" "$runtime")
fi
[[ -n "$iphone" ]] || die 'iPhone の識別子を取得できません。'
printf 'iPhone UDID: %s\n' "$iphone"
