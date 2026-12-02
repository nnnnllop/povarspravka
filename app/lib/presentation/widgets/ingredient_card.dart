import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import '../../core/calculation/calculation_engine.dart';
import '../../core/calculation/loss_table.dart';
import '../../core/calculation/models/heat_process.dart';
import '../../core/calculation/models/ingredient.dart';
import '../../core/theme/app_space.dart';
import '../../core/theme/app_typography.dart';
import 'app_buttons.dart';
import 'readable_layout.dart';

/// Строка потерь ингредиента в блюде со способом [dishProcess]:
/// «Потери: мясо · варка — Б 10 %, Ж 25 %, У 0 %».
///
/// Числа — из [LossTable.lossFor] (источники — `docs/COEFFICIENT_SOURCES.md`);
/// «(вручную)» — группа или способ заданы поваром, «оценка» — значение
/// не подтверждено таблицей источника (список UNVERIFIED).
String lossLabelFor(Ingredient ing, HeatProcess dishProcess) {
  final group = ing.lossGroup;
  final process = ing.processIn(dishProcess);
  final loss = LossTable.lossFor(group, process);
  final g = '${group.label}${ing.groupOverride != null ? ' (вручную)' : ''}';
  final p =
      '${process.label}${ing.processOverride != null ? ' (вручную)' : ''}';
  final none = loss.protein == 0 && loss.fat == 0 && loss.carbs == 0;
  final numbers = none
      ? 'нет'
      : 'Б ${CalculationEngine.formatGrams(loss.protein)} %, '
          'Ж ${CalculationEngine.formatGrams(loss.fat)} %, '
          'У ${CalculationEngine.formatGrams(loss.carbs)} %'
          '${loss.isVerified ? '' : ' (оценка)'}';
  return 'Потери: $g · $p — $numbers';
}

/// Чистая строка потерь для карточки ингредиента без повторяющегося префикса
/// «Потери:».
String ingredientLossDisplayText(Ingredient ing, HeatProcess dishProcess) =>
    lossLabelFor(ing, dishProcess).replaceFirst(RegExp(r'^Потери:\s*'), '');

/// Карточка ингредиента (компактная табличная вёрстка по UX/UI-разбору).
///
/// Строка 1: название слева + калорийность справа (`tabular-nums`).
/// Строка 2: нетто + (при отходах) брутто и процент отходов в одну строку.
/// Строка 3: 3 выровненные колонки Б/Ж/У (2 знака после запятой) без серых
/// разделителей и с приглушением нулей (для воды/нулевых — «Без БЖУ»).
class IngredientCard extends StatelessWidget {
  final int index;
  final Ingredient ingredient;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  /// Индекс в `ReorderableListView` — включает явную ручку перетаскивания.
  final int? dragHandleIndex;

  /// Флаги сгруппированного списка (скругления на первой/последней строке).
  final bool isFirst;
  final bool isLast;

  /// Отключить внешний нижний отступ (когда отступ задаёт обёртка [SwipeDeleteTile]).
  final bool omitOuterMargin;

  const IngredientCard({
    super.key,
    required this.index,
    required this.ingredient,
    required this.onTap,
    required this.onDelete,
    this.dragHandleIndex,
    this.lossLabel,
    this.onLossTap,
    this.isFirst = true,
    this.isLast = true,
    this.omitOuterMargin = false,
  });

  /// Строка потерь нового расчёта (таблица потерь по группам продуктов).
  /// `null` — старый расчёт (legacy), строки нет.
  final String? lossLabel;

  /// Выбор группы и способа обработки ингредиента (тап по [lossLabel]).
  final VoidCallback? onLossTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final ing = ingredient;
    final media = MediaQuery.sizeOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stackHeader = textScale >= 1.6 || AppLayout.isNarrow(media.width);
    final wrapMacros = textScale >= 1.45 || media.width < 340;

    final netGramsStr = _orDash(() => UiFormat.netGrams(
        ing.netGramsRounded, ing.product.wastePct));
    final grossGramsStr = UiFormat.grams(ing.weightGrams);
    final showGross = ing.isGross && ing.product.wastePct > 0;
    final wastePctStr =
        CalculationEngine.formatWastePercent(ing.product.wastePct);
    final cleanLossLabel =
        lossLabel?.replaceFirst(RegExp(r'^Потери:\s*'), '').trim();

    double? tryVal(double Function() fn) {
      try {
        final v = fn();
        return v.isFinite ? v : null;
      } on ArgumentError {
        return null;
      }
    }

    final protVal = tryVal(() => ing.proteinInDish);
    final fatVal = tryVal(() => ing.fatInDish);
    final carbsVal = tryVal(() => ing.carbsInDish);
    final kcalVal = tryVal(() => ing.blankKcalInDish);
    final isAllZero = protVal != null &&
        fatVal != null &&
        carbsVal != null &&
        kcalVal != null &&
        protVal == 0 &&
        fatVal == 0 &&
        carbsVal == 0 &&
        kcalVal == 0;

    final kcalDisplay = kcalVal == null
        ? '—\u00A0ккал'
        : '${CalculationEngine.formatKcal(kcalVal)}\u00A0ккал';
    final kcalDimmed = kcalVal != null && kcalVal == 0;

    final weightStyle = AppTypography.caption.copyWith(color: p.inkSecondary);
    final lossStyle = AppTypography.caption.copyWith(color: p.inkSecondary);
    final lossParts = cleanLossLabel == null
        ? const <String>[]
        : _lossAtoms(cleanLossLabel).toList();
    final nameStyle =
        AppTypography.body.copyWith(color: p.ink, fontWeight: FontWeight.w600);
    final kcalStyle = AppTypography.numSm.copyWith(
      color: kcalDimmed ? p.inkMuted.withOpacity(0.55) : p.ink,
      fontWeight: kcalDimmed ? FontWeight.w500 : FontWeight.w700,
    );

    final rowRadius = BorderRadius.vertical(
      top: Radius.circular(isFirst ? Radii.card : 0),
      bottom: Radius.circular(isLast ? Radii.card : 0),
    );

    final dragHandle = dragHandleIndex != null
        ? ReorderableDragStartListener(
            index: dragHandleIndex!,
            child: Semantics(
              label: 'Перетащить ингредиент',
              child: Padding(
                padding: const EdgeInsets.only(right: Space.x2),
                child: Icon(
                  Icons.drag_indicator_rounded,
                  size: IconSizes.md,
                  color: p.accent,
                ),
              ),
            ),
          )
        : null;

    final nameWidget = LayoutBuilder(builder: (context, constraints) {
      return Text(
        balancedName(context, ing.product.name, nameStyle, constraints.maxWidth),
        semanticsLabel: ing.product.name,
        key: ValueKey('ingredient-name-${ing.id}'),
        style: nameStyle,
      );
    });

    final kcalText = Text(
      kcalDisplay,
      key: ValueKey('ingredient-kcal-${ing.id}'),
      style: kcalStyle,
      maxLines: 1,
      softWrap: false,
    );

    final macroCells = <Widget>[
      InlineMacroCell(
        type: NutrientType.protein,
        value: protVal == null ? '—' : CalculationEngine.formatMacro(protVal),
        compact: true,
        unit: 'г',
        dimmed: protVal != null && protVal == 0,
      ),
      InlineMacroCell(
        type: NutrientType.fat,
        value: fatVal == null ? '—' : CalculationEngine.formatMacro(fatVal),
        compact: true,
        unit: 'г',
        dimmed: fatVal != null && fatVal == 0,
      ),
      InlineMacroCell(
        type: NutrientType.carbs,
        value: carbsVal == null ? '—' : CalculationEngine.formatMacro(carbsVal),
        compact: true,
        unit: 'г',
        dimmed: carbsVal != null && carbsVal == 0,
      ),
    ];

    return Semantics(
      customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
        const CustomSemanticsAction(label: 'Удалить ингредиент'): onDelete,
      },
      child: Container(
        margin: EdgeInsets.only(bottom: (!omitOuterMargin && isLast) ? Space.x2 : 0),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: rowRadius,
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x3,
                    Space.x4,
                    cleanLossLabel != null ? Space.x1 : Space.x3,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Строка 1: название + ккал в одной паре (без пустого разрыва под заголовком).
                      if (stackHeader)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              key: ValueKey('ingredient-name-row-${ing.id}'),
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                if (dragHandle != null) dragHandle,
                                Expanded(child: nameWidget),
                              ],
                            ),
                            const SizedBox(height: Space.x1),
                            kcalText,
                          ],
                        )
                      else
                        Row(
                          key: ValueKey('ingredient-name-row-${ing.id}'),
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (dragHandle != null) dragHandle,
                            Expanded(child: nameWidget),
                            const SizedBox(width: Space.x2),
                            kcalText,
                          ],
                        ),
                      const SizedBox(height: Space.x1),
                      // Строка 2: спокойная объединённая строка веса и отходов.
                      if (showGross)
                        AtomicReadouts(
                          [
                            'Нетто $netGramsStr\u00A0г',
                            'брутто\u00A0$grossGramsStr\u00A0г (−$wastePctStr\u00A0%)',
                          ],
                          style: weightStyle,
                          runSpacing: Space.x1,
                        )
                      else
                        Text(
                          'Нетто $netGramsStr\u00A0г',
                          style: weightStyle,
                        ),
                      const SizedBox(height: Space.x1),
                      // Строка 3: табличные колонки Б/Ж/У (2 знака) без серых точек, либо «Без БЖУ».
                      if (isAllZero)
                        Text(
                          'Без БЖУ',
                          key: ValueKey('ingredient-zero-macros-${ing.id}'),
                          style: AppTypography.caption.copyWith(
                            color: p.inkMuted.withOpacity(0.65),
                          ),
                        )
                      else if (wrapMacros)
                        Wrap(
                          spacing: Space.x3,
                          runSpacing: Space.x1,
                          children: macroCells,
                        )
                      else
                        Row(
                          children: [
                            Expanded(child: macroCells[0]),
                            Expanded(child: macroCells[1]),
                            Expanded(child: macroCells[2]),
                          ],
                        ),
                    ],
                  ),
                ),
                if (cleanLossLabel != null)
                  InkWell(
                    key: ValueKey('loss-${ing.id}'),
                    onTap: onLossTap,
                    child: ConstrainedBox(
                      constraints:
                          const BoxConstraints(minHeight: kMinTapTarget),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          Space.x4,
                          Space.x1,
                          Space.x4,
                          Space.x2,
                        ),
                        child: Semantics(
                          label: cleanLossLabel,
                          excludeSemantics: true,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              FirstLineIconText(
                                icon: Icon(Icons.local_fire_department_outlined,
                                    size: IconSizes.xs, color: p.accent),
                                text: lossParts.first,
                                style: lossStyle,
                                gap: Space.x1,
                                trailing: Icon(Icons.chevron_right_rounded,
                                    size: IconSizes.xs, color: p.inkMuted),
                              ),
                              if (lossParts.length > 1)
                                Padding(
                                  padding: const EdgeInsets.only(
                                      left: IconSizes.xs + Space.x1),
                                  child: AtomicReadouts(lossParts.sublist(1),
                                      style: lossStyle),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!isLast)
                  Container(
                    height: 1,
                    margin: const EdgeInsets.only(left: Space.x4),
                    color: p.divider,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Keep each nutrient, value and unit together in the loss action.
Iterable<String> _lossAtoms(String label) sync* {
  final sections = label.split(' — ');
  yield sections.first.replaceAll(' (вручную)', '\u00A0(вручную)');
  if (sections.length < 2) return;
  final values = sections.last;
  const estimate = ' (оценка)';
  final hasEstimate = values.endsWith(estimate);
  final numbers = hasEstimate
      ? values.substring(0, values.length - estimate.length)
      : values;
  for (final part in numbers.split(', ')) {
    yield part.replaceAll(' ', '\u00A0');
  }
  if (hasEstimate) yield '(оценка)';
}

/// Значение из сохранённого документа, которое отвергает валидатор
/// (например, отход 100 %), печатается как «—»: карточка не роняет экран,
/// а причину показывает баннер ошибки расчёта.
String _orDash(String Function() format) {
  try {
    return format();
  } on ArgumentError {
    return '—';
  }
}
