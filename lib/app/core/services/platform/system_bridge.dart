import 'package:flutter/services.dart';

/// 외부 입력은 화면을 여는 명령만 허용한다. 사진 ID나 삭제 명령은 전달하지 않는다.
class SystemBridge {
  static const channel = MethodChannel('swipe_clean/system');
  static const routes = {
    'today_review', 'memory_today', 'quick_cleanup', 'analyze',
    'candidate_review', 'share_review',
  };

  static String? validRoute(Object? value) =>
      value is String && routes.contains(value) ? value : null;

  static Future<String?> takeRoute() async {
    try {
      return validRoute(await channel.invokeMethod<String>('takeRoute'));
    } catch (_) {
      return null;
    }
  }

  static Future<void> snapshot(Map<String, Object?> data) async {
    try {
      await channel.invokeMethod<void>('snapshot', data);
    } catch (_) {}
  }

  static Future<bool> reminder({required bool enabled, int hour = 19, int minute = 0, int weekdays = 127}) async {
    try {
      return await channel.invokeMethod<bool>('reminder', {
        'enabled': enabled, 'hour': hour, 'minute': minute, 'weekdays': weekdays,
      }) ?? false;
    } catch (_) {
      return false;
    }
  }

  static const _device = MethodChannel('swipe_clean/device');

  static Future<bool> requestStoreReview() async {
    try { return await _device.invokeMethod<bool>('requestStoreReview') ?? false; }
    catch (_) { return false; }
  }

  static Future<bool> shareSummary(String text) async {
    try { return await _device.invokeMethod<bool>('shareSummary', {'text':text}) ?? false; }
    catch (_) { return false; }
  }

  static Future<void> analysisStatus({required bool running, int processed = 0, int total = 0}) async {
    try {
      await channel.invokeMethod<void>('analysisStatus', {
        'running': running, 'processed': processed, 'total': total,
      });
    } catch (_) {}
  }
}
