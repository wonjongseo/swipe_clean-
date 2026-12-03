import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:swipe_clean/app/core/services/media/jpeg_copy.dart';

void main() {
  test('JPEG 사본은 비율과 크기를 제한하고 디코딩 가능한 별도 데이터로 만든다', () {
    final image=img.Image(width:960,height:480,numChannels:3);
    final source=img.encodeJpg(image,quality:95);
    final copy=makeJpegCopy({'bytes':source,'edge':480,'quality':80});
    expect(copy,isNotNull);
    final decoded=img.decodeJpg(copy!);
    expect(decoded?.width,480);
    expect(decoded?.height,240);
    expect(source, isNot(same(copy)));
  });
  test('미지원 형식 및 뒤에 영상이 붙은 JPEG는 건너뛴다', () {
    expect(makeJpegCopy({'bytes':Uint8List.fromList([1,2,3]),'edge':480,'quality':80}),isNull);
    final bytes=img.encodeJpg(img.Image(width:10,height:10));
    expect(makeJpegCopy({'bytes':Uint8List.fromList([...bytes,1,2]),'edge':480,'quality':80}),isNull);
  });
}
