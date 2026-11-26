import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../core/services/analysis/local_analysis_service.dart';
import '../../data/models/media_record.dart';
import '../../widgets/media_thumbnail.dart';
import '../home/controllers/library_controller.dart';
import '../swipe/views/preview_page.dart';

class AnalysisPage extends StatefulWidget {
  const AnalysisPage({super.key});
  @override
  State<AnalysisPage> createState() => _AnalysisPageState();
}

class _AnalysisPageState extends State<AnalysisPage> {
  final a = Get.find<LocalAnalysisService>();
  bool exact = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('analysis'.tr)),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('analysisNotice'.tr),
          const SizedBox(height: 12),
          Obx(
            () => Column(
              children: [
                LinearProgressIndicator(value: a.progress.value),
                Text(
                  '${a.processed.value} · ${'skipped'.tr}: ${a.skipped.value}',
                ),
                if (a.message.value.isNotEmpty) Text(a.message.value.tr),
                SwitchListTile(
                  title: Text('exactScan'.tr),
                  subtitle: Text('exactNotice'.tr),
                  value: exact,
                  onChanged: a.running.value
                      ? null
                      : (v) => setState(() => exact = v),
                ),
                FilledButton.icon(
                  onPressed: a.running.value
                      ? a.cancel
                      : () async {
                          await a.run(exact: exact);
                          Get.find<LibraryController>().revision.value++;
                          if (mounted) setState(() {});
                        },
                  icon: Icon(
                    a.running.value ? Icons.pause : Icons.auto_awesome,
                  ),
                  label: Text(
                    (a.running.value ? 'pauseAnalysis' : 'startAnalysis').tr,
                  ),
                ),
                Text('${'similarDistance'.tr}: ${a.distance.value}'),
                Slider(
                  value: a.distance.value.toDouble(),
                  min: 0,
                  max: 7,
                  divisions: 7,
                  onChanged: a.running.value
                      ? null
                      : (v) => a.distance.value = v.round(),
                  onChangeEnd: (v) async {
                    await a.repository.setSetting(
                      'similarDistance',
                      v.round().toString(),
                    );
                    await a.regroup();
                    if (mounted) setState(() {});
                  },
                ),
                Text('${'blurThreshold'.tr}: ${a.blurThreshold.value.round()}'),
                Slider(
                  value: a.blurThreshold.value,
                  min: 10,
                  max: 250,
                  divisions: 24,
                  onChanged: a.running.value
                      ? null
                      : (v) => a.blurThreshold.value = v,
                  onChangeEnd: (v) =>
                      a.repository.setSetting('blurThreshold', v.toString()),
                ),
                TextButton(
                  onPressed: a.running.value
                      ? null
                      : () async {
                          await a.clearCache();
                          if (mounted) setState(() {});
                        },
                  child: Text('cache'.tr),
                ),
              ],
            ),
          ),
          for (final kind in [
            'duplicate',
            'similar',
            'blurry',
            'screenshots',
            'largeVideos',
            'videos',
            'unreviewed',
          ])
            Card(
              child: ListTile(
                leading: Icon(
                  kind == 'videos' || kind == 'largeVideos'
                      ? Icons.videocam_outlined
                      : Icons.photo_library_outlined,
                ),
                title: Text(kind.tr),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Get.to(() => AnalysisResultsPage(kind: kind));
                },
              ),
            ),
        ],
      ),
    ),
  );
}

class AnalysisResultsPage extends StatefulWidget {
  const AnalysisResultsPage({super.key, required this.kind, this.group});
  final String kind;
  final int? group;
  @override
  State<AnalysisResultsPage> createState() => _AnalysisResultsPageState();
}

class _AnalysisResultsPageState extends State<AnalysisResultsPage> {
  final a = Get.find<LocalAnalysisService>();
  final c = Get.find<LibraryController>();
  List<Map<String, Object?>> rows = [];
  final selected = <String>{};
  bool loading = true, more = true, saving = false;
  bool get grouped =>
      widget.group == null && ['duplicate', 'similar'].contains(widget.kind);
  late Worker worker;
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
    final offset = append ? rows.length : 0;
    List<Map<String, Object?>> result;
    if (grouped) {
      result = await a.repository.db.rawQuery(
        'SELECT g.*,COUNT(*) total FROM analysis_groups g JOIN analysis_members gm ON gm.group_id=g.id JOIN media_assets m ON m.id=gm.asset_id JOIN analysis_features f ON f.id=m.id AND f.modified=m.modified WHERE g.kind=? AND m.visible=1 AND m.state!=? GROUP BY g.id HAVING COUNT(*)>1 ORDER BY g.id LIMIT 60 OFFSET ?',
        [widget.kind, 'deleted', offset],
      );
    } else {
      String condition = '1';
      final args = <Object?>[];
      if (widget.group != null) {
        condition =
            'm.id IN (SELECT asset_id FROM analysis_members WHERE group_id=?)';
        args.add(widget.group);
      } else {
        switch (widget.kind) {
          case 'blurry':
            condition = 'a.sharpness<?';
            args.add(a.blurThreshold.value);
          case 'screenshots':
            condition = 'a.screenshot=1';
          case 'largeVideos':
            condition = 'm.type=2 AND COALESCE(m.bytes,a.bytes,0)>=100000000';
          case 'videos':
            condition = 'm.type=2';
          case 'unreviewed':
            condition = "m.state='unreviewed'";
        }
      }
      result = await a.repository.db.rawQuery(
        'SELECT m.*,g.recommended FROM media_assets m LEFT JOIN analysis_features a ON a.id=m.id AND a.modified=m.modified LEFT JOIN analysis_groups g ON g.id=? WHERE m.visible=1 AND $condition ORDER BY m.created DESC,m.id LIMIT 60 OFFSET ?',
        [widget.group, ...args, offset],
      );
    }
    if (mounted) {
      setState(() {
        rows = append ? [...rows, ...result] : result;
        more = result.length == 60;
        loading = false;
        selected.removeWhere((id) => !rows.any((r) => r['id'] == id));
      });
    }
  }

  Future<void> addCandidates() async {
    setState(() => saving = true);
    try {
      for (final row in rows.where((r) => selected.contains(r['id']))) {
        await c.decide(MediaRecord(row), ReviewState.pendingDeletion);
      }
      selected.clear();
    } catch (_) {
      Get.snackbar('SwipeClean', 'error'.tr);
    } finally {
      if (mounted) {
        setState(() => saving = false);
        await load();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.kind.tr)),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('analysisNotice'.tr),
          ),
          if (!grouped)
            Wrap(
              children: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => setState(
                          () => selected.addAll(
                            rows
                                .where(
                                  (r) =>
                                      r['id'] != r['recommended'] &&
                                      r['state'] == 'unreviewed',
                                )
                                .map((r) => r['id'] as String),
                          ),
                        ),
                  child: Text('selectExtras'.tr),
                ),
                TextButton(
                  onPressed: saving ? null : () => setState(selected.clear),
                  child: Text('clear'.tr),
                ),
              ],
            ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : rows.isEmpty
                ? Center(child: Text('empty'.tr))
                : grouped
                ? ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final row = rows[i];
                      return ListTile(
                        leading: SizedBox(
                          width: 56,
                          height: 56,
                          child: MediaThumbnail(row['recommended'] as String),
                        ),
                        title: Text('${widget.kind.tr} · ${row['total']}'),
                        subtitle: Text('recommended'.tr),
                        onTap: () => Get.to(
                          () => AnalysisResultsPage(
                            kind: widget.kind,
                            group: row['id'] as int,
                          ),
                        ),
                      );
                    },
                  )
                : GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 180,
                          childAspectRatio: .8,
                        ),
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final row = rows[i];
                      final id = row['id'] as String;
                      return Card(
                        child: InkWell(
                          onTap: saving
                              ? null
                              : () => setState(
                                  () => selected.contains(id)
                                      ? selected.remove(id)
                                      : selected.add(id),
                                ),
                          child: Column(
                            children: [
                              Expanded(
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    MediaThumbnail(id),
                                    Align(
                                      alignment: Alignment.topRight,
                                      child: Icon(
                                        selected.contains(id)
                                            ? Icons.check_circle
                                            : Icons.radio_button_unchecked,
                                        color: Colors.white,
                                      ),
                                    ),
                                    if (id == row['recommended'])
                                      Align(
                                        alignment: Alignment.topLeft,
                                        child: Chip(
                                          label: Text('recommended'.tr),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Text((row['state'] as String).tr),
                              IconButton(
                                tooltip: 'preview'.tr,
                                onPressed: () => Get.to(() => PreviewPage(id)),
                                icon: const Icon(Icons.zoom_in),
                              ),
                            ],
                          ),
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
          if (!grouped)
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                onPressed: saving || selected.isEmpty ? null : addCandidates,
                child: Text('${'addCandidates'.tr} (${selected.length})'),
              ),
            ),
        ],
      ),
    ),
  );
}
