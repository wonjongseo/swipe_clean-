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
  --dart-define=DONATION_SMALL_ID=com.example.swipeclean.support.small \
  --dart-define=DONATION_MEDIUM_ID=com.example.swipeclean.support.medium \
  --dart-define=DONATION_LARGE_ID=com.example.swipeclean.support.large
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
- 선택형 일회성 후원 인앱 상품과 구매 복원 (기능 잠금 해제 없음)
- 하단 배너 광고와 UMP 동의 절차, 언어 ko/ja/en, 시스템/라이트/다크 테마
- 일·주·월 정리/삭제 통계, 썸네일 지연 로딩과 제한 캐시

정확 중복 검사는 SHA-256을 위해 선택된 로컬 원본의 임시 복사본을 만들 수 있습니다. iCloud 원본과 Live Photo는 자동으로 내려받지 않으며 완전한 원본을 읽지 못하면 동일 파일이라고 판단하지 않습니다. 실제 삭제는 분석만으로 수행되지 않습니다.

## 검증 및 남은 출시 작업

현재 `flutter analyze`, `flutter test`, Android debug APK 및 iOS simulator build를 통과했습니다. 합성 데이터 성능 테스트는 실기기 사진 라이브러리 성능을 대표하지 않습니다.

App Store Connect와 Play Console에 후원 상품을 각각 비소모성(non-consumable) 상품으로 등록하고 ID를 맞춰야 합니다. 상품 가격은 스토어에서 관리합니다. 실제 광고 ID 설정, 기기별 미디어 권한과 삭제 확인, 지역 광고 동의, 정식 개인정보 정책/이용약관, Release 서명 및 스토어 심사도 필요합니다.
# swipe_clean-
