import 'dart:async';
import '../../../core/services/media/thumbnail_cache.dart';
import 'package:flutter/material.dart';
import '../../../widgets/clean_ui.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../../data/models/media_record.dart';
import '../../../data/models/media_scope.dart';
import '../../../data/models/media_order.dart';
import '../../home/controllers/library_controller.dart';
import '../../../widgets/media_thumbnail.dart';
import 'preview_page.dart';
import '../widgets/swipe_gesture_card.dart';

class SwipePage extends StatefulWidget {
  const SwipePage({super.key, this.month, this.albumId, this.title, this.type = 1});
  final String? month;
  final String? albumId;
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
  bool _gestureActive = false;
  MediaOrder order = MediaOrder.newest;
  int total = 0;
  int remaining = 0;
  bool measuring = false;
  late Worker revisionWorker;
  bool needsReload = false;
  bool loadFailed = false;
  bool _reloading = false;
  bool get _canReview => !saving && !loading && !loadFailed;
  MediaScope get scope => MediaScope(
    month: widget.month, type: widget.type, albumId: widget.albumId,
  );
  @override
  void initState() {
    super.initState();
    if (widget.albumId == null) {
      unawaited(c.repository.setSetting('lastMonth', widget.month ?? ''));
      unawaited(c.repository.setSetting('lastType', widget.type.toString()));
    }
    revisionWorker = ever(c.revision, (_) {
      // 드래그 중 비동기 갱신으로 카드가 바뀌지 않게 다음 동작 전에 반영한다.
      needsReload = true;
      if (!saving && !loading && !_gestureActive) unawaited(reload());
    });
    reload();
  }

  Future<void> reload() async {
    if (_reloading || !mounted) return;
    _reloading = true;
    final revision = c.revision.value;
    setState(() {
      loading = true;
      loadFailed = false;
    });
    try {
      final result = await c.records(
        month: widget.month,
        state: 'unreviewed',
        type: widget.type,
        albumId: widget.albumId,
        order: order,
      );
      final stats = await c.statsForType(
        widget.type, month: widget.month, albumId: widget.albumId,
      );
      if (!mounted) return;
      setState(() {
        items = result;
        total = ((stats['reviewTotal'] ?? stats['total']) as num).toInt();
        remaining = (stats['remaining'] as num).toInt();
        needsReload = c.revision.value != revision;
      });
      unawaited(preload(result.skip(1).take(2).map((a) => a.id).toList()));
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    } finally {
      _reloading = false;
      if (mounted) {
        setState(() => loading = false);
        if (needsReload && !loadFailed && !saving) unawaited(reload());
      }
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

  // 드래그 상태는 시작/끝에서만 전달하며 프레임별 이동은 카드 내부에서 처리한다.
  void _onInteractionChanged(bool active) {
    if (!mounted || _gestureActive == active) return;
    setState(() => _gestureActive = active);
    if (!active && needsReload && !saving && !loading) {
      unawaited(reload());
    }
  }

  Future<void> _onGestureDecision(SwipeAction action) async {
    if (!mounted) return;
    switch (action) {
      case SwipeAction.keep:
        await decide(ReviewState.kept, fromGesture: true);
      case SwipeAction.pendingDeletion:
        await decide(ReviewState.pendingDeletion, fromGesture: true);
      case SwipeAction.favorite:
        await decide(ReviewState.kept, favorite: true, fromGesture: true);
    }
  }

  Future<void> decide(
    ReviewState state, {
    bool favorite = false,
    bool fromGesture = false,
  }) async {
    if (!_canReview || items.isEmpty || (_gestureActive && !fromGesture)) return;
    setState(() => saving = true);
    try {
      final externalChange = needsReload;
      final previousRevision = c.revision.value;
      await c.decide(items.first, state, favorite: favorite);
      needsReload = externalChange || c.revision.value != previousRevision + 1;
      // 준비된 카드 목록을 소비하므로 다음 사진마다 60개를 다시 읽지 않는다.
      if (mounted) {
        setState(() {
          items = items.skip(1).toList();
          remaining = (remaining - 1).clamp(0, total).toInt();
        });
      }
      if (items.isEmpty || needsReload) {
        await reload();
      } else {
        unawaited(preload(items.skip(1).take(2).map((a) => a.id).toList()));
      }
    } catch (_) {
      Get.snackbar('SwipeClean', 'error'.tr);
      await reload();
    } finally {
      if (mounted) {
        setState(() {
          saving = false;
          _gestureActive = false;
        });
        if (needsReload && !loadFailed) unawaited(reload());
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title ?? widget.month ?? 'all'.tr, maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: [
        PopupMenuButton<MediaOrder>(
          tooltip: 'sortOrder'.tr,
          icon: const Icon(Icons.sort_rounded),
          enabled: _canReview && !_gestureActive && !measuring,
          initialValue: order,
          onSelected: (value) {
            if (value == order || !_canReview || _gestureActive) return;
            setState(() => order = value);
            unawaited(reload());
          },
          itemBuilder: (_) => [
            for (final value in MediaOrder.values)
              PopupMenuItem(value: value, child: Text(value.label.tr)),
          ],
        ),
      ],
    ),
    body: SafeArea(
      child: loading
          ? const Center(child: CircularProgressIndicator())
          : loadFailed
          ? CleanEmptyState(icon: Icons.error_outline, title: 'loadError'.tr,
              action: FilledButton(onPressed: reload, child: Text('retry'.tr)))
          : Obx(() {
              if (!c.permission.value.hasAccess || !c.ready.value) {
                return CleanEmptyState(icon: Icons.lock_outline, title: 'permission'.tr);
              }
              final theme = Theme.of(context);
              final canAct = _canReview && !_gestureActive && !measuring;
              final ready = canAct && items.isNotEmpty;
              final progress = total == 0 ? 0.0 : ((total - remaining) / total).clamp(0.0, 1.0).toDouble();
              final item = items.isEmpty ? null : items.first;
              final metadata = item == null ? '' : [
                '${item.data['width']} × ${item.data['height']}',
                item.bytes == null ? 'unknown'.tr : formatBytes(item.bytes),
                if (item.type == 2) '${item.data['duration']}s',
              ].join(' · ');
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Column(
                  children: [
                    // 사진 영역을 넓게 유지하면서 진행률과 보조 조작을 한 줄에 배치한다.
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        children: [
                          Expanded(child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${'reviewed'.tr}  ${total - remaining} / $total',
                                maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall),
                              const SizedBox(height: 6),
                              CleanProgress(value: progress),
                              const SizedBox(height: 4),
                              Text('${'remaining'.tr}: $remaining',
                                style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                            ],
                          )),
                          const SizedBox(width: 10),
                          IconButton.filledTonal(
                            tooltip: 'undo'.tr,
                            onPressed: !canAct ? null : () async {
                              setState(() => saving = true);
                              try {
                                await c.undo(scope: scope);
                                await reload();
                              } finally {
                                if (mounted) setState(() => saving = false);
                              }
                            },
                            icon: const Icon(Icons.undo_rounded),
                          ),
                          IconButton.filledTonal(
                            tooltip: 'favorite'.tr,
                            onPressed: !ready ? null : () => decide(ReviewState.kept, favorite: true),
                            icon: Icon(Icons.star_outline_rounded, color: ready ? theme.colorScheme.primary : null),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: item == null
                          ? CleanEmptyState(icon: Icons.check_circle_outline_rounded, title: 'done'.tr,
                              subtitle: 'doneSubtitle'.tr)
                          : SwipeGestureCard(
                              key: ValueKey("${item.id}:${item.data['modified']}"),
                              enabled: _canReview && !measuring,
                              onInteractionChanged: _onInteractionChanged,
                              onDecision: _onGestureDecision,
                              onTap: () => Get.to(() => PreviewPage(item.id)),
                              child: ColoredBox(
                                color: const Color(0xff17211e),
                                child: MediaThumbnail(item.id, size: 1080, fit: BoxFit.contain),
                              ),
                              nextCard: items.length > 1
                                  ? ColoredBox(
                                      color: const Color(0xff17211e),
                                      child: MediaThumbnail(items[1].id, size: 1080, fit: BoxFit.contain),
                                    )
                                  : null,
                            ),
                    ),
                    if (item != null) ...[
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Row(children: [
                          Icon(item.type == 2 ? Icons.videocam_outlined : Icons.photo_outlined,
                            size: 20, color: theme.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 9),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(item.created.toLocal().toString().split(' ').first,
                              style: theme.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                            Text(metadata,
                              style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ])),
                          if (item.bytes == null)
                            IconButton(
                              tooltip: 'measureSize'.tr,
                              onPressed: !canAct ? null : () async {
                                final target = item;
                                setState(() => measuring = true);
                                try {
                                  await c.measureSize(target);
                                  if (mounted && items.isNotEmpty && items.first.id == target.id) {
                                    await reload();
                                  }
                                } finally {
                                  if (mounted) setState(() => measuring = false);
                                }
                              },
                              icon: measuring
                                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Icon(Icons.data_usage_outlined),
                            ),
                          IconButton(
                            tooltip: 'preview'.tr,
                            onPressed: !canAct ? null : () => Get.to(() => PreviewPage(item.id)),
                            icon: const Icon(Icons.open_in_full_rounded, size: 20),
                          ),
                        ]),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(child: CleanDecisionButton(
                        label: 'pending'.tr,
                        icon: Icons.delete_outline_rounded,
                        danger: true,
                        onPressed: !ready ? null : () => decide(ReviewState.pendingDeletion),
                      )),
                      const SizedBox(width: 10),
                      Expanded(child: CleanDecisionButton(
                        label: 'keep'.tr,
                        icon: Icons.check_rounded,
                        onPressed: !ready ? null : () => decide(ReviewState.kept),
                      )),
                    ]),
                    const SizedBox(height: 6),
                    Text('swipeSideHint'.tr,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis),
                  ],
                ),
              );
            }),
    ),
  );
}
