import 'dart:async';
import '../../../core/services/platform/system_bridge.dart';
import '../../../data/repositories/routine_repository.dart';
import '../../routine/routine_page.dart';
import '../../routine/share_review_page.dart';
import 'package:flutter/material.dart';
import '../../../widgets/clean_ui.dart';
import '../../../core/theme/swipe_theme.dart';
import '../../../core/translations/app_languages.dart';
import '../../analysis/analysis_page.dart';
import '../../statistics/statistics_page.dart';
import '../../donation/donation_page.dart';
import '../../../core/services/analysis/local_analysis_service.dart';
import '../../../core/services/ads/reward_service.dart';
import '../../../core/services/ads/ad_test_mode.dart';
import '../../../core/services/ads/deletion_interstitial_service.dart';
import 'ad_test_page.dart';
import 'support_page.dart';
import '../../tools/smart_tools_page.dart';
import '../../tools/practice_page.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../controllers/library_controller.dart';
import '../../swipe/views/swipe_page.dart';
import '../../trash/views/trash_page.dart';
import '../../library/views/saved_media_page.dart';
import '../../../widgets/media_thumbnail.dart';

class ShellPage extends StatefulWidget {
  const ShellPage({super.key});
  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> with WidgetsBindingObserver {
  int index = 0;
  final c = Get.find<LibraryController>();
  late final routine = RoutineRepository(c.repository);
  final _workers = <Worker>[];
  Timer? _snapshotTimer;
  Timer? _dayTimer;
  String? _pending;
  bool _routing = false;
  bool _readingRoute = false;
  int _snapshotGeneration = 0;
  bool _foreground = true;
  String? _snapshotSignature;
  DateTime? _lastSnapshot;
  Timer? _progressTimer;
  bool _progressEnabled = false;
  bool _systemProgressActive = false;

  Future<void> _loadProgressSetting() async {
    final value = await c.repository.setting('routineProgress');
    if (!mounted) return;
    _progressEnabled = value == 'true';
    _publishProgress(immediate: true);
  }

  void _publishProgress({bool immediate = false}) {
    if (!Get.isRegistered<LocalAnalysisService>()) return;
    final analysis = Get.find<LocalAnalysisService>();
    final active = _foreground && _progressEnabled && analysis.running.value &&
        !analysis.stopping.value && c.ready.value && c.permission.value.hasAccess;
    if (!active) {
      _progressTimer?.cancel();
      if (_systemProgressActive) {
        _systemProgressActive = false;
        unawaited(SystemBridge.analysisStatus(running: false));
      }
      return;
    }
    if (immediate) {
      _progressTimer?.cancel();
      _systemProgressActive = true;
      unawaited(SystemBridge.analysisStatus(running: true, processed: analysis.processed.value, total: analysis.total.value));
      return;
    }
    if (_progressTimer?.isActive == true) return;
    _progressTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted || !_foreground || !_progressEnabled || !analysis.running.value ||
          analysis.stopping.value || !c.ready.value || !c.permission.value.hasAccess) {
        return;
      }
      _systemProgressActive = true;
      unawaited(SystemBridge.analysisStatus(
        running: true, processed: analysis.processed.value, total: analysis.total.value));
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemBridge.channel.setMethodCallHandler((call) async {
      if (call.method == 'routeAvailable') await _receive();
    });
    _workers.add(everAll([c.ready, c.permission, c.busy, c.revision, c.deleting], (_) {
      _scheduleSnapshot();
      _dispatch();
      _publishProgress();
    }));
    _workers.add(ever(c.revision, (_) => _loadProgressSetting()));
    if (Get.isRegistered<LocalAnalysisService>()) {
      final analysis = Get.find<LocalAnalysisService>();
      _workers.add(everAll([analysis.running, analysis.stopping, analysis.processed, analysis.total], (_) => _publishProgress()));
    }
    _loadProgressSetting();
    _dayTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_foreground) _scheduleSnapshot();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _receive();
      _scheduleSnapshot();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _publishProgress(immediate: true);
    if (_foreground) {
      _receive();
      _scheduleSnapshot();
    }
  }

  Future<void> _receive() async {
    if (_readingRoute) return;
    _readingRoute = true;
    try {
      final route = await SystemBridge.takeRoute();
      if (!mounted) return;
      if (route != null) setState(() => _pending = route);
      _dispatch();
    } finally {
      _readingRoute = false;
    }
  }

  void _dispatch() {
    if (!mounted || !_foreground || _routing || _pending == null ||
        !c.ready.value || !c.permission.value.hasAccess ||
        c.busy.value || c.deleting.value) {
      return;
    }
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !_foreground || _routing || _pending == null ||
          !c.ready.value || !c.permission.value.hasAccess || c.busy.value || c.deleting.value ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final route = _pending;
      setState(() { _pending = null; _routing = true; });
      try {
        switch (route) {
          case 'today_review':
            await Get.to(() => const RoutinePage());
          case 'memory_today':
            await Get.to(() => const RoutinePage(mode: 'memory'));
          case 'quick_cleanup':
            await Get.to(() => const RoutinePage(mode: 'quick'));
          case 'share_review':
            await Get.to(() => const SharedReviewPage());
          case 'analyze':
            await Get.to(() => const AnalysisPage());
          case 'candidate_review':
            await Get.to(() => Scaffold(appBar: AppBar(title: Text('trash'.tr)), body: const SafeArea(child: TrashPage())));
        }
      } finally {
        if (mounted) setState(() => _routing = false);
      }
    });
  }

  void _scheduleSnapshot() {
    final generation = ++_snapshotGeneration;
    _snapshotTimer?.cancel();
    if (!c.ready.value || !c.permission.value.hasAccess) {
      if (_snapshotSignature != 'unavailable') {
        _snapshotSignature = 'unavailable';
        unawaited(SystemBridge.snapshot({'available': false}));
      }
      return;
    }
    _snapshotTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final now = DateTime.now();
        final data = await routine.progress(now);
        if (!mounted || generation != _snapshotGeneration ||
            !c.ready.value || !c.permission.value.hasAccess) {
          return;
        }
        final signature = '${RoutineRepository.dayKey(now)}:${data['today']}:${data['goal']}';
        if (_snapshotSignature == signature && _lastSnapshot != null &&
            now.difference(_lastSnapshot!) < const Duration(minutes: 30)) {
          return;
        }
        _snapshotSignature = signature;
        _lastSnapshot = now;
        await SystemBridge.snapshot({
          'available': true,
          'today': data['today'], 'goal': data['goal'],
          'day': RoutineRepository.dayKey(now),
          'updatedAt': now.millisecondsSinceEpoch,
        });
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _snapshotTimer?.cancel();
    _dayTimer?.cancel();
    _progressTimer?.cancel();
    unawaited(SystemBridge.analysisStatus(running: false));
    for (final worker in _workers) { worker.dispose(); }
    WidgetsBinding.instance.removeObserver(this);
    SystemBridge.channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Get.find<LibraryController>();
    final labels = ['home', 'clean', 'trash', 'settings'];
    final wide = MediaQuery.sizeOf(context).width >= 840;
    return Scaffold(
      appBar: AppBar(
        title: index == 0
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 34, height: 34,
                  decoration: BoxDecoration(color: SwipeTheme.forest, borderRadius: BorderRadius.circular(11)),
                  child: const Icon(Icons.swipe_rounded, color: SwipeTheme.mint, size: 20),
                ),
                const SizedBox(width: UiSpace.sm),
                Flexible(child: Text('appName'.tr, overflow: TextOverflow.ellipsis)),
              ])
            : Text(labels[index].tr),
        actions: [
          IconButton(
            onPressed: () => c.sync(),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'retry'.tr,
          ),
        ],
      ),
      body: SafeArea(
        child: Row(children:[
          if (wide) NavigationRail(selectedIndex:index,onDestinationSelected:(v)=>setState(()=>index=v),labelType:NavigationRailLabelType.all,destinations:[
            for(var i=0;i<4;i++) NavigationRailDestination(icon:Icon([Icons.home_outlined,Icons.layers_outlined,Icons.delete_outline,Icons.settings_outlined][i]),label:Text(labels[i].tr)),
          ]),
          if (wide) const VerticalDivider(width:1),
          Expanded(child: Column(
          children: [
            if (_pending != null)
              TextButton.icon(
                onPressed: _dispatch,
                icon: const Icon(Icons.open_in_new),
                label: Text('routinePendingRoute'.tr),
              ),
            Obx(
              () => c.busy.value
                  ? Column(
                      children: [
                        const LinearProgressIndicator(),
                        Text('${'loading'.tr} · ${c.indexed.value}'),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
            Obx(
              () => c.error.value.isEmpty
                  ? const SizedBox.shrink()
                  : ListTile(
                      title: Text(c.error.value.tr),
                      trailing: TextButton(
                        onPressed: () => c.sync(),
                        child: Text('retry'.tr),
                      ),
                    ),
            ),
            Expanded(
              child: Obx(() {
                final access = c.permission.value.hasAccess;
                if (index != 3 && !access) {
                  return CleanEmptyState(
                    icon: Icons.photo_library_outlined,
                    title: 'access'.tr,
                    subtitle: 'permission'.tr,
                    action: Column(mainAxisSize: MainAxisSize.min, children: [
                      FilledButton.icon(
                        key: const ValueKey('request-photo-access'),
                        onPressed: () => c.sync(request: true),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: Text('access'.tr),
                      ),
                      TextButton(onPressed: () => PhotoManager.openSetting(), child: Text('manage'.tr)),
                      TextButton(onPressed: () => Get.to(() => const PracticePage()), child: Text('practiceTitle'.tr)),
                    ]),
                  );
                }
                if (index != 3 && !c.ready.value) {
                  return Center(child: c.busy.value
                      ? const CircularProgressIndicator()
                      : FilledButton(onPressed: () => c.sync(), child: Text('retry'.tr)));
                }
                return [
                  const HomePage(),
                  const CleanPage(),
                  const TrashPage(),
                  const SettingsPage(),
                ][index];
              }),
            ),
          ],
        )),
        ]),
      ),
      bottomNavigationBar: wide ? null : Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          NavigationBar(
            selectedIndex: index,
            onDestinationSelected: (v) => setState(() => index = v),
            destinations: [
              for (var i = 0; i < 4; i++)
                NavigationDestination(
                  icon: Icon(
                    [
                      Icons.home_outlined,
                      Icons.layers_outlined,
                      Icons.delete_outline,
                      Icons.settings_outlined,
                    ][i],
                  ),
                  selectedIcon: Icon([
                    Icons.home_rounded,
                    Icons.layers_rounded,
                    Icons.delete_rounded,
                    Icons.settings_rounded,
                  ][i]),
                  label: labels[i].tr,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  Future<void> _resume(LibraryController c) async {
    final month = await c.repository.setting('lastMonth');
    final type = int.tryParse(await c.repository.setting('lastType') ?? '') ?? 1;
    Get.to(() => SwipePage(month: month == null || month.isEmpty ? null : month, type: type));
  }

  @override
  Widget build(BuildContext context) {
    final c = Get.find<LibraryController>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Obx(() {
      c.revision.value;
      final limited = c.permission.value == PermissionState.limited;
      final free = c.storage['free'] as num?;
      final capacity = c.storage['total'] as num?;
      return FutureBuilder<Map<String, Object?>>(
        future: c.stats(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return CleanEmptyState(icon: Icons.error_outline, title: 'loadError'.tr,
              action: FilledButton(onPressed: () => c.sync(), child: Text('retry'.tr)));
          }
          final data = snapshot.data;
          if (data == null) return const Center(child: CircularProgressIndicator());
          int count(String key) => (data[key] as num? ?? 0).toInt();
          final total = (data['reviewTotal'] as num?)?.toInt() ?? count('total');
          final remaining = count('remaining');
          final reviewed = (total - remaining).clamp(0, total).toInt();
          final progress = total == 0 ? 0.0 : reviewed / total;
          return ListView(
            padding: UiSpace.page,
            children: [
              Text('homeHeading'.tr, style: theme.textTheme.headlineMedium),
              const SizedBox(height: UiSpace.xs),
              Text('homeSubheading'.tr, style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
              const SizedBox(height: UiSpace.lg),
              if (limited) ...[
                CleanPanel(
                  onTap: () => PhotoManager.presentLimited(),
                  child: Row(children: [
                    const CleanIcon(Icons.lock_outline),
                    const SizedBox(width: UiSpace.md),
                    Expanded(child: Text('limited'.tr, style: theme.textTheme.titleSmall)),
                    const Icon(Icons.chevron_right),
                  ]),
                ),
                const SizedBox(height: UiSpace.md),
              ],
              // 핵심 CTA와 정리 상태를 한 곳에 집중한다.
              Container(
                padding: const EdgeInsets.all(UiSpace.lg),
                decoration: BoxDecoration(
                  color: SwipeTheme.forest,
                  borderRadius: BorderRadius.circular(26),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: [Color(0xff123c32), Color(0xff205747)],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Icon(Icons.auto_awesome_outlined, size: 17, color: SwipeTheme.mint),
                      const SizedBox(width: UiSpace.sm),
                      Expanded(child: Text('reviewProgress'.tr,
                        style: theme.textTheme.labelLarge?.copyWith(color: SwipeTheme.mint))),
                    ]),
                    const SizedBox(height: UiSpace.lg),
                    Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('remaining'.tr, style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white70)),
                        const SizedBox(height: UiSpace.xs),
                        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                          child: Text('$remaining', style: const TextStyle(
                            color: Colors.white, fontSize: 43, fontWeight: FontWeight.w800, height: 1.1, letterSpacing: -2,
                          ))),
                        const SizedBox(height: UiSpace.sm),
                        Text('${'reviewed'.tr}  $reviewed / $total', style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70)),
                      ])),
                      const SizedBox(width: UiSpace.lg),
                      SizedBox(width: 88, height: 88, child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CircularProgressIndicator(
                            value: progress, strokeWidth: 8, color: SwipeTheme.mint,
                            backgroundColor: Colors.white.withValues(alpha: .15),
                          ),
                          Center(child: FittedBox(fit: BoxFit.scaleDown,
                            child: Text('${(progress * 100).round()}%',
                              style: const TextStyle(fontSize: 22, color: Colors.white, fontWeight: FontWeight.w800)))),
                        ],
                      )),
                    ]),
                    const SizedBox(height: UiSpace.lg),
                    SizedBox(width: double.infinity, child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: SwipeTheme.mint, foregroundColor: SwipeTheme.forest),
                      onPressed: () => Get.to(() => const MediaStartPage()),
                      icon: const Icon(Icons.swipe_rounded),
                      label: Text('start'.tr),
                    )),
                    Center(child: TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: Colors.white),
                      onPressed: () => _resume(c),
                      icon: const Icon(Icons.history, size: 18),
                      label: Text('resumeSession'.tr),
                    )),
                  ],
                ),
              ),
              const SizedBox(height: UiSpace.lg),
              CleanPanel(
                onTap: () => Get.to(() => const RoutinePage()),
                child: Row(children: [
                  const CleanIcon(Icons.today_outlined, size: 52),
                  const SizedBox(width: UiSpace.md),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('routine_today'.tr, style: theme.textTheme.titleMedium),
                    const SizedBox(height: UiSpace.xs),
                    Text('routineTodayNotice'.tr, style: theme.textTheme.bodySmall),
                    const SizedBox(height: UiSpace.sm),
                    FutureBuilder<Map<String, int>>(
                      future: RoutineRepository(c.repository).progress(DateTime.now()),
                      builder: (context, snapshot) {
                        if (!snapshot.hasData) return const SizedBox.shrink();
                        final count = snapshot.data!['today']!;
                        final goal = snapshot.data!['goal']!;
                        return CleanProgressLabel(
                          label: '$count / $goal',
                          value: goal > 0 ? count / goal : 0,
                          style: theme.textTheme.labelMedium,
                        );
                      },
                    ),
                  ])),
                  const Icon(Icons.chevron_right),
                ]),
              ),
              const SizedBox(height: UiSpace.sm),
              Row(children: [
                Expanded(child: CleanPanel(
                  onTap: () => Get.to(() => const RoutinePage(mode: 'memory')),
                  child: Column(children: [
                    const CleanIcon(Icons.calendar_month_outlined),
                    const SizedBox(height: UiSpace.sm),
                    Text('routine_memory'.tr, textAlign: TextAlign.center),
                  ]),
                )),
                const SizedBox(width: UiSpace.sm),
                Expanded(child: CleanPanel(
                  onTap: () => Get.to(() => const RoutinePage(mode: 'quick')),
                  child: Column(children: [
                    const CleanIcon(Icons.sd_storage_outlined),
                    const SizedBox(height: UiSpace.sm),
                    Text('routine_quick'.tr, textAlign: TextAlign.center),
                  ]),
                )),
              ]),
              if (Get.isRegistered<LocalAnalysisService>()) ...[
                const SizedBox(height: UiSpace.xl),
                CleanSectionTitle('analysis'.tr),
                CleanPanel(
                  onTap: () => Get.to(() => const AnalysisPage()),
                  child: Row(children: [
                    const CleanIcon(Icons.auto_awesome, size: 52),
                    const SizedBox(width: UiSpace.md),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('analysis'.tr, style: theme.textTheme.titleMedium),
                      const SizedBox(height: UiSpace.xs),
                      Text('analysisSummary'.tr, style: theme.textTheme.bodySmall),
                    ])),
                    const Icon(Icons.arrow_forward_rounded),
                  ]),
                ),
              ],
              const SizedBox(height: UiSpace.lg),
              CleanPanel(
                onTap: () => Get.to(() => const SmartToolsPage()),
                child: Row(children: [
                  const CleanIcon(Icons.manage_search),
                  const SizedBox(width: UiSpace.md),
                  Expanded(child: Text('smartToolsTitle'.tr)),
                  const Icon(Icons.chevron_right),
                ]),
              ),
              const SizedBox(height: UiSpace.xl),
              CleanSectionTitle('libraryOverview'.tr),
              Row(children: [
                Expanded(child: _HomeMetric(icon: Icons.photo_outlined, label: 'photos'.tr, value: count('photos'),
                  onTap: () => Get.to(() => const SwipePage(type: 1)))),
                const SizedBox(width: UiSpace.sm),
                Expanded(child: _HomeMetric(icon: Icons.videocam_outlined, label: 'videos'.tr, value: count('videos'),
                  onTap: () => Get.to(() => const SwipePage(type: 2)))),
              ]),
              const SizedBox(height: UiSpace.sm),
              Row(children: [
                Expanded(child: _HomeMetric(icon: Icons.check_circle_outline, label: 'keep'.tr, value: count('kept'),
                  onTap: () => Get.to(() => const SavedMediaPage()))),
                const SizedBox(width: UiSpace.sm),
                Expanded(child: _HomeMetric(icon: Icons.delete_outline, label: 'pending'.tr, value: count('pending'), danger: true,
                  onTap: () => Get.to(() => Scaffold(appBar: AppBar(title: Text('trash'.tr)),
                    body: const SafeArea(child: TrashPage()))))),
              ]),
              const SizedBox(height: UiSpace.lg),
              CleanPanel(
                onTap: () => Get.to(() => const SavedMediaPage(favoritesOnly: true)),
                child: Row(children: [
                  const CleanIcon(Icons.star_outline_rounded),
                  const SizedBox(width: UiSpace.md),
                  Expanded(child: Text('favorite'.tr, style: theme.textTheme.titleMedium)),
                  Text('${count('favorites')}', style: theme.textTheme.titleLarge),
                  const SizedBox(width: UiSpace.sm),
                  const Icon(Icons.chevron_right_rounded),
                ]),
              ),
              const SizedBox(height: UiSpace.xl),
              CleanSectionTitle('storage'.tr),
              CleanPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const CleanIcon(Icons.sd_storage_outlined),
                  const SizedBox(width: UiSpace.md),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(formatBytes(free), style: theme.textTheme.headlineSmall),
                    Text('available'.tr, style: theme.textTheme.bodySmall),
                  ])),
                  if (capacity != null) Text(formatBytes(capacity), style: theme.textTheme.bodySmall),
                ]),
                if (capacity != null && capacity > 0 && free != null) ...[
                  const SizedBox(height: UiSpace.lg),
                  CleanProgress(value: (1 - free / capacity).toDouble(), height: 8),
                ],
              ])),

            ],
          );
        },
      );
    });
  }
}

class _HomeMetric extends StatelessWidget {
  const _HomeMetric({required this.icon, required this.label, required this.value, this.danger = false, this.onTap});
  final IconData icon;
  final String label;
  final int value;
  final bool danger;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CleanPanel(
      onTap: onTap,
      padding: UiSpace.panel,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CleanIcon(icon, danger: danger, size: 38),
          const Spacer(),
          if (onTap != null) Icon(Icons.north_east, size: 16, color: theme.colorScheme.onSurfaceVariant),
        ]),
        const SizedBox(height: UiSpace.sm),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
          child: Text('$value', style: theme.textTheme.headlineMedium?.copyWith(
            color: danger ? theme.colorScheme.error : theme.colorScheme.onSurface))),
        Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
      ]),
    );
  }
}

class MediaStartPage extends StatelessWidget {
  const MediaStartPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('start'.tr)),
    body: SafeArea(child: ListView(
      padding: const EdgeInsets.all(UiSpace.lg),
      children: [
        Text('chooseMedia'.tr, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: UiSpace.lg),
        for (final type in [1, 2]) ...[
          CleanPanel(
            onTap: () => Get.to(() => SwipePage(type: type)),
            child: Row(children: [
              CleanIcon(type == 1 ? Icons.photo_library_outlined : Icons.video_library_outlined, size: 64),
              const SizedBox(width: UiSpace.lg),
              Expanded(child: Text((type == 1 ? 'photos' : 'videos').tr, style: Theme.of(context).textTheme.titleLarge)),
              const Icon(Icons.arrow_forward_rounded),
            ]),
          ),
          const SizedBox(height: UiSpace.md),
        ],
      ],
    )),
  );
}

class CleanPage extends StatefulWidget {
  const CleanPage({super.key});
  @override
  State<CleanPage> createState() => _CleanPageState();
}

class _CleanPageState extends State<CleanPage> {
  String? year;
  int mediaType = 1;

  @override
  Widget build(BuildContext context) {
    final c = Get.find<LibraryController>();
    final theme = Theme.of(context);
    return Obx(() {
      c.revision.value;
      final albums = c.albums.toList();
      return FutureBuilder<List<Map<String, Object?>>>(
        key: ValueKey(mediaType),
        future: c.months(type: mediaType),
        builder: (context, snapshot) {
          final rows = snapshot.data ?? [];
          final years = rows.map((r) => (r['month'] as String).substring(0, 4)).toSet().toList();
          final activeYear = years.contains(year) ? year : null;
          final filtered = rows.where((r) => activeYear == null || (r['month'] as String).startsWith(activeYear)).toList();
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: UiSpace.sectionHeader,
                sliver: SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('cleanHeading'.tr, style: theme.textTheme.headlineMedium),
                  const SizedBox(height: UiSpace.xs),
                  Text('cleanSubheading'.tr, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: UiSpace.lg),
                  SegmentedButton<int>(
                    segments: [
                      ButtonSegment(value: 1, label: Text('photos'.tr), icon: const Icon(Icons.photo_outlined)),
                      ButtonSegment(value: 2, label: Text('videos'.tr), icon: const Icon(Icons.videocam_outlined)),
                    ],
                    selected: {mediaType},
                    onSelectionChanged: (values) => setState(() { mediaType = values.first; year = null; }),
                  ),
                  const SizedBox(height: UiSpace.lg),
                  CleanPanel(
                    onTap: () => Get.to(() => SwipePage(type: mediaType)),
                    child: Row(children: [
                      CleanIcon(mediaType == 1 ? Icons.collections_outlined : Icons.video_library_outlined, size: 48),
                      const SizedBox(width: UiSpace.lg),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('all'.tr, style: theme.textTheme.titleMedium),
                        Text('start'.tr, style: theme.textTheme.bodySmall),
                      ])),
                      const Icon(Icons.arrow_forward_rounded),
                    ]),
                  ),
                  const SizedBox(height: UiSpace.lg),
                  CleanPanel(
                    padding: EdgeInsets.zero,
                    child: ExpansionTile(
                      leading: const Icon(Icons.folder_open_outlined),
                      title: Text((mediaType == 1 ? 'photoAlbums' : 'videoAlbums').tr),
                      children: [
                        if (albums.isEmpty) Padding(padding: const EdgeInsets.all(UiSpace.lg), child: Text('empty'.tr)),
                        for (final album in albums)
                          ListTile(title: Text(album.name), trailing: const Icon(Icons.chevron_right),
                            onTap: () => Get.to(() => AlbumPage(album, type: mediaType))),
                      ],
                    ),
                  ),
                  const SizedBox(height: UiSpace.lg),
                  Row(children: [
                    Expanded(child: Text('months'.tr, style: theme.textTheme.titleLarge)),
                    SizedBox(width: 136, child: CleanDropdown<String>(
                      label: 'year'.tr,
                      value: activeYear,
                      hint: Text('year'.tr),
                      items: [
                        DropdownMenuItem<String>(value: null, child: Text('all'.tr)),
                        ...years.map((y) => DropdownMenuItem(value: y, child: Text(y))),
                      ],
                      onChanged: (v) => setState(() => year = v),
                    )),
                  ]),
                  if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData)
                    const LinearProgressIndicator()
                  else if (snapshot.hasError)
                    CleanEmptyState(icon: Icons.error_outline, title: 'loadError'.tr,
                      action: TextButton(onPressed: () => c.sync(), child: Text('retry'.tr)))
                  else if (filtered.isEmpty)
                    CleanEmptyState(icon: Icons.calendar_month_outlined, title: 'empty'.tr),
                ])),
              ),
              SliverPadding(
                padding: UiSpace.sectionBody,
                sliver: SliverList.builder(
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final row = filtered[index];
                    final total = (row['total'] as num).toInt();
                    final reviewed = (row['reviewed'] as num? ?? 0).toInt();
                    final progress = total == 0 ? 0.0 : (reviewed / total).clamp(0.0, 1.0).toDouble();
                    final month = row['month'] as String;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: UiSpace.md),
                      child: CleanPanel(
                        padding: UiSpace.panel,
                        onTap: () => Get.to(() => SwipePage(month: month, type: mediaType)),
                        child: Row(children: [
                          ClipRRect(borderRadius: BorderRadius.circular(13),
                            child: SizedBox(width: 68, height: 68, child: MediaThumbnail(row['cover'] as String))),
                          const SizedBox(width: UiSpace.md),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(month, style: theme.textTheme.titleMedium),
                            const SizedBox(height: UiSpace.sm),
                            Text('${'reviewed'.tr} $reviewed / $total', style: theme.textTheme.bodySmall),
                            const SizedBox(height: UiSpace.sm),
                            CleanProgress(value: progress),
                          ])),
                          const SizedBox(width: UiSpace.sm),
                          Icon(progress == 1 ? Icons.check_circle_rounded : Icons.chevron_right_rounded,
                            color: progress == 1 ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant),
                        ]),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      );
    });
  }
}

class AlbumPage extends StatefulWidget {
  const AlbumPage(this.album, {super.key, this.type = 1});
  final AssetPathEntity album;
  final int type;
  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends State<AlbumPage> {
  final assets = <AssetEntity>[];
  bool more = true;
  bool busy = false;
  int page = 0;
  bool preparing = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final batch = await widget.album.getAssetListPaged(page: page, size: 200);
      final filtered = batch
          .where(
            (asset) => widget.type == 1
                ? asset.type == AssetType.image
                : asset.type == AssetType.video,
          )
          .toList();
      if (mounted) {
        setState(() {
          assets.addAll(filtered);
          page++;
          more = batch.length == 200;
        });
      }
    } catch (_) {
      Get.snackbar('appName'.tr, 'loadError'.tr);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.album.name)),
    body: Column(
      children: [
        Padding(
          padding: UiSpace.sectionHeader,
          child: Row(children: [
            const CleanIcon(Icons.folder_open_outlined),
            const SizedBox(width: UiSpace.md),
            Expanded(child: Text('${assets.length} ${'loaded'.tr}', style: Theme.of(context).textTheme.titleMedium)),
          ]),
        ),
        FilledButton(
          onPressed: busy || preparing
              ? null
              : () async {
                  setState(() => preparing = true);
                  try {
                    final c = Get.find<LibraryController>();
                    await c.prepareAlbum(widget.album);
                    if (!mounted) return;
                    await Get.to(() => SwipePage(
                      albumId: widget.album.id,
                      title: widget.album.name,
                      type: widget.type,
                    ));
                  } catch (_) {
                    Get.snackbar('appName'.tr, 'loadError'.tr);
                  } finally {
                    if (mounted) setState(() => preparing = false);
                  }
                },
          child: Text((preparing ? 'loading' : 'start').tr),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(UiSpace.lg),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 150,
              crossAxisSpacing: UiSpace.sm,
              mainAxisSpacing: UiSpace.sm,
            ),
            itemCount: assets.length,
            itemBuilder: (context, i) => ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: MediaThumbnail(assets[i].id),
            ),
          ),
        ),
        if (more)
          TextButton(onPressed: busy || preparing ? null : load, child: Text('more'.tr)),
      ],
    ),
  );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final c = Get.find<LibraryController>();
    return ListView(
      padding: UiSpace.page,
      children: [
        Text('settingsHeading'.tr, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: UiSpace.sm),
        Text('settingsSubheading'.tr, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: UiSpace.xl),
        CleanSectionTitle('appearanceSection'.tr),
        CleanPanel(padding: EdgeInsets.zero, child: Column(children: [
        ListTile(
          leading: const CleanIcon(Icons.language_rounded, size: 38),
          title: Text('language'.tr),
          trailing: SizedBox(
            width: (MediaQuery.sizeOf(context).width * .38).clamp(96.0, 184.0).toDouble(),
            child: CleanDropdown<String>(
            label: 'language'.tr,
            value: AppLanguages.resolve(
              saved: Get.locale?.languageCode,
              device: Get.deviceLocale,
            ).languageCode,
            items: AppLanguages.names.entries
                .map((entry) => DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ))
                .toList(),
            onChanged: (v) async {
              final locale = AppLanguages.forCode(v);
              if (locale == null) return;
              await c.repository.setSetting('language', locale.languageCode);
              await Get.updateLocale(locale);
            },
          )),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(UiSpace.lg, 0, UiSpace.lg, UiSpace.md),
          child: Text(
            'nativeLanguageNotice'.tr,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        ListTile(
          leading: const CleanIcon(Icons.palette_outlined, size: 38),
          title: Text('theme'.tr),
          trailing: SizedBox(
            width: (MediaQuery.sizeOf(context).width * .38).clamp(96.0, 184.0).toDouble(),
            child: CleanDropdown<ThemeMode>(
            label: 'theme'.tr,
            value: Get.find<ThemePreferences>().mode.value,
            items: ThemeMode.values
                .map((t) => DropdownMenuItem(value: t, child: Text(t.name.tr)))
                .toList(),
            onChanged: (v) async {
              if (v != null) {
                await c.repository.setSetting('theme', v.name);
                Get.find<ThemePreferences>().mode.value = v;
                Get.changeThemeMode(v);
              }
            },
          )),
        ),
        ])),
        const SizedBox(height: UiSpace.xl),
        CleanSectionTitle('accessSection'.tr),
        CleanPanel(padding: EdgeInsets.zero, child: Column(children: [
        ListTile(
          leading: const CleanIcon(Icons.photo_library_outlined, size: 38),
          title: Text('manage'.tr),
          onTap: () => PhotoManager.openSetting(),
        ),
        if (c.permission.value == PermissionState.limited)
          ListTile(
            title: Text('limited'.tr),
            onTap: () => PhotoManager.presentLimited(),
          ),
        ])),
        const SizedBox(height: UiSpace.xl),
        CleanSectionTitle('toolsSection'.tr),
        CleanPanel(padding: EdgeInsets.zero, child: Column(children: [
        const RoutineReminderTile(),
        const RoutineProgressTile(),
        ListTile(
          leading: const CleanIcon(Icons.manage_search, size: 38),
          title: Text('smartToolsTitle'.tr),
          onTap: () => Get.to(() => const SmartToolsPage()),
        ),
        ListTile(
          leading: const CleanIcon(Icons.swipe, size: 38),
          title: Text('practiceTitle'.tr),
          onTap: () => Get.to(() => const PracticePage()),
        ),
        if (Get.isRegistered<LocalAnalysisService>())
          ListTile(
            leading: const CleanIcon(Icons.auto_awesome, size: 38),
            title: Text('analysis'.tr),
            onTap: () => Get.to(() => const AnalysisPage()),
          ),
        ListTile(
          leading: const CleanIcon(Icons.bar_chart_rounded, size: 38),
          title: Text('statistics'.tr),
          onTap: () => Get.to(() => const StatisticsPage()),
        ),
        ListTile(
          leading: const CleanIcon(Icons.volunteer_activism_outlined, size: 38),
          title: Text('donationTitle'.tr),
          subtitle: Text('donationShortDescription'.tr),
          onTap: () => Get.to(() => const DonationPage()),
        ),
        ])),
        const SizedBox(height: UiSpace.xl),
        CleanSectionTitle('supportTitle'.tr),
        CleanPanel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            ListTile(
              leading: const CleanIcon(Icons.mail_outline, size: 38),
              title: Text('supportTitle'.tr),
              subtitle: Text('supportSubtitle'.tr),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Get.to(() => const SupportPage()),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const CleanIcon(Icons.star_outline, size: 38),
              title: Text('storeReview'.tr),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                if (!await SystemBridge.requestStoreReview()) {
                  Get.snackbar('appName'.tr, 'storeReviewUnavailable'.tr);
                }
              },
            ),
          ]),
        ),
        const SizedBox(height: UiSpace.xl),
        CleanSectionTitle('privacySection'.tr),
        CleanPanel(padding: EdgeInsets.zero, child: Column(children: [
        if (AdTestMode.available &&
            Get.isRegistered<BannerAdService>() &&
            Get.isRegistered<DeletionInterstitialService>())
          ListTile(
            leading: const CleanIcon(Icons.bug_report_outlined, size: 38),
            title: Text('adTestTitle'.tr),
            subtitle: Text('adTestSubtitle'.tr),
            onTap: () => Get.to(() => const AdTestPage()),
          ),
        if (!AdTestMode.disabled)
        ListTile(
          leading: const CleanIcon(Icons.security_outlined, size: 38),
          title: Text('adPrivacy'.tr),
          onTap: () async {
            final result = await Get.find<BannerAdService>().privacyOptions();
            if (!result) Get.snackbar('appName'.tr, 'adPrivacyUnavailable'.tr);
          },
        ),
        ListTile(
          leading: const CleanIcon(Icons.lock_outline_rounded, size: 38),
          title: Text('privacy'.tr),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Get.dialog(
            AlertDialog(
              title: Text('privacy'.tr),
              scrollable: true,
              content: Text('privacyText'.tr),
              actions: [
                TextButton(
                  onPressed: () => Get.back(),
                  child: Text('confirm'.tr),
                ),
              ],
            ),
          ),
        ),
        ListTile(
          leading: const CleanIcon(Icons.description_outlined, size: 38),
          title: Text('terms'.tr),
          onTap: () => Get.dialog(
            AlertDialog(
              title: Text('terms'.tr),
              content: Text('termsText'.tr),
              actions: [
                TextButton(
                  onPressed: () => Get.back(),
                  child: Text('confirm'.tr),
                ),
              ],
            ),
          ),
        ),
        ])),
        const SizedBox(height: UiSpace.xl),
        CleanSectionTitle('dataSection'.tr),
        CleanPanel(padding: EdgeInsets.zero, child: Column(children: [
        ListTile(
          leading: const CleanIcon(Icons.cleaning_services_outlined, size: 38),
          title: Text('cache'.tr),
          onTap: () async {
            try {
              if (Get.isRegistered<LocalAnalysisService>()) {
                final analysis = Get.find<LocalAnalysisService>();
                if (analysis.running.value) {
                  Get.snackbar('appName'.tr, 'cacheBusy'.tr);
                  return;
                }
                await analysis.clearCache();
              } else {
                await c.repository.db.transaction((t) async {
                  for (final table in ['analysis_members', 'analysis_groups',
                    'analysis_features', 'smart_categories', 'analysis_preferred',
                    'media_analysis']) {
                    await t.delete(table);
                  }
                });
              }
              c.revision.value++;
              Get.snackbar('appName'.tr, 'cacheCleared'.tr);
            } catch (_) {
              Get.snackbar('appName'.tr, 'cacheClearFailed'.tr);
            }
          },
        ),
        ListTile(
          leading: const CleanIcon(Icons.restart_alt_rounded, size: 38, danger: true),
          title: Text('reset'.tr),
          onTap: () async {
            bool busy() => c.deleting.value || (Get.isRegistered<LocalAnalysisService>() && Get.find<LocalAnalysisService>().running.value);
            if (busy()) {
              Get.snackbar('appName'.tr, 'historyResetBusy'.tr);
              return;
            }
            final yes = await Get.dialog<bool>(
              AlertDialog(
                title: Text('reset'.tr),
                content: Text('resetWarning'.tr),
                actions: [
                  TextButton(
                    onPressed: () => Get.back(result: false),
                    child: Text('cancel'.tr),
                  ),
                  TextButton(
                    onPressed: () => Get.back(result: true),
                    child: Text('confirm'.tr),
                  ),
                ],
              ),
            );
            if (yes != true) return;
            if (busy()) {
              Get.snackbar('appName'.tr, 'historyResetBusy'.tr);
              return;
            }
            try {
              await c.repository.reset();
              c.revision.value++;
              Get.snackbar('appName'.tr, 'historyResetDone'.tr);
            } catch (_) {
              Get.snackbar('appName'.tr, 'historyResetFailed'.tr);
            }
          },
        ),
        ListTile(leading: const CleanIcon(Icons.info_outline, size: 38), title: Text('version'.tr), trailing: const Text('1.1.0')),
        ])),
      ],
    );
  }
}

class ThemePreferences extends GetxService {
  ThemePreferences(ThemeMode initial) : mode = initial.obs;
  final Rx<ThemeMode> mode;
}
