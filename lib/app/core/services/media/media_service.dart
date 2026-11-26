import 'dart:io';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

abstract class MediaRepository {
  Future<List<String>> delete(List<String> ids);
}

class DeviceMediaRepository implements MediaRepository {
  @override
  Future<List<String>> delete(List<String> ids) async {
    if (Platform.isAndroid) {
      final storage = await const MethodChannel(
        'swipe_clean/device',
      ).invokeMapMethod<String, dynamic>('storage');
      if ((storage?['sdk'] as int? ?? 0) >= 30) {
        final assets = <AssetEntity>[];
        for (final id in ids) {
          final a = await AssetEntity.fromId(id);
          if (a != null) assets.add(a);
        }
        return PhotoManager.editor.android.moveToTrash(assets);
      }
    }
    return PhotoManager.editor.deleteWithIds(ids);
  }
}

class DeletionService {
  DeletionService(this.media);
  final MediaRepository media;
  Future<List<String>> execute(
    List<String> ids, {
    required bool confirmed,
  }) async {
    if (!confirmed || ids.isEmpty) return [];
    final requested = ids.toSet();
    return (await media.delete(
      requested.toList(),
    )).where(requested.contains).toSet().toList();
  }
}
