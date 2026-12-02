import 'package:flutter/material.dart';
import '../../core/calculation/calculation_engine.dart';
import '../../core/calculation/calculation_math.dart';
import '../../core/calculation/models/calculation_result.dart';
import '../../core/theme/app_space.dart';
import '../../core/theme/app_typography.dart';
import 'readable_layout.dart';

/// Мягкое неблокирующее предупреждение (A3-INPUT-01), когда указанный выход
/// меньше массы Б/Ж/У после тепловой обработки и расчёт на 100 г превысил 100 г.
class YieldDensityWarning extends StatelessWidget {
  final CalculationResult result;

  const YieldDensityWarning({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final cookedMacroMass = CalculationMath.sumRounded(
      [result.cookedProtein, result.cookedFat, result.cookedCarbs],
      2,
    );
    return Container(
      padding: const EdgeInsets.all(Space.x3),
      decoration: BoxDecoration(
        color: p.warningSoft,
        borderRadius: Radii.fieldAll,
      ),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: Space.x1),
        shape: const Border(),
        collapsedShape: const Border(),
        title: FirstLineIconText(
          icon: Icon(Icons.warning_amber_rounded,
              size: IconSizes.btn, color: p.warning),
          text: 'Выход меньше массы БЖУ',
          style: AppTypography.label.copyWith(color: p.warning),
        ),
        subtitle: Text(
          'Выход ${CalculationEngine.formatGrams(result.yieldGrams)}\u00A0г · БЖУ ${CalculationEngine.formatMacro(cookedMacroMass)}\u00A0г',
          style: AppTypography.caption.copyWith(color: p.inkSecondary),
        ),
        children: [
          Text(
            'Значения на 100\u00A0г превышают 100\u00A0г. Вес сохранён как введено. Проверьте вес готового блюда.',
            style: AppTypography.bodySm.copyWith(color: p.ink),
          ),
        ],
      ),
    );
  }
}
