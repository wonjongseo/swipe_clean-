import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../../data/models/media_record.dart';
import '../../../data/models/media_scope.dart';
import '../../../widgets/clean_ui.dart';
import '../../home/controllers/library_controller.dart';
import '../widgets/review_filmstrip.dart';
import 'review_preview_page.dart';

/// 이전에 분류한 항목만 현재 월·앨범·미디어 범위에서 페이지별 조회한다.
class ReviewHistoryPage extends StatefulWidget {
  const ReviewHistoryPage({super.key, required this.scope});
  final MediaScope scope;

  @override
  State<ReviewHistoryPage> createState() => _ReviewHistoryPageState();
}

class _ReviewHistoryPageState extends State<ReviewHistoryPage> {
  final c = Get.find<LibraryController>();
  List<MediaRecord> items = [];
  bool loading = true, fetching = false, failed = false, more = false;
  int generation = 0;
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
    if (!mounted || (append && fetching)) return;
    final token = ++generation;
    setState(() {
      fetching = true;
      failed = false;
      if (!append) {
        loading = true;
        items = [];
        more = false;
      }
    });
    try {
      final rows = await c.repository.reviewedRecords(
        scope: widget.scope, offset: append ? items.length : 0,
      );
      if (!mounted || token != generation) return;
      setState(() {
        items = append ? [...items, ...rows] : rows;
        more = rows.length == 60;
      });
    } catch (_) {
      if (mounted && token == generation) setState(() => failed = true);
    } finally {
      if (mounted && token == generation) {
        setState(() {
          loading = false;
          fetching = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('reviewHistoryTitle'.tr)),
    body: SafeArea(child: Obx(() {
      final allowed = c.ready.value && c.permission.value.hasAccess;
      final disabled = c.busy.value || c.deleting.value || fetching;
      if (!allowed) {
        return CleanEmptyState(icon: Icons.lock_outline, title: 'permission'.tr);
      }
      return Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Text('reviewHistoryNotice'.tr, style: Theme.of(context).textTheme.bodySmall),
        ),
        if (fetching) const LinearProgressIndicator(),
        Expanded(child: loading
            ? const Center(child: CircularProgressIndicator())
            : failed
            ? CleanEmptyState(
                icon: Icons.error_outline, title: 'loadError'.tr,
                action: TextButton(onPressed: () => load(), child: Text('retry'.tr)),
              )
            : items.isEmpty
            ? CleanEmptyState(icon: Icons.history, title: 'reviewHistoryEmpty'.tr)
            : GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 160, mainAxisSpacing: 10,
                  crossAxisSpacing: 10, childAspectRatio: .88,
                ),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  return ReviewThumbnailTile(
                    key: ValueKey(item.id),
                    item: item,
                    onTap: disabled ? null : () {
                      final snapshot = List<MediaRecord>.of(items);
                      final selected = snapshot.indexWhere((entry) => entry.id == item.id);
                      if (selected < 0) return;
                      Get.to(() => ReviewPreviewPage(
                        records: snapshot, initialIndex: selected,
                        scope: widget.scope, fromHistory: true,
                      ));
                    },
                  );
                },
              ),
        ),
        if (more && !failed)
          TextButton(onPressed: disabled ? null : () => load(append: true), child: Text('more'.tr)),
      ]);
    })),
  );
}
