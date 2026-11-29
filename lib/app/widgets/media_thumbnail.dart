import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../core/services/media/thumbnail_cache.dart';

class MediaThumbnail extends StatefulWidget {
  const MediaThumbnail(this.id, {super.key, this.size = 360, this.fit = BoxFit.cover});
  final String id;
  final int size;
  final BoxFit fit;
  @override
  State<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends State<MediaThumbnail> {
  late Future<Uint8List?> data;
  int generation = -1;
  @override
  void initState() {
    super.initState();
    data = load();
  }

  @override
  void didUpdateWidget(MediaThumbnail old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id || old.size != widget.size || generation != ThumbnailCache.generation) {
      data = load();
    }
  }

  Future<Uint8List?> load() {
    generation = ThumbnailCache.generation;
    return ThumbnailCache.load(widget.id, widget.size);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.data == null) {
        return const Center(child: Icon(Icons.cloud_outlined, size: 48));
      }
      return Image.memory(
        snapshot.data!,
        fit: widget.fit,
        gaplessPlayback: false,
      );
    },
  );
}

String formatBytes(num? value) {
  if (value == null) return '—';
  if (value >= 1073741824) {
    return '${(value / 1073741824).toStringAsFixed(1)} GB';
  }
  return '${(value / 1048576).toStringAsFixed(1)} MB';
}
