import 'dart:async';
import '../../../core/services/media/thumbnail_cache.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../data/models/media_record.dart';
import '../../home/controllers/library_controller.dart';
import '../../../widgets/media_thumbnail.dart';
import 'preview_page.dart';

class SwipePage extends StatefulWidget {
  const SwipePage({super.key, this.month, this.ids, this.title, this.type = 1});
  final String? month;
  final List<String>? ids;
  final String? title;
  final int type;
  @override
  State<SwipePage> createState() => _SwipePageState();
}

class _SwipePageState extends State<SwipePage> {
  final c = Get.find<LibraryController>();
  List<MediaRecord> items = [];
  bool loading = true;
  bool saving = false;
  Offset drag = Offset.zero;
  int total = 0;
  int remaining = 0;
  bool measuring = false;
  late Worker revisionWorker;
  bool needsReload = false;
  @override
  void initState() {
    super.initState();
    if (widget.ids == null) {
      unawaited(c.repository.setSetting('lastMonth', widget.month ?? ''));
      unawaited(c.repository.setSetting('lastType', widget.type.toString()));
    }
    revisionWorker = ever(c.revision, (_) {
      // 드래그 중 비동기 갱신으로 카드가 바뀌지 않게 다음 동작 전에 반영한다.
      needsReload = true;
      if (!saving && !loading && drag == Offset.zero) unawaited(reload());
    });
    reload();
  }

  Future<void> reload() async {
    final result = await c.records(
      month: widget.month,
      state: 'unreviewed',
      type: widget.type,
      ids: widget.ids,
    );
    if (result.isNotEmpty) {
      unawaited(preload(result.skip(1).take(2).map((a) => a.id).toList()));
    }
    final stats = await c.statsForType(widget.type);
    if (mounted) {
      setState(() {
        items = result;
        loading = false;
        total = stats['total'] as int;
        remaining = stats['remaining'] as int;
        needsReload = false;
      });
    }
  }

  Future<void> preload(List<String> ids) async {
    if (!mounted) return;
    for (final id in ids) {
      if (!mounted) return;
      await ThumbnailCache.load(id, 1080);
    }
  }

  @override
  void dispose() {
    revisionWorker.dispose();

    super.dispose();
  }

  Future<void> decide(ReviewState state, {bool favorite = false}) async {
    if (saving || items.isEmpty) return;
    setState(() => saving = true);
    try {
      final externalChange = needsReload;
      await c.decide(items.first, state, favorite: favorite);
      needsReload = externalChange;
      // 준비된 카드 목록을 소비하므로 다음 사진마다 60개를 다시 읽지 않는다.
      if (mounted) {
        setState(() {
          items = items.skip(1).toList();
          remaining = (remaining - 1).clamp(0, total);
        });
      }
      if (items.isEmpty || needsReload) {
        await reload();
      } else {
        unawaited(preload(items.skip(1).take(2).map((a) => a.id).toList()));
      }
    } catch (_) {
      Get.snackbar('SwipeClean', 'error'.tr);
    } finally {
      if (mounted) {
        setState(() {
          saving = false;
          drag = Offset.zero;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title ?? widget.month ?? 'all'.tr)),
    body: SafeArea(
      child: loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Column(
                  children: [
                    LinearProgressIndicator(
                      value: total == 0 ? 0 : (total - remaining) / total,
                    ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        '${'reviewed'.tr}: ${total - remaining} / $total · ${'remaining'.tr}: $remaining',
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: items.isEmpty
                      ? Center(child: Text('done'.tr))
                      : Padding(
                          padding: const EdgeInsets.all(20),
                          child: GestureDetector(
                            onPanUpdate: saving
                                ? null
                                : (d) => setState(() => drag += d.delta),
                            onPanEnd: saving
                                ? null
                                : (_) {
                                    if (drag.dx.abs() > 80) {
                                      decide(
                                        drag.dx < 0
                                            ? ReviewState.pendingDeletion
                                            : ReviewState.kept,
                                      );
                                    } else if (drag.dy < -80) {
                                      decide(ReviewState.kept, favorite: true);
                                    } else {
                                      setState(() => drag = Offset.zero);
                                    }
                                  },
                            onTap: () =>
                                Get.to(() => PreviewPage(items.first.id)),
                            child: AnimatedContainer(
                              duration: drag == Offset.zero
                                  ? const Duration(milliseconds: 180)
                                  : Duration.zero,
                              transform: Matrix4.translationValues(
                                drag.dx,
                                drag.dy,
                                0,
                              )..rotateZ(drag.dx / 1600),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(28),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ColoredBox(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.surfaceContainerHighest,
                                      child: MediaThumbnail(
                                        items.first.id,
                                        key: ValueKey(items.first.id),
                                        size: 1080,
                                      ),
                                    ),
                                    if (drag.distance > 30)
                                      Align(
                                        alignment: Alignment.topCenter,
                                        child: Chip(
                                          label: Text(
                                            (drag.dy < -80
                                                    ? 'favorite'
                                                    : drag.dx < 0
                                                    ? 'pending'
                                                    : 'keep')
                                                .tr,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
                if (items.isNotEmpty)
                  Text(
                    '${items.first.created.toLocal().toString().split(' ').first} · ${items.first.data['width']} × ${items.first.data['height']} · ${items.first.bytes == null ? 'unknown'.tr : formatBytes(items.first.bytes)}${items.first.type == 2 ? ' · ${items.first.data['duration']}s' : ''}',
                  ),
                if (items.isNotEmpty && items.first.bytes == null)
                  TextButton(
                    onPressed: measuring
                        ? null
                        : () async {
                            final item = items.first;
                            setState(() => measuring = true);
                            try {
                              await c.measureSize(item);
                              if (mounted &&
                                  items.isNotEmpty &&
                                  items.first.id == item.id) {
                                await reload();
                              }
                            } finally {
                              if (mounted) setState(() => measuring = false);
                            }
                          },
                    child: Text('measureSize'.tr),
                  ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('hint'.tr, textAlign: TextAlign.center),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 14,
                  children: [
                    IconButton.filledTonal(
                      tooltip: 'undo'.tr,
                      onPressed: saving
                          ? null
                          : () async {
                              await c.undo();
                              await reload();
                            },
                      icon: const Icon(Icons.undo),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'pending'.tr,
                      onPressed: saving || items.isEmpty
                          ? null
                          : () => decide(ReviewState.pendingDeletion),
                      icon: const Icon(Icons.delete_outline),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'favorite'.tr,
                      onPressed: saving || items.isEmpty
                          ? null
                          : () => decide(ReviewState.kept, favorite: true),
                      icon: const Icon(Icons.star_outline),
                    ),
                    IconButton.filled(
                      tooltip: 'keep'.tr,
                      onPressed: saving || items.isEmpty
                          ? null
                          : () => decide(ReviewState.kept),
                      icon: const Icon(Icons.check),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
              ],
            ),
    ),
  );
}
