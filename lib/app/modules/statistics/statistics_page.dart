import 'package:flutter/material.dart';
import '../../widgets/clean_ui.dart';
import 'package:get/get.dart';
import '../../data/repositories/cleanup_repository.dart';
import '../home/controllers/library_controller.dart';
import '../../widgets/media_thumbnail.dart';

class StatisticsPage extends StatefulWidget {
  const StatisticsPage({super.key});
  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> {
  String period = 'daily';
  late Future<List<Map<String, Object?>>> data;
  Worker? _revisionWorker;
  @override
  void initState() {
    super.initState();
    load();
    if (Get.isRegistered<LibraryController>()) {
      _revisionWorker = ever(Get.find<LibraryController>().revision, (_) {
        if (mounted) setState(load);
      });
    }
  }

  @override
  void dispose() {
    _revisionWorker?.dispose();
    super.dispose();
  }

  void load() {
    data = Get.find<CleanupRepository>().statistics(period);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('statistics'.tr)),
    body: Column(
      children: [
        Padding(
          padding: UiSpace.sectionHeader,
          child: SegmentedButton<String>(
          segments: [
            for (final p in ['daily', 'weekly', 'monthly'])
              ButtonSegment(value: p, label: Text(p.tr)),
          ],
          selected: {period},
          onSelectionChanged: (s) => setState(() {
            period = s.first;
            load();
          }),
        )),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: UiSpace.lg, vertical: UiSpace.sm),
          child: Text('bytesNotice'.tr),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: data,
            builder: (context, s) {
              if (s.connectionState == ConnectionState.waiting && !s.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (s.hasError) return CleanEmptyState(icon: Icons.error_outline, title: 'loadError'.tr);
              final rows = s.data ?? [];
              if (rows.isEmpty) return CleanEmptyState(icon: Icons.bar_chart_rounded, title: 'noHistory'.tr);
              return ListView.separated(
                padding: UiSpace.sectionBody,
                itemCount: rows.length,
                separatorBuilder: (_, _) => const SizedBox(height: UiSpace.md),
                itemBuilder: (context, i) {
                  final row = rows[i];
                  return CleanPanel(child: Row(children: [
                    const CleanIcon(Icons.bar_chart_rounded),
                    const SizedBox(width: UiSpace.md),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${row['period']}', style: Theme.of(context).textTheme.titleMedium),
                      Text('${'deleted'.tr}: ${row['count']} · ${'reviewed'.tr}: ${row['reviewed']}',
                        style: Theme.of(context).textTheme.bodySmall),
                      Text('${'unknown'.tr}: ${row['unknown']}', style: Theme.of(context).textTheme.bodySmall),
                    ])),
                    const SizedBox(width: UiSpace.sm),
                    Flexible(child: Text(formatBytes(row['bytes'] as num?), textAlign: TextAlign.end,
                      style: Theme.of(context).textTheme.titleSmall)),
                  ]));
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}
