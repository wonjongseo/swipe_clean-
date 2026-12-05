# SwipeClean

Android/iOS Flutter 사진 정리 앱입니다. 사진 원본과 분석은 기본적으로 기기 안에서 처리합니다. PhotoKit/MediaStore에 접근하고, 사진 결정과 분석 결과는 SQLite에 저장합니다.

## 실행

검증 환경: Flutter 3.38.9, Dart 3.10.8.

```sh
flutter pub get
flutter run
```

실제 배너 광고 단위 ID는 발급받은 뒤 환경 변수로 넣습니다. Debug 빌드는 Google 테스트 광고를 사용합니다.

```sh
flutter run \
  --dart-define=ADMOB_BANNER_ANDROID=your_android_banner_unit \
  --dart-define=ADMOB_BANNER_IOS=your_ios_banner_unit \
  --dart-define=DONATION_SMALL_ID=swipeclean.support.small \
  --dart-define=DONATION_MEDIUM_ID=swipeclean.support.medium \
  --dart-define=DONATION_LARGE_ID=swipeclean.support.large
```

Android 앱 ID는 Gradle `ADMOB_APP_ID` 속성, iOS 앱 ID는 `ios/Flutter/AdMob.xcconfig`의 `ADMOB_APP_ID`에 설정합니다. 실제 출시 빌드에는 플랫폼별 실제 앱 ID와 배너 광고 단위 ID가 필요합니다.

## 기능

- 홈, 월별/연도별/앨범, 스와이프, 삭제 후보, 분석, 통계, 설정
- 보관/삭제 후보/즐겨찾기, 되돌리기 및 이전 월 정리 이어하기
- 명시적 최종 확인 뒤 OS 삭제 API 호출. 성공한 ID만 완료로 기록
- dHash 유사 사진 후보, Laplacian 선명도, 선택형 SHA-256 중복 파일 검사
- 스크린샷, 동영상, 대용량 동영상, 미정리 분류와 추천 사진
- 분석 진행률·일시 중단·증분 분석·민감도 설정
- 사용량 제한 없는 정리
- 반복 가능한 선택형 소모성 후원 인앱 상품 (자동 갱신·기능 잠금 해제·광고 제거 없음)
- 하단 배너 광고와 UMP 동의 절차, 언어 ko/ja/en, 시스템/라이트/다크 테마
- 일·주·월 정리/삭제 통계, 썸네일 지연 로딩과 제한 캐시

정확 중복 검사는 SHA-256을 위해 선택된 로컬 원본의 임시 복사본을 만들 수 있습니다. iCloud 원본과 Live Photo는 자동으로 내려받지 않으며 완전한 원본을 읽지 못하면 동일 파일이라고 판단하지 않습니다. 실제 삭제는 분석만으로 수행되지 않습니다.

## OS 연동 및 오늘의 정리 (2026-12-01)

오늘 10/20/50장 정리, 과거의 오늘, 신규 발견 사진, 빠른 용량 추천, 스크린샷 OCR 후보 및 분석 결과 연속 미리보기를 추가했습니다. iOS의 CleanupWidget/ReviewAction 및 Android의 홈 위젯·타일·바로가기·공유·선택형 알림을 연결했습니다. 관련 설정과 실제 기기 검증은 [NATIVE_SETUP.md](docs/NATIVE_SETUP.md), 상세 사양은 [PRODUCT_SPEC.md](docs/PRODUCT_SPEC.md)를 확인하세요. iOS 위젯의 실제 수치 및 공유 마커는 App Group 설정이 필요합니다. 예약 알림과 분석 진행 표시는 기본 비활성화입니다. BGTaskScheduler/WorkManager 기반 백그라운드 분석 및 Apple Watch/Wear OS는 아직 미구현입니다.

이번 기능 변경의 Flutter/Dart 분석·테스트 및 iOS/Android 빌드는 SDK가 없는 환경에서 명령을 시도했으나 실행할 수 없었습니다. 새 Target/ML Kit 의존성 및 앱 서명은 실제 SDK 환경과 테스트 기기로 반드시 확인해야 합니다. 기존 빌드 성공 기록은 이번 변경의 빌드 성공을 의미하지 않습니다.

iOS 15.0 최소 지원 버전에서 CleanupWidget의 `Label.fontWeight` 컴파일 오류를 수정했습니다. 글꼴 굵기는 `Font.weight`로 지정하며 OS별 위젯 기능 분기와 기존 UI는 유지합니다. Xcode가 없는 환경에서 소스만 확인했으며 실제 재빌드는 아직 검증하지 않았습니다.

스와이프 정리 화면은 기존 진행률·촬영 정보·필름스트립·삭제 후보/보존 버튼 배치를 유지하며 사진만 안전 영역 전체 가로폭과 남은 높이를 사용하도록 개선했습니다. 사진 비율과 로컬 썸네일 방식 및 화면 절반 기준 스와이프 판정은 유지합니다. 레이아웃 회귀 테스트를 추가했으나 Flutter SDK가 없는 환경이므로 실행 및 실기기 확인은 미완료입니다.

## 다국어 및 Android (2026-12-02)

한국어·일본어·영어·중국어 간체·스페인어의 전체 앱 UI 번역(각 227개 키)을 제공하며 설정에서 선택한 언어는 재시작 후에도 유지합니다. 시스템 위젯/알림/바로가기/권한 안내는 OS 언어를 따릅니다. iOS Runner/Widget/ReviewAction 자원과 Android strings.xml 현지화를 추가했습니다. OCR 인식·분류는 기존 한·일·영 중심 범위를 유지하며 중국어/스페인어 UI와 OCR 지원은 별개입니다. 서버 및 추가 OCR 모델 의존성은 도입하지 않았습니다.

Android는 Flutter 공통 사진 최대화 및 정리 UI를 그대로 사용합니다. 현지화 리소스·키 및 빌드 참조 정적 검증(`python3 tool/check_localizations.py`)을 수행하고 번역/Locale 테스트를 추가했습니다. Flutter/Dart/Android SDK/Xcode 부재로 format/analyze/test, APK·iOS 빌드 및 실기기 검증은 미실행이며 실제 Android 동작 보장은 별도 테스트 후 가능합니다.

## 검증 및 남은 출시 작업

이전 커밋에서 `flutter analyze`, `flutter test`, Android debug APK 및 iOS simulator build 통과가 기록되어 있습니다. Phase 1~4 보완 패치는 Flutter SDK가 없는 검토 환경에서 적용 및 합성 SQL 검증만 완료했으며, 실제 도구 검증은 재실행해야 합니다. 합성 데이터 성능 테스트는 실기기 사진 라이브러리 성능을 대표하지 않습니다.

App Store Connect에는 소모성(Consumable) 인앱 구입, Play Console에는 구매 후 소비하는 일회성 상품을 등록하고 ID를 맞춰야 합니다. 상품 가격은 스토어에서 관리합니다. 실제 광고 ID 설정, 기기별 미디어 권한과 삭제 확인, 지역 광고 동의, 정식 개인정보 정책/이용약관, Release 서명 및 스토어 심사도 필요합니다.
# swipe_clean-

## Phase 1~4 보완 이후 출시

DB v4로 기존 정리 분류, 즐겨찾기, 이력 및 설정을 보존합니다. 기존 분석 캐시는 알고리즘 변경으로 한 번 재생성됩니다. 앨범은 시작 시 전체 ID를 페이지로 준비하며 현재 시점의 앨범 스냅샷을 사용합니다. 복귀 시 전체 메타데이터 스캔은 남아 있고, 변경 데이터만 DB에 반영합니다.

```sh
flutter pub get
dart format lib test
flutter analyze
flutter test
flutter build apk --debug
# macOS에서:
flutter build ios --simulator
```

출시 준비는 [docs/RELEASE_CHECKLIST.md](docs/RELEASE_CHECKLIST.md)를 확인하세요.
`config/store.example.json`을 `config/store.local.json`으로 복사해 실제 앱/배너/상품 ID를 입력한 후:

```sh
python3 tool/check_release.py
# Android: 실제 광고 앱 ID를 환경변수로 설정하고 key.properties를 작성한 뒤
export ORG_GRADLE_PROJECT_ADMOB_APP_ID=실제_Android_광고_앱_ID
flutter build appbundle --dart-define-from-file=config/store.local.json
# iOS: macOS/Xcode의 실제 Signing/Team 및 AdMob.xcconfig 설정 후
flutter build ipa --dart-define-from-file=config/store.local.json
```

Android Release는 실제 키 설정이 없으면 디버그 키로 서명하지 않습니다.
Android 스크린샷 검사는 파일명/경로 휴리스틱으로 완전하지 않습니다. 정확 중복은 iOS 복수 리소스 사진을 건너뜁니다. CPU Isolate는 중단 가능하지만 OS의 일부 요청은 완료 콜백까지 대기할 수 있습니다. 임시 파일 청소와 실제 기기 성능/권한/삭제, 결제 및 광고 동의 검증은 별도 기기에서 수행하세요.

## 스와이프 터치 반응 개선

- 좌우 분류 거리를 화면 폭의 10% (30~42dp)로 낮추고, 짧은 빠른 플릭을 인식한다. 위쪽 즐겨찾기는 64dp 이상으로 구분한다.
- 카드의 터치 슬롭을 줄이고 이동/회전만 프레임별 갱신한다. 다음 이미지를 카드 뒤에 표시하며 판정 후 90ms 이동, 미판정 시 125ms 복귀한다.
- 기존 분류 안전성과 DB 저장 흐름은 유지한다. 사진 삭제는 사용자 확인 후에만 가능하다.
- 이 패치는 Python 구문 및 소스 적용을 확인했다. Flutter SDK가 없는 환경에서 dart format, flutter analyze/test 및 실기기 빌드는 재실행하지 못했다. 실제 기기에서 감도를 확인한다.

## 화면 중앙선 기준 스와이프

- 앞선 감도 개선의 각도 및 속도 판정을 화면 중앙선 기준으로 대체한다. 가로로 10dp 이상 움직인 뒤 손을 떼면 화면의 왼쪽 절반은 삭제 후보, 오른쪽 절반은 보존으로 처리한다. 세로 이동량은 제한하지 않는다. 화면 중앙선에서 정확히 놓거나 가로 이동이 부족하면 취소한다.
- 위로 스와이프하는 즐겨찾기 판정은 없애고 기존 별 버튼을 유지한다. 화면 중앙선 판정의 미리보기와 최종 결과를 일치시킨다.
- 실제 삭제는 별도 사용자 확인으로만 가능하며 DB 분류 흐름을 유지한다.
- Python 구문 및 패치 적용은 검증했다. 환경에 Flutter SDK가 없어 dart format, flutter analyze/test 및 실기기 빌드는 실행하지 못했다. 실제 기기에서 감도를 확인한다.

## SwipeClean UI/UX 디자인 개편

- 에메랄드/아이보리 디자인 시스템과 다크 모드, 공통 패널, 버튼 및 탐색 스타일을 사용한다.
- 홈에 정리 진행률, 남은 항목 수, 시작/이어서 진행 버튼, 사진·동영상·보관·삭제 후보 현황을 배치했다. 기기 저장 공간과 삭제 후보는 별도로 표시한다.
- 월별/앨범별 사진 정리 화면은 대표 이미지와 진행률을 표시하고 월 목록을 지연 생성한다.
- 스와이프 화면은 여백을 줄여 사진 크기를 확보하고 날짜·해상도·용량 정보와 좌우 분류 버튼을 구분한다. 이전 화면 중앙선 판정 코드와 DB 분류 흐름은 변경하지 않는다.
- 삭제 후보에서 선택한 항목을 체크·테두리로 구분한다. 실제 삭제는 기존 확인 다이얼로그 및 OS 삭제 API를 통한다.
- 설정을 그룹으로 구분하고 분석, 후원, 통계, 원본 미리보기의 시각적 스타일을 통일한다. 한국어/일본어/영어 및 테마 설정을 유지한다.
- 별도 패키지, 원격 이미지, 서버, 광고 추가, 원본 사진 다운로드를 도입하지 않는다.
- Python 패치 적용/재실행 및 소스 구조 검사는 실행했다. 환경에 Flutter/Dart SDK가 없어 dart format, flutter analyze, flutter test, iOS/Android 빌드 및 실제 화면 렌더링은 실행하지 못했다. 로컬 환경에서 --verify와 실제 기기 테스트를 실행한다.

## Phase 5 — 사진 관리 편의성

- 홈의 보존 및 즐겨찾기 목록에서 원본 미리보기, 별 해제, 재정리를 지원한다. 즐겨찾기는 앱 내부 분류이며 시스템 앨범을 수정하지 않는다.
- 삭제 후보는 사진/동영상 필터, 최신/오래된/확인된 용량/섞기 정렬, 현재 필터의 첫 최대 500개 일괄 선택을 지원한다. 선택된 용량 미확인 항목은 요청 시 최대 10개씩 로컬에서 계산한다.
- 실제 OS 삭제 성공 항목을 전체·월별·앨범별 정리 진행률에 반영한다. 접근 불가 항목은 삭제 완료로 세지 않으며 기록 초기화 이후에는 삭제 이력이 진행률에 포함되지 않는다.
- 중복/유사 그룹에서 불러온 사진 두 장 확대 비교, 검토 대상 선택을 지원한다. 비교는 썸네일 기반이며 원본은 기존 미리보기에서 사용자가 요청한다.
- 스와이프 화면 정렬 및 동영상 미리보기의 재생 위치 이동을 추가했다. 화면 절반 기준 제스처와 OS 삭제 확인 흐름은 유지했다.
- 홈의 최근 삭제 기록은 표시하지 않는다. 내부 삭제 기록과 설정의 통계는 유지한다.
- Phase 5에는 DB 스키마 변경이나 신규 패키지가 없다. 용량은 확인된 값만 표시하며 iCloud 등 접근 불가 파일은 미확인으로 남을 수 있다.

검증: Python 패치 적용/재적용 및 합성 SQLite 쿼리 확인을 수행했다. 작업 환경에 Flutter/Dart SDK가 없어 dart format, flutter analyze, flutter test 및 플랫폼 빌드는 실행하지 못했다. `test/phase5_regression_test.dart` 및 기존 테스트, 소형 화면/회전/권한 변경/삭제 취소/동영상 탐색/유사 비교를 실제 테스트 기기에서 확인해야 한다.

### 분석 중단 후 결과 보기

수동 중단 시 새 사진·원본 조회를 멈추고, 이미 저장된 분석 캐시로 중복·유사 그룹을 정리한다. 완료 후 분석한 항목 수와 카테고리별 건수를 확인할 수 있으며, 다음 분석은 기존 캐시를 재사용한다. 중복 그룹은 원본 중복 검사로 저장된 SHA가 있는 항목에 한한다. 백그라운드/앱 종료 시에는 그룹화도 중단하고 기존 결과를 유지한다. 분류 및 실제 삭제 정책은 변경하지 않는다.

검증: 패치 적용/재적용, 번역 키 일치, 합성 SQLite 결과 집계를 확인했다. Flutter/Dart SDK가 없는 환경이므로 `test/partial_analysis_test.dart`와 기존 테스트, 포맷/분석/빌드 및 실기기에서 중단·재개를 별도 검증해야 한다.

### 스와이프 중 이전·다음 사진 확인

스와이프 화면에서 접을 수 있는 이전·다음 사진 목록을 열어 최근 분류 6장, 현재 항목, 다음 최대 2장을 확인한다. 썸네일 선택은 이전/다음 탐색과 확대가 가능한 읽기 전용 미리보기를 열며, 이전에 분류된 항목에 한해서는 보존/삭제 후보를 명시적으로 바꿀 수 있다. 전체 보기에서는 같은 월·앨범·미디어 범위의 유효한 분류 기록을 최근 결정 순으로 60개씩 조회한다. 실제 삭제 및 화면 반 기준 스와이프 동작은 변경하지 않는다.

검증: 합성 SQLite 이력·범위·권한·되돌리기 조회와 패치 적용/재실행을 확인했다. Flutter/Dart SDK가 없는 환경으로 `test/review_browser_test.dart` 및 기존 테스트, 포맷/분석/플랫폼 빌드와 화면 실기기 검증은 별도 수행해야 한다.

### 사진 분석 자동 잠금 방지 및 결과 탐색 (2026-11-30)

- 분석·그룹 정리 동안에만 iOS/Android 화면 자동 잠금을 방지하고 완료, 오류, 앱 백그라운드 진입 시 해제한다. 수동 중단 후 부분 결과 생성이 끝나면 자동 잠금을 복구한다.
- 전원 버튼으로 직접 잠그거나 앱을 백그라운드로 이동하면 기존처럼 중단하며 SQLite 캐시를 유지한다. 다시 분석을 시작하면 캐시를 재사용한다. 화면이 꺼진 상태에서 지속 실행을 보장하지 않는다.
- 분석 완료 건수 및 각 분류를 눌러 실제 사진을 확인한다. 중복·유사 그룹 목록 → 그룹의 사진 목록 → 사진 미리보기 순서로 각각 독립 화면을 연다.
- 사진 영역 터치는 미리보기이며 체크박스는 삭제 후보 선택 전용이다. 후보 등록과 실제 OS 삭제 확인 흐름은 유지한다. 결과는 60개씩 지연 조회한다.
- 합성 SQLite 조회, Python 패치 재적용 및 충돌 방지를 검증했다. Flutter/Dart SDK 및 Xcode 부재로 dart format, flutter analyze/test, 네이티브 빌드 및 실기기 자동 잠금/화면 이동 검증은 미실행이다.

### iOS 실제 배너 광고 연결 (2026-11-30)

- 발급받은 iOS AdMob 앱 ID는 `ios/Flutter/Release.xcconfig`, 배너 단위 ID는 `BannerAdService`와 `config/store.example.json`에 연결했다. 기존 `Info.plist`의 GADApplicationIdentifier와 하단 배너 슬롯을 그대로 사용한다.
- Debug/Profile은 항상 Google 테스트 배너를 사용한다. Release는 별도의 Dart define 없이도 등록된 iOS 광고 단위 ID를 사용하며, 다른 유닛이 필요한 경우 `ADMOB_BANNER_IOS`로 지정할 수 있다.
- 선택적 로컬 `AdMob.xcconfig`나 `config/store.local.json`이 존재하면 이번 Python 패치는 iOS 광고 ID 항목만 갱신한다. Android 광고와 후원 ID는 유지한다.
- macOS에서 `flutter pub get` 및 앱 재빌드 후 개발 중에는 테스트 배너를 확인한다. 실제 유닛을 검증할 때는 AdMob 테스트 기기를 설정한다. 실제 광고 노출은 광고 승인/게재 상태, 네트워크 및 UMP 동의 상태 등에 따라 달라진다.
- Python 패치 및 구성 일치 검사, Dart 소스 구조 검사를 수행했다. Flutter/Dart SDK 및 Xcode가 없는 환경이므로 flutter analyze/test, iOS 빌드, 광고 요청/노출 실기기 검증은 미실행이다. Android 실제 광고 설정 및 기타 출시 준비는 별도로 수행한다.

### Android 실제 배너 광고 연결 (2026-11-30)

- Android Release의 AdMob 앱 ID는 `android/app/build.gradle.kts`의 기본값으로 설정하고, 기존 Manifest의 `admobAppId`를 활용한다. Debug/Profile은 Google 테스트 앱/배너 ID를 사용한다.
- Android 배너 광고 단위 ID는 `BannerAdService`와 출시 설정 예시에 연결한다. Release는 별도 Dart define이나 Gradle 속성 없이 등록된 기본값을 사용한다. 다른 광고 설정이 필요한 경우에만 `ADMOB_BANNER_ANDROID`, `ORG_GRADLE_PROJECT_ADMOB_APP_ID`로 덮어쓴다.
- 기존 iOS 실제 광고와 개발용 테스트 광고, 하단 배너 슬롯, UMP 동의 및 사용자 개인정보 선택, 앱 서명 설정을 유지한다. 선택적 로컬 설정 파일의 Android 광고 항목만 갱신한다.
- 실제 광고 요청은 등록·게재 상태, 네트워크, 동의 여부에 따라 달라진다. 개발 및 테스트는 테스트 광고 또는 AdMob 테스트 기기를 이용한다.
- Python 패치와 구성 정적 검사, 재적용 및 로컬 설정 보존을 검증했다. Flutter/Dart SDK와 Android 빌드 환경이 없어 dart format, flutter analyze/test, APK/AAB 빌드 및 실기기 광고 노출 검증은 미실행이다.

### 삭제 완료 전면 광고 — 최소 30분 간격 (2026-11-30)

- iOS/Android의 실제 전면 광고 단위 ID를 Release 기본값으로 연결한다. 별도 Dart define 없이 동작하며 필요한 경우에만 `ADMOB_INTERSTITIAL_IOS`, `ADMOB_INTERSTITIAL_ANDROID`로 덮어쓴다. Debug/Profile은 Google 전면 광고 테스트 ID만 사용한다. 기존 앱 ID/배너 ID 및 UMP 동의 설정은 유지한다.
- 실제 OS 삭제 결과에서 성공 건수가 1개 이상이고 사용자가 결과 화면의 완료 버튼을 누른 경우에만 다음 전면 광고를 검토한다. 뒤로 가기, 삭제 취소, 성공 0건, 단순 스와이프, 분석, 앱 시작/복귀에는 표시하지 않는다.
- 30분은 자동 반복 시간이 아닌 최소 표시 간격이다. 첫 삭제 완료 시에는 광고가 준비되면 한 번만 표시하고, 이후 30분 이상 지난 다음 삭제 완료에서만 다시 표시한다. SQLite 설정에 표시 시각을 저장해 앱 재실행/정리 기록 초기화에도 유지한다. 앱 데이터 자체 삭제 시에는 초기화될 수 있다.
- UMP 동의 후 광고를 미리 로드하며, 준비되지 않거나 화면이 바뀌거나 앱이 백그라운드인 경우 그대로 넘어간다. 표시 실패/중단에도 예약 시각을 보수적으로 유지해 지나치게 자주 나타나지 않도록 한다. 실제 삭제 권한/성공 처리와 광고는 독립적이다.
- 출시 예시 및 존재하는 로컬 설정의 전면 광고 ID만 추가한다. 실제 광고는 등록/게재 상태, 네트워크 및 동의 여부에 따라 달라진다. 테스트에는 별도 샘플 사진과 테스트 광고/기기를 사용한다.
- Python 패치 적용·재적용·충돌 방지·설정 보존, 합성 SQLite 간격 검증을 수행했다. Flutter/Dart SDK와 플랫폼 빌드 환경이 없어 dart format, flutter analyze/test, iOS/Android 빌드 및 실기기 광고 노출은 미실행이다.

### 개발용 광고 테스트 및 진단

- 앱스토어 등록 전 Google 공식 테스트 배너/전면 광고를 확인할 수 있다. 개발·프로파일 빌드는 항상 플랫폼별 테스트 광고 단위를 사용하고, 출시 기본 빌드는 기존 실제 광고 ID를 사용한다.
- 실행: `flutter run`. 설정 → 개인정보 → 광고 테스트에서 광고 동의/SDK, 배너, 전면 광고의 로드 상태와 최근 오류를 확인한다. 준비 완료 상태에서 전면 광고 테스트를 누르면 사진 삭제 없이 표시한다. 배너는 기존 하단 슬롯에서 확인한다.
- 실제 삭제의 30분 제한은 그대로 유지된다. 진단 버튼은 테스트 광고만 표시하며 삭제 및 쿨다운 DB를 수정하지 않는다. UMP 동의는 우회하지 않으며, 실패 시 재시도 버튼으로 다시 요청하거나 광고를 다시 로드한다.
- 출시 모드의 동작을 테스트할 때만 `flutter run --release --dart-define=ADMOB_TEST_MODE=true`를 사용한다(플랫폼별 출시 서명/빌드 환경은 별도 필요). 이 명시적 옵션은 실제 광고 단위 덮어쓰기도 무시하고 테스트 광고 단위를 사용한다. 실제 배포 시 해당 옵션을 제거한다. 네이티브 앱 ID/서명 설정은 수정하지 않는다.
- Python 패치 적용/재적용, 변경 구간 보존, 테스트 ID·번역·기존 30분 조건 정적 검증을 수행했다. Flutter/Dart SDK 및 플랫폼 빌드 환경 부재로 dart format, flutter analyze/test, iOS/Android 빌드와 실기기 광고 확인은 미실행이다.

## 반복 가능한 개발자 후원

기본 상품 ID는 `swipeclean.support.small`, `swipeclean.support.medium`,
`swipeclean.support.large`이다. 스토어 등록, 가격 예시, StoreKit/Play
테스트 절차는 [docs/DONATION_SETUP.md](docs/DONATION_SETUP.md)를 참고한다.
같은 상품을 다시 구매할 수 있고, 구독이나 광고 제거 및 기능 제한 변경은 없다.
Flutter/Dart SDK와 실제 스토어 계정이 없는 검토 환경에서 패치 적용 및 정적
검토만 했으며 dart format, flutter analyze/test, 플랫폼 빌드, 실결제 테스트는 미실행이다.

## 앱 아이콘 (2026-12-03)

- 공통 원본은 `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png`이다. 새 디자인은 네 모서리까지 채운 RGB PNG를 사용한다. 기존 15개 iOS AppIcon PNG와 5개 Android mipmap PNG를 함께 교체해야 한다.
- `swift tool/generate_icon.swift <출력 PNG> [원본 PNG]`는 기존 기하 도형 대신 지정한 1024px 원본을 복사한다. 각 해상도 리소스는 원본에서 별도로 리사이즈한다.
- `main`의 `8682caa`에서 실제 20개 PNG 변경 커밋을 확인했다. Flutter 빌드 및 홈 화면 실기기 검증은 미실행이다.

## 문의 및 의견 보내기

설정에서 버그 제보와 일반 문의를 선택할 수 있다. 수신자는 `visionwill3322@gmail.com`이며 OS 메일 앱에서 사용자가 직접 전송한다. 자동 포함 정보는 앱 버전·빌드·OS 버전뿐이고 사진·로그는 첨부하지 않는다. 메일 앱을 열 수 없으면 주소/초안을 복사한다. 5개 언어 지원, 추가 서버/의존성 없음. 실제 Flutter 빌드와 메일 앱 연동은 미검증 상태이다.

## 스마트 정리 도구 및 안정화 1차 (2026-12-03)

- 홈/설정 → 스마트 정리 도구에서 조건 검색, 개별 보호, 500/1000/5000MB 목표 후보 선택. 보호를 해제하기 전 후보 추가/삭제 차단. DB v6은 기존 분류를 보존한다.
- 오늘의 정리에서 주간 목표 설정. 권한 안내/설정에서 샘플 카드 체험. 증분 분석은 완료된 캐시 건수를 먼저 표시하고 미분석/변경 항목만 순회한다.
- Flutter/Dart SDK 부재로 format/analyze/test/빌드 미실행. 전체 잔여 범위는 PRODUCT_SPEC.md §19 참조.

### 출시 문안 및 일괄 검증

- [개인정보 처리방침 초안](docs/PRIVACY_POLICY_DRAFT.md), [5개 언어 스토어 등록 문안](docs/STORE_METADATA.md), `app-ads.txt`를 준비했다. 실제 공개 주소·운영자 정보·스토어 연결은 별도 확인한다.
- `bash tool/verify.sh`는 Flutter 정적 분석·테스트·Android debug 빌드와 macOS에서 iOS simulator 빌드를 실행한다. 현재 환경에서는 SDK 미설치로 실행하지 못했다.

### 컴파일 오류 수정 (2026-12-03)

사용자가 보고한 이미지 그룹 정규식/중복 소스 및 보호 undo SQL 문법 오류를 수정했다. Flutter SDK가 설치된 환경에서 `flutter analyze`, `flutter test` 및 플랫폼 빌드를 다시 실행해야 한다.

보고된 lint도 정리했으나 실제 분석 결과는 재실행 전까지 미확정이다.

## 출시 후보 준비

[스토어 제출 안내](docs/STORE_SUBMISSION.md), [지원 페이지](docs/support.html), [정책 초안](docs/privacy.html). 확정 iOS ID `com.wonjongseo.swipeclean`, Android ID `com.visionwill.swipeclean`, Android API 36 이상, iOS 자체 privacy manifest 포함. `python3 tool/check_release.py --source-only` 및 `bash tool/verify.sh` 또는 GitHub Actions Release verification으로 자동 검증한다. 배포 서명, App Group, 공개 URL 및 스토어 계정은 실제 설정 필요. 자동 빌드 성공 전 출시하지 않는다.

App Group 소스 설정은 `group.com.wonjongseo.swipeclean` 및 `ios/Shared/AppGroup.entitlements`를 사용한다. Apple 계정에 등록 후 서명해야 한다. 최신 CI 성공 여부는 Actions에서 확인한다.

스마트 도구: 직접 용량 목표, 날짜 범위, 저장 가능한 필터와 길게 누르기 태그. OCR 지원 범위 확대, 통계 공유/앱 평가 진입, Android adaptive icon 추가. 이전 Android 빌드와 ELF 검사 성공, 이번 변경은 재검증 필요. 상세 §23.

원본 미리보기에서 일반 JPEG 및 SDR 영상의 압축 사본을 준비하고 검토 후 저장하거나 JPEG 사본을 공유할 수 있다. 원본 자동 삭제 금지. 현재 단건/형식/크기 제한 및 후속 CI·실기기 검증 필요(§23).

### 확장 기능 (2026-12-03)

스마트 앨범/태그, 직접 용량 목표, 촬영 묶음, 대표 지정, 기간·앨범 보호, 요일 알림, 일반 JPEG/SDR 영상 압축 사본 및 JPEG 공유, OCR 언어 확대를 추가했다. 지원 범위와 미검증/미구현 항목은 [제품 사양서 §23](docs/PRODUCT_SPEC.md)을 참조한다. 최신 CI 통과 전 병합·출시를 보류한다.

기존 요구 보완: 분석 결과 페이지 경계 탐색, 변경 감지 시 안전 중단, 대표 이유, 비율 검색, 선택형 OCR 추정 분류 및 정확 중복 우선 표시. DB v9. 최신 빌드 및 나머지 요구사항은 사양서 §24 참조.

기존 요구 추가 보완: Android 동일 세대 스캔 생략, 특수 미디어 메타데이터 정리, 연습 목표/확인, 큰 화면 NavigationRail, JPEG 검증 및 저장 재검증. 지원 범위와 미구현 사항은 §25 참조. 최신 CI 미확인.

출시용 아이콘: 홈 로고와 동일한 색상/모양을 적용했다. 스토어 5개 언어 문구는 [docs/STORE_METADATA.md](docs/STORE_METADATA.md). 시작 화면 및 최신 CI/실기기 검증 필요.

스토어 스크린샷: [docs/store-screenshots](docs/store-screenshots/README.md). macOS에서 전용 시뮬레이터로 5개 언어 실제 화면을 생성하고 규격을 검사한다. CI 결과 확인 전 제출하지 않는다.
