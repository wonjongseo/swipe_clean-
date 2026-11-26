import 'package:flutter/material.dart';
import 'package:get/get.dart';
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
    final rows = await c.records(
      state: 'pendingDeletion',
      offset: append ? items.length : 0,
    );
    if (mounted) {
      setState(() {
        items = append ? [...items, ...rows] : rows;
        more = rows.length == 60;
        loading = false;
        selected.removeWhere((id) => !items.any((a) => a.id == id));
      });
    }
  }

  Future<void> remove() async {
    final ids = selected.toList();
    for (final id in ids) {
      await c.repository.decide(id, ReviewState.unreviewed);
    }
    c.revision.value++;
  }

  Future<void> delete() async {
    final ids = selected.toList();
    final approved = await Get.dialog<bool>(
      AlertDialog(
        title: Text('${'delete'.tr} (${ids.length})'),
        content: Text('warning'.tr),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Get.back(result: true),
            child: Text('confirm'.tr),
          ),
        ],
      ),
    );
    if (approved != true) return;
    try {
      final count = await c.deleteSelected(ids);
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
                  Text('${'failed'.tr}: ${ids.length - count}'),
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
  Widget build(BuildContext context) => Obx(
    () => Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text(
                '${'selected'.tr}: ${selected.length} · ${formatBytes(items.where((a) => selected.contains(a.id)).fold<int>(0, (v, a) => v + (a.bytes ?? 0)))}',
              ),
              Text(
                'bytesNotice'.tr,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: c.deleting.value
                        ? null
                        : () => setState(
                            () => selected.addAll(items.map((a) => a.id)),
                          ),
                    child: Text('selectAll'.tr),
                  ),
                  TextButton(
                    onPressed: c.deleting.value
                        ? null
                        : () => setState(selected.clear),
                    child: Text('clear'.tr),
                  ),
                  TextButton(
                    onPressed: selected.isEmpty || c.deleting.value
                        ? null
                        : remove,
                    child: Text('remove'.tr),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
              ? Center(child: Text('empty'.tr))
              : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 160,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final a = items[index];
                    return GestureDetector(
                      onTap: c.deleting.value
                          ? null
                          : () => setState(
                              () => selected.contains(a.id)
                                  ? selected.remove(a.id)
                                  : selected.add(a.id),
                            ),
                      onLongPress: () => Get.to(() => PreviewPage(a.id)),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: MediaThumbnail(a.id),
                          ),
                          Positioned(
                            top: 4,
                            right: 4,
                            child: Icon(
                              selected.contains(a.id)
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                              color: selected.contains(a.id)
                                  ? Colors.lightGreenAccent
                                  : Colors.white,
                            ),
                          ),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: IconButton(
                              tooltip: 'preview'.tr,
                              onPressed: () => Get.to(() => PreviewPage(a.id)),
                              icon: const Icon(
                                Icons.zoom_in,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        if (more)
          TextButton(
            onPressed: () => load(append: true),
            child: Text('more'.tr),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            onPressed: selected.isEmpty || c.deleting.value || c.busy.value
                ? null
                : delete,
            icon: c.deleting.value
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(),
                  )
                : const Icon(Icons.delete_outline),
            label: Text('delete'.tr),
          ),
        ),
      ],
    ),
  );
}
