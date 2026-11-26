import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_clean/app/core/services/media/thumbnail_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('swipe_clean/device');
  tearDown(() {
    ThumbnailCache.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
  test('같은 썸네일 요청을 병합하고 갱신 후 다시 읽는다', () async {
    var calls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async {
          calls++;
          return Uint8List.fromList([1, 2, 3]);
        });
    await Future.wait([
      ThumbnailCache.load('a', 360),
      ThumbnailCache.load('a', 360),
    ]);
    expect(calls, 1);
    await ThumbnailCache.load('a', 360);
    expect(calls, 1);
    ThumbnailCache.clear();
    await ThumbnailCache.load('a', 360);
    expect(calls, 2);
  });
  test('네이티브 썸네일 동시 작업이 3개를 넘지 않는다', () async {
    var active = 0, maxActive = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async {
          active++;
          if (active > maxActive) maxActive = active;
          await Future<void>.delayed(const Duration(milliseconds: 2));
          active--;
          return Uint8List.fromList([1]);
        });
    await Future.wait(
      List.generate(30, (i) => ThumbnailCache.load('item-$i', 360)),
    );
    expect(maxActive, 3);
  });
}
