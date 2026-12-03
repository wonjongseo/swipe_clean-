#!/usr/bin/env bash
# SDK가 설치된 개발 환경에서 실행한다. 실제 기기/개인 사진을 사용하지 않는다.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v flutter >/dev/null || { echo "Flutter SDK 필요"; exit 1; }
command -v dart >/dev/null || { echo "Dart SDK 필요"; exit 1; }
flutter pub get
dart format lib test
flutter analyze
flutter test
flutter build apk --debug
if [[ "$(uname -s)" == Darwin ]]; then
  flutter build ios --simulator
else
  echo "iOS 빌드는 macOS에서 별도로 실행해야 합니다."
fi
