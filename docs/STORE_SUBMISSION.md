# 출시 콘솔 등록 및 검증 (2026-12-03)

## 현재 코드 기준

- iOS 확정 등록 ID: com.wonjongseo.swipeclean. Android applicationId는 com.visionwill.swipeclean 유지. ID 변경은 설치 데이터가 별도 앱으로 분리될 수 있다.
- iOS 최소 지원 15.0 유지, 제출 SDK는 Xcode 26/iOS 26 이상. Android compile/target API 36 이상, minSdk 23 이상 유지. Kotlin namespace는 기존 코드 패키지를 유지한다.
- iOS App Group `group.com.wonjongseo.swipeclean`을 프로젝트 및 Runner/CleanupWidget/ReviewAction의 Debug/Profile/Release entitlement에 연결했다. Apple Developer 계정에 동일 그룹을 생성하고 세 App ID에 할당해야 실제 서명이 가능하다. Team은 기존 값 유지.
- Android 서명: android/key.properties.example 참고. 실제 업로드 키 및 비밀번호는 Git에 저장하지 않는다.
- 버전 1.1.0+2 유지. 기존 스토어에 업로드한 번호보다 커야 한다면 실제 이력에 따라 조정한다.

## Google Play 사진·동영상 권한 선언 초안 (영문)

JgSwipeClean is a photo and video library management app. Its primary purpose is to let users repeatedly review their media library, find duplicate/similar photos and large videos, and manage deletion candidates. Full or user-limited library access is used for on-device indexing and analysis across the accessible library. A one-time picker does not support continuous library-wide comparison, incremental discovery and review across albums. The app respects limited access and can operate on the accessible selection. Actual deletion requires explicit user confirmation and the OS deletion flow. Media is not uploaded to a developer server. No all-files access permission is requested. The app includes ads; SDK disclosures are handled separately.

이 문안은 심사 승인을 보장하지 않는다. 접근 권한 화면, 정리/분석 화면, 삭제 확인을 보여주는 샘플 미디어 데모를 콘솔에 제출한다.

## 개인정보 공개 검토표

| 영역 | 확인 근거 / 콘솔 입력 검토 |
| --- | --- |
| 사진·영상 및 OCR | 로컬 처리, 원본/인식 결과 개발자 서버 전송 없음. Android ML Kit의 SDK 진단/설치 식별자 등은 별도 공개 검토 |
| AdMob/UMP | SDK의 IP, 기기/광고 식별자, 광고 상호작용 및 진단, 수집/공유 목적·선택 옵션 확인. SDK 문서와 실제 설정 기준으로 입력 |
| 후원 | 스토어 처리, 구매 관련 데이터 흐름과 거래 기록 확인 |
| 이메일 문의 | 이용자가 직접 전송하는 이메일 주소/문의 내용, 버전/OS. 운영자 실제 보존 및 삭제 처리 기준 확정 |
| iOS privacy manifest | 앱 자체 디스크 표시/마커 파일 timestamp 이유 선언. SDK별 manifest 및 Xcode archive privacy report 별도 확인. 광고 SDK까지 수집 없음이라는 뜻 아님 |

공식 자료:
- https://developer.apple.com/support/upcoming-requirements/
- https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api
- https://support.google.com/googleplay/android-developer/answer/11926878
- https://support.google.com/googleplay/android-developer/answer/16558241
- https://developer.android.com/guide/practices/page-sizes
- https://developers.google.com/ml-kit/android-data-disclosure
- https://developers.google.com/admob/ios/privacy/data-disclosure
- https://developers.google.com/admob/android/privacy/play-data-disclosure

## 등록 및 공개

- 지원/정책 페이지 소스는 docs/support.html 및 docs/privacy.html. GitHub Pages를 활성화하고 main /docs를 지정해야 URL이 공개된다. 정책의 운영자/시행일 및 실제 데이터 공개 사항 확인 후 게시.
- app-ads.txt는 개발자 웹사이트 호스트의 루트에 공개되어야 한다. 프로젝트 하위 경로의 파일만으로는 인증되지 않는다. 사용자 GitHub Pages 루트 사이트 또는 기존 개발자 웹사이트 루트에 동일 레코드를 게시하고 AdMob 콘솔에서 인증 확인.
- 후원 상품 ID 3개 및 AdMob ID 6개는 기존 값 유지. 실제 상품 등록/가격/앱 연결 여부는 각 콘솔에서 확인.
- 신규 개인 Google Play 계정은 적용되는 비공개 테스트 및 프로덕션 접근 조건을 확인. iOS 연령 등급, 암호화 수출 규정 문답, App Privacy, Play Data Safety, 콘텐츠 등급, 광고 포함 표시를 실제 설정에 맞춰 입력.
- 실제 스크린샷/스토어 이미지, 서명된 AAB/IPA 및 제출은 빌드와 사용자 계정이 필요하다. 앱에서 테스트 광고 모드로 검증하되 제출 빌드는 테스트 모드를 끈다.

## 자동 검증

GitHub Actions Release verification은 정적 검사, Flutter analyze/test, Android debug 및 unsigned release AAB, AAB 64비트 ELF 정렬, macOS iOS unsigned release/확장 리소스를 검사한다. 실제 APK ZIP 정렬/16KB 런타임, SDK privacy report 및 스토어 심사는 별도. 워크플로 성공 전 출시 가능으로 판정하지 않는다.
