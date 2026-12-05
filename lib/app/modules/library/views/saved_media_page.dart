import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../../data/models/media_order.dart';
import '../../../data/models/media_record.dart';
import '../../../widgets/clean_ui.dart';
import '../../../widgets/media_thumbnail.dart';
import '../../home/controllers/library_controller.dart';
import '../../swipe/views/preview_page.dart';

/// 앱 내부 분류만 변경하며 실제 사진 또는 OS 즐겨찾기는 변경하지 않는다.
class SavedMediaPage extends StatefulWidget {
  const SavedMediaPage({super.key, this.favoritesOnly = false});
  final bool favoritesOnly;

  @override
  State<SavedMediaPage> createState() => _SavedMediaPageState();
}

class _SavedMediaPageState extends State<SavedMediaPage> {
  final c = Get.find<LibraryController>();
  List<MediaRecord> items = [];
  int total = 0, generation = 0;
  int? type;
  MediaOrder order = MediaOrder.newest;
  bool loading = true, saving = false, failed = false;
  late Worker worker;

  String? get state => widget.favoritesOnly ? null : 'kept';

  @override
  void initState() {
    super.initState();
    worker = ever(c.revision, (_) {
      if (!saving) load();
    });
    load();
  }

  @override
  void dispose() {
    worker.dispose();
    super.dispose();
  }

  Future<void> load({bool append = false}) async {
    if (append && loading) return;
    final token = ++generation;
    setState(() {
      loading = true;
      failed = false;
      if (!append) items = [];
    });
    try {
      final rows = await c.records(
        state: state, favoritesOnly: widget.favoritesOnly,
        type: type, order: order, offset: append ? items.length : 0,
      );
      final count = await c.recordCount(
        state: state, favoritesOnly: widget.favoritesOnly, type: type,
      );
      if (!mounted || token != generation) return;
      setState(() {
        items = append ? [...items, ...rows] : rows;
        total = count;
      });
    } catch (_) {
      if (mounted && token == generation) setState(() => failed = true);
    } finally {
      if (mounted && token == generation) setState(() => loading = false);
    }
  }

  Future<void> change(MediaRecord item, {bool reReview = false}) async {
    if (saving || loading || c.busy.value || c.deleting.value) return;
    setState(() => saving = true);
    try {
      final count = await c.updateManaged(
        [item],
        state: reReview ? ReviewState.unreviewed : null,
        favorite: reReview ? false : !item.favorite,
      );
      if (count == 0) Get.snackbar('appName'.tr, 'staleCandidates'.tr);
    } catch (_) {
      Get.snackbar('appName'.tr, (reReview ? 'reviewUpdateFailed' : 'favoriteUpdateFailed').tr);
    } finally {
      if (mounted) {
        setState(() => saving = false);
        await load();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text((widget.favoritesOnly ? 'favorite' : 'kept').tr)),
    body: SafeArea(child: Obx(() {
      if (!c.ready.value || !c.permission.value.hasAccess) {
        return CleanEmptyState(icon: Icons.lock_outline, title: 'permission'.tr);
      }
      final disabled = saving || loading || c.busy.value || c.deleting.value;
      return Column(children: [
        Padding(
          padding: UiSpace.sectionHeader,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('savedMediaNotice'.tr, style: Theme.of(context).textTheme.bodySmall),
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
              const SizedBox(width: UiSpace.md),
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
            Text('${'loaded'.tr} ${items.length} / $total'),
          ]),
        ),
        if (loading || saving) const LinearProgressIndicator(),
        Expanded(child: failed
          ? CleanEmptyState(icon: Icons.error_outline, title: 'loadError'.tr,
              action: FilledButton(onPressed: () => load(), child: Text('retry'.tr)))
          : items.isEmpty && !loading
          ? CleanEmptyState(icon: Icons.photo_library_outlined, title: 'empty'.tr)
          : GridView.builder(
            padding: UiSpace.sectionBody,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 180, childAspectRatio: .83,
              mainAxisSpacing: 8, crossAxisSpacing: 8,
            ),
            itemCount: items.length,
            itemBuilder: (context, i) {
              final item = items[i];
              return Card(
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  Expanded(child: InkWell(
                    onTap: disabled ? null : () => Get.to(() => PreviewPage(item.id)),
                    child: Stack(fit: StackFit.expand, children: [
                      MediaThumbnail(item.id),
                      if (item.type == 2) const Align(alignment: Alignment.bottomLeft,
                        child: Icon(Icons.videocam, color: Colors.white)),
                    ]),
                  )),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    IconButton(
                      tooltip: (item.favorite ? 'unfavorite' : 'favorite').tr,
                      icon: Icon(item.favorite ? Icons.star_rounded : Icons.star_outline_rounded),
                      onPressed: disabled ? null : () => change(item),
                    ),
                    IconButton(
                      tooltip: 'reviewAgain'.tr,
                      icon: const Icon(Icons.replay_rounded),
                      onPressed: disabled ? null : () => change(item, reReview: true),
                    ),
                  ]),
                ]),
              );
            },
          )),
        if (items.length < total && !failed)
          TextButton(onPressed: disabled ? null : () => load(append: true), child: Text('more'.tr)),
      ]);
    })),
  );
}
