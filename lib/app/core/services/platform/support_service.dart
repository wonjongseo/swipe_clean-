import 'package:flutter/services.dart';
import 'package:get/get.dart';

/// 별도 서버 없이 OS의 메일 작성 화면을 연다. 직접 발송하지 않는다.
abstract final class SupportService {
  static const address = 'visionwill3322@gmail.com';
  static const channel = MethodChannel('swipe_clean/device');

  static Future<String> diagnostics() async {
    try {
      final info = await channel.invokeMapMethod<String, String>('supportInfo');
      if (info == null) return '';
      final lines = <String>[];
      const labels = {
        'version': 'supportAppVersion',
        'build': 'supportBuildNumber',
        'os': 'supportOsVersion',
      };
      for (final entry in labels.entries) {
        final value = info[entry.key]?.trim();
        if (value != null && value.isNotEmpty) {
          lines.add('${entry.value.tr}: $value');
        }
      }
      return lines.join('\n');
    } catch (_) {
      return '';
    }
  }

  static String draft(String template, String diagnostics) =>
      diagnostics.isEmpty ? template : '$template\n---\n$diagnostics';

  static Future<bool> open({required String subject, required String body}) async {
    try {
      return await channel.invokeMethod<bool>('openSupportMail', {
            'subject': subject,
            'body': body,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
