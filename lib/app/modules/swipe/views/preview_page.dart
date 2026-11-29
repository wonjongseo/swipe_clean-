import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

class PreviewPage extends StatefulWidget {
  const PreviewPage(this.id, {super.key});
  final String id;
  @override
  State<PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends State<PreviewPage> {
  File? file;
  VideoPlayerController? video;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    load(false);
  }

  Future<void> load(bool consent) async {
    setState(() => loading = true);
    try {
      final asset = await AssetEntity.fromId(widget.id);
      if (asset != null && (consent || await asset.isLocallyAvailable())) {
        final f = await asset.file;
        if (!mounted) return;
        if (f != null && asset.type == AssetType.video) {
          final v = VideoPlayerController.file(f);
          try {
            await v.initialize();
            if (!mounted) {
              await v.dispose();
              return;
            }
            video = v;
          } catch (_) {
            await v.dispose();
            rethrow;
          }
        }
        file = f;
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xff111a16),
    appBar: AppBar(
      title: Text('preview'.tr),
      backgroundColor: const Color(0xff111a16),
      foregroundColor: Colors.white,
      titleTextStyle: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white),
    ),
    body: SafeArea(
      child: Center(
        child: loading
            ? const CircularProgressIndicator()
            : file == null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('unavailable'.tr, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                  FilledButton(
                    onPressed: () => load(true),
                    child: Text('download'.tr),
                  ),
                ],
              )
            : video != null
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Expanded(child: Center(child: AspectRatio(
                    aspectRatio: video!.value.aspectRatio,
                    child: VideoPlayer(video!),
                  ))),
                  IconButton(
                    tooltip: 'play'.tr,
                    color: Colors.white,
                    onPressed: () {
                      setState(() {
                        video!.value.isPlaying ? video!.pause() : video!.play();
                      });
                    },
                    icon: Icon(
                      video!.value.isPlaying ? Icons.pause : Icons.play_arrow,
                    ),
                  ),
                ],
              )
            : InteractiveViewer(
                minScale: 0.5,
                maxScale: 5,
                child: Image.file(file!, cacheWidth: 2400),
              ),
      ),
    ),
  );
}
