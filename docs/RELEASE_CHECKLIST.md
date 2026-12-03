# 출시 전 확인 (Phase 4)

## 스토어 설정
- [ ] Android applicationId 및 iOS bundle identifier를 실제 등록 ID로 확정한다.
- [ ] App Store Connect에 3개 소모성, Play Console에 3개 일회성 후원 상품(구매 옵션 1개, 구매 후 소비)을 등록한다.
- [ ] AdMob에 각 플랫폼 앱과 배너 광고 단위를 등록한다.
- [ ] config/store.example.json을 config/store.local.json으로 복사해 실제 값 지정.
- [x] Android 실제 앱 ID와 배너 ID를 Gradle Release 및 Dart 기본값에 연결.
- [ ] 별도 Android 앱 ID가 필요한 경우에만 ORG_GRADLE_PROJECT_ADMOB_APP_ID로 덮어쓰고, 출시 실기기에서 광고 등록 및 게재 상태를 확인한다.
- [x] iOS 실제 앱 ID와 배너 ID를 Release.xcconfig 및 Dart 기본값에 연결.
- [ ] 별도 iOS 앱 ID가 필요한 경우에만 AdMob.xcconfig로 덮어쓰고, Release 실기기에서 등록 상태와 광고 요청 성공을 확인한다. 테스트는 테스트 광고/테스트 기기로 진행한다.
- [ ] Android key.properties.example을 key.properties로 복사해 실제 업로드 키로 서명 설정.
- [ ] iOS Xcode에서 Team, Signing, capability 및 배포 서명을 설정한다.
- [ ] python3 tool/check_release.py 실행 후 실제 계정의 상품/광고 등록 상태를 다시 확인한다.

## 안전성 및 실기기 QA
- [ ] 샘플 사진만 있는 별도 기기에서 전체/제한/거부/권한 철회 및 재허용을 시험한다.
- [ ] 사용자 확인 취소, OS 확인 취소, 일부만 성공, 편집된 후보, OS 휴지통 복원을 시험한다.
- [ ] 2만 장 이상의 메타데이터 동기화 시간, 메모리, FPS, 발열·배터리를 측정한다.
- [ ] iCloud 전용 사진과 Live Photo/RAW/편집 사진, 다양한 Android 스크린샷 이름 및 100MB 이상 동영상을 시험한다.
- [ ] 분석 단계별 중단, 백그라운드 복귀, 증분 분석, 정확 중복 임시 파일 정리를 시험한다.
- [ ] 광고 테스트 기기에서 UMP 지역별 동의, 선택 변경, 네트워크 실패 후 재시도 및 화면별 표시를 확인한다.
- [ ] 스토어 테스트 환경에서 결제 성공/실패/취소/대기/동일 상품 재구매 및 승인·소비 완료와 미완료 거래 재처리를 시험한다.
- [ ] 개인정보 처리방침, 이용약관, 운영자 정보와 고객지원 연락처를 실제 운영 내용에 맞게 확정하고 공개 URL을 등록한다.
- [ ] 광고/결제 SDK 개인정보 처리, 스토어 데이터 공개 양식 및 최신 심사 정책을 확인한다.

## 초기 정책 문안 (공개 전 검토 및 채우기 필요)
- 운영자: [실제 사업자/개발자 이름]
- 고객지원: visionwill3322@gmail.com / [공개 URL 확정 필요]
- 시행일: [실제 출시일]
- 개인정보: 사진·영상 및 분석 결과는 기본적으로 기기에 저장하고 사진 원본은 개발자 서버로 전송하지 않는다.
- 사용자에 의한 원본 보기: iCloud에만 있는 항목은 명시적으로 불러오기를 선택할 수 있다.
- 광고: Google 광고 SDK를 사용하며, 실제 데이터 처리 범위와 개인정보 선택 방법은 배포 설정 및 공급자 문서에 맞춰 명시한다.
- 후원: 자동 갱신 없이 반복 구매 가능한 소모성 선택 상품으로 기능이나 광고 표시를 변경하지 않으며 거래 처리와 환불 절차는 실제 스토어 안내를 따른다.
- 삭제: 분석은 참고 정보이며 사용자가 선택한 후보에 대해 OS 삭제 요청을 한다. 휴지통 정책에 따라 즉시 용량이 확보되지 않을 수 있다.
- 로컬 기록: 앱에서 기록 초기화가 가능하며 앱 삭제 시 로컬 DB가 제거될 수 있다.

## 삭제 완료 전면 광고 QA

- [x] iOS/Android 출시용 전면 광고 ID를 Dart 기본값과 출시 설정에 연결.
- [ ] 테스트 광고로 샘플 사진 삭제 성공 후 결과의 완료 버튼에서 최대 1회 표시되는지 확인한다.
- [ ] 30분 이내 반복 삭제·재실행·기록 초기화, 삭제 취소/실패, 뒤로 가기, 앱 복귀에서는 표시하지 않는지 확인한다.
- [ ] 30분 이상 지난 다음 삭제 성공에서 다시 표시 가능하며, 광고 미로드/네트워크 실패/UMP 철회 시 삭제와 화면 이동이 계속되는지 확인한다.
- [ ] 실제 광고 단위 등록과 게재 상태, 별도 테스트 기기, AdMob 전면 광고 게재 정책을 확인한다.

## 광고 테스트 진단

- [ ] Debug/Profile 또는 명시적으로 `ADMOB_TEST_MODE=true`를 지정한 테스트 빌드에서 공식 테스트 배너/전면 광고 및 오류/재시도를 확인한다.
- [ ] 테스트 화면의 전면 광고 버튼이 사진 삭제/30분 기록을 변경하지 않는지 확인한다.
- [ ] 실제 배포 빌드에서 `ADMOB_TEST_MODE`를 지정하지 않거나 false로 설정하고 테스트 메뉴가 표시되지 않으며 실제 광고 단위를 사용하는지 확인한다.

## 추가 회귀 QA (2026-12-03)

- [ ] DB v5→v6에서 기존 상태/기록 보존 및 보호 기본값 확인.
- [ ] 보호 추가 후 후보 제거, undo·일괄 선택·최종 삭제 차단, 보호 해제 확인.
- [ ] 용량 목표 중복 합산/미확인 용량/보호/즐겨찾기 제외 및 날짜 필터, 권한 변경.
- [ ] 주간 목표/샘플 체험/증분 분석 재개 진행률 및 5개 언어 UI 확인.

## 출시 문안과 검증 도구

- [x] 개인정보/이용 안내 초안 및 5개 언어 스토어 등록 문안 작성.
- [x] app-ads.txt 게시자 레코드 초안 작성.
- [ ] 운영자/시행일/실제 SDK 공개 항목 검토 후 정책 게시, 지원 웹 URL 확정.
- [ ] AdMob 콘솔 발급 레코드와 대조 및 실제 호스트 루트 게시, 스토어 웹사이트 연결과 검증 상태 확인.
- [ ] `bash tool/verify.sh` 실행 결과를 기록한다. 현재 Flutter/Dart SDK 없음.

## 출시 후보 설정 (2026-12-03)

- [x] 신규 등록용 ID 후보를 iOS/Android에 적용하고 Android shortcut 및 iOS 확장 접두사를 일치시켰다. 기존 스토어 등록 여부는 미확인.
- [x] Android compile/target SDK 36 이상 설정, iOS 자체 required-reason API manifest 연결.
- [x] 공개용 정책/지원 HTML과 콘솔 등록 문안, 소스 사전 검사 및 CI 워크플로 준비.
- [ ] GitHub Actions 결과 확인: Flutter analyze/test, Android unsigned release, ELF 16KB 정렬, iOS unsigned release 및 확장 리소스.
- [ ] App Group 실제 계정 등록/entitlements/배포 서명, Pages 공개 및 정책 확정, app-ads.txt 호스트 루트 인증, 스토어 콘솔 등록. 상세 [STORE_SUBMISSION.md](STORE_SUBMISSION.md).

## 출시 검증 후속

- [x] 이전 main 9139e9c iOS unsigned release 및 확장/PrivacyInfo 리소스 확인.
- [x] App Group 소스 설정 및 3개 Target entitlement 연결.
- [ ] 후속 CI 76개 테스트 및 양 플랫폼 빌드/16KB 검사 성공 확인.
- [ ] Apple Developer 포털에서 App Group 생성/세 App ID 연결 및 서명, Android 업로드 키, 정책 공개 및 콘솔 설정.
