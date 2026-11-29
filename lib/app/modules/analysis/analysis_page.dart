import 'package:flutter/material.dart';
import '../../widgets/clean_ui.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../core/services/analysis/local_analysis_service.dart';
import '../../core/services/analysis/analysis_queries.dart';
import '../trash/views/trash_page.dart';
import '../../data/models/media_record.dart';
import '../../widgets/media_thumbnail.dart';
import '../home/controllers/library_controller.dart';
import '../swipe/views/preview_page.dart';
import 'compare_page.dart';

class AnalysisPage extends StatefulWidget {
  const AnalysisPage({super.key});
  @override
  State<AnalysisPage> createState() => _AnalysisPageState();
}

class _AnalysisPageState extends State<AnalysisPage> {
  final a = Get.find<LocalAnalysisService>();
  final c = Get.find<LibraryController>();
  bool exact = false;
  late final queries = AnalysisQueries(a.repository.db);
  Future<Map<String, Object?>>? _summary;
  int _summaryRevision = -1;

  Future<Map<String, Object?>> _summaryForRevision(int revision) {
    if (_summary == null || _summaryRevision != revision) {
      _summaryRevision = revision;
      _summary = queries.summary(blurThreshold: a.blurThreshold.value);
    }
    return _summary!;
  }

  Widget _resultList(Map<String, Object?> summary) {
    int count(String key) => (summary[key] as num? ?? 0).toInt();
    final analyzed = count('analyzed');
    final total = count('total');
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CleanSectionTitle('analysisResults'.tr),
        CleanPanel(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${'analyzedItems'.tr} $analyzed / $total',
              style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            CleanProgress(value: total == 0 ? 0.0 : analyzed / total),
            if (analyzed < total) ...[
              const SizedBox(height: 8),
              Text('analysisPartialNotice'.tr, style: theme.textTheme.bodySmall),
            ],
          ],
        )),
        const SizedBox(height: 8),
        for (final kind in [
          'duplicate', 'similar', 'blurry', 'screenshots',
          'largeVideos', 'videos', 'unreviewed',
        ])
          Card(
            child: ListTile(
              leading: CleanIcon(switch (kind) {
                'duplicate' => Icons.copy_outlined,
                'similar' => Icons.collections_outlined,
                'blurry' => Icons.blur_on,
                'screenshots' => Icons.screenshot_monitor,
                'largeVideos' || 'videos' => Icons.videocam_outlined,
                _ => Icons.photo_library_outlined,
              }),
              title: Text(kind.tr),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('${count(kind)} ${(['duplicate', 'similar'].contains(kind) ? 'analysisGroups' : 'analysisItems').tr}',
                  style: theme.textTheme.bodyMedium),
                const Icon(Icons.chevron_right),
              ]),
              onTap: () => Get.to(() => AnalysisResultsPage(kind: kind)),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('analysis'.tr)),
    body: Obx(() {
      if (!c.ready.value || !c.permission.value.hasAccess) {
        return Center(child: Text('permission'.tr));
      }
      final revision = c.revision.value;
      final analyzing = a.running.value;
      return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          CleanPanel(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const CleanIcon(Icons.auto_awesome_outlined, size: 48),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('analysis'.tr, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text('analysisNotice'.tr, style: Theme.of(context).textTheme.bodySmall),
            ])),
          ])),
          const SizedBox(height: 12),
          Obx(
            () => Column(
              children: [
                if (a.running.value) ...[
                  Text(a.phase.value.tr),
                  LinearProgressIndicator(
                    value: a.publishingPartial.value ? null : a.progress.value,
                  ),
                  if (a.stopping.value && !a.publishingPartial.value)
                    Text('analysisStopping'.tr),
                  if (!a.publishingPartial.value && a.phase.value != 'analysisGroup')
                    Text(
                      '${a.processed.value}/${a.total.value} · ${'skipped'.tr}: ${a.skipped.value}',
                    ),
                ],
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
                  onPressed: a.stopping.value ||
                          (a.running.value && a.phase.value == 'analysisGroup')
                      ? null
                      : a.running.value
                      ? a.stopAndPublish
                      : () async {
                          await a.run(exact: exact);
                          Get.find<LibraryController>().revision.value++;
                          if (mounted) setState(() {});
                        },
                  icon: Icon(
                    a.running.value ? Icons.pause : Icons.auto_awesome,
                  ),
                  label: Text(
                    (a.publishingPartial.value
                        ? 'analysisPartialGrouping'
                        : a.running.value && a.phase.value == 'analysisGroup'
                        ? 'analysisGroup'
                        : a.running.value
                        ? 'pauseAnalysis'
                        : (a.message.value == 'analysisPartialDone' ||
                           a.message.value == 'analysisPaused')
                        ? 'resumeAnalysis'
                        : 'startAnalysis').tr,
                  ),
                ),
                ExpansionTile(
                  title: Text('settings'.tr),
                  children: [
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
                        c.revision.value++;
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
                      onChangeEnd: (v) async {
                        await a.repository.setSetting('blurThreshold', v.toString());
                        c.revision.value++;
                      },
                    ),
                    TextButton(
                      onPressed: a.running.value
                          ? null
                          : () async {
                              await a.clearCache();
                              c.revision.value++;
                              if (mounted) setState(() {});
                            },
                      child: Text('cache'.tr),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (!analyzing)
            FutureBuilder<Map<String, Object?>>(
              future: _summaryForRevision(revision),
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError || !snapshot.hasData) {
                  return CleanEmptyState(
                    icon: Icons.error_outline, title: 'loadError'.tr,
                    action: TextButton(
                      onPressed: () => setState(() => _summary = null),
                      child: Text('retry'.tr),
                    ),
                  );
                }
                return _resultList(snapshot.data!);
              },
            ),
        ],
      ),
    );
    }),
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
  bool loading = true, more = true, saving = false, fetching = false;
  int _loadGeneration = 0;
  late final queries = AnalysisQueries(a.repository.db);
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
    if (append && (fetching || saving)) return;
    final generation = ++_loadGeneration;
    if (mounted) setState(() => fetching = true);
    try {
      final offset = append ? rows.length : 0;
      final result = grouped
          ? await queries.groups(widget.kind, offset: offset)
          : await queries.items(
              widget.kind, group: widget.group, offset: offset,
              blurThreshold: a.blurThreshold.value,
            );
      if (mounted && generation == _loadGeneration) {
        setState(() {
          rows = append ? [...rows, ...result] : result;
          more = result.length == 60;
          loading = false;
          selected.removeWhere((id) => !rows.any((r) => r['id'] == id));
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

  Future<void> compare() async {
    if (saving || fetching || rows.length < 2 || widget.group == null) return;
    final revision = c.revision.value;
    final chosen = await Get.to<String>(() => ComparePage(
      items: rows.map(MediaRecord.new).toList(),
      recommended: rows.first['recommended'] as String?,
      revision: revision,
    ));
    if (!mounted || chosen == null || revision != c.revision.value) return;
    if (rows.any((row) => row['id'] == chosen)) {
      setState(() => selected.add(chosen));
    }
  }

  Future<void> addCandidates() async {
    if (saving || !c.ready.value || !c.permission.value.hasAccess || a.running.value) return;
    setState(() => saving = true);
    var count = 0;
    try {
      // 그룹이 재생성되거나 사진이 수정되었으면 이전 선택을 사용하지 않는다.
      final current = await queries.items(
        widget.kind, group: widget.group, all: true,
        blurThreshold: a.blurThreshold.value,
      );
      final byId = {for (final row in current) row['id']: row};
      for (final row in rows.where((r) => selected.contains(r['id']))) {
        final fresh = byId[row['id']];
        if (fresh == null || fresh['modified'] != row['modified']) continue;
        try {
          await c.decide(MediaRecord(fresh), ReviewState.pendingDeletion);
          count++;
        } catch (_) {
          // 중간에 접근 권한이 변경된 항목은 후보로 추가하지 않는다.
        }
      }
      selected.clear();
      if (count == 0) Get.snackbar('SwipeClean', 'staleCandidates'.tr);
    } catch (_) {
      Get.snackbar('SwipeClean', 'error'.tr);
    } finally {
      if (mounted) {
        setState(() => saving = false);
        await load();
      }
    }
    if (mounted && count > 0) {
      await Get.to(() => Scaffold(
        appBar: AppBar(title: Text('trash'.tr)),
        body: const SafeArea(child: TrashPage()),
      ));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.kind.tr)),
    body: Obx(() {
      if (!c.ready.value || !c.permission.value.hasAccess) {
        return Center(child: Text('permission'.tr));
      }
      return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('analysisNotice'.tr),
          ),
          if (!grouped)
            Wrap(
              children: [
                if (widget.group != null)
                  OutlinedButton.icon(
                    onPressed: saving || fetching || rows.length < 2 ? null : compare,
                    icon: const Icon(Icons.compare_outlined),
                    label: Text('comparePhotos'.tr),
                  ),
                TextButton(
                  onPressed: saving
                      ? null
                      : () => setState(
                          () => selected.addAll(
                            rows
                                .where(
                                  (r) =>
                                      r['id'] != r['recommended'] &&
                                      r['state'] == 'unreviewed' && r['favorite'] != 1,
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
              onPressed: fetching || saving ? null : () => load(append: true),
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
    );
    }),
  );
}
