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
import 'review_history_page.dart';
import 'review_preview_page.dart';
import '../widgets/review_filmstrip.dart';
import '../widgets/swipe_gesture_card.dart';

class SwipePage extends StatefulWidget {
  const SwipePage({super.key, this.month, this.albumId, this.title, this.type = 1, this.ids});
  final String? month;
  final String? albumId;
  final String? title;
  final int type;
  final List<String>? ids;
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
  bool _browsing = false;
  bool _filmstripOpen = false;
  bool _recentLoading = false;
  bool _recentFailed = false;
  int _recentGeneration = 0;
  static const _recentLimit = 6;
  List<MediaRecord> _recent = [];
  bool get _canReview => !saving && !loading && !loadFailed && !_browsing;

  // 과거 목록은 최근 결정 순으로 저장하고 화면에는 오래된 항목부터 표시한다.
  // 현재 카드 및 이미 불러온 다음 두 장은 DB 추가 조회 없이 연결한다.
  List<MediaRecord> get _filmstripRecords {
    final visibleQueue = items.take(3).toList();
    final queueIds = visibleQueue.map((item) => item.id).toSet();
    return [
      ..._recent.where((item) => !queueIds.contains(item.id)).toList().reversed,
      ...visibleQueue,
    ];
  }
  MediaScope get scope => MediaScope(
    month: widget.month, type: widget.type, albumId: widget.albumId, ids: widget.ids,
  );
  @override
  void initState() {
    super.initState();
    if (widget.albumId == null && widget.ids == null) {
      unawaited(c.repository.setSetting('lastMonth', widget.month ?? ''));
      unawaited(c.repository.setSetting('lastType', widget.type.toString()));
    }
    revisionWorker = ever(c.revision, (_) {
      // 드래그 중 비동기 갱신으로 카드가 바뀌지 않게 다음 동작 전에 반영한다.
      needsReload = true;
      if (!saving && !loading && !_gestureActive && !_browsing && !measuring) {
        unawaited(reload());
      }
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
        ids: widget.ids,
      );
      final stats = await c.statsForType(
        widget.type, month: widget.month, albumId: widget.albumId, ids: widget.ids,
      );
      if (!mounted) return;
      setState(() {
        items = result;
        total = ((stats['reviewTotal'] ?? stats['total']) as num).toInt();
        remaining = (stats['remaining'] as num).toInt();
        needsReload = c.revision.value != revision;
      });
      unawaited(preload(result.skip(1).take(2).map((a) => a.id).toList()));
      if (_filmstripOpen) unawaited(_loadRecent());
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    } finally {
      _reloading = false;
      if (mounted) {
        setState(() => loading = false);
        if (needsReload && !loadFailed && !saving && !_browsing) unawaited(reload());
      }
    }
  }

  Future<void> _loadRecent() async {
    if (!mounted || !_filmstripOpen) return;
    final generation = ++_recentGeneration;
    setState(() {
      _recentLoading = true;
      _recentFailed = false;
      _recent = [];
    });
    try {
      final rows = await c.repository.reviewedRecords(scope: scope, limit: _recentLimit);
      if (!mounted || generation != _recentGeneration) return;
      setState(() {
        final currentIds = items.map((item) => item.id).toSet();
        _recent = rows.where((item) => !currentIds.contains(item.id)).toList();
      });
    } catch (_) {
      if (mounted && generation == _recentGeneration) {
        setState(() {
          _recentFailed = true;
          _recent = [];
        });
      }
    } finally {
      if (mounted && generation == _recentGeneration) {
        setState(() => _recentLoading = false);
      }
    }
  }

  void _toggleFilmstrip() {
    if (!_canReview || _gestureActive || measuring) return;
    setState(() {
      _filmstripOpen = !_filmstripOpen;
      if (!_filmstripOpen) {
        _recentGeneration++;
        _recentLoading = false;
        _recent = [];
      }
    });
    if (_filmstripOpen) {
      // 다음 카드가 페이지 끝에 있으면 현재 카드를 포함해 다음 큐를 준비한다.
      if (items.isNotEmpty && items.length < 3 && remaining > items.length) {
        unawaited(reload());
      } else {
        unawaited(_loadRecent());
      }
    }
  }

  Future<void> _openBrowser(Widget Function() page) async {
    if (!_canReview || _gestureActive || measuring ||
        !c.ready.value || !c.permission.value.hasAccess) return;
    setState(() => _browsing = true);
    try {
      await Get.to(page);
    } finally {
      if (mounted) {
        setState(() => _browsing = false);
        // 미리보기만 했다면 원래 큐와 위치를 그대로 유지한다.
        // 이전 결정을 바꿨다면 기존 범위·순서 그대로 재검증한다.
        if (needsReload) await reload();
      }
    }
  }

  void _previewFromStrip(MediaRecord item) {
    final records = _filmstripRecords;
    final index = records.indexWhere((a) => a.id == item.id);
    if (index < 0) return;
    unawaited(_openBrowser(() => ReviewPreviewPage(
      records: records, initialIndex: index, scope: scope,
    )));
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
    if (!active && needsReload && !saving && !loading && !_browsing) {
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
      final decided = items.first;
      await c.decide(decided, state, favorite: favorite);
      needsReload = externalChange || c.revision.value != previousRevision + 1;
      // 준비된 카드 목록을 소비하므로 다음 사진마다 60개를 다시 읽지 않는다.
      if (mounted) {
        setState(() {
          items = items.skip(1).toList();
          remaining = (remaining - 1).clamp(0, total).toInt();
          if (_filmstripOpen) {
            // 성공한 결정만 메모리의 최근 목록에 추가한다.
            // 일반 스와이프마다 이력 SQL이나 원본 조회를 실행하지 않는다.
            final reviewed = MediaRecord({
              ...decided.data,
              'state': state.name,
              'favorite': favorite || decided.favorite ? 1 : 0,
            });
            _recent = [
              reviewed,
              ..._recent.where((a) => a.id != reviewed.id),
            ].take(_recentLimit).toList();
          }
        });
      }
      if (items.isEmpty || needsReload ||
          (_filmstripOpen && items.length < 3 && remaining > items.length)) {
        await reload();
      } else {
        if (_filmstripOpen && (_recentLoading || _recentFailed)) {
          unawaited(_loadRecent());
        }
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
                    ReviewFilmstrip(
                      expanded: _filmstripOpen,
                      enabled: canAct,
                      loading: _recentLoading,
                      failed: _recentFailed,
                      records: _filmstripRecords,
                      currentId: item?.id,
                      onToggle: _toggleFilmstrip,
                      onShowAll: () => _openBrowser(() => ReviewHistoryPage(scope: scope)),
                      onPreview: _previewFromStrip,
                    ),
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
