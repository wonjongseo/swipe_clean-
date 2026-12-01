# OS 연동 설정 및 검증 (2026-12-01)

## iOS

1. `flutter pub get` 후 `ios/Runner.xcworkspace`를 Xcode에서 연다.
2. Runner.xcodeproj의 프로젝트 Build Settings에서 공통 `SWIPECLEAN_BUNDLE_ID`를 실제 앱 ID로 지정한다. 기본값은 기존 개발용 ID와 같다. Runner, CleanupWidget, ReviewAction의 Bundle Identifier가 각각 접두사, 접두사.CleanupWidget, 접두사.ReviewAction인지 확인한다. 세 대상의 Team 및 자동/수동 서명을 확인한다.
3. 위젯의 실제 목표/검토 수와 화면 간 공유 요청을 연결하려면 세 Target에 동일한 **App Groups** capability를 추가하고 실제 등록된 그룹 ID를 프로젝트 Build Settings의 `SWIPECLEAN_APP_GROUP`에 설정한다. 기본값은 비어 있으며 그룹 없이도 위젯/단축어의 화면 진입은 사용할 수 있다. 자동으로 미등록 entitlement를 강제하지 않는다. 그룹 추가 시 Xcode가 생성한 entitlement와 프로비저닝을 확인한다.
4. iOS 15에서는 홈 위젯과 아이콘 바로가기, iOS 16+에서는 단축어 및 잠금 화면 위젯, iOS 16.1+에서는 선택형 Live Activity, Xcode 16+/iOS 18+에서는 제어센터 Control을 시험한다. 기기와 시스템 설정에 따라 기능이 보이지 않을 수 있다. 최신 SDK로 빌드하는 것이 권장된다.
5. 공유 메뉴의 ReviewAction은 사용자가 요청한 검토 화면의 짧은 수명 마커만 작성한다. 사진 앱이 원본 PhotoKit ID를 보장하지 않아 원본을 복사/전송하지 않고 앱에서 직접 선택하게 한다. 그룹 설정이 없으면 빠른 정리 > 공유한 미디어 검토에서 직접 선택한다.

App Group의 `cleanup-summary.json`은 날짜, 최근 갱신 시각, 오늘 확인 수와 목표만 갖는다. 사진 ID, 이미지, 경로, OCR 문장을 공유하지 않는다. 마커는 5분 뒤 무효화되며 한 번만 소비한다. 확장에서 Runner SQLite를 읽거나 수정하지 않는다.

## Android

- 앱 모듈에 RemoteViews 위젯, TileService, 아이콘 바로가기, SEND/SEND_MULTIPLE 수신, 선택형 일일 정리 알림, 선택형 분석 진행 알림을 등록했다. API 24+ 타일 / API 25+ 바로가기 / API 33+ 알림 권한을 확인한다. API 34+ 타일은 PendingIntent로 실행한다.
- 정식 Application ID를 변경할 때 `res/xml/cleanup_shortcuts.xml`의 targetPackage도 변경한다. Kotlin 패키지/namespace와 다를 수 있으므로 targetClass도 확인한다.
- 일일 알림은 정확한 알람 권한 없이 OS의 비정확 AlarmManager 스케줄을 사용한다. 재부팅 및 시간대 변경을 처리하며 지정 시각과 실제 표시 시각이 다를 수 있다. 설정에서 기본 꺼짐.
- 공유된 URI가 표준 MediaStore external 이미지/영상 URI로 검증된 경우에만 앱 DB의 현재 가시성 및 상태와 대조한다. 부분 일치, 클라우드, FileProvider URI, 다른 볼륨은 재선택한다. 공유 진입 시 직접 삭제/분류하지 않는다.
- 스마트 스크린샷 기능은 묶음 내 기기 인식 모델(단독 ML Kit Latin/Korean/Japanese)을 사용한다. 모델 크기 증가와 SDK 데이터 공개 항목을 출시 전 확인한다. OCR은 사용자 실행 시 로컬 썸네일만 처리, 원문은 저장하지 않고 현재 화면에 분류 후보만 유지한다.

## 검증 시나리오

- [ ] Flutter SDK 환경에서 `dart format lib test`, `flutter analyze`, `flutter test`, `flutter build apk --debug`, macOS `flutter build ios --simulator`.
- [ ] 실기기/샘플 사진: v4 DB에서 v5 업그레이드, 2만 장, 10/20/50 목표, 중단/재개/되돌리기, 달력 날짜 변경, 최초 방문/새 사진/권한 제한.
- [ ] 외부 진입: 앱 미실행/실행/다른 페이지 열림/권한 미허용/삭제 중, 잘못된 URL, 같은 요청 중복, 사진 단순 공유/부분 일치.
- [ ] iOS 15 호환성: CleanupWidget의 굵기는 `Font.weight`로 지정한다. iOS 15 최소 버전 유지 상태에서 Runner와 CleanupWidget/ReviewAction을 함께 컴파일하고, iOS 15 홈 위젯 및 iOS 16+/16.1+/17+/18+ 조건 분기를 검증한다. 사용자 Xcode 오류 보고 후 소스 수정, Xcode 재빌드 미실행.
- [ ] 위젯: 서명/App Group 설정 전후, 데이터 없음·권한 철회·날짜 변경·재설치·초기화, 시스템 위젯 갱신 주기.
- [ ] 알림: 권한 거부/허용/끄기, 재부팅·시간 변경, 알림 선택 후 화면, 분석 시작/종료/앱 백그라운드 이동 시 진행 표시 제거.
- [ ] 스마트 분류: 한·일·영 OCR, 로컬 불가·클라우드 전용, 중단·수정·권한 변경, 오분류가 직접 삭제로 연결되지 않음.
- [ ] 큰 화면: 분석 목록+미리보기, 회전·창 크기·큰 글자, 미리보기 좌우 제스처/확대 충돌.
- [ ] AdMob 및 후원 회귀: 위젯/확장에 SDK 없음, 기존 배너·실제 삭제 성공 후 30분 쿨다운 유지.

## 아직 구현하지 않은 기능

- BGTaskScheduler/WorkManager를 통한 백그라운드 라이브러리 분석: 운영체제 실행 조건과 기존 분석 취소 안전성에 대한 실기기 검증 이후 도입. 현재는 기존 앱의 증분 캐시 및 변경 알림/복귀 동기화로 유지한다. Live Activity/진행 알림이 지속 실행을 허가하지 않는다.
- Apple Watch/Wear OS 별도 타깃/모듈, 독립 Spotlight 인덱스, Photo Editing/File Provider Extension: 현재 제품 가치 및 안전성 검증 후 별도 구현. App Intents를 통한 시스템 검색 노출은 지원 OS에 의존한다.
- 공유 Extension에서 원본 자동 식별(iOS), 장시간 백그라운드 작업, 독립 위젯 사진 정리/삭제, 원본 자동 다운로드는 제공하지 않는다.
- 실제 빌드 및 실기기 동작은 아직 확인하지 않았다. 이번 작업 환경에 Flutter/Dart/Android SDK/Xcode가 없어 SDK 검증을 실행할 수 없었고, 정적 구성 및 합성 SQL 검사를 수행했다. 개인 사진 삭제는 수행하지 않았다.
