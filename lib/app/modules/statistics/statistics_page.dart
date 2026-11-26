import 'package:flutter/material.dart';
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
        SegmentedButton<String>(
          segments: [
            for (final p in ['daily', 'weekly', 'monthly'])
              ButtonSegment(value: p, label: Text(p.tr)),
          ],
          selected: {period},
          onSelectionChanged: (s) => setState(() {
            period = s.first;
            load();
          }),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text('bytesNotice'.tr),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: data,
            builder: (context, s) => ListView(
              children: [
                for (final row in s.data ?? [])
                  ListTile(
                    title: Text(
                      '${row['period']} · ${'deleted'.tr}: ${row['count']} · ${'reviewed'.tr}: ${row['reviewed']}',
                    ),
                    subtitle: Text(
                      '${formatBytes(row['bytes'] as num?)} · ${'unknown'.tr}: ${row['unknown']}',
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
