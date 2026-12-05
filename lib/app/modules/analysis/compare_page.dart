import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../data/models/media_record.dart';
import '../../widgets/clean_ui.dart';
import '../../widgets/media_thumbnail.dart';
import '../home/controllers/library_controller.dart';
import '../swipe/views/preview_page.dart';

/// 현재 불러온 그룹의 사진 두 장을 로컬 썸네일로 비교한다.
class ComparePage extends StatefulWidget {
  const ComparePage({
    super.key, required this.items, required this.recommended, required this.revision,
  });
  final List<MediaRecord> items;
  final String? recommended;
  final int revision;

  @override
  State<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends State<ComparePage> {
  final c = Get.find<LibraryController>();
  late int left, right;

  @override
  void initState() {
    super.initState();
    final recommendedIndex = widget.items.indexWhere((a) => a.id == widget.recommended);
    left = recommendedIndex < 0 ? 0 : recommendedIndex;
    right = left == 0 ? 1 : 0;
  }

  Widget _photo(int index, bool first) {
    final item = widget.items[index];
    return Column(children: [
      CleanDropdown<int>(
        value: index, items: [
          for (var i = 0; i < widget.items.length; i++)
            DropdownMenuItem(
              value: i,
              enabled: i != (first ? right : left),
              child: Text('${i + 1}${widget.items[i].id == widget.recommended ? " · ${'recommended'.tr}" : ""}',
                overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) {
          if (v == null || v == (first ? right : left)) return;
          setState(() {
            if (first) { left = v; } else { right = v; }
          });
        },
      ),
      const SizedBox(height: UiSpace.sm),
      Expanded(child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ColoredBox(
          color: const Color(0xff17211e),
          child: InteractiveViewer(
            key: ValueKey('${first ? "left" : "right"}:${item.id}'),
            minScale: 1, maxScale: 4,
            child: SizedBox.expand(child: MediaThumbnail(item.id, size: 1080, fit: BoxFit.contain)),
          ),
        ),
      )),
      const SizedBox(height: 8),
      Text('${item.data['width']} × ${item.data['height']}', textAlign: TextAlign.center),
      Text(item.bytes == null ? 'unknown'.tr : formatBytes(item.bytes),
        style: Get.textTheme.bodySmall, textAlign: TextAlign.center),
      if (item.favorite) const Icon(Icons.star_rounded, color: Colors.amber),
      if (item.id == widget.recommended)
        Text((item.data['recommendation_reason'] as String? ?? 'reasonQuality').tr,
          textAlign: TextAlign.center, style:Get.textTheme.bodySmall),
      if (item.data['sharpness'] is num)
        Text("${'analysisSharpness'.tr}: ${(item.data['sharpness'] as num).toStringAsFixed(1)}",style:Get.textTheme.bodySmall),
      IconButton(
        tooltip: 'preview'.tr,
        onPressed: () => Get.to(() => PreviewPage(item.id)),
        icon: const Icon(Icons.open_in_full_rounded),
      ),
      TextButton(
        onPressed: item.id == widget.recommended || item.data['protected'] == 1 ? null : () => Get.back(result: item.id),
        child: Text('selectForReview'.tr, textAlign: TextAlign.center),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('comparePhotos'.tr)),
    body: SafeArea(child: Obx(() {
      if (!c.ready.value || !c.permission.value.hasAccess || c.revision.value != widget.revision) {
        return CleanEmptyState(
          icon: Icons.info_outline, title: 'staleCandidates'.tr,
          action: FilledButton(onPressed: () => Get.back(), child: Text('confirm'.tr)),
        );
      }
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          Text('compareNotice'.tr, textAlign: TextAlign.center, style: Get.textTheme.bodySmall),
          const SizedBox(height: 8),
          Expanded(child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _photo(left, true)),
              const SizedBox(width: 8),
              Expanded(child: _photo(right, false)),
            ],
          )),
        ]),
      );
    })),
  );
}
