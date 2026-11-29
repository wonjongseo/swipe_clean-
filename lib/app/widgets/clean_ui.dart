import 'package:flutter/material.dart';

/// 화면마다 달라지던 여백과 테두리를 한 컴포넌트로 통일한다.
class CleanPanel extends StatelessWidget {
  const CleanPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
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
    padding: const EdgeInsets.only(top: 8, bottom: 12),
    child: Row(
      children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
        if (trailing != null) trailing!,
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
