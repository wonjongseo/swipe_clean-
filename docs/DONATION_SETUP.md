# 개발자 후원 등록 및 테스트

## 상품 ID (iOS / Android 공통)

| 상품 ID | 한국어 상품명 | 일본 스토어 가격 예시 |
| --- | --- | ---: |
| `swipeclean.support.small` | 커피 한 잔 후원 | ¥150 |
| `swipeclean.support.medium` | 개발 응원 후원 | ¥500 |
| `swipeclean.support.large` | 특별 후원 | ¥1,000 |

위 ID는 아직 판매 상품을 등록하지 않았다는 전제로 정한 신규 기본값이다.
가격은 예시이며 실제 가격은 스토어가 제공하는 현지 통화/가격을 표시한다.
상품명 및 설명의 한국어, 일본어, 영어 현지화는 각 스토어에서 등록한다.
이전에 비소모성으로 등록/판매한 ID가 있다면 해당 ID를 소모성으로 재사용하지 말고 새 ID를 발급한다.

후원은 선택적인 개발 지원이다. 자동 갱신, 기능 추가, 광고 제거, 자선단체
기부 또는 후원자 전용 권한을 제공하지 않는다. 기존 결제 복원 UI와
상품 ID별 구매 완료 잠금은 제거하며 기존 사진/정리 DB는 수정하지 않는다.

## iOS (App Store Connect)

1. 유료 앱 계약, 세금 및 은행 계좌 정보를 완료한다.
2. 대상 앱의 인앱 구입에서 소모성(Consumable) 상품 3개를 각각 만든다.
3. 위 표와 동일한 제품 ID를 입력하고 가격, 현지화, 심사 정보를 설정한다.
4. 앱에서 설정 → SwipeClean 후원하기에 진입해 상품을 조회한다.
5. 최초 인앱 구입 유형은 새 앱 버전과 함께 심사에 제출한다.

앱 등록 없이 로컬에서 먼저 확인하려면 Xcode의 File → New → File에서
StoreKit Configuration File을 만들고 소모성 테스트 상품 3개를 같은 ID로
등록한다. Runner scheme의 Edit Scheme → Run → Options → StoreKit
Configuration에서 파일을 선택하고 Xcode로 실행한다.
실제 App Store Connect 등록 후에는 설정을 None으로 바꾸고 Sandbox Apple
계정 또는 TestFlight에서 테스트한다. 출시 Archive에는 개발용 StoreKit
설정을 사용하지 않는다.

공식 문서:
- https://developer.apple.com/help/app-store-connect/manage-in-app-purchases/create-consumable-or-non-consumable-in-app-purchases/
- https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-in-app-purchase/
- https://developer.apple.com/documentation/xcode/setting-up-storekit-testing-in-xcode

## Android (Google Play Console)

1. 개발자 결제 프로필과 지급 계좌를 설정한다.
2. 대상 앱의 정식 applicationId, 서명과 일치하는 AAB를 내부 테스트 트랙에 업로드한다.
3. 수익 창출 설정의 일회성 제품(One-time products)에서 상품 3개를 만든다.
4. 같은 ID와 지역별 가격/현지화를 지정하고 각 상품의 일반 구매(Buy) 옵션 하나를 활성화한다.
   구독, 대여, 여러 구매 옵션/할인은 사용하지 않는다.
5. 라이선스 테스트 계정을 등록하고 테스트용 결제수단으로 확인한다.

앱에서 Google Play의 구매 완료 이벤트 또는 미소비 거래 조회 결과를 처리하고
소비(consume) 성공 이후 다시 구매할 수 있도록 한다. Play에서 소비 성공은
승인 처리를 포함하므로 소비 뒤 별도로 acknowledge하지 않는다.
테스트 계정이 아닌 실제 결제 수단은 실제로 청구될 수 있다.

공식 문서:
- https://support.google.com/googleplay/android-developer/answer/16430488
- https://developer.android.com/google/play/billing/integrate
- https://developer.android.com/google/play/billing/test

## 빌드

기본 ID대로 등록하면 별도의 dart-define이 없어도 상품을 조회한다.
기존 `config/store.local.json`이 있으면 다른 설정을 그대로 두고
`DONATION_SMALL_ID`, `DONATION_MEDIUM_ID`, `DONATION_LARGE_ID` 세 값만
위 표와 일치시키거나 실제 신규 등록 ID를 지정한다.
예전 `com.example.swipeclean.support.*` 예시 ID를 사용하면 상품을 조회할 수 없다.

```sh
flutter pub get
dart format lib test
flutter analyze
flutter test
flutter run
# 검증된 실제 출시 설정 및 서명 완료 후:
python3 tool/check_release.py
flutter build appbundle --dart-define-from-file=config/store.local.json
flutter build ipa --dart-define-from-file=config/store.local.json
```

광고 테스트 플래그 ADMOB_TEST_MODE는 인앱 구입 테스트 모드와 별개다.
실제 결제가 발생하지 않도록 Apple StoreKit/Sandbox 또는 Google Play 라이선스
테스트 환경을 확인한 후 테스트한다. 가짜 결제 성공 버튼이나 가격을 표시하지 않는다.

## 검증 항목

- 동일 상품 2회 연속 후원, 취소/실패, 지연 승인, 앱 재시작, 미완료 소비 재시도.
- 상품 ID 미등록, 스토어 오프라인, 가격 현지화, 다국어 및 다크 테마.
- 스토어 거래 상태에 따라 감사 메시지 표시 및 버튼 잠금 해제.
- 기존 후원 기록을 새로운 후원 성공이나 기능 권한으로 처리하지 않음.
- iOS 구매 스트림 또는 Android 미완료 조회로 거래 마무리, 중복 거래 이벤트 방지.
- SDK 결과가 불확실하면 성공 표시 대신 결제 상태 확인을 안내한다.
  iOS에서 거래 상태 이벤트가 유실되어 화면이 잠긴 경우 앱을 다시 실행해 미완료
  거래를 확인하고 스토어 구매 내역을 확인한다. 완료 여부가 불분명한 상황에서
  바로 새로운 결제를 시도하지 않는다.

별도 계정/서버 없이 SDK 거래 상태를 사용한다. 서버 영수증 검증·환불 감지·
실제 정산 확인은 제공하지 않는다. 수익/환불 및 지급은 각 스토어 콘솔에서 확인한다.
서버에서 권한을 지급하는 결제로 확장하는 경우 별도 영수증 및 거래 검증을 설계한다.
Flutter/Dart SDK와 실제 상점 계정이 없는 검토 환경에서는 플랫폼 빌드와 결제 테스트를
실행하지 못했다. 위 과정과 테스트 파일을 실제 개발 기기에서 반드시 검증한다.
