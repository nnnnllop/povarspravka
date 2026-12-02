import 'dart:io' show FileSystemException;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;

import '../../core/calculation/calculation_engine.dart';
import '../../core/calculation/calculation_math.dart';
import '../../core/calculation/models/product.dart';
import '../../core/theme/app_space.dart';
import '../../core/theme/app_theme.dart';

export 'nutrient_chip.dart' show InlineMacroCell, NutrientChip, NutrientType;

/// Центрирует контент в колонке шириной не более [Space.maxWidth] (640 dp)
/// на планшетах и в альбомной ориентации.
class AppContentFrame extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const AppContentFrame({
    super.key,
    required this.child,
    this.maxWidth = Space.maxWidth,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Единый нижний док с SafeArea и ограничением ширины до [Space.maxWidth] —
/// либо плоский с 1 px разделителем, либо в виде парящей швейцарской капсулы
/// (`floating: true`).
class AppBottomBar extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final bool floating;

  const AppBottomBar({
    super.key,
    required this.child,
    this.padding,
    this.floating = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final hPad = Space.gutter(width);

    if (floating) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(hPad, Space.x1, hPad, Space.x2),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: Space.maxWidth),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: p.isDark ? p.raised : p.surface,
                  borderRadius: Radii.dockAll,
                  border: Border.all(
                    color: p.borderStatic.withOpacity(p.isDark ? 0.9 : 0.75),
                  ),
                  boxShadow: p.dockShadow,
                ),
                child: Padding(
                  padding: padding ?? const EdgeInsets.all(Space.x2),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.divider)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding:
              padding ??
              EdgeInsets.symmetric(horizontal: hPad, vertical: Space.x2),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: Space.maxWidth),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Унифицированный стиль [SegmentedButton] для всей дизайн-системы:
/// 48 dp минимальная высота, 1 px граница >= 3:1, активный сегмент — [Palette.accent],
/// неактивный — [Palette.sunken]. Единая точка правды с [AppTheme.segmentedStyle].
class AppSegmentedStyle {
  const AppSegmentedStyle._();

  static ButtonStyle of(Palette p, {bool compact = false}) =>
      AppTheme.segmentedStyle(p, compact: compact);
}

/// Лёгкий тактильный отклик нажатия (`scale: 0.97` за [Motion.fast]).
///
/// Использует [Listener], чтобы не конкурировать на арене жестов и не вносить
/// задержку нажатия в [InkWell], кнопки или клавиши нумпада. При скролле/свайпе
/// (сдвиг дальше [kTouchSlop]) и при `MediaQuery.disableAnimationsOf(context)`
/// анимация корректно сбрасывается / отключается.
class TactilePress extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final double scale;

  const TactilePress({
    super.key,
    required this.child,
    this.enabled = true,
    this.scale = 0.97,
  });

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _pressed = false;
  int? _activePointer;
  Offset? _downPosition;

  @override
  void didUpdateWidget(covariant TactilePress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _pressed) {
      _pressed = false;
      _activePointer = null;
      _downPosition = null;
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!widget.enabled || _activePointer != null) return;
    _activePointer = event.pointer;
    _downPosition = event.position;
    if (!_pressed) setState(() => _pressed = true);
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer || _downPosition == null) return;
    if ((event.position - _downPosition!).distance > kTouchSlop) {
      _release(event.pointer);
    }
  }

  void _release(int pointer) {
    if (pointer != _activePointer) return;
    _activePointer = null;
    _downPosition = null;
    if (_pressed && mounted) {
      setState(() => _pressed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final targetScale =
        (!disableAnimations && widget.enabled && _pressed) ? widget.scale : 1.0;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: (e) => _release(e.pointer),
      onPointerCancel: (e) => _release(e.pointer),
      child: AnimatedScale(
        scale: targetScale,
        duration: disableAnimations ? Duration.zero : Motion.fast,
        curve: Motion.ease,
        child: widget.child,
      ),
    );
  }
}

/// Человеческое склонение количества ингредиентов:
/// «1 ингредиент», «2 ингредиента», «5 ингредиентов».
String pluralIngredients(int count) {
  final n = count.abs();
  final mod100 = n % 100;
  final mod10 = n % 10;
  if (mod100 >= 11 && mod100 <= 14) {
    return '$count ингредиентов';
  }
  if (mod10 == 1) {
    return '$count ингредиент';
  }
  if (mod10 >= 2 && mod10 <= 4) {
    return '$count ингредиента';
  }
  return '$count ингредиентов';
}

/// Человеческое склонение количества блюд:
/// «1 блюдо», «2 блюда», «5 блюд».
String pluralDishes(int count) {
  final n = count.abs();
  final mod100 = n % 100;
  final mod10 = n % 10;
  if (mod100 >= 11 && mod100 <= 14) {
    return '$count блюд';
  }
  if (mod10 == 1) {
    return '$count блюдо';
  }
  if (mod10 >= 2 && mod10 <= 4) {
    return '$count блюда';
  }
  return '$count блюд';
}

/// Единое форматирование чисел, процентов, дат и ккал в UI.
class UiFormat {
  const UiFormat._();

  /// Единая основа ккал для продукта на 100 г: по формуле Этуотера 4/9/4.
  static double productKcal(Product product) =>
      CalculationMath.energy(product.protein, product.fat, product.carbs);

  /// Подпись «по источнику ...», если калорийность из справочника отличается от 4/9/4 на >= 1 ккал.
  static String? sourceKcalFootnote(Product product) {
    final calcKcal = productKcal(product);
    if ((product.kcal - calcKcal).abs() < 1.0 || !product.kcal.isFinite) {
      return null;
    }
    return 'по источнику ${CalculationEngine.formatKcal(product.kcal)}';
  }

  /// Процент с узким неразрывным пробелом перед «%».
  static String percent(double value) =>
      '${CalculationEngine.formatWastePercent(value)}\u202F%';

  /// Разбивка разрядов целых чисел в сообщениях («9 999 999»).
  static String intSpaced(int value) {
    final s = value.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final revIdx = s.length - i;
      if (i > 0 && revIdx % 3 == 0) {
        buf.write('\u202F');
      }
      buf.write(s[i]);
    }
    return value < 0 ? '−$buf' : '$buf';
  }

  /// Разряды отделяются пробелом только в представлении. Редактируемая строка
  /// нумпада остаётся без разделителей, включая незавершённое «1000,».
  static String numberText(String text) {
    final match = RegExp(r'^([−-]?)(\d+)([,.]\d*)?$').firstMatch(text);
    if (match == null) return text;
    final digits = match.group(2)!;
    final grouped = digits.replaceAllMapped(
        RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');
    return '${match.group(1)}$grouped${match.group(3) ?? ''}';
  }

  static String grams(double value) =>
      numberText(CalculationEngine.formatGrams(value));

  static String netGrams(double value, double wastePct) =>
      numberText(CalculationEngine.formatNetGrams(value, wastePct));

  static String kcal(double value) =>
      '${numberText(CalculationEngine.formatKcal(value))} ккал';

  /// Аномальный выход — подсказка повару, а не новая физическая модель.
  /// Строго более чем в 3 раза в любую сторону, без изменения расчётов.
  static String? anomalousYieldWarning(double rawNet, double yieldGrams) {
    if (!rawNet.isFinite || !yieldGrams.isFinite ||
        rawNet <= 0 || yieldGrams <= 0 ||
        (yieldGrams <= rawNet * 3 && rawNet <= yieldGrams * 3)) {
      return null;
    }
    return 'Проверьте выход: ${grams(yieldGrams)} г при '
        '${grams(rawNet)} г нетто сырья. Массы отличаются более чем в 3 раза. '
        'Если это верно, можно сохранить полуфабрикат.';
  }

  /// Локализованная дата и время «дд.мм.гггг, чч:мм».
  static String dateTimeRu(DateTime dt) {
    final local = dt.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final y = local.year.toString().padLeft(4, '0');
    final h = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$d.$m.$y, $h:$min';
  }

  /// Единая строка Б/Ж/У с «г» после каждого нутриента.
  static String macrosWithUnits(double protein, double fat, double carbs) =>
      'Б ${CalculationEngine.formatMacro(protein)} г · '
      'Ж ${CalculationEngine.formatMacro(fat)} г · '
      'У ${CalculationEngine.formatMacro(carbs)} г';
}

/// Безопасный пользовательский текст ошибки без сырых исключений (`$e`),
/// путей ОС и stack trace.
String friendlyErrorMessage(
  Object error, {
  String? prefix,
  String fallback = 'Не удалось выполнить действие. Попробуйте ещё раз.',
}) {
  final String? reason;
  if (error is FileSystemException) {
    final code = error.osError?.errorCode;
    if (code == 28 || code == 112) {
      reason = 'недостаточно свободного места на устройстве';
    } else if (code == 13 || code == 1 || code == 5) {
      reason = 'нет доступа к файлу или папке сохранения';
    } else {
      reason = 'ошибка при работе с файлами устройства';
    }
  } else if (error is FormatException) {
    reason = 'некорректный формат данных';
  } else if (error is ArgumentError || error is RangeError) {
    reason = 'проверьте введённые числа и параметры';
  } else if (error is StateError) {
    reason = 'действие сейчас недоступно';
  } else if (error is MissingPluginException || error is PlatformException) {
    reason = 'операция не поддерживается на этом устройстве';
  } else {
    reason = null;
  }

  final cleanPrefix = prefix?.trim();
  if (cleanPrefix != null && cleanPrefix.isNotEmpty) {
    return reason != null
        ? '$cleanPrefix: $reason.'
        : '$cleanPrefix. Попробуйте ещё раз.';
  }
  if (reason != null) {
    return '${reason[0].toUpperCase()}${reason.substring(1)}.';
  }
  return fallback;
}

/// Пилюля с минимальной областью нажатия [kMinTapTarget] (48 dp, WCAG 2.5.5),
/// но с визуальным эффектом нажатия строго внутри скруглённого контура пилюли.
///
/// Решает проблему «вылезающего» серого прямоугольника InkWell на компактных
/// чипах и кнопках фильтров без потери 48 dp зоны нажатия пальцем.
class AppPillTap extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final Color backgroundColor;
  final Color? borderColor;
  final Color? pressOverlayColor;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final bool expand;
  final Key? pillKey;

  const AppPillTap({
    super.key,
    required this.child,
    required this.onTap,
    required this.backgroundColor,
    this.borderColor,
    this.pressOverlayColor,
    this.borderRadius = Radii.chipAll,
    this.padding = const EdgeInsets.symmetric(
      horizontal: Space.x3,
      vertical: Space.x2,
    ),
    this.expand = false,
    this.pillKey,
  });

  @override
  State<AppPillTap> createState() => _AppPillTapState();
}

class _AppPillTapState extends State<AppPillTap> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final enabled = widget.onTap != null;
    final overlay = widget.pressOverlayColor ??
        p.ink.withOpacity(p.isDark ? 0.14 : 0.08);
    final effectiveBg = _pressed
        ? Color.alphaBlend(overlay, widget.backgroundColor)
        : widget.backgroundColor;

    final body = AnimatedScale(
      scale: _pressed ? 0.97 : 1.0,
      duration: Motion.fast,
      curve: Motion.ease,
      child: AnimatedContainer(
        key: widget.pillKey,
        duration: Motion.fast,
        curve: Motion.ease,
        width: widget.expand ? double.infinity : null,
        padding: widget.padding,
        decoration: BoxDecoration(
          color: effectiveBg,
          borderRadius: widget.borderRadius,
          border: widget.borderColor != null
              ? Border.all(color: widget.borderColor!)
              : null,
        ),
        child: widget.child,
      ),
    );

    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: enabled ? (_) => _setPressed(true) : null,
        onTapUp: enabled ? (_) => _setPressed(false) : null,
        onTapCancel: enabled ? () => _setPressed(false) : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: kMinTapTarget,
            minHeight: kMinTapTarget,
          ),
          child: Center(
            widthFactor: widget.expand ? null : 1.0,
            heightFactor: 1.0,
            child: body,
          ),
        ),
      ),
    );
  }
}
