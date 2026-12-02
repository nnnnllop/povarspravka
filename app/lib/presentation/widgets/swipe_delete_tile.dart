import 'package:flutter/material.dart';

import '../../core/theme/app_haptics.dart';
import '../../core/theme/app_space.dart';
import '../../core/theme/app_typography.dart';

/// Плавное свайп-раскрытие кнопки удаления («сдвинуть влево → нажать на корзину»).
///
/// В отличие от [Dismissible], никогда не удаляет элемент случайным смахиванием:
/// жест ограничен шириной [actionWidth] и фиксирует кнопку корзины справа,
/// удаление происходит только по явному нажатию на корзину.
class SwipeDeleteTile extends StatefulWidget {
  final String itemId;
  final Widget child;
  final VoidCallback onDelete;
  final bool enabled;
  final bool isOpen;
  final ValueChanged<bool>? onOpenChanged;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry margin;
  final double actionWidth;

  const SwipeDeleteTile({
    super.key,
    required this.itemId,
    required this.child,
    required this.onDelete,
    this.enabled = true,
    this.isOpen = false,
    this.onOpenChanged,
    this.borderRadius = BorderRadius.zero,
    this.margin = EdgeInsets.zero,
    this.actionWidth = 84,
  });

  @override
  State<SwipeDeleteTile> createState() => _SwipeDeleteTileState();
}

class _SwipeDeleteTileState extends State<SwipeDeleteTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: Motion.fast,
      value: widget.isOpen && widget.enabled ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant SwipeDeleteTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _ctrl.value > 0) {
      _animateTo(0.0, notify: false);
    } else if (widget.isOpen != oldWidget.isOpen) {
      _animateTo(widget.isOpen && widget.enabled ? 1.0 : 0.0, notify: false);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _animateTo(double target, {required bool notify}) {
    final nextOpen = target >= 0.5;
    _ctrl.animateTo(
      target,
      duration: Motion.fast,
      curve: Motion.ease,
    );
    if (notify && nextOpen != widget.isOpen) {
      widget.onOpenChanged?.call(nextOpen);
    }
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!widget.enabled) return;
    final delta = -(details.primaryDelta ?? 0.0) / widget.actionWidth;
    final next = (_ctrl.value + delta).clamp(0.0, 1.0);
    _ctrl.value = next;
  }

  void _onDragEnd(DragEndDetails details) {
    if (!widget.enabled) return;
    final vx = details.primaryVelocity ?? 0.0;
    final shouldOpen = vx < -250 || (vx <= 250 && _ctrl.value >= 0.35);
    if (shouldOpen && !widget.isOpen) {
      AppHaptics.toggle();
    }
    _animateTo(shouldOpen ? 1.0 : 0.0, notify: true);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);

    return Container(
      margin: widget.margin,
      child: ClipRRect(
        borderRadius: widget.borderRadius,
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(color: p.dangerSoft),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    width: widget.actionWidth,
                    height: double.infinity,
                    child: Material(
                      color: p.dangerSoft,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: ValueKey('swipe-delete-${widget.itemId}'),
                        onTap: () {
                          AppHaptics.commit();
                          widget.onOpenChanged?.call(false);
                          widget.onDelete();
                        },
                        child: Semantics(
                          button: true,
                          label: 'Удалить ингредиент',
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Space.x1,
                            ),
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.delete_outline_rounded,
                                      size: IconSizes.lg,
                                      color: p.danger,
                                    ),
                                    const SizedBox(height: Space.x1),
                                    Text(
                                      'Удалить',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.caption.copyWith(
                                        color: p.danger,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            AnimatedBuilder(
              animation: _ctrl,
              builder: (context, child) {
                final dx = -_ctrl.value * widget.actionWidth;
                final revealed = _ctrl.value > 0.05;
                return Transform.translate(
                  offset: Offset(dx, 0),
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragUpdate:
                        widget.enabled ? _onDragUpdate : null,
                    onHorizontalDragEnd: widget.enabled ? _onDragEnd : null,
                    onTap: revealed
                        ? () => _animateTo(0.0, notify: true)
                        : null,
                    child: AbsorbPointer(
                      absorbing: revealed,
                      child: child,
                    ),
                  ),
                );
              },
              child: widget.child,
            ),
          ],
        ),
      ),
    );
  }
}
