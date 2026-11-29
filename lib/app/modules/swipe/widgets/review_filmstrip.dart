import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../data/models/media_record.dart';
import '../../../widgets/media_thumbnail.dart';

/// 정리 카드 밖에 둔 독립적인 탐색 영역으로 스와이프 제스처와 충돌하지 않는다.
class ReviewFilmstrip extends StatelessWidget {
  const ReviewFilmstrip({
    super.key,
    required this.expanded,
    required this.enabled,
    required this.loading,
    required this.failed,
    required this.records,
    required this.currentId,
    required this.onToggle,
    required this.onShowAll,
    required this.onPreview,
  });

  final bool expanded, enabled, loading, failed;
  final List<MediaRecord> records;
  final String? currentId;
  final VoidCallback onToggle, onShowAll;
  final ValueChanged<MediaRecord> onPreview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(child: TextButton.icon(
            key: const ValueKey('review-filmstrip-toggle'),
            style: TextButton.styleFrom(alignment: Alignment.centerLeft),
            onPressed: enabled ? onToggle : null,
            icon: Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 18),
            label: Text('reviewBrowse'.tr, overflow: TextOverflow.ellipsis),
          )),
          TextButton(
            key: const ValueKey('review-history-open'),
            onPressed: enabled ? onShowAll : null,
            child: Text('reviewAll'.tr),
          ),
        ]),
        if (expanded)
          SizedBox(
            height: 76,
            child: loading && records.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : failed && records.isEmpty
                ? Center(child: Text('loadError'.tr, style: theme.textTheme.bodySmall))
                : records.isEmpty
                ? Center(child: Text('empty'.tr, style: theme.textTheme.bodySmall))
                : ListView.separated(
                    key: const ValueKey('review-filmstrip'),
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    itemCount: records.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, index) {
                      final item = records[records.length - 1 - index];
                      return SizedBox(
                        width: 64,
                        child: ReviewThumbnailTile(
                          key: ValueKey('strip-${item.id}'),
                          item: item,
                          isCurrent: item.id == currentId,
                          compact: true,
                          onTap: enabled ? () => onPreview(item) : null,
                        ),
                      );
                    },
                  ),
          ),
      ],
    );
  }
}

class ReviewThumbnailTile extends StatelessWidget {
  const ReviewThumbnailTile({
    super.key,
    required this.item,
    this.isCurrent = false,
    this.compact = false,
    this.onTap,
  });

  final MediaRecord item;
  final bool isCurrent, compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final state = item.state;
    final color = isCurrent
        ? colors.primary
        : state == ReviewState.pendingDeletion
        ? colors.error
        : state == ReviewState.kept
        ? colors.primary
        : colors.onSurfaceVariant;
    final label = isCurrent
        ? 'reviewCurrent'.tr
        : state == ReviewState.unreviewed
        ? 'reviewUpcoming'.tr
        : (state == ReviewState.kept ? 'keep' : 'pending').tr;
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Column(children: [
          Expanded(child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: color, width: isCurrent ? 2.5 : 1),
            ),
            child: Stack(fit: StackFit.expand, children: [
              MediaThumbnail(item.id, size: compact ? 160 : 360),
              if (item.type == 2)
                const Positioned(
                  bottom: 4, right: 4,
                  child: Icon(Icons.play_circle_fill, color: Colors.white, size: 18),
                ),
              if (item.favorite)
                const Positioned(
                  top: 3, left: 3,
                  child: Icon(Icons.star_rounded, color: Colors.amber, size: 16),
                ),
            ]),
          )),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color, fontWeight: FontWeight.w600,
            ),
          ),
        ]),
      ),
    );
  }
}
