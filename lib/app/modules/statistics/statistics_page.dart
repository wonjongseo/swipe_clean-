import 'package:flutter/material.dart';
import '../../widgets/clean_ui.dart';
import 'package:get/get.dart';
import '../../data/repositories/cleanup_repository.dart';
import '../../widgets/media_thumbnail.dart';

class StatisticsPage extends StatefulWidget {
  const StatisticsPage({super.key});
  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> {
  String period = 'daily';
  late Future<List<Map<String, Object?>>> data;
  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    final format = {
      'daily': '%Y-%m-%d',
      'weekly': '%Y-W%W',
      'monthly': '%Y-%m',
    }[period]!;
    data = Get.find<CleanupRepository>().db.rawQuery(
      "SELECT strftime('$format',created/1000,'unixepoch','localtime') period,SUM(deleted) count,SUM(reviewed) reviewed,COALESCE(SUM(bytes),0) bytes,SUM(unknown) unknown FROM (SELECT created,1 deleted,0 reviewed,bytes,bytes IS NULL unknown FROM cleanup_history UNION ALL SELECT created,0 deleted,1 reviewed,0 bytes,0 unknown FROM review_events) GROUP BY period ORDER BY period DESC LIMIT 100",
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('statistics'.tr)),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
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
          padding: const EdgeInsets.all(12),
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
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                itemCount: rows.length,
                separatorBuilder: (_, _) => const SizedBox(height: UiSpace.sm),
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
