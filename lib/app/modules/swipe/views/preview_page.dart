import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';
import '../../tools/media_copy_page.dart';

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

  String _time(Duration value) {
    final minutes = value.inMinutes.toString().padLeft(2, '0');
    final seconds = (value.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xff111a16),
    appBar: AppBar(
      title: Text('preview'.tr),
      actions: [if (file != null && !loading) IconButton(
        tooltip: 'copyTitle'.tr, icon: const Icon(Icons.compress),
        onPressed: () async {
          await video?.pause();
          if (!mounted) return;
          await Get.to(() => MediaCopyPage(widget.id,isVideo:video!=null));
        },
      )],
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
            ? ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: video!,
                builder: (context, value, _) {
                  final end = value.duration.inMilliseconds;
                  final position = value.position.inMilliseconds.clamp(0, end).toDouble();
                  return Column(
                    children: [
                      Expanded(child: Center(child: AspectRatio(
                        aspectRatio: value.aspectRatio,
                        child: VideoPlayer(video!),
                      ))),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Column(children: [
                          Slider(
                            value: position,
                            max: end > 0 ? end.toDouble() : 1.0,
                            onChanged: end <= 0 ? null : (v) {
                              video!.seekTo(Duration(milliseconds: v.round()));
                            },
                            semanticFormatterCallback: (v) => _time(Duration(milliseconds: v.round())),
                          ),
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                            Text(_time(Duration(milliseconds: position.round())), style: const TextStyle(color: Colors.white)),
                            Text(_time(value.duration), style: const TextStyle(color: Colors.white)),
                          ]),
                        ]),
                      ),
                      IconButton(
                        tooltip: 'play'.tr,
                        color: Colors.white,
                        onPressed: () async {
                          if (value.isPlaying) {
                            await video!.pause();
                          } else {
                            if (position >= end) await video!.seekTo(Duration.zero);
                            await video!.play();
                          }
                        },
                        icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow, size: 32),
                      ),
                      const SizedBox(height: 12),
                    ],
                  );
                },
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
