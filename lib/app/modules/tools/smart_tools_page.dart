import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../data/models/media_record.dart';
import '../../data/repositories/smart_tools_repository.dart';
import '../../widgets/media_thumbnail.dart';
import '../../widgets/clean_ui.dart';
import '../home/controllers/library_controller.dart';
import '../swipe/views/preview_page.dart';
import 'capture_sessions_page.dart';
import 'special_media_page.dart';

enum SmartToolMode { search, storage, protection }

class SmartToolsPage extends StatelessWidget {
  const SmartToolsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('smartToolsTitle'.tr)),
    body: SafeArea(child: ListView(
      padding: UiSpace.page,
      children: [
        Text('smartToolsIntro'.tr),
        const SizedBox(height: UiSpace.lg),
        for (final tool in <(IconData, String, String, Widget Function())>[
          (Icons.manage_search, 'searchTitle', 'smartSearchDetail',
            () => const SmartToolDetailPage(mode: SmartToolMode.search)),
          (Icons.sd_storage_outlined, 'goalTitle', 'smartStorageDetail',
            () => const SmartToolDetailPage(mode: SmartToolMode.storage)),
          (Icons.collections_outlined, 'captureSessions', 'captureSessionsNotice',
            () => const CaptureSessionsPage()),
          (Icons.burst_mode_outlined, 'specialMedia', 'smartSpecialDetail',
            () => const SpecialMediaPage()),
          (Icons.shield_outlined, 'smartProtectionTitle', 'smartProtectionDetail',
            () => const SmartToolDetailPage(mode: SmartToolMode.protection)),
          (Icons.bookmarks_outlined, 'smartAlbumsTitle', 'smartAlbumsDetail',
            () => const SmartAlbumsPage()),
        ]) ...[
          CleanToolTile(icon: tool.$1, title: tool.$2.tr, subtitle: tool.$3.tr,
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => tool.$4()))),
          const SizedBox(height: UiSpace.md),
        ],
      ],
    )),
  );
}

class SmartAlbumsPage extends StatefulWidget {
  const SmartAlbumsPage({super.key});
  @override
  State<SmartAlbumsPage> createState() => _SmartAlbumsPageState();
}

class _SmartAlbumsPageState extends State<SmartAlbumsPage> {
  late final tools = SmartToolsRepository(Get.find<LibraryController>().repository);
  late Future<Map<String, Map<String, dynamic>>> filters;
  @override
  void initState() {
    super.initState();
    filters = tools.savedFilters();
  }
  void reload() {
    if (mounted) setState(() => filters = tools.savedFilters());
  }
  Future<void> open([Map<String, dynamic>? filter]) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => SmartToolDetailPage(mode: SmartToolMode.search, initialFilter: filter),
    ));
    reload();
  }
  Future<void> remove(String name) async {
    final yes = await showDialog<bool>(context: context, builder: (context) =>
      AlertDialog(title: Text('smartAlbumDelete'.tr), content: Text(name), actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text('cancel'.tr)),
        TextButton(onPressed: () => Navigator.pop(context, true), child: Text('confirm'.tr)),
      ]));
    if (!mounted || yes != true) return;
    try {
      final removed = await tools.saveFilter(name, null);
      if (mounted) Get.snackbar('appName'.tr, (removed ? 'smartAlbumDeleted' : 'smartAlbumSaveFailed').tr);
      reload();
    } catch (_) {
      if (mounted) Get.snackbar('appName'.tr, 'smartAlbumSaveFailed'.tr);
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('smartAlbumsTitle'.tr)),
    body: SafeArea(child: FutureBuilder<Map<String, Map<String, dynamic>>>(
      future: filters,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return CleanEmptyState(icon: Icons.error_outline,
            title: 'loadError'.tr, action: TextButton(onPressed: reload, child: Text('retry'.tr)));
        }
        final rows = snapshot.data ?? {};
        return ListView(padding: UiSpace.page, children: [
          Text('smartAlbumsDetail'.tr),
          const SizedBox(height: UiSpace.md),
          FilledButton.icon(onPressed: () => open(), icon: const Icon(Icons.add),
            label: Text('searchTitle'.tr)),
          const SizedBox(height: UiSpace.lg),
          if (rows.isEmpty) CleanEmptyState(icon: Icons.bookmark_border, title: 'empty'.tr),
          for (final entry in rows.entries) ...[
            CleanPanel(padding: EdgeInsets.zero, child: ListTile(
              leading: const CleanIcon(Icons.bookmark_outline),
              title: Text(entry.key), onTap: () => open(entry.value),
              trailing: IconButton(tooltip: 'smartAlbumDelete'.tr,
                icon: const Icon(Icons.delete_outline), onPressed: () => remove(entry.key)),
            )),
            const SizedBox(height: UiSpace.md),
          ],
        ]);
      },
    )),
  );
}

class SmartToolDetailPage extends StatefulWidget {
  const SmartToolDetailPage({super.key, required this.mode, this.initialFilter});
  final SmartToolMode mode;
  final Map<String, dynamic>? initialFilter;

  @override
  State<SmartToolDetailPage> createState() => _SmartToolDetailPageState();
}

class _SmartToolDetailPageState extends State<SmartToolDetailPage> {
  final c = Get.find<LibraryController>();
  late final tools = SmartToolsRepository(c.repository);
  late final Worker worker;
  late final Worker syncWorker;
  final items = <MediaRecord>[];
  final selected = <String, MediaRecord>{};
  int? type;
  String? state;
  DateTime? day, endDay;
  String? tag, aspect, category;
  List<String> tags = [];
  List<Map<String,Object?>> ranges = [], protectedAlbums = [];
  int minimumMb = 0;
  int targetMb = 1000;
  bool protectedOnly = false, loading = false, more = true, failed = false;
  bool get goal => widget.mode == SmartToolMode.storage;
  bool get protection => widget.mode == SmartToolMode.protection;
  int generation = 0;

  bool get allowed => c.ready.value && c.permission.value.hasAccess &&
      !c.busy.value && !c.deleting.value;

  @override
  void initState() {
    super.initState();
    protectedOnly = protection;
    if (widget.initialFilter != null) _applyFilter(widget.initialFilter!);
    worker = ever(c.revision, (_) {
      if (mounted) {
        _load(reset: true);
        if (protection) _loadFilters();
      }
    });
    syncWorker = ever(c.busy, (bool busy) {
      if (mounted && !busy && items.isEmpty) _load(reset: true);
    });
    _load(reset: true);
    _loadFilters();
  }

  @override
  void dispose() {
    worker.dispose();
    syncWorker.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (!mounted || (!reset && (loading || !more))) return;
    final token = ++generation;
    setState(() {
      loading = true;
      failed = false;
      if (reset) {
        items.clear();
        selected.clear();
        more = true;
      }
    });
    try {
      if (!allowed) return;
      final rows = await tools.search(type: type, state: goal ? null : state,
        day: day, endDay: endDay, tag: goal ? null : tag, aspect:aspect, category:goal?null:category, minimumBytes: minimumMb * 1000000,
        protectedOnly: !goal && protectedOnly, goalMode: goal, offset: items.length);
      if (!mounted || token != generation || !allowed) return;
      setState(() {
        items.addAll(rows);
        more = rows.length == 60;
      });
    } catch (_) {
      if (mounted && token == generation) setState(() => failed = true);
    } finally {
      if (mounted && token == generation) setState(() => loading = false);
    }
  }

  void _filter(VoidCallback change) {
    setState(change);
    _load(reset: true);
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final picked = await showDatePicker(context: context,
      initialDate: day ?? now, firstDate: DateTime(1900), lastDate: now);
    if (mounted && picked != null) _filter(() { day = picked; endDay = null; });
  }

  Future<void> _loadFilters() async {
    try {
      if (goal) return;
      final names = protection ? <String>[] : await tools.tags();
      final rules = protection ? await c.repository.protectionRanges() : <Map<String,Object?>>[];
      final albums = protection ? await c.repository.protectionAlbums() : <Map<String,Object?>>[];
      if (mounted) setState(() { tags = names; ranges=rules; protectedAlbums=albums; });
    } catch (_) { if (mounted) Get.snackbar('appName'.tr, 'loadError'.tr); }
  }

  Future<String?> _text(String title, {bool numeric = false}) async {
    var value = '';
    return showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(autofocus: true, maxLength: numeric ? 7 : 40,
        keyboardType: numeric ? TextInputType.number : TextInputType.text,
        onChanged: (v) => value = v.trim()),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text('cancel'.tr)),
        TextButton(onPressed: () => Navigator.pop(context,value), child: Text('confirm'.tr)),
      ],
    ));
  }

  Future<void> _customGoal() async {
    final value = int.tryParse(await _text('customGoal'.tr,numeric:true) ?? '');
    if (mounted && value != null && value >= 1 && value <= 1000000) {
      setState(() => targetMb = value);
    }
  }

  Future<void> _range() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(context: context,
      firstDate: DateTime(1900), lastDate: now);
    if (mounted && range != null) _filter(() { day = range.start; endDay = range.end; });
  }

  Future<void> _saveFilter() async {
    final name = await _text('saveSmartAlbum'.tr);
    if (!mounted || name == null || name.isEmpty) return;
    try {
      final saved = await tools.saveFilter(name, {'type':type,'state':state,'day':day?.millisecondsSinceEpoch,
        'endDay':endDay?.millisecondsSinceEpoch,'minimumMb':minimumMb,'protectedOnly':protectedOnly,'tag':tag,'aspect':aspect,'category':category});
      if (mounted) Get.snackbar('appName'.tr, (saved ? 'smartAlbumSaved' : 'smartAlbumSaveFailed').tr);
    } catch (_) {
      if (mounted) Get.snackbar('appName'.tr, 'smartAlbumSaveFailed'.tr);
    }
  }

  void _applyFilter(Map<String,dynamic> f) {
    type = [1, 2].contains(f['type']) ? f['type'] as int : null;
    state = ['unreviewed', 'kept', 'pendingDeletion'].contains(f['state']) ? f['state'] as String : null;
    DateTime? date(Object? value) {
      if (value is! int || value < -2208988800000 || value > DateTime.now().millisecondsSinceEpoch) return null;
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    day = date(f['day']);
    endDay = date(f['endDay']);
    final size = f['minimumMb'];
    minimumMb = [0, 1, 10, 100, 500].contains(size) ? size as int : 0;
    protectedOnly = f['protectedOnly'] == true;
    tag = f['tag'] is String ? f['tag'] as String : null;
    aspect = ['landscape', 'portrait', 'square'].contains(f['aspect']) ? f['aspect'] as String : null;
    category = SmartToolsRepository.categories.contains(f['category']) ? f['category'] as String : null;
  }

  Future<void> _editTags(MediaRecord item) async {
    final current = await tools.tags(assetId:item.id);
    if (!mounted || !allowed) return;
    final choice = await showDialog<String>(context: context,builder:(context)=>SimpleDialog(
      title:Text('tagsTitle'.tr),children:[
        SimpleDialogOption(onPressed:()=>Navigator.pop(context,''),child:Text('tagAdd'.tr)),
        for(final name in current) SimpleDialogOption(onPressed:()=>Navigator.pop(context,name),
          child:Text("${'tagRemove'.tr}: $name")),
      ]));
    if (!mounted || choice == null || !allowed) return;
    final name = choice.isEmpty ? await _text('tagAdd'.tr) : choice;
    if (!mounted || name == null || name.isEmpty || !allowed) return;
    await tools.setTag(item.id,name,choice.isEmpty);
    await _loadFilters();
    if (mounted) await _load(reset:true);
  }

  Future<void> _protectRange() async {
    final range = await showDateRangePicker(context:context,firstDate:DateTime(1900),lastDate:DateTime.now());
    if (!mounted || range == null || !allowed) return;
    final end = DateTime(range.end.year,range.end.month,range.end.day+1);
    await c.repository.setRangeProtection(range.start.millisecondsSinceEpoch,end.millisecondsSinceEpoch,true);
    c.revision.value++;
    await _loadFilters();
  }

  Future<void> _protectAlbum() async {
    final albums = c.albums.toList();
    final album = await showDialog<AssetPathEntity>(context:context,builder:(context)=>SimpleDialog(
      title:Text('protectAlbum'.tr),children:[
        for(final a in albums) SimpleDialogOption(onPressed:()=>Navigator.pop(context,a),child:Text(a.name)),
      ]));
    if (!mounted || album==null || !allowed) return;
    setState(()=>loading=true);
    try {
      if (!await c.protectAlbum(album) && mounted) Get.snackbar('appName'.tr,'protectedAlbumUnavailable'.tr);
      await _loadFilters();
    } catch (_) { if (mounted) Get.snackbar('appName'.tr,'protectedAlbumUnavailable'.tr); }
    finally { if (mounted) await _load(reset:true); }
  }

  Future<void> _removeRule(Map<String,Object?> rule,bool album) async {
    final yes = await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text('protectRemove'.tr),content:Text('ruleNotice'.tr),actions:[
        TextButton(onPressed:()=>Navigator.pop(context,false),child:Text('cancel'.tr)),
        TextButton(onPressed:()=>Navigator.pop(context,true),child:Text('confirm'.tr)),
      ]));
    if (!mounted || yes!=true || !allowed) return;
    if (album) {
      await c.repository.setAlbumProtection(rule['album_id'] as String,rule['label'] as String,false);
    } else {
      await c.repository.setRangeProtection(rule['start'] as int,rule['end'] as int,false);
    }
    c.revision.value++;
    await _loadFilters();
  }

  Future<void> _protect(MediaRecord item) async {
    if (!allowed || loading) return;
    final protect = item.data['protected'] != 1;
    if (!protect) {
      final approved = await showDialog<bool>(context: context, builder: (context) =>
        AlertDialog(title: Text('protectRemove'.tr), content: Text('protectNotice'.tr),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text('cancel'.tr)),
            TextButton(onPressed: () => Navigator.pop(context, true), child: Text('confirm'.tr)),
          ]));
      if (approved != true || !mounted || !allowed) return;
    }
    try {
      if (!await c.setProtected(item, protect) && mounted) {
        Get.snackbar('appName'.tr, 'staleCandidates'.tr);
      }
    } catch (_) {
      if (mounted) Get.snackbar('appName'.tr, 'protectionUpdateFailed'.tr);
    }
  }

  Future<void> _add() async {
    if (!allowed || loading || selected.isEmpty) return;
    final snapshot = selected.values.toList();
    setState(() => loading = true);
    var count = 0;
    try {
      count = await c.updateManaged(snapshot, state: ReviewState.pendingDeletion);
      if (mounted) Get.snackbar('appName'.tr, "${'goalAdded'.tr}: $count / ${snapshot.length}");
    } catch (_) {
      if (mounted) Get.snackbar('appName'.tr, 'candidateAddFailed'.tr);
    } finally {
      if (mounted) await _load(reset: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text((goal ? 'goalTitle' : protection ? 'smartProtectionTitle' : 'searchTitle').tr), actions: [
      IconButton(onPressed: () => _load(reset: true), icon: const Icon(Icons.refresh),
        tooltip: 'retry'.tr),
    ]),
    body: Obx(() {
      if (!c.permission.value.hasAccess) return Center(child: Text('permission'.tr));
      final enabled = allowed && !loading;
      final bytes = SmartToolsRepository.selectedBytes(selected.values);
      return SafeArea(child: CustomScrollView(slivers: [
        SliverToBoxAdapter(child: Padding(padding: UiSpace.sectionHeader, child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, spacing: UiSpace.sm, children: [
            if (protection) Text('protectNotice'.tr),
            if (!protection && !goal) ...[
              Text('smartSearchDetail'.tr),
              Text('smartTagHint'.tr, style: Theme.of(context).textTheme.bodySmall),
            ],
            Wrap(spacing: UiSpace.sm, runSpacing: UiSpace.xs, children: [
              for (final entry in <int?, String>{null:'all',1:'photos',2:'videos'}.entries)
                ChoiceChip(label: Text(entry.value.tr), selected: type == entry.key,
                  onSelected: enabled ? (_) => _filter(() => type = entry.key) : null),
              if (!goal)
                FilterChip(label: Text('protectOnly'.tr), selected: protectedOnly,
                  onSelected: enabled ? (v) => _filter(() => protectedOnly = v) : null),
            ]),
            Row(children: [
              if (!goal && !protection) Expanded(child: CleanDropdown<String>(
                label: 'smartReviewFilter'.tr,
                value: state ?? 'all',
                items: ['all','unreviewed','kept','pendingDeletion'].map((v) =>
                  DropdownMenuItem(value:v, child: Text(v.tr, overflow: TextOverflow.ellipsis))).toList(),
                onChanged: enabled ? (v) => _filter(() => state = v == 'all' ? null : v) : null,
              )),
              if (!goal && !protection) const SizedBox(width: UiSpace.sm),
              Expanded(child: CleanDropdown<int>(
                value: minimumMb,
                items: [0, 1, 10, 100, 500].map((v) =>
                  DropdownMenuItem(value:v, child: Text("${'minSize'.tr}: $v MB", overflow: TextOverflow.ellipsis))).toList(),
                onChanged: enabled ? (v) { if (v != null) _filter(() => minimumMb = v); } : null,
              )),
            ]),
            Row(children: [
              Expanded(child: TextButton.icon(onPressed: enabled ? _pickDay : null,
                icon: const Icon(Icons.calendar_today),
                label: Text(day == null ? 'eventDay'.tr : MaterialLocalizations.of(context).formatCompactDate(day!)))),
              if (day != null) IconButton(onPressed: enabled ? () => _filter(() { day = null; endDay = null; }) : null,
                icon: const Icon(Icons.close), tooltip: 'clearDateFilter'.tr),
            ]),
            TextButton.icon(onPressed:enabled ? _range : null,icon:const Icon(Icons.date_range),
              label:Text(endDay == null || day == null ? 'eventRange'.tr : '${MaterialLocalizations.of(context).formatCompactDate(day!)} – ${MaterialLocalizations.of(context).formatCompactDate(endDay!)}')),
            if (!goal && !protection) ...[
              Wrap(spacing: UiSpace.sm, runSpacing: UiSpace.sm, children:[
                for(final value in [null,'landscape','portrait','square']) ChoiceChip(label:Text(value==null?'smartAllRatios'.tr:('aspect_$value').tr),selected:aspect==value,onSelected:enabled?(_)=>_filter(()=>aspect=value):null),
              ]),
              CleanDropdown<String>(label: 'smartCategoryFilter'.tr, value:category??'all',items:['all',...SmartToolsRepository.categories].map((v)=>DropdownMenuItem(value:v,child:Text(v=='all'?'smartAllCategories'.tr:('ocr_$v').tr))).toList(),onChanged:enabled?(v)=>_filter(()=>category=v=='all'?null:v):null),
              Wrap(spacing: UiSpace.sm, runSpacing: UiSpace.sm, children:[
                ChoiceChip(label:Text('smartAllTags'.tr),selected:tag==null,onSelected:enabled?(_)=>_filter(()=>tag=null):null),
                for(final name in tags) ChoiceChip(label:Text(name),selected:tag==name,
                  onSelected:enabled?(_)=>_filter(()=>tag=name):null),
              ]),
              TextButton.icon(onPressed:enabled?_saveFilter:null,icon:const Icon(Icons.bookmark_add_outlined),
                label:Text('saveSmartAlbum'.tr)),
            ],
            if (protection) ...[
              CleanPanel(padding: EdgeInsets.zero, child: ExpansionTile(initiallyExpanded: true,
                title:Text('protectionRules'.tr), childrenPadding: UiSpace.panel, children:[
                Text('ruleNotice'.tr),
                Wrap(spacing: UiSpace.sm, runSpacing: UiSpace.sm, children:[
                  TextButton(onPressed:enabled?_protectRange:null,child:Text('protectRange'.tr)),
                  TextButton(onPressed:enabled?_protectAlbum:null,child:Text('protectAlbum'.tr)),
                ]),
                for(final rule in ranges) ListTile(
                  title:Text("${MaterialLocalizations.of(context).formatCompactDate(DateTime.fromMillisecondsSinceEpoch(rule['start'] as int))} - ${MaterialLocalizations.of(context).formatCompactDate(DateTime.fromMillisecondsSinceEpoch((rule['end'] as int)-1))}"),
                  trailing:IconButton(icon:const Icon(Icons.remove_circle_outline),onPressed:enabled?()=>_removeRule(rule,false):null)),
                for(final rule in protectedAlbums) ListTile(title:Text(rule['label'] as String),
                  trailing:IconButton(icon:const Icon(Icons.remove_circle_outline),onPressed:enabled?()=>_removeRule(rule,true):null)),
              ])),
            ],
            if (goal) ...[
              Text('goalNotice'.tr, style: Theme.of(context).textTheme.bodySmall),
              Wrap(spacing: UiSpace.sm, runSpacing: UiSpace.sm, children: [
                for (final mb in [500,1000,5000]) ChoiceChip(label: Text('$mb MB'),
                  selected: targetMb == mb, onSelected: enabled ? (_) => setState(() => targetMb = mb) : null),
                ActionChip(label:Text('customGoal'.tr),onPressed:enabled?_customGoal:null),
              ]),
              CleanProgressLabel(label: "${'goalSelected'.tr}: ${(bytes / 1000000).toStringAsFixed(1)} / $targetMb MB", value: (bytes / (targetMb * 1000000)).clamp(0,1).toDouble()),
              FilledButton(onPressed: enabled && selected.isNotEmpty ? _add : null,
                child: Text("${'goalAdd'.tr} (${selected.length})")),
            ],
          ],
        ))),
        if (loading) const SliverToBoxAdapter(child: LinearProgressIndicator()),
        if (failed) SliverToBoxAdapter(child: TextButton(onPressed: () => _load(reset: true), child: Text('retry'.tr))),
        if (!allowed) SliverToBoxAdapter(child: Center(child: Text('loading'.tr)))
        else if (!loading && !more && items.isEmpty)
          SliverToBoxAdapter(child: Center(child: Text('empty'.tr)))
        else SliverPadding(padding: UiSpace.sectionBody, sliver: SliverList(delegate: SliverChildBuilderDelegate(
            (context, i) {
              if (i == items.length) {
                return TextButton(
                  onPressed: enabled ? () => _load() : null, child: Text('more'.tr));
              }
              final item = items[i];
              final protected = item.data['protected'] == 1;
              return Padding(padding: const EdgeInsets.only(bottom: UiSpace.sm),
                child: CleanPanel(padding: EdgeInsets.zero, child: ListTile(
                leading: SizedBox(width: 56, height: 56, child: MediaThumbnail(item.id)),
                title: Text(MaterialLocalizations.of(context).formatCompactDate(item.created)),
                subtitle: Text(item.bytes == null ? 'unknown'.tr : formatBytes(item.bytes)),
                onTap: enabled ? () => Get.to(() => PreviewPage(item.id)) : null,
                onLongPress: enabled && !goal && !protection ? () => _editTags(item) : null,
                trailing: goal ? Checkbox(value: selected.containsKey(item.id),
                  onChanged: enabled ? (v) => setState(() {
                    if (v == true && selected.length >= 500) {
                      Get.snackbar('appName'.tr, 'batchLimit'.tr);
                      return;
                    }
                    if (v == true) selected[item.id] = item;
                    if (v != true) selected.remove(item.id);
                  }) : null) : protection ? IconButton(
                  tooltip: (protected ? 'protectRemove' : 'protectAdd').tr,
                  icon: Icon(protected ? Icons.shield : Icons.shield_outlined),
                  onPressed: enabled ? () => _protect(item) : null,
                ) : Icon(protected ? Icons.shield : Icons.chevron_right),
              )));
            },
            childCount: items.length + (more ? 1 : 0),
          ))),
      ]));
    }),
  );
}
