import 'package:flutter/material.dart';
import '../../../widgets/clean_ui.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../../core/services/ads/deletion_interstitial_service.dart';
import '../../../data/models/media_record.dart';
import '../../../data/models/media_order.dart';
import '../../home/controllers/library_controller.dart';
import '../../swipe/views/preview_page.dart';
import '../../../widgets/media_thumbnail.dart';

class TrashPage extends StatefulWidget {
  const TrashPage({super.key});
  @override
  State<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<TrashPage> {
  final c = Get.find<LibraryController>();
  static const batchLimit = 500;
  final selected = <String, MediaRecord>{};
  final sizeAttempts = <String>{};
  int? type;
  int total = 0;
  MediaOrder order = MediaOrder.newest;
  bool working = false;
  bool failed = false;
  List<MediaRecord> items = [];
  bool loading = true;
  bool more = true;
  int _loadGeneration = 0;
  bool fetching = false;
  late Worker worker;
  @override
  void initState() {
    super.initState();
    worker = ever(c.revision, (_) { if (!working) load(); });
    load();
  }

  @override
  void dispose() {
    worker.dispose();
    super.dispose();
  }

  Future<void> load({bool append = false, bool preserveSelection = false}) async {
    if (append && (fetching || working)) return;
    final generation = ++_loadGeneration;
    final oldSelection = preserveSelection ? Map<String, MediaRecord>.of(selected) : <String, MediaRecord>{};
    if (!mounted) return;
    setState(() {
      fetching = true;
      failed = false;
      if (!append) {
        selected.clear();
        if (!preserveSelection) sizeAttempts.clear();
        items = [];
        total = 0;
        loading = true;
      }
    });
    try {
      final rows = await c.records(
        state: 'pendingDeletion',
        offset: append ? items.length : 0,
        type: type,
        order: order,
      );
      final count = await c.recordCount(state: 'pendingDeletion', type: type);
      // 용량만 갱신한 경우 선택 ID의 현재 상태와 수정 버전을 대조한다.
      final refreshed = <String, MediaRecord>{};
      if (oldSelection.isNotEmpty) {
        final fresh = await c.repository.db.query(
          'media_assets',
          where: "visible=1 AND state='pendingDeletion' AND id IN (${List.filled(oldSelection.length, '?').join(',')})",
          whereArgs: oldSelection.keys.toList(),
        );
        for (final row in fresh) {
          final item = MediaRecord(row);
          final previous = oldSelection[item.id]!;
          if (item.data['modified'] == previous.data['modified'] && item.favorite == previous.favorite) {
            refreshed[item.id] = item;
          }
        }
      }
      if (mounted && generation == _loadGeneration) {
        setState(() {
          items = append ? [...items, ...rows] : rows;
          total = count;
          more = items.length < total;
          loading = false;
          if (preserveSelection) selected.addAll(refreshed);
        });
      }
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        setState(() => failed = true);
        Get.snackbar('appName'.tr, 'loadError'.tr);
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          fetching = false;
          loading = false;
        });
      }
    }
  }

  Future<void> selectBatch() async {
    if (working || fetching || c.busy.value || c.deleting.value) return;
    setState(() => working = true);
    final revision = c.revision.value;
    try {
      final rows = await c.records(
        state: 'pendingDeletion', type: type, order: order, limit: batchLimit,
      );
      if (!mounted) return;
      if (revision != c.revision.value || !c.ready.value) {
        Get.snackbar('appName'.tr, 'staleCandidates'.tr);
        return;
      }
      setState(() {
        selected.clear();
        for (final item in rows) { selected[item.id] = item; }
      });
    } catch (_) {
      Get.snackbar('appName'.tr, 'batchSelectFailed'.tr);
    } finally {
      if (mounted) {
        setState(() => working = false);
        if (revision != c.revision.value) await load();
      }
    }
  }

  Future<void> measureSelected() async {
    if (working || fetching || c.busy.value || c.deleting.value) return;
    final unknownItems = selected.values.where((a) => a.bytes == null).toList();
    if (unknownItems.every((a) => sizeAttempts.contains(a.id))) sizeAttempts.clear();
    final unknown = unknownItems.where((a) => !sizeAttempts.contains(a.id)).take(10).toList();
    if (unknown.isEmpty) return;
    setState(() => working = true);
    try {
      // 사용자가 요청한 소량의 로컬 용량만 순차 계산한다.
      for (final item in unknown) {
        if (!mounted || !c.ready.value || !c.permission.value.hasAccess || c.busy.value) break;
        sizeAttempts.add(item.id);
        await c.measureSize(item);
      }
      if (mounted) Get.snackbar('appName'.tr, 'sizeCalculated'.tr);
    } catch (_) {
      Get.snackbar('appName'.tr, 'sizeUpdateFailed'.tr);
    } finally {
      if (mounted) {
        setState(() => working = false);
        await load(preserveSelection: true);
      }
    }
  }

  Future<void> remove() async {
    if (working || fetching || selected.isEmpty) return;
    setState(() => working = true);
    final candidates = selected.values.toList();
    try {
      final count = await c.updateManaged(candidates, state: ReviewState.unreviewed);
      if (count != candidates.length) Get.snackbar('appName'.tr, 'staleCandidates'.tr);
    } catch (_) {
      Get.snackbar('appName'.tr, 'candidateRemoveFailed'.tr);
    } finally {
      if (mounted) {
        setState(() => working = false);
        await load();
      }
    }
  }

  Future<void> delete() async {
    if (working || fetching || c.busy.value || c.deleting.value) return;
    final candidates = selected.values.toList();
    if (candidates.isEmpty) return;
    setState(() => working = true);
    final revision = c.revision.value;
    var requested = false;
    try {
      final approved = await Get.dialog<bool>(
        AlertDialog(
          title: Text('${'delete'.tr} (${candidates.length})'),
          content: Text([
            formatBytes(candidates.fold<int>(0, (sum, a) => sum + (a.bytes ?? 0))),
            if (candidates.any((a) => a.bytes == null))
              "${'unknown'.tr}: ${candidates.where((a) => a.bytes == null).length}",
            if (candidates.any((a) => a.favorite)) 'favoriteDeleteWarning'.tr,
            'warning'.tr,
          ].join('\n\n')),
          actions: [
            TextButton(
              onPressed: () => Get.back(result: false),
              child: Text('cancel'.tr),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Get.back(result: true),
              child: Text('confirm'.tr),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
      if (revision != c.revision.value) {
        Get.snackbar('appName'.tr, 'staleCandidates'.tr);
        return;
      }
      requested = true;
      final count = await c.deleteSelected(candidates, confirmed: approved == true);
      if (!mounted) return;
      // 명시적으로 결과를 확인하고 완료한 경우에만 화면 전환에서 광고를 검토한다.
      final completed = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (resultContext) => Scaffold(
            appBar: AppBar(title: Text('result'.tr)),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.task_alt, size: 72),
                    Text(
                      '${'success'.tr}: $count',
                      style: Get.textTheme.headlineMedium,
                    ),
                    Text('${'failed'.tr}: ${candidates.length - count}'),
                    const SizedBox(height: UiSpace.lg),
                    Text('warning'.tr),
                    const SizedBox(height: UiSpace.xl),
                    FilledButton(
                      onPressed: () {
                        if (ModalRoute.of(resultContext)?.isCurrent == true) {
                          Navigator.of(resultContext).pop(true);
                        }
                      },
                      child: Text('deletionFinish'.tr),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      if (completed == true &&
          count > 0 &&
          mounted &&
          Get.isRegistered<DeletionInterstitialService>()) {
        // OS 삭제 결과가 확정된 뒤만 호출한다. 홈/설정 이동 또는 다른 화면은 제외한다.
        await Get.find<DeletionInterstitialService>().showAfterDeletion(
          deletedCount: count,
          isStillAtTransition: () =>
              mounted && ModalRoute.of(context)?.isCurrent == true,
        );
      }
    } catch (_) {
      Get.snackbar('appName'.tr, 'deletionFailed'.tr);
    } finally {
      if (mounted) {
        setState(() => working = false);
        if (requested || revision != c.revision.value) await load();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    if (!c.ready.value || !c.permission.value.hasAccess) {
      return CleanEmptyState(icon: Icons.lock_outline, title: 'permission'.tr);
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final deleting = c.deleting.value;
    final syncing = c.busy.value;
    final disabled = deleting || syncing || working || fetching || failed;
    final chosen = selected.values.toList();
    final bytes = chosen.fold<int>(0, (v, a) => v + (a.bytes ?? 0));
    final unknown = chosen.where((a) => a.bytes == null).length;
    final sizeText = [formatBytes(bytes), if (unknown > 0) '${'unknown'.tr}: $unknown'].join(' · ');
    return Column(
      children: [
        Padding(
          padding: UiSpace.sectionHeader,
          child: CleanPanel(
            padding: UiSpace.panel,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const CleanIcon(Icons.delete_outline_rounded, danger: true, size: 48),
                const SizedBox(width: UiSpace.md),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${'selected'.tr} ${selected.length} / $total', style: theme.textTheme.titleLarge),
                  Text(sizeText,
                    style: theme.textTheme.bodySmall),
                ])),
              ]),
              const SizedBox(height: UiSpace.sm),
              Row(children: [
                Expanded(child: CleanDropdown<int>(
                  value: type ?? 0,
                  onChanged: disabled ? null : (v) {
                    setState(() => type = v == 0 ? null : v);
                    load();
                  },
                  items: [
                    DropdownMenuItem(value: 0, child: Text('all'.tr)),
                    DropdownMenuItem(value: 1, child: Text('photos'.tr)),
                    DropdownMenuItem(value: 2, child: Text('videos'.tr)),
                  ],
                )),
                const SizedBox(width: UiSpace.sm),
                Expanded(child: CleanDropdown<MediaOrder>(
                  value: order,
                  onChanged: disabled ? null : (v) {
                    if (v == null) return;
                    setState(() => order = v);
                    load();
                  },
                  items: [for (final v in MediaOrder.values)
                    DropdownMenuItem(value: v, child: Text(v.label.tr))],
                )),
              ]),
              const SizedBox(height: UiSpace.sm),
              Text('${'loaded'.tr} ${items.length} / $total · ${'batchLimit'.tr}'),
              const SizedBox(height: UiSpace.sm),
              Text('bytesNotice'.tr, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
              const SizedBox(height: UiSpace.sm),
              Wrap(
                spacing: 4,
                runSpacing: 0,
                children: [
                  TextButton.icon(
                    onPressed: disabled || total == 0 ? null : selectBatch,
                    icon: const Icon(Icons.select_all, size: 18),
                    label: Text('${'selectBatch'.tr} (${total.clamp(0, batchLimit)})'),
                  ),
                  TextButton(
                    onPressed: disabled || selected.isEmpty ? null : () => setState(selected.clear),
                    child: Text('clear'.tr),
                  ),
                  if (unknown > 0)
                    TextButton.icon(
                      onPressed: disabled ? null : measureSelected,
                      icon: const Icon(Icons.data_usage_outlined, size: 18),
                      label: Text('selectedSize'.tr),
                    ),
                  TextButton.icon(
                    onPressed: selected.isEmpty || disabled ? null : remove,
                    icon: const Icon(Icons.restore, size: 18),
                    label: Text('remove'.tr),
                  ),
                ],
              ),
            ]),
          ),
        ),
        if (working || fetching) const LinearProgressIndicator(),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : failed
              ? CleanEmptyState(icon: Icons.error_outline, title: 'loadError'.tr, action: FilledButton(onPressed: () => load(), child: Text('retry'.tr)))
              : items.isEmpty
              ? CleanEmptyState(icon: Icons.delete_outline, title: 'empty'.tr, subtitle: 'trashEmptySubtitle'.tr)
              : GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: UiSpace.lg, vertical: UiSpace.xs),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 148,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final a = items[index];
                    final marked = selected.containsKey(a.id);
                    return Semantics(
                      selected: marked,
                      button: true,
                      child: Material(
                        color: colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(15),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: disabled ? null : () {
                            if (!marked && selected.length >= batchLimit) {
                              Get.snackbar('appName'.tr, 'batchLimit'.tr);
                              return;
                            }
                            setState(() {
                              if (marked) { selected.remove(a.id); }
                              else { selected[a.id] = a; }
                            });
                          },
                          onLongPress: () => Get.to(() => PreviewPage(a.id)),
                          child: Stack(fit: StackFit.expand, children: [
                            MediaThumbnail(a.id),
                            if (marked)
                              IgnorePointer(child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.primary.withValues(alpha: .14),
                                  border: Border.all(color: colors.primary, width: 3),
                                  borderRadius: BorderRadius.circular(15),
                                ),
                              )),
                            Positioned(
                              top: 6, right: 6,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: marked ? colors.primary : Colors.black54,
                                  shape: BoxShape.circle,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(marked ? Icons.check_rounded : Icons.circle_outlined,
                                    size: 19, color: marked ? colors.onPrimary : Colors.white),
                                ),
                              ),
                            ),
                            Positioned(
                              bottom: 4, right: 4,
                              child: IconButton(
                                tooltip: 'preview'.tr,
                                style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                                icon: const Icon(Icons.zoom_in_rounded, size: 20),
                                onPressed: () => Get.to(() => PreviewPage(a.id)),
                              ),
                            ),
                            if (a.favorite)
                              const Positioned(top: 8, left: 8, child: Icon(Icons.star_rounded, color: Colors.amber)),
                            if (a.type == 2)
                              const Positioned(bottom: 12, left: 10,
                                child: Icon(Icons.videocam_rounded, color: Colors.white, shadows: [Shadow(color: Colors.black, blurRadius: 5)])),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (more && !loading && !failed)
          TextButton(onPressed: disabled ? null : () => load(append: true), child: Text('more'.tr)),
        Padding(
          padding: UiSpace.sectionHeader,
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: colors.error, foregroundColor: colors.onError,
                minimumSize: const Size(0, 54)),
              onPressed: selected.isEmpty || disabled || !c.ready.value ? null : delete,
              icon: deleting
                  ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: colors.onError))
                  : const Icon(Icons.delete_outline_rounded),
              label: Text('${'delete'.tr} (${selected.length})'),
            ),
          ),
        ),
      ],
    );
  });
}
