import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/services/platform/system_bridge.dart';
import '../../core/services/analysis/local_analysis_service.dart';
import '../../data/models/media_record.dart';
import '../../data/repositories/smart_tools_repository.dart';
import '../../widgets/clean_ui.dart';
import '../../widgets/media_thumbnail.dart';
import '../home/controllers/library_controller.dart';
import '../swipe/views/swipe_page.dart';

/// OCR 결과 전체를 저장하지 않고, 화면에서 선택할 후보 묶음만 만든다.
String screenshotCategory(String text) {
  final value = text.toLowerCase();
  bool has(List<String> words) => words.any(value.contains);
  if (has(['영수증', '결제 금액', 'receipt', '領収書', 'レシート', '收据', '发票', 'recibo', 'factura'])) return 'receipt';
  if (has(['쿠폰', 'coupon', 'クーポン', '优惠券', 'cupon', 'cupón'])) return 'coupon';
  if (has(['배송', '운송장', 'tracking number', '配送', '配達', '追跡番号', '物流', '运单', 'envío', 'seguimiento'])) return 'delivery';
  if (has(['예약', '탑승권', 'reservation', 'boarding pass', '予約', '搭乗券', '预订', '登机牌', 'reserva', 'tarjeta de embarque'])) return 'reservation';
  if (has(['문서','계약서','신청서','document','agreement','application form','書類','契約書','申請書','文件','合同','申请表','documento','contrato','formulario'])) return 'document';
  return 'other';
}

class SmartScreenshotPage extends StatefulWidget {
  const SmartScreenshotPage({super.key});
  @override
  State<SmartScreenshotPage> createState() => _SmartScreenshotPageState();
}

class _SmartScreenshotPageState extends State<SmartScreenshotPage> with WidgetsBindingObserver {
  final c = Get.find<LibraryController>();
  final groups = <String, List<MediaRecord>>{};
  bool running = false;
  bool rememberCategories = false;
  late final smartTools = SmartToolsRepository(c.repository);
  bool inflight = false;
  int generation = 0, processed = 0, unavailable = 0;
  int offset = 0;
  bool exhausted = false;
  late Worker worker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    worker = ever(c.revision, (_) {
      stop();
      if (mounted) {
        setState(() {
          groups.clear();
          offset = 0;
          processed = 0;
          unavailable = 0;
          exhausted = false;
        });
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) stop();
  }

  void stop() {
    generation++;
    if (mounted && running) setState(() => running = false);
  }

  @override
  void dispose() {
    generation++;
    worker.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> scan() async {
    if (running || inflight || exhausted || c.busy.value ||
        Get.find<LocalAnalysisService>().running.value || !c.ready.value ||
        !c.permission.value.hasAccess) {
      return;
    }
    final token = ++generation;
    final revision = c.revision.value;
    setState(() { running = true; inflight = true; });
    try {
      final rows = await c.repository.db.rawQuery('''
        SELECT m.* FROM media_assets m JOIN analysis_features a
          ON m.id=a.id AND m.modified=a.modified
        WHERE m.visible=1 AND m.type=1 AND m.state='unreviewed' AND a.screenshot=1
        ORDER BY m.created DESC,m.id LIMIT 30 OFFSET ?
      ''', [offset]);
      if (!mounted || generation != token) return;
      for (final row in rows) {
        if (!mounted || generation != token || revision != c.revision.value ||
            !c.ready.value || !c.permission.value.hasAccess) {
          break;
        }
        final item = MediaRecord(row);
        String? category;
        try {
          final bytes = await const MethodChannel('swipe_clean/device')
              .invokeMethod<Uint8List>('localThumbnail', {'id': item.id, 'size': 1080});
          if (bytes != null && mounted && generation == token) {
            final text = await SystemBridge.channel.invokeMethod<String>(
              'recognizeText',
              {'bytes': bytes, 'language': Get.locale?.languageCode ?? 'en'},
            );
            if (text != null) category = screenshotCategory(text);
          }
        } catch (_) {}
        if (!mounted || generation != token || revision != c.revision.value) break;
        if (category != null && rememberCategories) await smartTools.setCategory(item,category);
        if (!mounted || generation != token || revision != c.revision.value) break;
        setState(() {
          offset++;
          processed++;
          if (category == null) {
            unavailable++;
          } else {
            groups.putIfAbsent(category, () => []).add(item);
          }
        });
      }
      if (mounted && generation == token && revision == c.revision.value &&
          rows.length < 30) {
        setState(() => exhausted = true);
      }
    } catch (_) {
      if (mounted && generation == token) Get.snackbar('appName'.tr, 'loadError'.tr);
    } finally {
      if (mounted) {
        setState(() {
          inflight = false;
          if (generation == token) running = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('routineSmart'.tr)),
    body: Obx(() {
      if (!c.ready.value || !c.permission.value.hasAccess) {
        return CleanEmptyState(icon: Icons.lock_outline, title: 'permission'.tr);
      }
      return ListView(
        padding: UiSpace.page,
        children: [
          Text('routineOcrNotice'.tr),
          SwitchListTile(title:Text('rememberOcrCategories'.tr),value:rememberCategories,onChanged:running||inflight?null:(v)=>setState(()=>rememberCategories=v)),
          TextButton(onPressed:running||inflight?null:() async { try { await smartTools.clearCategories(); if(mounted) Get.snackbar('appName'.tr,'ocrCleared'.tr); } catch (_) { if(mounted) Get.snackbar('appName'.tr,'ocrClearFailed'.tr); } },child:Text('clearOcrCategories'.tr)),
          const SizedBox(height: UiSpace.sm),
          FilledButton.icon(
            onPressed: running ? stop : (exhausted || inflight || Get.find<LocalAnalysisService>().running.value) ? null : scan,
            icon: Icon(running ? Icons.stop_circle_outlined : Icons.text_snippet_outlined),
            label: Text((running ? 'pauseAnalysis' : 'routineOcrBatch').tr),
          ),
          if (running) const LinearProgressIndicator(),
          Text('${'reviewed'.tr}: $processed · ${'skipped'.tr}: $unavailable'),
          for (final entry in groups.entries)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: CleanPanel(
                onTap: running || c.busy.value ? null : () async {
                  // 현재 접근 가능한 같은 버전의 사진만 정리 화면에 인계한다.
                  final ids = <String>[];
                  for (final item in entry.value.take(500)) {
                    final current = await c.repository.db.query('media_assets',
                      columns: ['id'],
                      where: "id=? AND visible=1 AND state='unreviewed' AND modified=?",
                      whereArgs: [item.id, item.data['modified']]);
                    if (current.isNotEmpty) ids.add(item.id);
                  }
                  if (!mounted || !c.ready.value || !c.permission.value.hasAccess) return;
                  if (ids.isEmpty) {
                    Get.snackbar('appName'.tr, 'routineNoItems'.tr);
                  } else {
                    await Get.to(() => SwipePage(ids: ids, title: ('ocr_${entry.key}').tr));
                  }
                },
                child: Row(children: [
                  SizedBox(width: 52, height: 52, child: MediaThumbnail(entry.value.first.id)),
                  const SizedBox(width: UiSpace.md),
                  Expanded(child: Text(('ocr_${entry.key}').tr)),
                  Text('${entry.value.length}'),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            ),
        ],
      );
    }),
  );
}
