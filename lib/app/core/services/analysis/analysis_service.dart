// Phase 2의 기기 내 분석 계약. 일반 정리 기능과 독립적으로 구현한다.
abstract class AnalysisService {
  Stream<double> analyze({required bool incremental});
  Future<void> cancel();
  Future<void> clearCache();
}
