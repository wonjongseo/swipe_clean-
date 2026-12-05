import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/services/platform/system_bridge.dart';
import '../../data/repositories/routine_repository.dart';
import '../../widgets/clean_ui.dart';
import '../analysis/analysis_page.dart';
import '../home/controllers/library_controller.dart';
import '../statistics/statistics_page.dart';
import '../swipe/views/swipe_page.dart';
import 'smart_screenshot_page.dart';
import 'share_review_page.dart';

class RoutinePage extends StatefulWidget {
  const RoutinePage({super.key, this.mode = 'today'});
  final String mode;

  @override
  State<RoutinePage> createState() => _RoutinePageState();
}

class _RoutinePageState extends State<RoutinePage> {
  final c = Get.find<LibraryController>();
  late final routine = RoutineRepository(c.repository);
  late Future<Map<String, int>> progress;
  bool opening = false;
  late Worker worker;

  @override
  void initState() {
    super.initState();
    progress = routine.progress(DateTime.now());
    worker = ever(c.revision, (_) {
      if (mounted) setState(() => progress = routine.progress(DateTime.now()));
    });
  }

  @override
  void dispose() {
    worker.dispose();
    super.dispose();
  }

  Future<void> start(String mode) async {
    if (opening || c.busy.value || c.deleting.value ||
        !c.permission.value.hasAccess || !c.ready.value) {
      return;
    }
    setState(() => opening = true);
    try {
      final now = DateTime.now();
      final ids = mode == 'today'
          ? await routine.todaySession(now)
          : await routine.photoBatch(mode, now, since: c.discoverySince);
      if (!mounted) return;
      if (!c.ready.value || !c.permission.value.hasAccess || c.busy.value) return;
      if (ids.isEmpty) {
        Get.snackbar('appName'.tr, 'routineNoItems'.tr);
        return;
      }
      await Get.to(() => SwipePage(
        ids: ids,
        title: ('routine_$mode').tr,
      ));
    } catch (_) {
      if (mounted) Get.snackbar('appName'.tr, 'loadError'.tr);
    } finally {
      if (mounted) {
        setState(() {
          opening = false;
          progress = routine.progress(DateTime.now());
        });
      }
    }
  }

  Widget tile(String label, IconData icon, VoidCallback? action, {String? detail}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: UiSpace.md),
        child: CleanPanel(
          onTap: action,
          child: Row(children: [
            CleanIcon(icon),
            const SizedBox(width: UiSpace.md),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label.tr, style: Theme.of(context).textTheme.titleMedium),
              if (detail != null) Text(detail.tr, style: Theme.of(context).textTheme.bodySmall),
            ])),
            const Icon(Icons.chevron_right),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(('routine_${widget.mode}').tr)),
    body: Obx(() {
      final allowed = c.ready.value && c.permission.value.hasAccess &&
          !c.busy.value && !c.deleting.value;
      if (!c.permission.value.hasAccess) {
        return CleanEmptyState(icon: Icons.lock_outline, title: 'permission'.tr);
      }
      return ListView(
        padding: UiSpace.page,
        children: [
          if (widget.mode == 'share') ...[
            CleanPanel(child: Text('routineShareNotice'.tr)),
            const SizedBox(height: UiSpace.md),
            tile('photos', Icons.photo_library_outlined,
                allowed ? () => Get.to(() => const SwipePage()) : null),
            tile('videos', Icons.video_library_outlined,
                allowed ? () => Get.to(() => const SwipePage(type: 2)) : null),
          ] else if (widget.mode == 'quick') ...[
            Text('routineQuickNotice'.tr),
            const SizedBox(height: UiSpace.md),
            for (final kind in ['largeVideos', 'oldScreenshots', 'duplicate', 'similar', 'blurry'])
              tile(kind, Icons.auto_awesome_outlined,
                allowed ? () => Get.to(() => AnalysisResultsPage(kind: kind)) : null),
            tile('routine_share', Icons.share_outlined,
                allowed ? () => Get.to(() => const SharedReviewPage()) : null),
            tile('routineSmart', Icons.text_snippet_outlined,
                allowed ? () => Get.to(() => const SmartScreenshotPage()) : null),
            const SizedBox(height: UiSpace.sm),
            tile('analysis', Icons.analytics_outlined,
                allowed ? () => Get.to(() => const AnalysisPage()) : null),
          ] else ...[
            if (widget.mode == 'today')
              FutureBuilder<Map<String, int>>(
                future: progress,
                builder: (context, snapshot) {
                  if (snapshot.hasError) return Text('loadError'.tr);
                  if (!snapshot.hasData) return const LinearProgressIndicator();
                  final data = snapshot.data!;
                  final goal = data['goal']!;
                  final today = data['today']!;
                  return CleanPanel(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('routineGoal'.tr),
                      const SizedBox(height: UiSpace.xs),
                      CleanProgressLabel(
                        label: '$today / $goal',
                        value: goal > 0 ? today / goal : 0,
                        style: Theme.of(context).textTheme.headlineLarge,
                      ),
                      const SizedBox(height: UiSpace.md),
                      Wrap(spacing: UiSpace.sm, runSpacing: UiSpace.sm, children: [
                        for (final value in [10, 20, 50])
                          ChoiceChip(
                            label: Text('$value'),
                            selected: goal == value,
                            onSelected: opening ? null : (_) async {
                              await routine.setGoal(value);
                              c.revision.value++;
                            },
                          ),
                      ]),
                      const SizedBox(height: UiSpace.sm),
                      FilledButton.icon(
                        onPressed: allowed && !opening && today < goal ? () => start('today') : null,
                        icon: const Icon(Icons.swipe_rounded),
                        label: Text((today >= goal ? 'routineGoalDone' : 'start').tr),
                      ),
                      if (today >= goal)
                        TextButton(
                          onPressed: allowed ? () => Get.to(() => const SwipePage()) : null,
                          child: Text('routineContinue'.tr),
                        ),
                      const SizedBox(height: UiSpace.sm),
                      CleanProgressLabel(
                        label: '${'routineWeek'.tr}: ${data['week']} / ${data['weeklyGoal']}',
                        value: data['weeklyGoal']! > 0 ? data['week']! / data['weeklyGoal']! : 0,
                      ),
                      const SizedBox(height: UiSpace.md),
                      Wrap(spacing: UiSpace.sm, runSpacing: UiSpace.sm, children: [
                        for (final value in [70, 140, 350])
                          ChoiceChip(
                            label: Text('$value'),
                            selected: data['weeklyGoal'] == value,
                            onSelected: opening ? null : (_) async {
                              await routine.setWeeklyGoal(value);
                              c.revision.value++;
                            },
                          ),
                      ]),
                      const SizedBox(height: UiSpace.md),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final text = "${'appName'.tr} · ${'routineGoal'.tr}: $today / $goal · ${'routineWeek'.tr}: ${data['week']}";
                          if (!await SystemBridge.shareSummary(text) && mounted) {
                            Get.snackbar('appName'.tr, 'shareFailed'.tr);
                          }
                        },
                        icon:const Icon(Icons.share_outlined),label:Text('shareProgress'.tr)),
                      TextButton(onPressed: () => Get.to(() => const StatisticsPage()),
                          child: Text('statistics'.tr)),
                    ],
                  ));
                },
              )
            else ...[
              CleanPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text((widget.mode == 'memory' ? 'routineMemoryNotice' : 'routineNewNotice').tr),
                const SizedBox(height: UiSpace.md),
                FilledButton.icon(
                  onPressed: allowed && !opening ? () => start(widget.mode) : null,
                  icon: const Icon(Icons.swipe_rounded),
                  label: Text('start'.tr),
                ),
              ])),
            ],
            const SizedBox(height: UiSpace.md),
            if (widget.mode != 'memory')
              tile('routine_memory', Icons.calendar_month_outlined,
                allowed ? () => Get.to(() => const RoutinePage(mode: 'memory'), preventDuplicates: false) : null),
            if (widget.mode != 'new')
              tile('routine_new', Icons.new_releases_outlined,
                allowed ? () => Get.to(() => const RoutinePage(mode: 'new'), preventDuplicates: false) : null),
            tile('routine_quick', Icons.storage_outlined,
                allowed ? () => Get.to(() => const RoutinePage(mode: 'quick'), preventDuplicates: false) : null),
          ],
        ],
      );
    }),
  );
}

/// 알림은 사용자가 명시적으로 시간을 선택해 허용했을 때만 사용한다.
class RoutineReminderTile extends StatefulWidget {
  const RoutineReminderTile({super.key});
  @override
  State<RoutineReminderTile> createState() => _RoutineReminderTileState();
}

class _RoutineReminderTileState extends State<RoutineReminderTile> {
  final repository = Get.find<LibraryController>().repository;
  late Future<String?> setting;
  bool saving = false;
  int weekdays = 127;

  @override
  void initState() {
    super.initState();
    setting = _readSetting();
  }

  Future<String?> _readSetting() async {
    final mask = int.tryParse(await repository.setting('routineReminderDays') ?? '') ?? 127;
    weekdays = mask >= 1 && mask <= 127 ? mask : 127;
    return repository.setting('routineReminder');
  }

  Future<void> change(bool enabled, String? old) async {
    if (saving) return;
    final parts = (old ?? '19:00').split(':');
    final initial = TimeOfDay(
      hour: (int.tryParse(parts.first) ?? 19).clamp(0, 23).toInt(),
      minute: (int.tryParse(parts.last) ?? 0).clamp(0, 59).toInt(),
    );
    final time = enabled ? await showTimePicker(context: context, initialTime: initial) : initial;
    if (time == null || !mounted) return;
    var mask = weekdays;
    if (enabled) {
      final labels = MaterialLocalizations.of(context).narrowWeekdays;
      final selected = await showDialog<int>(context: context, builder: (context) =>
        StatefulBuilder(builder:(context,update)=>AlertDialog(
          title:Text('reminderDays'.tr),
          content:Wrap(spacing: UiSpace.sm,children:[
            for(var i=0;i<7;i++) FilterChip(
              label:Text(labels[(i+1)%7]), selected:(mask & (1<<i))!=0,
              onSelected:(value)=>update(()=>mask=value ? mask | (1<<i) : mask & ~(1<<i)),
            ),
          ]),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(context),child:Text('cancel'.tr)),
            TextButton(onPressed:mask==0?null:()=>Navigator.pop(context,mask),child:Text('confirm'.tr)),
          ],
        )));
      if (!mounted || selected==null) return;
      mask=selected;
    }
    setState(() => saving = true);
    try {
      final ok = await SystemBridge.reminder(enabled: enabled, hour: time.hour, minute: time.minute, weekdays: mask);
      if (!ok) {
        await repository.setSetting('routineReminder', '');
        Get.snackbar('appName'.tr, 'routineReminderUnavailable'.tr);
      } else {
        await repository.setSetting('routineReminderDays', '$mask');
        await repository.setSetting('routineReminder',
            enabled ? '${time.hour.toString().padLeft(2,'0')}:${time.minute.toString().padLeft(2,'0')}' : '');
      }
    } finally {
      if (mounted) {
        setState(() {
          saving = false;
          setting = _readSetting();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: setting,
    builder: (context, snapshot) {
      final time = snapshot.data;
      final on = time != null && time.isNotEmpty;
      return ListTile(
        leading: const CleanIcon(Icons.notifications_none, size: 38),
        title: Text('routineReminder'.tr),
        subtitle: Text(on ? "$time · ${List.generate(7, (i) => i).where((i) => (weekdays & (1<<i))!=0).map((i) => MaterialLocalizations.of(context).narrowWeekdays[(i+1)%7]).join(' ')}" : 'routineReminderOff'.tr),
        onTap: saving || snapshot.connectionState != ConnectionState.done ? null : () => change(true, time),
        trailing: Switch(
          value: on,
          onChanged: saving || snapshot.connectionState != ConnectionState.done ? null : (value) => change(value, time),
        ),
      );
    },
  );
}


class RoutineProgressTile extends StatefulWidget {
  const RoutineProgressTile({super.key});
  @override
  State<RoutineProgressTile> createState() => _RoutineProgressTileState();
}

class _RoutineProgressTileState extends State<RoutineProgressTile> {
  final c = Get.find<LibraryController>();
  late Future<String?> enabled;

  @override
  void initState() {
    super.initState();
    enabled = c.repository.setting('routineProgress');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: enabled,
    builder: (context, snapshot) => SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: UiSpace.lg, vertical: UiSpace.xs),
      secondary: const CleanIcon(Icons.timeline, size: 38),
      title: Text('routineProgress'.tr),
      subtitle: Text('routineProgressNotice'.tr),
      value: snapshot.data == 'true',
      onChanged: snapshot.connectionState != ConnectionState.done ? null : (value) async {
        await c.repository.setSetting('routineProgress', value.toString());
        c.revision.value++;
        if (!value) await SystemBridge.analysisStatus(running: false);
        if (mounted) setState(() => enabled = c.repository.setting('routineProgress'));
      },
    ),
  );
}
