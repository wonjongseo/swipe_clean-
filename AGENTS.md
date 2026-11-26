# SwipeClean 개발 규칙

- Flutter / Dart / GetX / SQLite를 유지한다. 주석과 문서는 한국어로 작성한다.
- 스와이프는 DB 분류만 변경한다. 실제 삭제는 사용자 확인 후 OS 정식 API만 호출한다.
- 개인 사진 삭제 테스트는 금지한다. MockMediaRepository 또는 별도 테스트 기기만 사용한다.
- 제한된 접근에서 보이지 않는 항목을 삭제 완료로 처리하지 않는다.
- 사진 원본 일괄 다운로드, 서버 전송, Firebase, 로그인 기능을 추가하지 않는다.
- CPU 분석은 향후 Isolate와 취소 가능한 서비스로 구현한다.
- 변경 후 dart format, flutter analyze, flutter test 및 가능한 플랫폼 빌드를 실행한다.
- 미실행 검증과 남은 제한 사항은 README와 CHANGELOG에 명시한다.
