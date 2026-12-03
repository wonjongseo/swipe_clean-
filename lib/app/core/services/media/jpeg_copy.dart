import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// 일반 JPEG만 보수적으로 허용하며 원본 EXIF/XMP/ICC를 출력에 복사하지 않는다.
Uint8List? makeJpegCopy(Map<String,Object> input) {
  final bytes = input['bytes'] as Uint8List;
  final edge = input['edge'] as int;
  final quality = input['quality'] as int;
  if (bytes.length < 4 || bytes.length > 16*1024*1024 ||
      bytes[0]!=255 || bytes[1]!=216 || bytes[bytes.length-2]!=255 || bytes.last!=217 ||
      edge<480 || edge>4096 || quality<40 || quality>95) {
    return null;
  }
  final header = String.fromCharCodes(bytes.take(256*1024)).toLowerCase();
  if (['motionphoto','microvideo','hdrgm','mpf\u0000','gainmap'].any(header.contains)) {
    return null;
  }
  final decoder = img.JpegDecoder();
  final info = decoder.startDecode(bytes);
  if (info == null || info.width<=0 || info.height<=0 || info.width*info.height>24000000) {
    return null;
  }
  final original = decoder.decodeFrame(0);
  if (original==null) return null;
  final oriented = img.bakeOrientation(original);
  final resized = oriented.width>edge || oriented.height>edge
      ? (oriented.width>=oriented.height ? img.copyResize(oriented,width:edge) : img.copyResize(oriented,height:edge))
      : oriented;
  // 새 픽셀 이미지에만 합성한다. 원본의 GPS/메타데이터 객체를 재사용하지 않는다.
  final clean = img.Image(width:resized.width,height:resized.height,numChannels:3);
  img.compositeImage(clean,resized);
  final output = img.encodeJpg(clean,quality:quality);
  final verified = img.JpegDecoder().startDecode(output);
  return verified!=null && verified.width==clean.width && verified.height==clean.height ? output : null;
}
