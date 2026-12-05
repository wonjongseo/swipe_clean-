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
import '../swipe/views/review_preview_page.dart';
import '../../data/models/media_scope.dart';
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

  Future<void> _openResults(String kind) async {
    // 종류/그룹별 화면이 같은 위젯 타입이더라도 각각 Navigator 스택에 추가한다.
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => AnalysisResultsPage(kind: kind)),
    );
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
        CleanPanel(
          onTap: () => _openResults('analyzedItems'),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text('${'analyzedItems'.tr} $analyzed / $total',
                style: theme.textTheme.titleMedium)),
              const Icon(Icons.chevron_right),
            ]),
            const SizedBox(height: UiSpace.sm),
            CleanProgress(value: total == 0 ? 0.0 : analyzed / total),
            if (analyzed < total) ...[
              const SizedBox(height: UiSpace.sm),
              Text('analysisPartialNotice'.tr, style: theme.textTheme.bodySmall),
            ],
          ],
        )),
        const SizedBox(height: UiSpace.md),
        Text('analysisOpenResults'.tr, style: theme.textTheme.bodySmall),
        const SizedBox(height: UiSpace.sm),
        for (final kind in [
          'duplicate', 'similar', 'blurry', 'screenshots',
          'largeVideos', 'videos', 'unreviewed',
        ])
          Card(
            child: ListTile(
              key: ValueKey('analysis-result-$kind'),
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
              onTap: () => _openResults(kind),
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
        padding: UiSpace.page,
        children: [
          CleanPanel(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const CleanIcon(Icons.auto_awesome_outlined, size: 48),
            const SizedBox(width: UiSpace.md),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('analysis'.tr, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: UiSpace.sm),
              Text('analysisNotice'.tr, style: Theme.of(context).textTheme.bodySmall),
            ])),
          ])),
          const SizedBox(height: UiSpace.md),
          Obx(
            () => Column(
              children: [
                if (a.running.value) ...[
                  Text(a.phase.value.tr),
                  if (a.keepingScreenOn.value)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('analysisScreenOn'.tr,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall),
                    ),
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
  String? widePreviewId;
  bool loading = true, more = true, saving = false, fetching = false;
  bool loadFailed = false;
  final scroll = ScrollController();
  int _loadGeneration = 0;
  late final queries = AnalysisQueries(a.repository.db);
  bool get grouped =>
      widget.group == null && ['duplicate', 'similar'].contains(widget.kind);
  late Worker worker;
  @override
  void initState() {
    super.initState();
    scroll.addListener(_loadNearEnd);
    worker = ever(c.revision, (_) {
      if (!saving) load();
    });
    load();
  }

  @override
  void dispose() {
    worker.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _loadNearEnd() {
    if (scroll.hasClients && scroll.position.extentAfter < 400 &&
        more && !loading && !fetching && !saving && !loadFailed) {
      load(append: true);
    }
  }

  Future<void> load({bool append = false}) async {
    if (append && (fetching || saving || !more)) return;
    final generation = ++_loadGeneration;
    if (mounted) {
      setState(() {
        fetching = true;
        loadFailed = false;
        if (!append && rows.isEmpty) loading = true;
      });
    }
    try {
      final previous = {for (final row in rows) row['id']:row['modified']};
      final wanted = append ? 60 : (rows.length < 60 ? 60 : rows.length);
      final result = <Map<String,Object?>>[];
      var hasMore = true;
      for (var offset = append ? rows.length : 0; result.length < wanted; offset += 60) {
        final batch = grouped ? await queries.groups(widget.kind, offset: offset) :
          await queries.items(widget.kind, group:widget.group, offset:offset,
            blurThreshold:a.blurThreshold.value);
        if (!mounted || generation != _loadGeneration) return;
        result.addAll(batch);
        hasMore = batch.length == 60;
        if (!hasMore) break;
      }
      if (mounted && generation == _loadGeneration) {
        setState(() {
          rows = append ? [...rows, ...result] : result;
          more = hasMore;
          loading = false;
          final current = {for (final row in rows) row['id']:row};
          selected.removeWhere((id) {
            final row = current[id];
            return row == null || row['modified'] != previous[id] || row['protected'] == 1 ||
                row['id'] == row['recommended'];
          });
        });
      }
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          loadFailed = true;
          if (!append) {
            rows = [];
            selected.clear();
            more = false;
          }
        });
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
    final chosen = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => ComparePage(
        items: rows.map(MediaRecord.new).toList(),
        recommended: rows.first['recommended'] as String?,
        revision: revision,
      )),
    );
    if (!mounted || chosen == null || revision != c.revision.value) return;
    if (rows.any((row) => row['id'] == chosen && row['protected'] != 1 && row['id'] != row['recommended'])) {
      setState(() => selected.add(chosen));
    }
  }

  Future<void> addCandidates() async {
    if (saving || fetching || loadFailed || !c.ready.value || !c.permission.value.hasAccess || a.running.value) return;
    setState(() => saving = true);
    var count = 0;
    try {
      // 그룹이 재생성되거나 사진이 수정되었으면 이전 선택을 사용하지 않는다.
      final current = await queries.items(
        widget.kind, group: widget.group, all: true,
        blurThreshold: a.blurThreshold.value,
      );
      final byId = {for (final row in current) row['id']: row};
      final eligible = widget.group == null ? selected : AnalysisQueries.safeGroupSelection(current,selected);
      for (final row in rows.where((r) => eligible.contains(r['id']))) {
        final fresh = byId[row['id']];
        if (fresh == null || fresh['modified'] != row['modified'] || fresh['protected'] == 1) continue;
        try {
          await c.decide(MediaRecord(fresh), ReviewState.pendingDeletion);
          count++;
        } catch (_) {
          // 중간에 접근 권한이 변경된 항목은 후보로 추가하지 않는다.
        }
      }
      selected.clear();
      if (count == 0) Get.snackbar('appName'.tr, 'staleCandidates'.tr);
    } catch (_) {
      Get.snackbar('appName'.tr, 'candidateAddFailed'.tr);
    } finally {
      if (mounted) {
        setState(() => saving = false);
        await load();
      }
    }
    if (mounted && count > 0) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => Scaffold(
          appBar: AppBar(title: Text('trash'.tr)),
          body: const SafeArea(child: TrashPage()),
        )),
      );
    }
  }

  Future<void> _openGroup(int group) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AnalysisResultsPage(kind: widget.kind, group: group),
      ),
    );
  }

  Future<void> _openPreview(String id) async {
    final revision = c.revision.value;
    final threshold = a.blurThreshold.value;
    final records = rows.map(MediaRecord.new).toList(growable: false);
    final index = records.indexWhere((item) => item.id == id);
    if (index < 0) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ReviewPreviewPage(
        records: records,
        initialIndex: index,
        scope: const MediaScope(),
        readOnly: true,
        hasMore: more,
        loadNext: (offset) async {
          if (!mounted || revision != c.revision.value || a.running.value || !c.permission.value.hasAccess) return [];
          final batch = await queries.items(widget.kind, group:widget.group, offset:offset, blurThreshold:threshold);
          if (!mounted || revision != c.revision.value || a.running.value || !c.permission.value.hasAccess) return [];
          return batch.map(MediaRecord.new).toList();
        },
      )),
    );
  }

  Widget _groupTile(Map<String, Object?> row) {
    final group = row['id'] as int;
    return Card(
      child: ListTile(
        key: ValueKey('analysis-group-$group'),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 64,
            height: 64,
            child: MediaThumbnail(row['recommended'] as String),
          ),
        ),
        title: Text('${widget.kind.tr} · ${row['total']} ${'analysisItems'.tr}'),
        subtitle: Text('analysisOpenGroup'.tr),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _openGroup(group),
      ),
    );
  }

  Future<void> _chooseRepresentative(Map<String,Object?> row) async {
    final group = widget.group;
    if (group==null || saving || fetching || a.running.value || !c.permission.value.hasAccess) return;
    final accepted = await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text('chooseRepresentative'.tr),
      content:Text('representativeNotice'.tr),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context,false),child:Text('cancel'.tr)),
        TextButton(onPressed:()=>Navigator.pop(context,true),child:Text('confirm'.tr)),
      ],
    ));
    if (!mounted || accepted!=true || saving || fetching || a.running.value || !c.permission.value.hasAccess) return;
    setState(()=>saving=true);
    try {
      if (await queries.chooseRepresentative(widget.kind,group,row['id'] as String,row['modified'] as int)) {
        selected.remove(row['id']);
        c.revision.value++;
      } else if (mounted) { Get.snackbar('appName'.tr,'staleCandidates'.tr); }
    } catch (_) {
      if (mounted) Get.snackbar('appName'.tr, 'representativeUpdateFailed'.tr);
    } finally {
      if (mounted) { setState(()=>saving=false); await load(); }
    }
  }

  Widget _photoTile(Map<String, Object?> row, bool canSelect, bool wide) {
    final id = row['id'] as String;
    final checked = selected.contains(id);
    final colors = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: checked ? colors.primary : colors.outlineVariant,
          width: checked ? 2 : 1,
        ),
      ),
      child: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                InkWell(
                  key: ValueKey('analysis-preview-$id'),
                  onTap: saving ? null : () {
                    if (wide) {
                      setState(() => widePreviewId = id);
                    } else {
                      _openPreview(id);
                    }
                  },
                  onLongPress: canSelect && widget.group != null && row['state']!='pendingDeletion' ? ()=>_chooseRepresentative(row) : null,
                  child: MediaThumbnail(id),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: Material(
                    color: colors.surface,
                    shape: const CircleBorder(),
                    child: Checkbox(
                      key: ValueKey('analysis-select-$id'),
                      value: checked,
                      onChanged: canSelect && row['protected'] != 1 && row['id'] != row['recommended']
                          ? (value) => setState(() {
                              if (value == true) {
                                selected.add(id);
                              } else {
                                selected.remove(id);
                              }
                            })
                          : null,
                    ),
                  ),
                ),
                if (id == row['recommended'])
                  Positioned(
                    top: 8, left: 8,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text('recommended'.tr,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(child: Text((row['state'] as String).tr,
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
                IconButton(
                  tooltip: 'preview'.tr,
                  onPressed: saving ? null : () => _openPreview(id),
                  icon: const Icon(Icons.open_in_full, size: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mediaGrid(bool canSelect) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 760;
      final grid = GridView.builder(
        controller: scroll,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 180,
          childAspectRatio: .8,
        ),
        itemCount: rows.length,
        itemBuilder: (_, i) => _photoTile(rows[i], canSelect, wide),
      );
      if (!wide || rows.isEmpty) return grid;
      final found = rows.indexWhere((row) => row['id'] == widePreviewId);
      final index = found < 0 ? 0 : found;
      final id = rows[index]['id'] as String;
      return Row(children: [
        Expanded(flex: 3, child: grid),
        const VerticalDivider(width: 1),
        Expanded(flex: 4, child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Expanded(child: InkWell(
              onTap: () => _openPreview(id),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(
                  color: const Color(0xff17211e),
                  child: MediaThumbnail(id, size: 1080, fit: BoxFit.contain),
                ),
              ),
            )),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                tooltip: 'reviewPrevious'.tr,
                onPressed: index == 0 ? null : () => setState(() => widePreviewId = rows[index - 1]['id'] as String),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('${index + 1} / ${rows.length}'),
              IconButton(
                tooltip: 'reviewNext'.tr,
                onPressed: index == rows.length - 1 && !more ? null : () async {
                  if (index == rows.length - 1) await load(append:true);
                  if (mounted && index+1 < rows.length) setState(() => widePreviewId = rows[index+1]['id'] as String);
                },
                icon: const Icon(Icons.chevron_right),
              ),
            ]),
            FilledButton.tonalIcon(onPressed: saving ? null : () => _openPreview(id),
              icon: const Icon(Icons.open_in_full), label: Text('preview'.tr)),
          ]),
        )),
      ]);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.kind.tr)),
    body: Obx(() {
      if (!c.ready.value || !c.permission.value.hasAccess) {
        return Center(child: Text('permission'.tr));
      }
      final analyzing = a.running.value;
      final canSelect = !saving && !fetching && !loadFailed && !analyzing;
      return SafeArea(
        child: Column(
          children: [
            Padding(
              padding: UiSpace.sectionHeader,
              child: Text(
                (grouped ? 'analysisOpenGroup' : 'analysisPreviewHint').tr,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            if (widget.group != null && rows.isNotEmpty)
              Text('representativeHint'.tr,textAlign:TextAlign.center),
            if (!grouped && rows.isNotEmpty)
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  if (widget.group != null)
                    OutlinedButton.icon(
                      onPressed: canSelect && rows.length >= 2 ? compare : null,
                      icon: const Icon(Icons.compare_outlined),
                      label: Text('comparePhotos'.tr),
                    ),
                  TextButton(
                    onPressed: canSelect
                        ? () => setState(() => selected.addAll(
                            rows.where((r) =>
                              r['id'] != r['recommended'] &&
                              r['state'] == 'unreviewed' && r['favorite'] != 1 && r['protected'] != 1,
                            ).map((r) => r['id'] as String),
                          ))
                        : null,
                    child: Text((widget.group == null
                        ? 'analysisSelectLoaded' : 'selectExtras').tr),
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
                  ? CleanEmptyState(
                      icon: loadFailed ? Icons.error_outline : Icons.photo_library_outlined,
                      title: (loadFailed ? 'loadError' : 'empty').tr,
                      action: loadFailed ? TextButton(
                        onPressed: () => load(),
                        child: Text('retry'.tr),
                      ) : null,
                    )
                  : grouped
                  ? ListView.builder(
                      controller: scroll,
                      padding: const EdgeInsets.symmetric(horizontal: UiSpace.lg),
                      itemCount: rows.length,
                      itemBuilder: (_, i) => _groupTile(rows[i]),
                    )
                  : _mediaGrid(canSelect),
            ),
            if (fetching && !loading)
              const LinearProgressIndicator(),
            if (rows.isNotEmpty && more)
              TextButton(
                onPressed: fetching || saving ? null : () => load(append: true),
                child: Text((loadFailed ? 'retry' : 'more').tr),
              ),
            if (!grouped && rows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: canSelect && selected.isNotEmpty ? addCandidates : null,
                    child: Text('${'addCandidates'.tr} (${selected.length})'),
                  ),
                ),
              ),
          ],
        ),
      );
    }),
  );
}
