import 'package:flutter/material.dart';

import '../../core/theme/app_space.dart';
import '../../core/theme/app_typography.dart';

/// Единый контракт формы: постоянный заголовок над полем, единицы — внутри.
class AppField extends StatelessWidget {
  const AppField({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label,
              style: AppTypography.label
                  .copyWith(color: Palette.of(context).ink)),
          const SizedBox(height: Space.x2),
          child,
        ],
      );
}

/// Заметное, но неблокирующее предупреждение с доступной текстовой подписью.
class AppWarningCallout extends StatelessWidget {
  const AppWarningCallout({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(Space.x3),
        decoration: BoxDecoration(
          color: p.warningSoft,
          border: Border.all(color: p.warning.withOpacity(.55)),
          borderRadius: Radii.fieldAll,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_rounded,
                color: p.warning, size: IconSizes.lg),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Text(text,
                  style: AppTypography.bodySm.copyWith(color: p.warning)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Общий порядок действий шторок: отмена слева, позитивное действие справа;
/// на узком экране — основное сверху. Disabled задаётся самим onPressed: null.
class AppSheetActions extends StatelessWidget {
  const AppSheetActions({super.key, required this.primary, this.secondary});

  final Widget primary;
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    if (secondary == null) return primary;
    if (AppLayout.shouldStackActions(MediaQuery.sizeOf(context).width,
        MediaQuery.textScalerOf(context).scale(1))) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [primary, const SizedBox(height: Space.x2), secondary!],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [secondary!, const SizedBox(width: Space.x2), Expanded(child: primary)],
      ),
    );
  }
}
