#!/usr/bin/env bash
# macOS + Xcode + Flutter. 기존 사용자의 기기를 사용하지 않는다.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname)" == Darwin ]] || { echo "macOS/Xcode required" >&2; exit 1; }
kind="${1:?iphone or ipad}"
case "$kind" in iphone|ipad) ;; *) exit 2;; esac
bundle=com.wonjongseo.swipeclean
work="$(mktemp -d)"
udid=""
cleanup() {
  if [[ -n "$udid" ]]; then
    xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
    xcrun simctl delete "$udid" >/dev/null 2>&1 || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT
python3 -m venv "$work/venv"
"$work/venv/bin/pip" install --quiet Pillow==11.3.0
py="$work/venv/bin/python"
xcrun simctl list devices available -j > "$work/devices.json"
read -r runtime type < <("$py" - "$work/devices.json" "$kind" <<'PY'
import json,re,sys
data=json.load(open(sys.argv[1]))['devices']
kind=sys.argv[2]
patterns=([r'iPhone 17 Pro Max',r'iPhone 16 Pro Max',r'iPhone 15 Pro Max',r'iPhone 14 Pro Max'] if kind=='iphone' else [r'iPad Pro 13-inch',r'iPad Pro \(12\.9-inch\)'])
for runtime,devices in reversed(list(data.items())):
    if '.iOS-' not in runtime:
        continue
    for pattern in patterns:
        for device in devices:
            if re.search(pattern,device['name']) and device.get('deviceTypeIdentifier'):
                print(runtime,device['deviceTypeIdentifier'])
                sys.exit(0)
raise SystemExit('No compatible iPhone/iPad simulator type installed')
PY
)
udid="$(xcrun simctl create "SwipeCleanStore-$kind-$$" "$type" "$runtime")"
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b
xcrun simctl status_bar "$udid" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
xcrun simctl ui "$udid" appearance light
"$py" tool/create_screenshot_samples.py "$work/samples"
xcrun simctl addmedia "$udid" "$work/samples/"*.jpg
flutter pub get
# 동일 ID 앱을 먼저 설치해 전용 시뮬레이터에서만 사진 권한을 부여한다.
flutter build ios --simulator --debug --dart-define=ADMOB_TEST_MODE=true
xcrun simctl install "$udid" build/ios/iphonesimulator/Runner.app
xcrun simctl privacy "$udid" grant photos "$bundle"
flutter drive --debug --no-pub --driver=test_driver/store_screenshots_driver.dart \
  --target=integration_test/store_screenshots_test.dart -d "$udid" \
  --dart-define=ADMOB_TEST_MODE=true --dart-define=STORE_SCREENSHOT_CAPTURE=true
data="$(xcrun simctl get_app_container "$udid" "$bundle" data)"
source_dir="$data/tmp/swipeclean-store-captures"
test -d "$source_dir"
target="docs/store-screenshots/$kind"
mkdir -p "$target"
cp -R "$source_dir/." "$target/"
"$py" tool/verify_store_screenshots.py docs/store-screenshots "$kind"
