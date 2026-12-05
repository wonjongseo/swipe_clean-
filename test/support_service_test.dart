import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:swipe_clean/app/core/translations/app_translations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/core/services/platform/support_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    Get.addTranslations(AppTranslations().keys);
    Get.locale = const Locale('en');
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(SupportService.channel, null);
  });

  test('진단정보는 앱 버전, 빌드, OS만 사용한다', () async {
    messenger.setMockMethodCallHandler(SupportService.channel, (call) async {
      expect(call.method, 'supportInfo');
      return {'version': '1.1.0', 'build': '2', 'os': 'Android 15',
        'deviceId': 'not-allowed'};
    });
    expect(await SupportService.diagnostics(),
        'App version: 1.1.0\nBuild number: 2\nOS version: Android 15');
  });

  test('메일 작성 요청은 제목과 본문만 전달한다', () async {
    messenger.setMockMethodCallHandler(SupportService.channel, (call) async {
      expect(call.method, 'openSupportMail');
      expect(call.arguments, {'subject': '문의 & 質問', 'body': 'Hello\n+ test'});
      return true;
    });
    expect(await SupportService.open(subject: '문의 & 質問', body: 'Hello\n+ test'), isTrue);
  });

  test('메일 앱을 열 수 없거나 플랫폼 호출 실패 시 false를 반환한다', () async {
    messenger.setMockMethodCallHandler(SupportService.channel, (_) async => false);
    expect(await SupportService.open(subject: '문의', body: ''), isFalse);
    messenger.setMockMethodCallHandler(SupportService.channel, (_) async {
      throw PlatformException(code: 'unavailable');
    });
    expect(await SupportService.open(subject: '문의', body: ''), isFalse);
    expect(await SupportService.diagnostics(), isEmpty);
  });

  test('진단정보가 없더라도 템플릿을 유지한다', () {
    expect(SupportService.draft('hello', ''), 'hello');
    expect(SupportService.draft('hello', 'OS: iOS 15'), 'hello\n---\nOS: iOS 15');
  });
}
