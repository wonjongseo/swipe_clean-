import 'package:flutter/material.dart';
import '../../../core/theme/ui_spacing.dart';

/// 기존 상하 조작 순서를 유지하고 가운데 사진에 남은 공간 전체를 할당한다.
/// SafeArea는 호출 화면에서 적용하므로 사진만 안전 영역의 가로폭을 사용한다.
class SwipeReviewLayout extends StatelessWidget {
  const SwipeReviewLayout({
    super.key,
    required this.header,
    required this.photo,
    this.details,
    required this.filmstrip,
    required this.decisions,
    required this.hint,
  });

  final Widget header;
  final Widget photo;
  final Widget? details;
  final Widget filmstrip;
  final Widget decisions;
  final Widget hint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 2, bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: UiSpace.lg),
          child: header,
        ),
        const SizedBox(height: 4),
        Expanded(child: photo),
        if (details != null) ...[
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: UiSpace.lg),
            child: details!,
          ),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: UiSpace.lg),
          child: filmstrip,
        ),
        const SizedBox(height: 3),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: UiSpace.lg),
          child: decisions,
        ),
        const SizedBox(height: 3),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: UiSpace.lg),
          child: hint,
        ),
      ],
    ),
  );
}
