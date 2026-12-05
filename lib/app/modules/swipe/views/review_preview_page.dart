import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../../data/models/media_record.dart';
import '../../../data/models/media_scope.dart';
import '../../../widgets/clean_ui.dart';
import '../../../widgets/media_thumbnail.dart';
import '../../home/controllers/library_controller.dart';
import 'preview_page.dart';

/// 미리보기와 실제 분류 동작을 분리한다. 사진은 DB 확인 후 로컬 썸네일만 읽는다.
class ReviewPreviewPage extends StatefulWidget {
  const ReviewPreviewPage({
    super.key,
    required this.records,
    required this.initialIndex,
    required this.scope,
    this.fromHistory = false,
    this.readOnly = false,
    this.loadNext,
    this.hasMore = false,
  });

  final List<MediaRecord> records;
  final int initialIndex;
  final MediaScope scope;
  final bool fromHistory;
  final bool readOnly;
  final Future<List<MediaRecord>> Function(int offset)? loadNext;
  final bool hasMore;

  @override
  State<ReviewPreviewPage> createState() => _ReviewPreviewPageState();
}

class _ReviewPreviewPageState extends State<ReviewPreviewPage> {
  final c = Get.find<LibraryController>();
  late int index;
  late final List<MediaRecord> records;
  late bool more;
  bool loadingNext = false;
  late Future<MediaRecord?> record;
  late Worker worker;
  bool saving = false;
  final transform = TransformationController();
  Offset? dragStart;
  int? dragPointer;
  bool multiTouch = false;

  @override
  void initState() {
    super.initState();
    index = widget.initialIndex;
    records = List.of(widget.records);
    more = widget.hasMore && widget.loadNext != null;
    record = _read();
    worker = ever(c.revision, (_) {
      if (!saving && mounted) setState(() => record = _read());
    });
  }

  Future<MediaRecord?> _read() async {
    if (records.isEmpty || index < 0 || index >= records.length ||
        !c.ready.value || !c.permission.value.hasAccess) {
      return null;
    }
    return c.repository.reviewableRecord(records[index].id, scope: widget.scope);
  }

  @override
  void dispose() {
    worker.dispose();
    transform.dispose();
    super.dispose();
  }

  Future<void> _move(int delta) async {
    final next = index + delta;
    if (saving || loadingNext || next < 0) return;
    if (next >= records.length && more && widget.loadNext != null) {
      setState(() => loadingNext = true);
      try {
        final loaded = await widget.loadNext!(records.length);
        if (!mounted) return;
        final existing = records.map((r) => r.id).toSet();
        final fresh = loaded.where((r) => existing.add(r.id)).toList();
        records.addAll(fresh);
        more = loaded.length == 60 && fresh.isNotEmpty;
      } catch (_) {
        if (mounted) Get.snackbar('appName'.tr, 'loadError'.tr);
      } finally {
        if (mounted) setState(() => loadingNext = false);
      }
    }
    if (!mounted || next >= records.length || !c.ready.value || !c.permission.value.hasAccess) return;
    setState(() {
      transform.value = Matrix4.identity();
      index = next;
      record = _read();
    });
  }

  bool _wasReviewed() {
    if (widget.readOnly || records.isEmpty || index < 0 || index >= records.length) return false;
    final state = records[index].state;
    return state == ReviewState.kept || state == ReviewState.pendingDeletion;
  }

  Future<void> _change(MediaRecord item, ReviewState state) async {
    if (saving || !_wasReviewed() || item.state == state ||
        (item.state != ReviewState.kept && item.state != ReviewState.pendingDeletion)) {
      return;
    }
    if (c.busy.value || c.deleting.value || !c.ready.value || !c.permission.value.hasAccess) return;
    setState(() => saving = true);
    try {
      final count = await c.updateManaged([item], state: state);
      if (mounted) Get.snackbar('appName'.tr, (count == 0 ? 'staleCandidates' : state == ReviewState.kept ? 'reviewKept' : state == ReviewState.pendingDeletion ? 'reviewCandidateAdded' : 'reviewUpdated').tr);
    } catch (_) {
      if (mounted) Get.snackbar('appName'.tr, 'reviewUpdateFailed'.tr);
    } finally {
      if (mounted) {
        setState(() {
          saving = false;
          record = _read();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('reviewPreview'.tr)),
    body: SafeArea(child: Obx(() {
      final allowed = c.ready.value && c.permission.value.hasAccess;
      final disabled = saving || loadingNext || c.busy.value || c.deleting.value;
      if (!allowed) {
        return CleanEmptyState(icon: Icons.lock_outline, title: 'permission'.tr);
      }
      return Column(children: [
        Expanded(child: FutureBuilder<MediaRecord?>(
          future: record,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final item = snapshot.data;
            if (item == null || snapshot.hasError) {
              return CleanEmptyState(
                icon: Icons.photo_library_outlined,
                title: 'staleCandidates'.tr,
                action: TextButton(
                  onPressed: () => setState(() => record = _read()),
                  child: Text('retry'.tr),
                ),
              );
            }
            final editable = _wasReviewed() &&
                (item.state == ReviewState.kept || item.state == ReviewState.pendingDeletion);
            final label = editable
                ? (item.state == ReviewState.kept ? 'keep' : 'pending').tr
                : 'reviewReadOnly'.tr;
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              child: Column(children: [
                Row(children: [
                  Expanded(child: Text(label, style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 2, overflow: TextOverflow.ellipsis)),
                  IconButton(
                    tooltip: 'preview'.tr,
                    onPressed: disabled ? null : () => Get.to(() => PreviewPage(item.id)),
                    icon: const Icon(Icons.open_in_full_rounded),
                  ),
                ]),
                Expanded(child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: ColoredBox(
                    color: const Color(0xff17211e),
                    child: Listener(
                      onPointerDown: (event) {
                        if (dragPointer != null) {
                          multiTouch = true;
                          return;
                        }
                        dragPointer = event.pointer;
                        dragStart = event.position;
                        multiTouch = false;
                      },
                      onPointerCancel: (_) {
                        dragPointer = null;
                        dragStart = null;
                      },
                      onPointerUp: (event) {
                        if (event.pointer != dragPointer) return;
                        final start = dragStart;
                        dragPointer = null;
                        dragStart = null;
                        if (disabled || multiTouch || start == null ||
                            transform.value.getMaxScaleOnAxis() > 1.01) {
                          return;
                        }
                        final delta = event.position - start;
                        if (delta.dx.abs() > 50 && delta.dx.abs() > delta.dy.abs()) {
                          _move(delta.dx < 0 ? 1 : -1);
                        }
                      },
                      child: InteractiveViewer(
                        key: ValueKey('review-${item.id}:${item.data['modified']}'),
                        transformationController: transform,
                        minScale: 1, maxScale: 4,
                        child: SizedBox.expand(
                          child: MediaThumbnail(item.id, size: 1080, fit: BoxFit.contain),
                        ),
                      ),
                    ),
                  ),
                )),
                const SizedBox(height: 8),
                Text(
                  '${MaterialLocalizations.of(context).formatCompactDate(item.created.toLocal())} · ${item.data['width']} × ${item.data['height']}',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                ),
                if (item.type == 2)
                  TextButton.icon(
                    onPressed: disabled ? null : () => Get.to(() => PreviewPage(item.id)),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text('preview'.tr),
                  ),
                if (editable) ...[
                  const SizedBox(height: 8),
                  Text('reviewChangeNotice'.tr, textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(child: CleanDecisionButton(
                      label: 'pending'.tr,
                      icon: Icons.delete_outline_rounded,
                      danger: true,
                      onPressed: disabled || item.state == ReviewState.pendingDeletion
                          ? null : () => _change(item, ReviewState.pendingDeletion),
                    )),
                    const SizedBox(width: 8),
                    Expanded(child: CleanDecisionButton(
                      label: 'keep'.tr,
                      icon: Icons.check_rounded,
                      onPressed: disabled || item.state == ReviewState.kept
                          ? null : () => _change(item, ReviewState.kept),
                    )),
                  ]),
                ],
              ]),
            );
          },
        )),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton.filledTonal(
                tooltip: 'reviewPrevious'.tr,
                onPressed: disabled || index <= 0 ? null : () => _move(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Text('${records.isEmpty ? 0 : index + 1} / ${records.length}${more ? '+' : ''}'),
              IconButton.filledTonal(
                tooltip: 'reviewNext'.tr,
                onPressed: disabled || (index + 1 >= records.length && !more) ? null : () => _move(1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        ),
        TextButton(onPressed: saving ? null : () => Get.back(),
          child: Text((widget.readOnly || widget.fromHistory ? 'reviewReturnList' : 'reviewReturn').tr)),
      ]);
    })),
  );
}
