import 'package:flutter/material.dart';
import '../core/theme/ui_spacing.dart';
export '../core/theme/ui_spacing.dart';

/// 화면마다 달라지던 여백과 테두리를 한 컴포넌트로 통일한다.
class CleanPanel extends StatelessWidget {
  const CleanPanel({
    super.key,
    required this.child,
    this.padding = UiSpace.panel,
    this.onTap,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class CleanSectionTitle extends StatelessWidget {
  const CleanSectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: UiSpace.md),
    child: Row(
      children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
        ?trailing,
      ],
    ),
  );
}

class CleanIcon extends StatelessWidget {
  const CleanIcon(this.icon, {super.key, this.danger = false, this.size = 44});
  final IconData icon;
  final bool danger;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: danger ? colors.errorContainer : colors.primaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        icon,
        size: size * .49,
        color: danger ? colors.onErrorContainer : colors.onPrimaryContainer,
      ),
    );
  }
}

class CleanProgress extends StatelessWidget {
  const CleanProgress({super.key, required this.value, this.color, this.trackColor, this.height = 6});
  final double value;
  final Color? color, trackColor;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: LinearProgressIndicator(
      value: value.isFinite ? value.clamp(0.0, 1.0).toDouble() : 0,
      minHeight: height,
      color: color,
      backgroundColor: trackColor,
    ),
  );
}

class CleanEmptyState extends StatelessWidget {
  const CleanEmptyState({super.key, required this.icon, required this.title, this.subtitle, this.action});
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CleanIcon(icon, size: 80),
          const SizedBox(height: 18),
          Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
          if (subtitle != null) ...[
            const SizedBox(height: 8),
            Text(subtitle!, textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}

/// 좌측 삭제 후보, 우측 보존 버튼을 큰 터치 영역과 텍스트로 구분한다.
class CleanDecisionButton extends StatelessWidget {
  const CleanDecisionButton({
    super.key, required this.label, required this.icon, required this.onPressed,
    this.danger = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: danger ? c.errorContainer : c.primary,
            foregroundColor: danger ? c.onErrorContainer : c.onPrimary,
            minimumSize: const Size(0, 54),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 21),
              const SizedBox(width: 6),
              Flexible(child: Text(label, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
      ),
    );
  }
}


/// A bounded selection button and a scrollable, checked option sheet.
/// Returning an index distinguishes a null-valued choice from cancellation.
class CleanDropdown<T> extends StatelessWidget {
  const CleanDropdown({
    super.key, required this.value, required this.items,
    required this.onChanged, this.label, this.hint,
  });
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String? label;
  final Widget? hint;

  Future<void> _open(BuildContext context) async {
    final current = items.indexWhere((item) => item.value == value);
    final index = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final colors = theme.colorScheme;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * .72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (label != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      UiSpace.lg, 0, UiSpace.lg, UiSpace.md,
                    ),
                    child: Text(label!, style: theme.textTheme.titleLarge),
                  ),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(
                      UiSpace.md, 0, UiSpace.md, UiSpace.lg,
                    ),
                    itemCount: items.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: UiSpace.xs),
                    itemBuilder: (_, i) {
                      final item = items[i];
                      final selected = current == i;
                      final child = item.child;
                      return ListTile(
                        enabled: item.enabled,
                        selected: selected,
                        selectedTileColor: colors.primaryContainer,
                        selectedColor: colors.onPrimaryContainer,
                        title: child is Text && child.data != null
                            ? Text(child.data!)
                            : child,
                        trailing: selected
                            ? const Icon(Icons.check_rounded)
                            : const SizedBox(width: 24),
                        onTap: item.enabled
                            ? () => Navigator.of(sheetContext).pop(i)
                            : null,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!context.mounted || index == null) return;
    onChanged?.call(items[index].value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final index = items.indexWhere((item) => item.value == value);
    final selected = index >= 0 ? items[index].child : hint;
    final enabled = onChanged != null && items.any((item) => item.enabled);
    return SizedBox(
      width: double.infinity,
      child: Semantics(
        label: label,
        child: OutlinedButton(
          onPressed: enabled ? () => _open(context) : null,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, UiSpace.control),
            padding: const EdgeInsets.symmetric(
              horizontal: UiSpace.md, vertical: UiSpace.sm,
            ),
            backgroundColor: colors.surface,
            foregroundColor: colors.onSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(UiSpace.radius),
            ),
            textStyle: theme.textTheme.bodyMedium,
          ),
          child: Row(
            children: [
              Expanded(
                child: DefaultTextStyle.merge(
                  maxLines: 2, overflow: TextOverflow.ellipsis,
                  child: selected ?? const SizedBox.shrink(),
                ),
              ),
              const SizedBox(width: UiSpace.xs),
              const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}


/// Keep a visible, consistent gap between a progress label and its track.
class CleanProgressLabel extends StatelessWidget {
  const CleanProgressLabel({
    super.key, required this.label, required this.value, this.style,
  });
  final String label;
  final double value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: style),
      const SizedBox(height: UiSpace.sm),
      CleanProgress(value: value),
    ],
  );
}


class CleanToolTile extends StatelessWidget {
  const CleanToolTile({super.key, required this.icon, required this.title,
    required this.subtitle, required this.onTap});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => CleanPanel(
    onTap: onTap,
    child: Row(children: [
      CleanIcon(icon),
      const SizedBox(width: UiSpace.md),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: UiSpace.xs),
        Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      ])),
      const SizedBox(width: UiSpace.sm),
      const Icon(Icons.chevron_right_rounded),
    ]),
  );
}
