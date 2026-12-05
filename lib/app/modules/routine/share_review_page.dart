import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/services/platform/system_bridge.dart';
import '../../data/models/media_record.dart';
import '../../widgets/clean_ui.dart';
import '../../widgets/media_thumbnail.dart';
import '../home/controllers/library_controller.dart';
import '../swipe/views/swipe_page.dart';

/// 외부에서 받은 ID를 신뢰하지 않고 현재 접근 가능한 DB 범위에서 재검증한다.
class SharedReviewPage extends StatefulWidget {
  const SharedReviewPage({super.key});
  @override
  State<SharedReviewPage> createState() => _SharedReviewPageState();
}

class _SharedReviewPageState extends State<SharedReviewPage> {
  final c = Get.find<LibraryController>();
  final selected = <String>{};
  List<MediaRecord> items = [];
  List<String> verified = [];
  int type = 1;
  bool loading = true, more = false, onlyShared = false;
  int generation = 0;
  late Worker worker;

  @override
  void initState() {
    super.initState();
    worker = ever(c.revision, (_) {
      selected.clear();
      load();
    });
    init();
  }

  Future<void> init() async {
    try {
      final raw = await SystemBridge.channel.invokeListMethod<String>('takeSharedIds') ?? [];
      if (!mounted) return;
      verified = raw.where((id) => id.isNotEmpty && id.length < 64).toSet().take(50).toList();
      if (verified.isNotEmpty) {
        final args = List.filled(verified.length, '?').join(',');
        final rows = await c.repository.db.rawQuery(
          "SELECT id,type FROM media_assets WHERE visible=1 AND state='unreviewed' AND id IN ($args)",
          verified,
        );
        if (!mounted) return;
        // 현재 앱 권한으로 직접 확인 가능한 모든 ID만 후보 목록에 표시한다.
        if (rows.length == verified.length && rows.isNotEmpty) {
          type = rows.first['type'] as int;
          onlyShared = true;
        }
      }
    } catch (_) {}
    if (mounted) await load();
  }

  Future<void> load({bool append = false}) async {
    final token = ++generation;
    if (!mounted) return;
    setState(() => loading = true);
    try {
      final result = await c.records(
        type: type, state: 'unreviewed', offset: append ? items.length : 0,
        ids: onlyShared ? verified : null,
      );
      if (mounted && token == generation) {
        setState(() {
          items = append ? [...items, ...result] : result;
          more = result.length == 60;
        });
      }
    } catch (_) {
      if (mounted && token == generation) Get.snackbar('appName'.tr, 'loadError'.tr);
    } finally {
      if (mounted && token == generation) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    generation++;
    worker.dispose();
    super.dispose();
  }

  Future<void> start() async {
    if (loading || selected.isEmpty || !c.ready.value || c.busy.value ||
        !c.permission.value.hasAccess) {
      return;
    }
    final ids = selected.toList(growable: false);
    await Get.to(() => SwipePage(ids: ids, type: type, title: 'routine_share'.tr));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('routine_share'.tr)),
    body: Obx(() {
      if (!c.ready.value || !c.permission.value.hasAccess) {
        return CleanEmptyState(icon: Icons.lock_outline, title: 'permission'.tr);
      }
      return Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text((onlyShared ? 'routineShareVerify' : 'routineShareNotice').tr),
        ),
        SegmentedButton<int>(
          segments: [
            ButtonSegment(value: 1, label: Text('photos'.tr)),
            ButtonSegment(value: 2, label: Text('videos'.tr)),
          ],
          selected: {type},
          onSelectionChanged: loading ? null : (value) {
            setState(() { type = value.first; selected.clear(); items = []; });
            load();
          },
        ),
        if (onlyShared)
          TextButton(onPressed: loading ? null : () {
            setState(() { onlyShared = false; selected.clear(); items = []; });
            load();
          }, child: Text('all'.tr)),
        Expanded(
          child: loading && items.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
              ? CleanEmptyState(icon: Icons.photo_library_outlined, title: 'empty'.tr)
              : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 128, crossAxisSpacing: 8, mainAxisSpacing: 8),
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final item = items[i];
                    return InkWell(
                      onTap: loading ? null : () => setState(() {
                        if (!selected.remove(item.id) && selected.length < 50) selected.add(item.id);
                      }),
                      child: Stack(fit: StackFit.expand, children: [
                        MediaThumbnail(item.id),
                        Align(alignment: Alignment.topRight, child: Icon(
                          selected.contains(item.id) ? Icons.check_circle : Icons.radio_button_unchecked,
                          color: selected.contains(item.id) ? Colors.greenAccent : Colors.white,
                        )),
                      ]),
                    );
                  },
                ),
        ),
        if (more) TextButton(onPressed: loading ? null : () => load(append: true), child: Text('more'.tr)),
        Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: loading || selected.isEmpty || c.busy.value ? null : start,
            icon: const Icon(Icons.swipe_rounded),
            label: Text('${'start'.tr} (${selected.length})'),
          ),
        ),
      ]);
    }),
  );
}
