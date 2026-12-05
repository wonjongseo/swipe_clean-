# App Store 실제 스크린샷

실제 앱을 독립적으로 새로 생성한 iOS 시뮬레이터에 설치하고 테스트 전용 이미지로 캡처한다. 테스트는 권한·앱 초기화·실제 PhotoKit 인덱싱·분석·사용자 확인 전 후보 분류를 확인한다. 사용자의 실기기 사진, 구매, OS 실제 삭제는 사용하지 않는다. 시뮬레이터는 스크립트가 새로 만든 것만 종료/삭제한다.

- 기기: iPhone 6.9/6.7인치 및 iPad 13/12.9인치 호환 규격.
- 언어: en-US, ja, ko, zh-Hans, es-ES
- 화면: 홈, 스와이프, 분석, 스마트 도구, 삭제 후보, 일일 목표 (총 60장).
- 경로: `iphone/<locale>/01-home.png` 등 및 `ipad/<locale>/...`
- 캡처 모드는 배너·전면 광고 및 광고 동의 화면을 표시하지 않는다. 실제 릴리스에서는 광고가 표시될 수 있다.
- 수동 촬영: Xcode `Runner.xcworkspace` → `Release-Screenshots` → Run (실기기). 광고 확인은 `Release-AdTest`, 정식 Archive는 기본 `Runner`를 사용한다.
- 캡처는 실제 앱 PNG이고 테스트 사진만 합성 샘플이다. 마케팅 문구는 `../STORE_METADATA.md`에서 확인한다.
- 캡처 파일은 워크플로의 두 기기 작업 및 크기/언어 검사 성공 후 작업 브랜치에만 추가한다. 파일이 없는 경우에는 미생성 상태이다. 실제 제출 전 육안 확인 필요.

macOS에서 재생성:
```bash
bash tool/capture_store_screenshots.sh iphone
bash tool/capture_store_screenshots.sh ipad
```

Apple 규격: https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/
