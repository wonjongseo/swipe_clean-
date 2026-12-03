import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:swipe_clean/app/core/services/analysis/image_algorithms.dart';

void main() {
  test('완전히 같은 파일만 동일한 SHA-256을 갖는다', () async {
    final dir = await Directory.systemTemp.createTemp('analysis-test');
    try {
      final a = File('${dir.path}/a');
      final b = File('${dir.path}/b');
      await a.writeAsBytes([1, 2, 3]);
      await b.writeAsBytes([1, 2, 3]);
      expect(await hashFile(a.path), await hashFile(b.path));
      await b.writeAsBytes([1, 2, 4]);
      expect(await hashFile(a.path), isNot(await hashFile(b.path)));
    } finally {
      await dir.delete(recursive: true);
    }
  });
  test('흐림 지표와 dHash는 합성 이미지에서 동작한다', () {
    final sharp = img.Image(width: 128, height: 128);
    for (var y = 0; y < 128; y++) {
      for (var x = 0; x < 128; x++) {
        final v = ((x ~/ 8 + y ~/ 8) % 2) * 255;
        sharp.setPixelRgb(x, y, v, v, v);
      }
    }
    final blurred = img.gaussianBlur(img.Image.from(sharp), radius: 8);
    final a = analyzeThumbnail(Uint8List.fromList(img.encodePng(sharp)));
    final b = analyzeThumbnail(Uint8List.fromList(img.encodePng(blurred)));
    expect((a['sharpness'] as num) > (b['sharpness'] as num), isTrue);
    expect(hamming(a['hash'] as String, a['hash'] as String), 0);
    expect(hamming('0000000000000000', 'ffffffffffffffff'), 64);
  });
  test('원본 해시 없는 유사 사진을 정확한 중복으로 분류하지 않는다', () {
    final groups = buildGroups({
      'distance': 4,
      'rows': [
        {'id': 'a', 'hash': '0000000000000000', 'sharpness': 20},
        {'id': 'b', 'hash': '0000000000000001', 'sharpness': 100},
      ],
    });
    expect(groups.where((g) => g['kind'] == 'duplicate'), isEmpty);
    expect(groups.single['recommended'], 'b');
  });
  test('보호한 사진은 그룹 대표로 우선 추천하고 손상된 해시는 건너뛴다', () {
    final groups = buildGroups({
      'distance': 4,
      'rows': [
        {'id': 'a', 'hash': '0000000000000000', 'sharpness': 1000},
        {'id': 'b', 'hash': '0000000000000001', 'sharpness': 10, 'protected': 1},
        {'id': 'bad', 'hash': 'broken'},
      ],
    });
    expect(groups.single['recommended'], 'b');
    expect(groups.single['ids'], ['b', 'a']);
  });
  test('2만 개 해시의 후보 인덱스가 대량 동일 사진을 묶는다', () {
    final watch = Stopwatch()..start();
    final result = buildGroups({
      'distance': 4,
      'rows': List.generate(
        20000,
        (i) => <String, Object?>{
          'id': '$i',
          'hash': '1234567890abcdef',
          'sha': 'same-full-file',
          'sharpness': i,
        },
      ),
    });
    expect(result.length, 2);
    expect((result.first['ids'] as List).length, 20000);
    expect(result.first['recommended'], '19999');
    watch.stop();
    // 호스트 알고리즘 검증이며 실기기 이미지 분석 속도를 의미하지 않는다.
    debugPrint('20,000 hash grouping: ${watch.elapsedMilliseconds} ms');
  });
}
