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
  return verified!=null && verified.width==clean.width && verified.height==clean.height && isMetadataFreeJpeg(output) ? output : null;
}

 /// 새 인코더의 단일 baseline scan에 대해 APP/COM 메타데이터를 검사한다.
 /// JFIF 표준 헤더(썸네일 없음)만 허용한다. 다른 인코딩 구조는 안전하게 거절한다.
bool isMetadataFreeJpeg(Uint8List bytes) {
  if(bytes.length<4 || bytes[0]!=255 || bytes[1]!=216 || bytes[bytes.length-2]!=255 || bytes.last!=217) return false;
  var p=2;
  while(p<bytes.length-2) {
    if(bytes[p++]!=255) return false;
    while(p<bytes.length && bytes[p]==255) { p++; }
    if(p>=bytes.length-2) return false;
    final marker=bytes[p++];
    if(p+2>bytes.length) return false;
    final length=(bytes[p]<<8)|bytes[p+1];
    if(length<2 || p+length>bytes.length-2) return false;
    if(marker>=224 && marker<=239) {
      // APP0은 썸네일이 없는 JFIF 고정 16바이트 헤더만 허용한다.
      if(marker!=224 || length!=16 || String.fromCharCodes(bytes.sublist(p+2,p+7))!='JFIF\u0000' ||
          bytes[p+14]!=0 || bytes[p+15]!=0) {
        return false;
      }
    } else if(marker==254) { return false; }
    if(marker==218) {
      p+=length;
      while(p<bytes.length-2) {
        if(bytes[p++]!=255) continue;
        if(p>=bytes.length-2) return false;
        final next=bytes[p++];
        if(next!=0 && (next<208 || next>215)) return false;
      }
      return p==bytes.length-2;
    }
    p+=length;
  }
  return false;
}
