import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;

Map<String, Object> analyzeThumbnail(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('image');
  final gray = img.grayscale(img.copyResize(decoded, width: 128, height: 128));
  final small = img.copyResize(gray, width: 9, height: 8);
  var hash = BigInt.zero;
  for (var y = 0; y < 8; y++) {
    for (var x = 0; x < 8; x++) {
      hash =
          (hash << 1) |
          (small.getPixel(x, y).r > small.getPixel(x + 1, y).r
              ? BigInt.one
              : BigInt.zero);
    }
  }
  double sum = 0, squares = 0, light = 0;
  var count = 0;
  for (var y = 1; y < 127; y++) {
    for (var x = 1; x < 127; x++) {
      final center = gray.getPixel(x, y).r.toDouble();
      final lap =
          gray.getPixel(x - 1, y).r +
          gray.getPixel(x + 1, y).r +
          gray.getPixel(x, y - 1).r +
          gray.getPixel(x, y + 1).r -
          4 * center;
      sum += lap;
      squares += lap * lap;
      light += center;
      count++;
    }
  }
  return {
    'hash': hash.toRadixString(16).padLeft(16, '0'),
    'sharpness': squares / count - (sum / count) * (sum / count),
    'exposure': light / count,
  };
}

Future<String> hashFile(String path) async =>
    (await sha256.bind(File(path).openRead()).first).toString();
int hamming(String a, String b) {
  var bits = BigInt.parse(a, radix: 16) ^ BigInt.parse(b, radix: 16);
  var count = 0;
  while (bits != BigInt.zero) {
    bits &= bits - BigInt.one;
    count++;
  }
  return count;
}

double quality(Map<String, Object?> a) =>
    (a['sharpness'] as num? ?? 0).toDouble() +
    ((a['width'] as num? ?? 0) * (a['height'] as num? ?? 0)) / 1000000 -
    ((a['exposure'] as num? ?? 128) - 128).abs();

List<Map<String, Object?>> buildGroups(Map<String, Object?> input) {
  final rows = (input['rows'] as List).cast<Map<String, Object?>>();
  final distance = input['distance'] as int;
  final exact = <String, List<Map<String, Object?>>>{};
  final similar = <List<Map<String, Object?>>>[];
  final buckets = <String, List<int>>{};
  final representativeHashes = <BigInt>[];
  final hashFormat = RegExp(r'^[0-9a-fA-F]{16}
  for (final row in rows) {
    final digest = row['sha'] as String?;
    if (digest != null) (exact[digest] ??= []).add(row);
    final hash = row['hash'] as String?;
    if (hash == null || !hashFormat.hasMatch(hash)) continue;
    final hashBits = BigInt.parse(hash, radix: 16);
    final candidates = <int>{};
    // 8개 해시 구간으로 후보를 찾고 후보 수를 제한하여 전수 쌍 비교를 피한다.
    for (var band = 0; band < 8; band++) {
      final key = '$band:${hash.substring(band * 2, band * 2 + 2)}';
      candidates.addAll((buckets[key] ?? []).reversed.take(32));
    }
    final created = row['created'] as int?;
    if (created != null) {
      for (
        var index = similar.length - 1;
        index >= 0 && index >= similar.length - 16;
        index--
      ) {
        final other = similar[index].first['created'] as int?;
        if (other != null && (created - other).abs() <= 10000) {
          candidates.add(index);
        }
      }
    }
    int? match;
    var bestDistance = distance + 1;
    for (final index in candidates.take(128)) {
      var bits = hashBits ^ representativeHashes[index];
      var count = 0;
      while (bits != BigInt.zero && count < bestDistance) {
        bits &= bits - BigInt.one;
        count++;
      }
      if (bits == BigInt.zero && count < bestDistance) {
        bestDistance = count;
        match = index;
        if (count == 0) break;
      }
    }
    if (match != null) {
      similar[match].add(row);
    } else {
      final index = similar.length;
      similar.add([row]);
      representativeHashes.add(hashBits);
      for (var band = 0; band < 8; band++) {
        (buckets['$band:${hash.substring(band * 2, band * 2 + 2)}'] ??= []).add(
          index,
        );
      }
    }
  }
  final result = <Map<String, Object?>>[];
  void add(String kind, List<Map<String, Object?>> members) {
    if (members.length < 2) return;
    members.sort((a, b) {
      int priority(Map<String, Object?> row) =>
          (row['protected'] == 1 ? 8 : 0) +
          (row['favorite'] == 1 ? 4 : 0) +
          (row['state'] == 'kept' ? 2 : 0) +
          (row['state'] != 'pendingDeletion' ? 1 : 0);
      final protectedOrder = priority(b).compareTo(priority(a));
      if (protectedOrder != 0) return protectedOrder;
      final score = quality(b).compareTo(quality(a));
      return score != 0 ? score : (a['id'] as String).compareTo(b['id'] as String);
    });
    result.add({
      'kind': kind,
      'recommended': members.first['id'],
      'ids': members.map((r) => r['id']).toList(),
    });
  }

  for (final members in exact.values) {
    add('duplicate', members);
  }
  for (final members in similar) {
    add('similar', members);
  }
  return result;
}
);
  for (final row in rows) {
    final digest = row['sha'] as String?;
    if (digest != null) (exact[digest] ??= []).add(row);
    final hash = row['hash'] as String?;
    if (hash == null) continue;
    final candidates = <int>{};
    // 8개 해시 구간으로 후보를 찾고 후보 수를 제한하여 전수 쌍 비교를 피한다.
    for (var band = 0; band < 8; band++) {
      final key = '$band:${hash.substring(band * 2, band * 2 + 2)}';
      candidates.addAll((buckets[key] ?? []).reversed.take(32));
    }
    final created = row['created'] as int?;
    if (created != null) {
      for (
        var index = similar.length - 1;
        index >= 0 && index >= similar.length - 16;
        index--
      ) {
        final other = similar[index].first['created'] as int?;
        if (other != null && (created - other).abs() <= 10000) {
          candidates.add(index);
        }
      }
    }
    int? match;
    for (final index in candidates.take(128)) {
      final representative = similar[index].first;
      if (hamming(hash, representative['hash'] as String) <= distance) {
        match = index;
        break;
      }
    }
    if (match != null) {
      similar[match].add(row);
    } else {
      final index = similar.length;
      similar.add([row]);
      for (var band = 0; band < 8; band++) {
        (buckets['$band:${hash.substring(band * 2, band * 2 + 2)}'] ??= []).add(
          index,
        );
      }
    }
  }
  final result = <Map<String, Object?>>[];
  void add(String kind, List<Map<String, Object?>> members) {
    if (members.length < 2) return;
    members.sort((a, b) => quality(b).compareTo(quality(a)));
    result.add({
      'kind': kind,
      'recommended': members.first['id'],
      'ids': members.map((r) => r['id']).toList(),
    });
  }

  for (final members in exact.values) {
    add('duplicate', members);
  }
  for (final members in similar) {
    add('similar', members);
  }
  return result;
}
