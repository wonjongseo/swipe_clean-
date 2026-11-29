import 'package:flutter/material.dart';
import '../../../widgets/clean_ui.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../../data/models/media_record.dart';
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
  final selected = <String>{};
  List<MediaRecord> items = [];
  bool loading = true;
  bool more = true;
  int _loadGeneration = 0;
  bool fetching = false;
  late Worker worker;
  @override
  void initState() {
    super.initState();
    worker = ever(c.revision, (_) => load());
    load();
  }

  @override
  void dispose() {
    worker.dispose();
    super.dispose();
  }

  Future<void> load({bool append = false}) async {
    if (append && fetching) return;
    final generation = ++_loadGeneration;
    if (mounted) setState(() => fetching = true);
    try {
    final rows = await c.records(
      state: 'pendingDeletion',
      offset: append ? items.length : 0,
    );
    if (mounted && generation == _loadGeneration) {
      setState(() {
        items = append ? [...items, ...rows] : rows;
        more = rows.length == 60;
        loading = false;
        selected.removeWhere((id) => !items.any((a) => a.id == id));
      });
    }
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        Get.snackbar('SwipeClean', 'loadError'.tr);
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

  Future<void> remove() async {
    final ids = selected.toList();
    for (final item in items.where((item) => ids.contains(item.id))) {
      try {
        await c.decide(item, ReviewState.unreviewed);
      } catch (_) {
        Get.snackbar('SwipeClean', 'error'.tr);
        break;
      }
    }
    selected.clear();
    if (mounted) setState(() {});
  }

  Future<void> delete() async {
    final candidates = items.where((item) => selected.contains(item.id)).toList();
    if (candidates.isEmpty) return;
    final approved = await Get.dialog<bool>(
      AlertDialog(
        title: Text('${'delete'.tr} (${candidates.length})'),
        content: Text('warning'.tr),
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
    if (approved != true) return;
    try {
      final count = await c.deleteSelected(candidates, confirmed: approved == true);
      await Get.to(
        () => Scaffold(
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
                  const SizedBox(height: 20),
                  Text('warning'.tr),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (_) {
      Get.snackbar('SwipeClean', 'error'.tr);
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
    final chosen = items.where((a) => selected.contains(a.id)).toList();
    final bytes = chosen.fold<int>(0, (v, a) => v + (a.bytes ?? 0));
    final unknown = chosen.where((a) => a.bytes == null).length;
    final sizeText = [formatBytes(bytes), if (unknown > 0) '${'unknown'.tr}: $unknown'].join(' · ');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: CleanPanel(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const CleanIcon(Icons.delete_outline_rounded, danger: true, size: 48),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${'selected'.tr} ${selected.length} / ${items.length}', style: theme.textTheme.titleLarge),
                  Text(sizeText,
                    style: theme.textTheme.bodySmall),
                ])),
              ]),
              const SizedBox(height: 8),
              Text('bytesNotice'.tr, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 0,
                children: [
                  TextButton.icon(
                    onPressed: deleting || items.isEmpty ? null : () => setState(() => selected.addAll(items.map((a) => a.id))),
                    icon: const Icon(Icons.select_all, size: 18),
                    label: Text('selectAll'.tr),
                  ),
                  TextButton(
                    onPressed: deleting || selected.isEmpty ? null : () => setState(selected.clear),
                    child: Text('clear'.tr),
                  ),
                  TextButton.icon(
                    onPressed: selected.isEmpty || deleting ? null : remove,
                    icon: const Icon(Icons.restore, size: 18),
                    label: Text('remove'.tr),
                  ),
                ],
              ),
            ]),
          ),
        ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
              ? CleanEmptyState(icon: Icons.delete_outline, title: 'empty'.tr, subtitle: 'trashEmptySubtitle'.tr)
              : GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 148,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final a = items[index];
                    final marked = selected.contains(a.id);
                    return Semantics(
                      selected: marked,
                      button: true,
                      child: Material(
                        color: colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(15),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: deleting ? null : () => setState(() =>
                            marked ? selected.remove(a.id) : selected.add(a.id)),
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
        if (more && !loading)
          TextButton(onPressed: fetching ? null : () => load(append: true), child: Text('more'.tr)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: colors.error, foregroundColor: colors.onError,
                minimumSize: const Size(0, 54)),
              onPressed: selected.isEmpty || deleting || syncing || !c.ready.value ? null : delete,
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
