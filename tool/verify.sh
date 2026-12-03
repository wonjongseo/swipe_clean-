#!/usr/bin/env bash
# 실기기와 배포 비밀키 없이 실행하는 호스트 검증. 소스를 자동 변경하지 않는다.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 tool/check_localizations.py
python3 tool/check_release.py --source-only
command -v flutter >/dev/null || { echo "Flutter SDK 필요"; exit 1; }
flutter --version
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
flutter build appbundle --release --dart-define=ADMOB_TEST_MODE=true
if [[ "$(uname -s)" == Darwin ]]; then
  xcodebuild -version
  xcrun --sdk iphoneos --show-sdk-version
  flutter build ios --release --no-codesign --dart-define=ADMOB_TEST_MODE=true
else
  echo "iOS 빌드는 macOS/Xcode에서 별도로 실행해야 합니다."
fi
