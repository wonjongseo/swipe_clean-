import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

enum SwipeAction { keep, pendingDeletion, favorite }

/// 실제 화면의 중앙선과 손가락의 마지막 위치로 좌우 분류를 결정한다.
/// 세로 이동량과 스와이프 각도, 속도에는 제한을 두지 않는다.
class SwipeMotion {
  static const double minimumHorizontalTravel = 10;

  static SwipeAction? resolve(
    Offset travel,
    double releaseX,
    double screenWidth,
  ) {
    // 탭, 순수 세로 스크롤, 미세한 떨림은 분류하지 않는다.
    if (travel.dx.abs() < minimumHorizontalTravel || screenWidth <= 0) {
      return null;
    }
    final center = screenWidth / 2;
    if (releaseX < center) return SwipeAction.pendingDeletion;
    if (releaseX > center) return SwipeAction.keep;
    return null;
  }
}

/// 제스처 및 애니메이션을 정리 페이지의 통계/메타데이터에서 분리한다.
class SwipeGestureCard extends StatefulWidget {
  const SwipeGestureCard({
    super.key,
    required this.enabled,
    required this.onDecision,
    required this.onInteractionChanged,
    required this.onTap,
    required this.child,
    this.nextCard,
  });

  final bool enabled;
  final Future<void> Function(SwipeAction) onDecision;
  final ValueChanged<bool> onInteractionChanged;
  final VoidCallback onTap;
  final Widget child;
  final Widget? nextCard;

  @override
  State<SwipeGestureCard> createState() => _SwipeGestureCardState();
}

class _SwipeGestureCardState extends State<SwipeGestureCard>
    with SingleTickerProviderStateMixin {
  final _offset = ValueNotifier<Offset>(Offset.zero);
  late final AnimationController _animation;
  Offset _from = Offset.zero;
  Offset _target = Offset.zero;
  Offset _travel = Offset.zero;
  Offset _startGlobal = Offset.zero;
  double _lastGlobalX = 0;
  int? _pointer;
  static const double _dragSlop = 4;
  SwipeAction? _settlingAction;
  bool _dragging = false;
  bool _settling = false;
  bool _active = false;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(vsync: this)
      ..addListener(() {
        _offset.value = Offset.lerp(
          _from,
          _target,
          Curves.easeOutCubic.transform(_animation.value),
        )!;
      });
  }

  void _setActive(bool active) {
    if (_active == active) return;
    _active = active;
    widget.onInteractionChanged(active);
  }

  void _pointerDown(PointerDownEvent event) {
    if (!widget.enabled || _settling || _dragging || _pointer != null ||
        (event.buttons & kPrimaryButton) == 0) {
      return;
    }
    _pointer = event.pointer;
    _startGlobal = event.position;
    _lastGlobalX = event.position.dx;
    _travel = Offset.zero;
    _settlingAction = null;
  }

  void _pointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer || !widget.enabled || _settling) return;
    // Raw pointer positions are logical coordinates in the Flutter view.
    // Do not derive the endpoint from a recognizer's accumulated drag delta
    // or from the translated/rotated card.
    final travel = event.position - _startGlobal;
    _lastGlobalX = event.position.dx;
    _travel = travel;
    if (!_dragging) {
      if (travel.distance < _dragSlop) return;
      _dragging = true;
      _animation.stop();
      _setActive(true);
    }
    _offset.value = travel;
  }

  void _pointerUp(
    PointerUpEvent event, double screenWidth, double width, double height,
  ) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    final travel = event.position - _startGlobal;
    _lastGlobalX = event.position.dx;
    _travel = travel;
    if (!_dragging) {
      // A quick movement may finish between pointer-move events.
      if (travel.distance >= _dragSlop && widget.enabled && !_settling) {
        _dragging = true;
        _setActive(true);
      } else {
        if (widget.enabled && !_settling && travel.distance < _dragSlop) {
          widget.onTap();
        }
        return;
      }
    }
    _offset.value = travel;
    unawaited(_finish(
      widget.enabled
          ? SwipeMotion.resolve(travel, event.position.dx, screenWidth)
          : null,
      width,
      height,
    ));
  }

  void _pointerCancel(PointerCancelEvent event, double width, double height) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    if (_dragging && !_settling) {
      unawaited(_finish(null, width, height));
    }
  }

  @override
  void didUpdateWidget(covariant SwipeGestureCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled) {
      _pointer = null;
      if (_dragging && !_settling) {
        // Parent rebuilds (e.g. permission changes) must not commit a gesture.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _dragging && !_settling) {
            unawaited(_finish(null, 0, 0));
          }
        });
      }
    }
  }

  Future<void> _animateTo(Offset target, Duration duration) async {
    _from = _offset.value;
    _target = target;
    _animation.duration = duration;
    try {
      await _animation.forward(from: 0).orCancel;
    } on TickerCanceled {
      // 화면을 이탈했거나 애니메이션이 종료되었다.
    }
  }

  Future<void> _finish(
    SwipeAction? action,
    double width,
    double height,
  ) async {
    if (!_dragging || _settling) return;
    _dragging = false;
    _settling = true;
    _settlingAction = action;
    try {
      if (action != null && widget.enabled) {
        final target = switch (action) {
          SwipeAction.keep => Offset(width * 1.12, _travel.dy * 0.5),
          SwipeAction.pendingDeletion =>
            Offset(-width * 1.12, _travel.dy * 0.5),
          SwipeAction.favorite => Offset(_travel.dx * 0.5, -height * 1.12),
        };
        // 성공 동작은 짧게 화면 밖으로 이동시키고 분류를 한 번만 저장한다.
        await _animateTo(target, const Duration(milliseconds: 90));
        if (mounted && widget.enabled) await widget.onDecision(action);
      } else {
        await _animateTo(Offset.zero, const Duration(milliseconds: 125));
      }
    } finally {
      if (mounted) {
        _travel = Offset.zero;
        _settling = false;
        _settlingAction = null;
        _offset.value = Offset.zero;
        _setActive(false);
      }
    }
  }

  @override
  void dispose() {
    if (_active) {
      // 권한 변경 등으로 카드가 제거될 때 부모의 드래그 잠금도 해제한다.
      final callback = widget.onInteractionChanged;
      WidgetsBinding.instance.addPostFrameCallback((_) => callback(false));
    }
    _animation.dispose();
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final height = constraints.maxHeight;
      // PointerEvent.position and the view width use the same logical coordinate system.
      final view = View.of(context);
      final screenWidth = view.physicalSize.width / view.devicePixelRatio;
      final next = widget.nextCard;
      // 회전/이동 중 사진이 위아래 조작 영역을 가리지 않도록
      // 고정된 사진 영역 전체에서 자른다. 정지 상태의 모서리는 잘리지 않는다.
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.hardEdge,
          children: [
            if (next != null)
              IgnorePointer(
                child: ExcludeSemantics(
                  child: RepaintBoundary(child: next),
                ),
              ),
            // 이동하는 이미지가 아닌 카드의 고정 영역이 터치 입력을 받는다.
            Listener(
              key: const ValueKey('swipe-gesture-surface'),
              behavior: HitTestBehavior.opaque,
              onPointerDown: _pointerDown,
              onPointerMove: _pointerMove,
              onPointerUp: (event) => _pointerUp(event, screenWidth, width, height),
              onPointerCancel: (event) => _pointerCancel(event, width, height),
              child: Semantics(
                button: widget.enabled,
                onTap: widget.enabled
                    ? () {
                        if (!_settling && !_dragging && _pointer == null) {
                          widget.onTap();
                        }
                      }
                    : null,
                child: ValueListenableBuilder<Offset>(
                  valueListenable: _offset,
                  // 이 이미지와 FutureBuilder는 매 프레임 다시 빌드하지 않는다.
                  child: RepaintBoundary(child: widget.child),
                  builder: (context, offset, photo) {
                    // 미리보기와 확정 판정은 동일한 화면 중심선 기준을 사용한다.
                    final action = _settling
                        ? _settlingAction
                        : SwipeMotion.resolve(
                            _travel,
                            _lastGlobalX,
                            screenWidth,
                          );
                    final rotation = (offset.dx / 2200)
                        .clamp(-0.12, 0.12)
                        .toDouble();
                    return Transform.translate(
                      offset: offset,
                      transformHitTests: false,
                      child: Transform.rotate(
                        angle: rotation,
                        transformHitTests: false,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            photo!,
                            if (action != null)
                              Positioned(
                                top: 16,
                                left: 12,
                                right: 12,
                                child: Center(
                                  child: _SwipeLabel(action: action),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _SwipeLabel extends StatelessWidget {
  const _SwipeLabel({required this.action});
  final SwipeAction action;

  @override
  Widget build(BuildContext context) {
    final (label, icon, color) = switch (action) {
      SwipeAction.keep => ('keep', Icons.check, Colors.green.shade700),
      SwipeAction.pendingDeletion =>
        ('pending', Icons.delete_outline, Colors.red.shade700),
      SwipeAction.favorite =>
        ('favorite', Icons.star_rounded, Colors.amber.shade800),
    };
    return Chip(
      backgroundColor: color,
      side: BorderSide.none,
      avatar: Icon(icon, color: Colors.white),
      label: Text(
        label.tr,
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
      ),
    );
  }
}
