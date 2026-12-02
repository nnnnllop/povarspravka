import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/calculation/calculation_engine.dart';
import '../../core/calculation/calculation_math.dart';
import '../../core/calculation/calculation_validation.dart';
import '../../core/calculation/food_classifier.dart';
import '../../core/calculation/loss_table.dart';
import '../../core/calculation/models/blank_mode.dart';
import '../../core/calculation/models/calculation_result.dart';
import '../../core/calculation/models/dish.dart';
import '../../core/calculation/models/heat_process.dart';
import '../../core/calculation/models/ingredient.dart';
import '../../core/calculation/models/loss_group.dart';
import '../../core/calculation/yield_explanation.dart';
import '../../core/theme/app_haptics.dart';
import '../../core/theme/app_space.dart';
import '../../core/theme/app_typography.dart';
import '../providers/dish_provider.dart';
import '../providers/search_provider.dart';
import '../widgets/app_buttons.dart';
import '../widgets/app_field.dart';
import '../widgets/app_sheet.dart';
import '../widgets/calc_error_banner.dart';
import '../widgets/custom_numpad.dart';
import '../widgets/custom_product_form_sheet.dart';
import '../widgets/ingredient_card.dart';
import '../widgets/instrument_widgets.dart';
import '../widgets/loss_clarity_hints.dart';
import '../widgets/macro_summary_bar.dart';
import '../widgets/persistence_error_banner.dart';
import '../widgets/share_recipe_sheet.dart';
import '../widgets/swipe_delete_tile.dart';
import '../widgets/yield_density_warning.dart';
import 'blank_preview_screen.dart';
import 'search_product_modal.dart';

class RecipeEditorScreen extends ConsumerStatefulWidget {
  const RecipeEditorScreen({super.key});

  @override
  ConsumerState<RecipeEditorScreen> createState() => _RecipeEditorScreenState();
}

enum _ExitChoice { stay, discard, saveAndExit }

class _RecipeEditorScreenState extends ConsumerState<RecipeEditorScreen> {
  final TextEditingController _titleCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _listAreaKey = GlobalKey();
  final GlobalKey _ingredientsHeaderKey = GlobalKey();
  ScaffoldMessengerState? _messenger;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _ingredientUndo;
  String? _highlightedIngredientId;
  Timer? _highlightTimer;

  @override
  void initState() {
    super.initState();
    final dish = ref.read(dishProvider);
    _syncControllers(dish);
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final offset = _scrollCtrl.offset;
    final nextScrolled = offset > 4;
    final nextCollapsed =
        _showCollapsedKcal ? offset >= 152 : offset > 168;
    var nextSticky = false;
    final listBox =
        _listAreaKey.currentContext?.findRenderObject() as RenderBox?;
    final headerBox =
        _ingredientsHeaderKey.currentContext?.findRenderObject() as RenderBox?;
    if (listBox != null && listBox.attached) {
      if (headerBox != null && headerBox.attached) {
        final listTop = listBox.localToGlobal(Offset.zero).dy;
        final headerTop = headerBox.localToGlobal(Offset.zero).dy;
        nextSticky = headerTop <= listTop + 1;
      } else {
        nextSticky = offset > 168;
      }
    }
    if (nextScrolled != _isScrolled ||
        nextCollapsed != _showCollapsedKcal ||
        nextSticky != _showStickyIngredientsHeader ||
        _openSwipeIngredientId != null) {
      setState(() {
        _isScrolled = nextScrolled;
        _showCollapsedKcal = nextCollapsed;
        _showStickyIngredientsHeader = nextSticky;
        _openSwipeIngredientId = null;
      });
    }
  }

  void _syncControllers(Dish dish) {
    if (_titleCtrl.text != dish.title) {
      _titleCtrl.text = dish.title;
    }
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _messenger?.clearSnackBars();
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _titleCtrl.dispose();
    super.dispose();
  }

  bool _yieldDetailsExpanded = false;
  bool _isScrolled = false;
  bool _showCollapsedKcal = false;
  bool _showStickyIngredientsHeader = false;
  bool _heroShowPer100g = false;
  bool _isReordering = false;
  String? _openSwipeIngredientId;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final dish = ref.watch(dishProvider);
    final calc = ref.watch(calculationResultProvider);
    final calcError = ref.watch(calculationErrorProvider);
    final persistenceError = ref.watch(persistenceErrorProvider);
    final media = MediaQuery.sizeOf(context);
    final gutter = Space.gutter(media.width);
    final listHPad = math.max(gutter, (media.width - Space.maxWidth) / 2);

    ref.listen<Dish>(dishProvider, (previous, next) {
      if (previous?.id != next.id) {
        _syncControllers(next);
        setState(() {
          _heroShowPer100g = false;
          _isReordering = false;
          _highlightedIngredientId = null;
          _showStickyIngredientsHeader = false;
          _openSwipeIngredientId = null;
        });
      } else {
        if (_isReordering && next.ingredients.length <= 1) {
          setState(() => _isReordering = false);
        }
        if (previous != null &&
            next.ingredients.length > previous.ingredients.length) {
          final prevIds = {for (final i in previous.ingredients) i.id};
          final added = next.ingredients.where((i) => !prevIds.contains(i.id));
          if (added.isNotEmpty) {
            final newId = added.last.id;
            setState(() => _highlightedIngredientId = newId);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_scrollCtrl.hasClients) return;
              _scrollCtrl.animateTo(
                _scrollCtrl.position.maxScrollExtent,
                duration: Motion.base,
                curve: Motion.ease,
              );
            });
            _highlightTimer?.cancel();
            _highlightTimer = Timer(const Duration(milliseconds: 900), () {
              if (mounted && _highlightedIngredientId == newId) {
                setState(() => _highlightedIngredientId = null);
              }
            });
          }
        }
        if (previous?.title != next.title && _titleCtrl.text != next.title) {
          _titleCtrl.text = next.title;
        }
      }
    });

    final isDirty = ref.read(dishProvider.notifier).isDirty;
    final actions = _buildActions(dish, isDirty, calc);
    final shortScreen = AppLayout.isShort(media.height);
    final showHeroExpanded =
        calc != null && dish.ingredients.isNotEmpty && !shortScreen;
    final showHeaderKcal = calc != null &&
        (_showCollapsedKcal || (shortScreen && dish.ingredients.isNotEmpty));

    // Защита от тихой потери работы (аудит P0-3): системный «назад»,
    // жестовый back и кнопка в AppBar проходят через один и тот же вопрос.
    return PopScope(
      canPop: !isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) {
          _messenger?.clearSnackBars();
          return;
        }
        final leave = await _confirmDiscardChanges();
        if (!mounted || !leave) return;
        _messenger?.clearSnackBars();
        final nav = Navigator.of(context);
        if (nav.canPop()) {
          nav.pop();
        } else {
          // Экран смонтирован как корень (домашняя) — «выйти» некуда,
          // но и терять нечего: сохраняем в библиотеку и сообщаем.
          try {
            await ref.read(dishProvider.notifier).saveCurrentToLibrary();
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Черновик сохранён')),
            );
          } catch (e) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  friendlyErrorMessage(e, prefix: 'Не удалось сохранить блюдо'),
                ),
              ),
            );
          }
        }
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: kToolbarHeight,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          shape: _isScrolled
              ? Border(bottom: BorderSide(color: p.divider, width: 1))
              : null,
          title: AnimatedSwitcher(
            duration: Motion.fast,
            child: showHeaderKcal
                ? Builder(
                    key: const ValueKey('appbar-collapsed-kcal'),
                    builder: (context) {
                      final title = Text(
                        dish.title.trim().isEmpty ? 'Блюдо' : dish.title.trim(),
                        style: AppTypography.bodySm.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      );
                      final per100 = calc.hasYield && _heroShowPer100g;
                      final rawNet = _safeGrams(() => dish.totalRawNetGrams);
                      final weightSuffix = calc.hasYield
                          ? '${UiFormat.grams(calc.yieldGrams)}\u00A0г'
                          : (rawNet > 0
                              ? '${UiFormat.grams(rawNet)}\u00A0г нетто'
                              : 'всего');
                      final kcal = Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: Space.x2),
                        decoration: BoxDecoration(
                            color: p.slab, borderRadius: Radii.chipAll),
                        child: Text(
                          per100
                              ? '${CalculationEngine.formatKcal(calc.per100gKcal)}\u00A0ккал / 100 г · $weightSuffix'
                              : '${CalculationEngine.formatKcal(calc.cookedKcal)}\u00A0ккал · $weightSuffix',
                          key: const ValueKey('collapsed-kcal-value'),
                          style: AppTypography.caption.copyWith(
                              color: p.slabInk, fontWeight: FontWeight.w700),
                          maxLines: 1,
                          softWrap: false,
                        ),
                      );
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (MediaQuery.textScalerOf(context).scale(1) < 1.6 &&
                              !shortScreen) ...[
                            title,
                            const SizedBox(height: Space.x1),
                          ],
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                                alignment: Alignment.centerLeft,
                                fit: BoxFit.scaleDown,
                                child: kcal),
                          ),
                        ],
                      );
                    },
                  )
                : Align(
                    key: const ValueKey('appbar-idle-title'),
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Блюдо',
                      style: AppTypography.headline
                          .copyWith(color: p.inkSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
          ),
          titleSpacing: 0,
          actions: actions,
        ),
        bottomNavigationBar: dish.ingredients.isEmpty
            ? null
            : DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: p.divider)),
                ),
                position: DecorationPosition.foreground,
                child: _buildBottomDock(calc, dish),
              ),
        body: Column(
          children: [
            if (persistenceError != null)
              AppContentFrame(
                child: PersistenceErrorBanner(
                  margin:
                      EdgeInsets.fromLTRB(gutter, Space.x2, gutter, Space.x1),
                  onRetry: () =>
                      ref.read(dishProvider.notifier).retryPersistence(),
                ),
              ),
            // STATE-01: баннер ошибки расчёта закреплён над лентой, поэтому
            // виден на любом скролле и при компактном экране.
            if (calcError != null)
              AppContentFrame(child: CalcErrorBanner(detail: calcError)),
            Expanded(
              key: _listAreaKey,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ReorderableListView.builder(
                    scrollController: _scrollCtrl,
                    buildDefaultDragHandles: false,
                    padding: EdgeInsets.fromLTRB(
                      listHPad,
                      Space.x2,
                      listHPad,
                      (Space.x6 + Space.x4) +
                          (_ingredientUndo == null
                              ? 0
                              : 112 *
                                  MediaQuery.textScalerOf(context).scale(1)),
                    ),
                    proxyDecorator: (child, index, animation) {
                      return AnimatedBuilder(
                        animation: animation,
                        builder: (context, child) {
                          return Material(
                            color: p.surface,
                            elevation: 6,
                            shadowColor: p.ink.withOpacity(0.18),
                            borderRadius: Radii.cardAll,
                            child: child,
                          );
                        },
                        child: child,
                      );
                    },
                    header: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _titleCtrl,
                          key: const ValueKey('editor-title-field'),
                          textCapitalization: TextCapitalization.sentences,
                          // Название растёт по высоте и видно целиком даже
                          // при крупном тексте; Enter/Done завершает ввод.
                          keyboardType: TextInputType.text,
                          textInputAction: TextInputAction.done,
                          minLines: 1,
                          maxLines: null,
                          style: AppTypography.title.copyWith(color: p.ink),
                          onChanged: (value) =>
                              ref.read(dishProvider.notifier).setTitle(value),
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: p.surface,
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: Radii.fieldAll,
                              borderSide: BorderSide(color: p.borderStatic),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: Radii.fieldAll,
                              borderSide: BorderSide(color: p.borderStatic),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: Radii.fieldAll,
                              borderSide:
                                  BorderSide(color: p.accent, width: 1.5),
                            ),
                            hintText: 'Название блюда',
                            hintStyle:
                                AppTypography.title.copyWith(color: p.inkMuted),
                            suffixIcon: Icon(
                              Icons.edit_outlined,
                              size: IconSizes.btn,
                              color: p.inkMuted,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: Space.x3,
                              vertical: Space.x2,
                            ),
                          ),
                        ),
                        const SizedBox(height: Space.x2),
                        if (dish.ingredients.isEmpty) ...[
                          _buildEmptyState(context),
                          const SizedBox(height: Space.x4),
                        ],
                        if (showHeroExpanded) ...[
                          MacroSummaryBar(
                            key: ValueKey(dish.id),
                            result: calc,
                            hero: true,
                            ingredients: dish.ingredients,
                            showPer100g: _heroShowPer100g,
                            onModeChanged: (v) =>
                                setState(() => _heroShowPer100g = v),
                          ),
                          const SizedBox(height: Space.x4),
                        ],
                        _buildParameters(dish, calc),
                        if (dish.ingredients.isNotEmpty) ...[
                          const SizedBox(height: Space.x4),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Visibility(
                                visible: !_showStickyIngredientsHeader,
                                maintainSize: true,
                                maintainAnimation: true,
                                maintainState: true,
                                child: _buildIngredientsHeaderRow(
                                  p,
                                  dish.ingredients.length,
                                  rowKey: _ingredientsHeaderKey,
                                  reorderButtonKey:
                                      const ValueKey('toggle-reorder-btn'),
                                ),
                              ),
                              if (!dish.process.isLegacy)
                                Padding(
                                  padding: const EdgeInsets.only(top: Space.x1),
                                  child: Text(
                                    dish.process == HeatProcess.cold
                                        ? 'КБЖУ в строках указано по нетто сырья'
                                        : 'КБЖУ в строках указано до готовки (по нетто сырья)',
                                    style: AppTypography.caption
                                        .copyWith(color: p.inkMuted),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: Space.x2),
                        ],
                      ],
                    ),
                    itemCount: dish.ingredients.length,
                    onReorder: (a, b) => ref
                        .read(dishProvider.notifier)
                        .reorderIngredients(a, b),
                    itemBuilder: (context, index) {
                      final ing = dish.ingredients[index];
                      String? inlineLossLabel;
                      if (!dish.process.isLegacy) {
                        final proc = ing.processIn(dish.process);
                        final loss = LossTable.lossFor(ing.lossGroup, proc);
                        final isCustomOrUnverified =
                            ing.groupOverride != null ||
                                ing.processOverride != null ||
                                !loss.isVerified;
                        if (isCustomOrUnverified) {
                          inlineLossLabel = lossLabelFor(ing, dish.process);
                        }
                      }
                      final rowRadius = BorderRadius.vertical(
                        top: Radius.circular(index == 0 ? Radii.card : 0),
                        bottom: Radius.circular(
                          index == dish.ingredients.length - 1 ? Radii.card : 0,
                        ),
                      );
                      return SwipeDeleteTile(
                        key: ValueKey(ing.id),
                        itemId: ing.id,
                        enabled: !_isReordering,
                        isOpen: _openSwipeIngredientId == ing.id,
                        borderRadius: rowRadius,
                        margin: EdgeInsets.only(
                          bottom: index == dish.ingredients.length - 1
                              ? Space.x2
                              : 0,
                        ),
                        onOpenChanged: (open) {
                          setState(() {
                            if (open) {
                              _openSwipeIngredientId = ing.id;
                            } else if (_openSwipeIngredientId == ing.id) {
                              _openSwipeIngredientId = null;
                            }
                          });
                        },
                        onDelete: () => _removeIngredient(ing, index),
                        child: AnimatedContainer(
                          duration: Motion.base,
                          decoration: BoxDecoration(
                            color: _highlightedIngredientId == ing.id
                                ? p.accentSoft
                                : Colors.transparent,
                            borderRadius: rowRadius,
                          ),
                          child: IngredientCard(
                            index: index + 1,
                            ingredient: ing,
                            dragHandleIndex: _isReordering ? index : null,
                            isFirst: index == 0,
                            isLast: index == dish.ingredients.length - 1,
                            omitOuterMargin: true,
                            lossLabel: inlineLossLabel,
                            onLossTap: dish.process.isLegacy
                                ? null
                                : () => _editIngredientLoss(context, ing.id),
                            onTap: () => _editIngredient(context, ing, index),
                            onDelete: () => _removeIngredient(ing, index),
                          ),
                        ),
                      );
                    },
                  ),
                  if (_showStickyIngredientsHeader &&
                      dish.ingredients.isNotEmpty)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: Container(
                        key: const ValueKey('sticky-ingredients-header'),
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: p.canvas,
                          border: Border(bottom: BorderSide(color: p.divider)),
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: listHPad,
                          vertical: Space.x1,
                        ),
                        child: _buildIngredientsHeaderRow(
                          p,
                          dish.ingredients.length,
                          reorderButtonKey:
                              const ValueKey('sticky-toggle-reorder-btn'),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: Space.x8,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              p.canvas.withOpacity(0),
                              p.canvas.withOpacity(0.85),
                              p.canvas,
                            ],
                            stops: const [0, 0.65, 1],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIngredientsHeaderRow(
    Palette p,
    int count, {
    Key? rowKey,
    required Key reorderButtonKey,
  }) {
    final media = MediaQuery.sizeOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final wrapHeader =
        media.width <= 360 && textScale >= 1.5;
    final reorderBg = _isReordering ? p.accent : p.sunken;
    final reorderFg = _isReordering ? p.onAccent : p.ink;
    final reorderBorder = _isReordering ? p.accent : p.borderStatic;

    final titleWithBadge = Semantics(
      label: 'Ингредиенты · $count',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              'Ингредиенты',
              style: AppTypography.headline.copyWith(color: p.ink),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: Space.x2),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.x2,
              vertical: Space.x1 / 2,
            ),
            decoration: BoxDecoration(
              color: p.sunken,
              borderRadius: Radii.chipAll,
            ),
            child: Text(
              '$count',
              style: AppTypography.numSm.copyWith(color: p.inkSecondary),
            ),
          ),
        ],
      ),
    );

    final reorderBtn = AppPillTap(
      pillKey: reorderButtonKey,
      backgroundColor: reorderBg,
      borderColor: reorderBorder,
      pressOverlayColor: _isReordering
          ? p.onAccent.withOpacity(0.16)
          : p.ink.withOpacity(p.isDark ? 0.14 : 0.08),
      onTap: () {
        AppHaptics.toggle();
        setState(() {
          _isReordering = !_isReordering;
          if (_isReordering) _openSwipeIngredientId = null;
        });
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _isReordering ? Icons.check_rounded : Icons.swap_vert_rounded,
            size: IconSizes.xs,
            color: reorderFg,
          ),
          const SizedBox(width: Space.x1),
          Text(
            _isReordering ? 'Готово' : 'Порядок',
            style: AppTypography.label.copyWith(color: reorderFg),
          ),
        ],
      ),
    );

    if (wrapHeader) {
      return Wrap(
        key: rowKey,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Space.x2,
        runSpacing: Space.x1,
        children: [
          titleWithBadge,
          if (count > 1) reorderBtn,
        ],
      );
    }

    return Row(
      key: rowKey,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: titleWithBadge),
        if (count > 1) ...[
          const SizedBox(width: Space.x2),
          reorderBtn,
        ],
      ],
    );
  }

  /// Плоский нижний док редактора: «Бланк» + «Добавить продукт».
  Widget _buildBottomDock(CalculationResult? calc, Dish dish) {
    final media = MediaQuery.sizeOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stackActions = AppLayout.shouldStackActions(media.width, textScale) ||
        (media.width <= 380 && textScale >= 1.25);
    final shortLandscape =
        AppLayout.isShort(media.height) && media.width >= 560;
    final compactDock = shortLandscape || (stackActions && media.height < 640);

    final compactPad = compactDock
        ? const EdgeInsets.symmetric(
            horizontal: Space.x3,
            vertical: Space.x2,
          )
        : null;

    final showIcons = stackActions || (media.width > 390 && textScale <= 1.15);
    Widget dockLabel(IconData icon, String label) {
      final text = Text(label, textAlign: TextAlign.center);
      if (!showIcons) return text;
      return Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: IconSizes.md),
          const SizedBox(width: Space.x2),
          Flexible(child: text),
        ],
      );
    }

    final p = Palette.of(context);
    final blankBtn = OutlinedButton(
      onPressed: dish.ingredients.isEmpty ? null : _openBlank,
      style: OutlinedButton.styleFrom(
        backgroundColor: p.dockSecondarySurface,
        padding: compactPad,
      ),
      child: dockLabel(Icons.description_outlined, 'Бланк'),
    );

    final addBtn = FilledButton(
      onPressed: () async {
        AppHaptics.commit();
        await SearchProductModal.show(
          context,
          mode: SearchMode.pickForRecipe,
        );
      },
      style: FilledButton.styleFrom(padding: compactPad),
      child: dockLabel(Icons.add_rounded, 'Добавить продукт'),
    );
    final buttonsWidget = stackActions
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              addBtn,
              SizedBox(height: compactDock ? Space.x1 : Space.x2),
              blankBtn,
            ],
          )
        : IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 2, child: blankBtn),
                const SizedBox(width: Space.x2),
                Expanded(flex: 3, child: addBtn),
              ],
            ),
          );

    // STATE-01: при невычислимом сохранённом документе показываем прочерки
    // вместо нуля или молчаливого скрытия, закреплённые в доке при любом скролле.
    final showNullSummary = calc == null && dish.ingredients.isNotEmpty;

    return AppBottomBar(
      floating: !compactDock,
      padding: compactDock
          ? EdgeInsets.symmetric(
              horizontal: Space.gutter(media.width),
              vertical: Space.x1,
            )
          : null,
      child: showNullSummary
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${dish.process == HeatProcess.cold ? 'Итого' : 'После готовки'} · — Б — Ж — У — ккал',
                  style: AppTypography.numSm.copyWith(color: p.inkSecondary),
                ),
                const SizedBox(height: Space.x2),
                buttonsWidget,
              ],
            )
          : buttonsWidget,
    );
  }

  Future<void> _saveToLibrary() async {
    try {
      await ref.read(dishProvider.notifier).saveCurrentToLibrary();
      if (!mounted) return;
      AppHaptics.commit();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Блюдо сохранено в «Мои блюда»')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, prefix: 'Не удалось сохранить блюдо'),
          ),
        ),
      );
    }
  }

  List<Widget> _buildActions(
    Dish dish,
    bool isDirty,
    CalculationResult? calc,
  ) {
    final p = Palette.of(context);
    final isSavedInLibrary =
        ref.watch(savedDishesProvider).any((d) => d.id == dish.id);
    final hasContent =
        dish.ingredients.isNotEmpty || dish.title.trim().isNotEmpty;
    final needsSave = (isDirty || !isSavedInLibrary) && hasContent;

    final media = MediaQuery.sizeOf(context);
    final compactSaveAction = AppLayout.isNarrow(media.width) &&
        AppLayout.isLargeText(MediaQuery.textScalerOf(context).scale(1.0));

    return [
      if (!needsSave)
        IconButton(
          key: const ValueKey('save-recipe-btn'),
          tooltip: hasContent ? 'Сохранено в «Мои блюда»' : 'Сохранено',
          onPressed: hasContent ? _saveToLibrary : null,
          icon: Container(
            width: Space.x6,
            height: Space.x6,
            decoration: BoxDecoration(
              color: hasContent ? p.accentSoft : p.sunken,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.check_rounded,
              size: IconSizes.xs,
              color: hasContent ? p.accent : p.inkMuted,
            ),
          ),
        )
      else if (compactSaveAction)
        IconButton(
          key: const ValueKey('save-recipe-btn'),
          icon: Icon(Icons.save_outlined, color: p.accent),
          tooltip: 'Сохранить',
          onPressed: _saveToLibrary,
        )
      else
        TextButton.icon(
          key: const ValueKey('save-recipe-btn'),
          onPressed: _saveToLibrary,
          style: TextButton.styleFrom(
            foregroundColor: p.accent,
            minimumSize: const Size(0, kMinTapTarget),
            padding: const EdgeInsets.symmetric(horizontal: Space.x2),
          ),
          icon: const Icon(Icons.save_outlined, size: IconSizes.btn),
          label: const Text('Сохранить'),
        ),
      PopupMenuButton<String>(
        tooltip: 'Другие действия',
        onSelected: (value) {
          if (value == 'params') {
            _showRetentionSettingsDialog(context, dish);
          } else if (value == 'reorder') {
            AppHaptics.toggle();
            setState(() {
              _isReordering = !_isReordering;
              if (_isReordering) _openSwipeIngredientId = null;
            });
          } else if (value == 'scale') {
            _openScaleDialog(dish);
          } else if (value == 'semi') {
            _saveAsSemiFinished(dish);
          } else if (value == 'share-recipe') {
            ShareRecipeSheet.show(
              context,
              dish: dish,
              customProducts: ref.read(customProductsProvider),
            );
          } else if (value == 'clear') {
            _showClearConfirmation(context);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'params',
            child: Text('Параметры блюда и бланка'),
          ),
          if (dish.ingredients.length > 1)
            PopupMenuItem(
              value: 'reorder',
              child: Text(_isReordering
                  ? 'Закончить сортировку'
                  : 'Изменить порядок ингредиентов'),
            ),
          PopupMenuItem(
            value: 'scale',
            enabled: dish.ingredients.isNotEmpty,
            child: const Text('Масштабировать веса'),
          ),
          PopupMenuItem(
            value: 'semi',
            enabled: dish.ingredients.isNotEmpty,
            child: const Text('Сохранить как полуфабрикат'),
          ),
          PopupMenuItem(
            value: 'share-recipe',
            enabled: hasContent,
            child: const Text('Поделиться рецептом'),
          ),
          PopupMenuItem(
            value: 'clear',
            enabled: hasContent,
            child: const Text('Убрать все ингредиенты'),
          ),
        ],
      ),
    ];
  }

  void _openBlank() {
    Navigator.push(
        context, MaterialPageRoute(builder: (_) => const BlankPreviewScreen()));
  }

  void _removeIngredient(Ingredient ingredient, int index) {
    final dishNotifier = ref.read(dishProvider.notifier);
    final dishId = ref.read(dishProvider).id;
    dishNotifier.removeIngredient(ingredient.id);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final undo = messenger.showSnackBar(SnackBar(
      content: Text(
        'Удалён: ${ingredient.product.name}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      action: SnackBarAction(
        label: 'Отменить',
        onPressed: () => dishNotifier.restoreIngredient(
          ingredient,
          index,
          dishId: dishId,
        ),
      ),
    ));
    // The SnackBar overlays the list above the dock. Give the last card room
    // to scroll above it, including when there is only one ingredient left.
    setState(() => _ingredientUndo = undo);
    undo.closed.then((_) {
      if (mounted && identical(_ingredientUndo, undo)) {
        setState(() => _ingredientUndo = null);
      }
    });
  }

  /// Группа таблицы потерь и способ обработки одного ингредиента.
  ///
  /// «Автоматически» — группа классификатора ([FoodClassifier.classify]),
  /// «Как у блюда» — способ блюда. Изменения применяются сразу
  /// (`setIngredientGroup` / `setIngredientProcess`) и сохраняются в документе.
  void _editIngredientLoss(BuildContext context, String ingredientId) {
    showDialog(
      context: context,
      builder: (ctx) => Consumer(builder: (ctx, ref, _) {
        final dish = ref.watch(dishProvider);
        final matches = dish.ingredients.where((i) => i.id == ingredientId);
        if (matches.isEmpty) {
          return AlertDialog(
            content: const Text('Ингредиент удалён из блюда.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Закрыть')),
            ],
          );
        }
        final ing = matches.first;
        final notifier = ref.read(dishProvider.notifier);
        final auto = FoodClassifier.classify(ing.product);
        final process = ing.processIn(dish.process);
        final loss = LossTable.lossFor(ing.lossGroup, process);
        return AlertDialog(
          title: Text(ing.product.name,
              maxLines: 3, overflow: TextOverflow.ellipsis),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppField(
                  label: 'Группа продукта',
                  child: DropdownButtonFormField<LossGroup?>(
                    key: const ValueKey('ingredient-group'),
                    value: ing.groupOverride,
                    isExpanded: true,
                    decoration: const InputDecoration(isDense: true),
                    items: [
                      DropdownMenuItem<LossGroup?>(
                          value: null,
                          child: Text('Автоматически: ${auto.label}',
                              softWrap: true)),
                      for (final g in LossGroup.values)
                        DropdownMenuItem<LossGroup?>(
                            value: g, child: Text(g.label, softWrap: true)),
                    ],
                    onChanged: (g) => notifier.setIngredientGroup(ing.id, g),
                  ),
                ),
                const SizedBox(height: Space.x3),
                AppField(
                  label: 'Способ обработки',
                  child: DropdownButtonFormField<HeatProcess?>(
                    key: const ValueKey('ingredient-process'),
                    value: ing.processOverride,
                    isExpanded: true,
                    decoration: const InputDecoration(isDense: true),
                    items: [
                      DropdownMenuItem<HeatProcess?>(
                          value: null,
                          child: Text(
                              ing.product.isDishOnly
                                  ? 'Готовое блюдо: без обработки'
                                  : 'Как у блюда: ${dish.process.label}',
                              softWrap: true)),
                      for (final p in HeatProcess.ingredientChoices)
                        DropdownMenuItem<HeatProcess?>(
                            value: p,
                            child: Text(p.titleLabel, softWrap: true)),
                    ],
                    onChanged: (p) => notifier.setIngredientProcess(ing.id, p),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  lossLabelFor(ing, dish.process),
                  key: const ValueKey('ingredient-loss-summary'),
                  style: AppTypography.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Источник: ${loss.source.title}'
                  '${loss.isVerified ? '' : '. Не подтверждено таблицей источника — ближайший аналог (${loss.note})'}.',
                  style: AppTypography.caption.copyWith(
                    color: Palette.of(ctx).inkSecondary,
                  ),
                ),
                if (LossClarityHints.forIngredient(
                  group: ing.lossGroup,
                  process: process,
                )
                    case final String clarityHint) ...[
                  const SizedBox(height: Space.x2),
                  Container(
                    key: const ValueKey('ingredient-loss-clarity-hint'),
                    padding: const EdgeInsets.all(Space.x2),
                    decoration: BoxDecoration(
                      color: Palette.of(ctx).accentSoft,
                      borderRadius: Radii.fieldAll,
                    ),
                    child: Text(
                      clarityHint,
                      style: AppTypography.caption.copyWith(
                        color: Palette.of(ctx).ink,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Готово')),
          ],
        );
      }),
    );
  }

  static double _cookedMacroMass(Dish dish,
      {double? protein, double? fat, double? carbs}) {
    final probe = dish.copyWith(
      customYieldGrams: 999999,
      retentionProtein: protein,
      retentionFat: fat,
      retentionCarbs: carbs,
    );
    final r = CalculationEngine.calculate(probe);
    return CalculationMath.sumRounded(
        [r.cookedProtein, r.cookedFat, r.cookedCarbs], 2);
  }

  static double _safeGrams(double Function() read) {
    try {
      final v = read();
      return v.isFinite ? v : 0;
    } on ArgumentError {
      return 0;
    }
  }

  Widget _buildParameters(
    Dish dish,
    CalculationResult? calc,
  ) {
    final p = Palette.of(context);
    final legacy = dish.process.isLegacy;
    final custom = dish.customYieldGrams != null;
    // Новый расчёт: поле веса готового блюда видно всегда (вес вводит повар).
    // Старый расчёт (legacy): прежний переключатель «Задать фактический выход».
    final showYieldField = custom || !legacy;
    final rawNet = _safeGrams(() => dish.totalRawNetGrams);
    final effYield = _safeGrams(() => dish.effectiveYieldGrams);
    final explanation = YieldExplanation(rawNet, effYield);
    final media = MediaQuery.sizeOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stackYieldRow = AppLayout.shouldStackYieldRow(media.width, textScale);
    final catLabel = DishCategories.labelOf(dish.category);
    final yieldDisplayText = dish.customYieldGrams != null
        ? '${UiFormat.grams(dish.customYieldGrams!)}\u00A0г'
        : '—\u00A0г';

    // Единый ввод «Выход блюда» (V27-1, S11-4, S15-4): тап по любой области
    // поля открывает кастомный нумпад, предзаполненный текущим значением.
    final yieldInput = Semantics(
      button: true,
      label: 'Вес готового блюда, граммы',
      value: yieldDisplayText,
      child: Material(
        color: p.sunken,
        borderRadius: Radii.fieldAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('actual-yield'),
          onTap: () => _openYieldNumpad(dish),
          child: Container(
            constraints: const BoxConstraints(minHeight: kMinTapTarget),
            padding: const EdgeInsets.symmetric(
              horizontal: Space.x3,
              vertical: Space.x2,
            ),
            decoration: BoxDecoration(
              borderRadius: Radii.fieldAll,
              border: Border.all(color: p.borderStatic),
            ),
            alignment: stackYieldRow
                ? Alignment.centerLeft
                : (dish.customYieldGrams != null
                    ? Alignment.centerRight
                    : Alignment.center),
            child: Text(
              yieldDisplayText,
              style: AppTypography.num.copyWith(
                color: dish.customYieldGrams != null ? p.ink : p.inkMuted,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: const ValueKey('heat-process-row'),
          onTap: () => _showRetentionSettingsDialog(context, dish),
          borderRadius: Radii.fieldAll,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kMinTapTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.x1),
              child: Row(
                children: [
                  Icon(Icons.local_fire_department_outlined,
                      size: IconSizes.btn, color: p.accent),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          dish.process == HeatProcess.cold
                              ? 'Без тепловой обработки'
                              : 'Обработка: ${dish.process.label}',
                          style: AppTypography.bodySm.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (catLabel != null)
                          Text(
                            'Категория: $catLabel',
                            style: AppTypography.caption
                                .copyWith(color: p.inkMuted),
                          ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      size: IconSizes.btn, color: p.inkMuted),
                ],
              ),
            ),
          ),
        ),
        Divider(color: p.divider, height: Space.x2),
        if (legacy) ...[
          if (!custom)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.x1),
              child: Text(
                'Выход готового блюда: ${CalculationEngine.formatGrams(effYield)} г',
                style: AppTypography.bodySm.copyWith(
                  color: p.inkSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            title: const Text('Задать фактический выход'),
            subtitle: Text(
              custom
                  ? 'Ручной выход · нетто сырья ${CalculationEngine.formatGrams(rawNet)} г'
                  : 'Автоматически: сумма нетто ингредиентов',
              style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
            ),
            value: custom,
            onChanged: (enabled) {
              if (enabled && rawNet <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Сначала добавьте ингредиенты')));
                return;
              }
              ref
                  .read(dishProvider.notifier)
                  .setCustomYield(enabled ? effYield : null);
            },
          ),
        ],
        if (showYieldField) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.x1),
            child: stackYieldRow
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Выход блюда',
                        style: AppTypography.bodySm.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: Space.x1),
                      yieldInput,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Выход блюда',
                              style: AppTypography.bodySm.copyWith(
                                color: p.ink,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (!legacy && rawNet > 0)
                              Text(
                                'Сырьё нетто ${UiFormat.grams(rawNet)} г',
                                style: AppTypography.caption
                                    .copyWith(color: p.inkMuted),
                              )
                            else if (!legacy && !dish.hasCustomYield)
                              Text(
                                'Для расчёта на 100 г и на порцию',
                                style: AppTypography.caption
                                    .copyWith(color: p.inkMuted),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.x2),
                      ConstrainedBox(
                        constraints:
                            const BoxConstraints(minWidth: 96, maxWidth: 124),
                        child: yieldInput,
                      ),
                    ],
                  ),
          ),
        ],
        AnimatedSize(
          duration: Motion.fast,
          curve: Motion.ease,
          child: (calc != null &&
                  CalculationValidation.warnsImpossiblePer100g(calc))
              ? Padding(
                  padding: const EdgeInsets.only(top: Space.x1),
                  child: YieldDensityWarning(
                    key: const ValueKey('yield-density-warning'),
                    result: calc,
                  ),
                )
              : const SizedBox.shrink(),
        ),
        if (showYieldField && (legacy || rawNet > 0)) ...[
          const SizedBox(height: Space.x1),
          Divider(color: p.divider, height: 1),
          InkWell(
            key: const ValueKey('yield-explanation'),
            onTap: () => setState(
              () => _yieldDetailsExpanded = !_yieldDetailsExpanded,
            ),
            borderRadius: Radii.fieldAll,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kMinTapTarget),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.x1),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            explanation.badge,
                            style: AppTypography.label.copyWith(color: p.ink),
                          ),
                        ),
                        Icon(
                          _yieldDetailsExpanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: IconSizes.md,
                          color: p.accent,
                        ),
                      ],
                    ),
                    if (_yieldDetailsExpanded) ...[
                      const SizedBox(height: Space.x1),
                      Text(
                        explanation.description,
                        style: AppTypography.bodySm
                            .copyWith(color: p.inkSecondary),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );

    return GroupedSurface(
      padding: const EdgeInsets.all(Space.x4),
      child: body,
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final p = Palette.of(context);
    return GroupedSurface(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x5,
        vertical: Space.x6,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: kMinTapTarget,
            height: kMinTapTarget,
            decoration: BoxDecoration(
              color: p.accentSoft,
              borderRadius: Radii.cardAll,
            ),
            child: Icon(
              Icons.restaurant_menu_rounded,
              size: IconSizes.lg,
              color: p.accent,
            ),
          ),
          const SizedBox(height: Space.x3),
          Text(
            'Рецепт пока пуст',
            style: AppTypography.title.copyWith(color: p.ink),
          ),
          const SizedBox(height: Space.x1),
          Text(
            'Добавьте первый продукт, чтобы начать расчёт КБЖУ.',
            textAlign: TextAlign.center,
            style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
          ),
          const SizedBox(height: Space.x4),
          FilledButton.icon(
            key: const ValueKey('empty-state-add-product-btn'),
            onPressed: () async {
              AppHaptics.commit();
              await SearchProductModal.show(
                context,
                mode: SearchMode.pickForRecipe,
              );
            },
            icon: const Icon(Icons.add_rounded, size: IconSizes.md),
            label: const Text('Добавить продукт'),
          ),
        ],
      ),
    );
  }

  void _openYieldNumpad(Dish dish) {
    FocusManager.instance.primaryFocus?.unfocus();
    final macroMass = _cookedMacroMass(dish);
    final minGrams = math.max(
      CalculationValidation.minCustomYieldGrams,
      macroMass,
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: !AppLayout.isShort(MediaQuery.sizeOf(context).height),
      backgroundColor: Palette.of(context).surface,
      shape: const RoundedRectangleBorder(borderRadius: Radii.sheetTop),
      builder: (_) => SimpleGramsNumpadSheet(
        title: 'Выход блюда',
        subtitle: macroMass > 0
            ? 'Минимум ${CalculationEngine.formatMacro(macroMass)} г (сумма БЖУ после готовки)'
            : 'Для расчёта на 100 г и на порцию',
        initialGrams: dish.customYieldGrams,
        minGrams: minGrams,
        maxGrams: CalculationValidation.maxCustomYieldGrams,
        onClearValue: dish.process.isLegacy
            ? null
            : () {
                ref.read(dishProvider.notifier).setCustomYield(null);
              },
        onConfirm: (grams) {
          ref.read(dishProvider.notifier).setCustomYield(grams);
        },
      ),
    );
  }

  void _editIngredient(BuildContext context, Ingredient ing, int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: MediaQuery.sizeOf(context).height >= 460,
      backgroundColor: Palette.of(context).surface,
      shape: const RoundedRectangleBorder(borderRadius: Radii.sheetTop),
      builder: (_) => CustomNumpadSheet(
        product: ing.product,
        initialGrams: ing.weightGrams,
        initialIsGross: ing.isGross,
        isEditing: true,
        onProductUpdated: (updatedProduct) {
          ref.read(dishProvider.notifier).updateIngredient(
                ing.id,
                ing.weightGrams,
                isGross: ing.isGross,
                product: updatedProduct,
              );
        },
        onConfirm: (grams, isGross) {
          ref.read(dishProvider.notifier).updateIngredient(
                ing.id,
                grams,
                isGross: isGross,
              );
        },
        onEditLoss: ref.read(dishProvider).process.isLegacy
            ? null
            : () {
                Navigator.pop(context);
                _editIngredientLoss(context, ing.id);
              },
        onReplaceProduct: () => _replaceIngredientProduct(ing),
        onAddAsNewRow: (grams, isGross) {
          final currentProduct = ref
                  .read(dishProvider)
                  .ingredients
                  .where((i) => i.id == ing.id)
                  .firstOrNull
                  ?.product ??
              ing.product;
          ref.read(dishProvider.notifier).addIngredient(
                currentProduct,
                grams,
                isGross: isGross,
              );
          recordRecentProduct(ref, currentProduct);
        },
        onDelete: () => _removeIngredient(ing, index),
      ),
    );
  }

  Future<void> _replaceIngredientProduct(Ingredient ing) async {
    final replacement = await SearchProductModal.pickReplacement(
      context,
      replacingName: ing.product.name,
    );
    if (!mounted || replacement == null) return;
    final dishNotifier = ref.read(dishProvider.notifier);
    final currentDish = ref.read(dishProvider);
    final currentIng = currentDish.ingredients
        .where((i) => i.id == ing.id)
        .cast<Ingredient?>()
        .firstOrNull;
    final activeIng = currentIng ?? ing;
    final prevProduct = activeIng.product;
    final prevGroup = activeIng.groupOverride;
    final prevNet = activeIng.netGramsRounded;
    final ok = dishNotifier.replaceIngredientProduct(ing.id, replacement);
    if (!ok) return;
    recordRecentProduct(ref, replacement);
    final nextIng = ref
        .read(dishProvider)
        .ingredients
        .where((i) => i.id == ing.id)
        .cast<Ingredient?>()
        .firstOrNull;
    final nextNet = nextIng?.netGramsRounded ?? prevNet;
    final netSuffix = activeIng.isGross && (nextNet - prevNet).abs() >= 0.05
        ? ' (нетто ${CalculationEngine.formatGrams(prevNet)} → ${CalculationEngine.formatGrams(nextNet)} г)'
        : '';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Заменено: ${prevProduct.name} → ${replacement.name}$netSuffix',
          ),
          action: SnackBarAction(
            label: 'Отменить',
            onPressed: () {
              dishNotifier.replaceIngredientProduct(ing.id, prevProduct);
              if (prevGroup != null) {
                dishNotifier.setIngredientGroup(ing.id, prevGroup);
              }
            },
          ),
        ),
      );
  }

  /// Подтверждение выхода с несохранёнными правками (аудит P0-3, V25-1).
  Future<bool> _confirmDiscardChanges() async {
    final p = Palette.of(context);
    final choice = await showDialog<_ExitChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Сохранить изменения перед выходом?'),
        content: const Text(
          'В блюде есть несохранённые правки. Если выйти без сохранения, они пропадут.',
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  onPressed: () async {
                    try {
                      await ref
                          .read(dishProvider.notifier)
                          .saveCurrentToLibrary();
                      if (ctx.mounted) {
                        Navigator.pop(ctx, _ExitChoice.saveAndExit);
                      }
                    } catch (e) {
                      if (ctx.mounted) Navigator.pop(ctx, _ExitChoice.stay);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              friendlyErrorMessage(
                                e,
                                prefix: 'Не удалось сохранить блюдо',
                              ),
                            ),
                          ),
                        );
                      }
                    }
                  },
                  child: const Text('Сохранить и выйти'),
                ),
                const SizedBox(height: Space.x2),
                OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, _ExitChoice.discard),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.danger,
                    side: BorderSide(color: p.danger),
                  ),
                  child: const Text('Выйти без сохранения'),
                ),
                const SizedBox(height: Space.x1),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, _ExitChoice.stay),
                  child: const Text('Остаться'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (choice == null || choice == _ExitChoice.stay) return false;
    if (choice == _ExitChoice.discard) {
      ref.read(dishProvider.notifier).discardChanges();
    }
    AppHaptics.commit();
    return true;
  }

  void _showRetentionSettingsDialog(BuildContext context, Dish dish) {
    FocusManager.instance.primaryFocus?.unfocus();
    final p = Palette.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(borderRadius: Radii.sheetTop),
      builder: (_) => _RecipeSettingsDialog(initialDish: dish),
    );
  }

  Future<void> _saveAsSemiFinished(Dish dish) async {
    final calc = ref.read(calculationResultProvider);
    if (calc == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Сначала исправьте ошибки в параметрах блюда'),
        ),
      );
      return;
    }
    if (!calc.hasYield) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Укажите вес готового блюда для пересчёта на 100 г',
          ),
        ),
      );
      return;
    }
    final rawNet = _safeGrams(() => dish.totalRawNetGrams);
    final String? anomalousYieldWarning = rawNet > 0 &&
            (calc.yieldGrams > rawNet * 3.0 || calc.yieldGrams < rawNet / 3.0)
        ? 'Выход (${UiFormat.grams(calc.yieldGrams)} г) отличается от массы '
            'сырья нетто (${UiFormat.grams(rawNet)} г) более чем в 3 раза. '
            'Проверьте вес готового блюда — иначе КБЖУ на 100 г будет искажено.'
        : null;
    final created = await CustomProductFormSheet.show(
      context,
      initialName:
          dish.title.trim().isNotEmpty ? dish.title.trim() : 'Полуфабрикат',
      initialProtein: calc.per100gProtein,
      initialFat: calc.per100gFat,
      initialCarbs: calc.per100gCarbs,
      initialKcal: calc.per100gKcal,
      initialWastePct: 0.0,
      initialIsDish: true,
      sheetTitle: 'Сохранить как полуфабрикат',
      sheetSubtitle:
          'Пищевая ценность на 100 г готового блюда сохранится в «Свои продукты».',
      warningText: anomalousYieldWarning,
    );
    if (!mounted || created == null) return;
    recordRecentProduct(ref, created);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Сохранено в «Свои продукты»: ${created.name}'),
        ),
      );
  }

  Future<void> _openScaleDialog(Dish dish) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final p = Palette.of(context);
    final res = await showModalBottomSheet<({double factor, bool scaleYield})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(borderRadius: Radii.sheetTop),
      builder: (_) => _ScaleRecipeSheet(dish: dish),
    );
    if (!mounted || res == null) return;
    final dishNotifier = ref.read(dishProvider.notifier);
    final previous = ref.read(dishProvider);
    final ok = dishNotifier.scaleIngredients(
      res.factor,
      scaleCustomYield: res.scaleYield,
    );
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Не удалось масштабировать: веса выходят за допустимые границы',
          ),
        ),
      );
      return;
    }
    AppHaptics.commit();
    final factorLabel =
        (res.factor * 100 - (res.factor * 100).round()).abs() < 0.5
            ? CalculationEngine.formatMacro(res.factor)
            : CalculationEngine.formatGrams(res.factor);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Вес ингредиентов изменён в ${factorLabel}×'),
          action: SnackBarAction(
            label: 'Отменить',
            onPressed: () {
              dishNotifier.restoreIngredientsSnapshot(
                dishId: previous.id,
                ingredients: previous.ingredients,
                customYieldGrams: previous.customYieldGrams,
              );
            },
          ),
        ),
      );
  }

  void _showClearConfirmation(BuildContext context) {
    final p = Palette.of(context);
    final dishNotifier = ref.read(dishProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Убрать все ингредиенты?'),
        content: const Text(
          'Название, способ обработки и вес останутся. Действие можно отменить.',
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton(
                  onPressed: () {
                    final previous = dishNotifier.clearIngredients();
                    Navigator.pop(ctx);
                    messenger
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: const Text('Ингредиенты убраны'),
                          action: SnackBarAction(
                            label: 'Отменить',
                            onPressed: () {
                              dishNotifier.restoreIngredientsSnapshot(
                                dishId: previous.id,
                                ingredients: previous.ingredients,
                                customYieldGrams: previous.customYieldGrams,
                              );
                            },
                          ),
                        ),
                      );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.danger,
                    side: BorderSide(color: p.danger),
                  ),
                  child: const Text('Убрать'),
                ),
                const SizedBox(height: Space.x1),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Отмена'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecipeSettingsDialog extends ConsumerStatefulWidget {
  final Dish initialDish;

  const _RecipeSettingsDialog({required this.initialDish});

  @override
  ConsumerState<_RecipeSettingsDialog> createState() =>
      _RecipeSettingsDialogState();
}

class _RecipeSettingsDialogState extends ConsumerState<_RecipeSettingsDialog> {
  late final TextEditingController _pCtrl;
  late final TextEditingController _fCtrl;
  late final TextEditingController _cCtrl;
  late HeatProcess _process;
  String? _category;
  late bool _showPer100g;
  late bool _showTitleInExport;
  late BlankMode _blankMode;
  String? _retentionError;

  @override
  void initState() {
    super.initState();
    final d = widget.initialDish;
    _process = d.process;
    _category = d.category;
    _showPer100g = d.showPer100gRowInExport;
    _showTitleInExport = d.showTitleInExport;
    _blankMode = d.blankMode;
    _pCtrl = TextEditingController(
      text: CalculationEngine.formatPercent(d.retentionProtein),
    );
    _fCtrl = TextEditingController(
      text: CalculationEngine.formatPercent(d.retentionFat),
    );
    _cCtrl = TextEditingController(
      text: CalculationEngine.formatPercent(d.retentionCarbs),
    );
  }

  @override
  void dispose() {
    _pCtrl.dispose();
    _fCtrl.dispose();
    _cCtrl.dispose();
    super.dispose();
  }

  void _fillRetention(double protein, double fat, double carbs) {
    _pCtrl.text = CalculationEngine.formatPercent(protein);
    _fCtrl.text = CalculationEngine.formatPercent(fat);
    _cCtrl.text = CalculationEngine.formatPercent(carbs);
  }

  void _apply() {
    final notifier = ref.read(dishProvider.notifier);
    final current = ref.read(dishProvider);

    if (!_process.isLegacy) {
      if (_process != current.process) {
        notifier.setHeatProcess(_process);
      }
      notifier.setCategory(_category);
      notifier.setBlankMode(_blankMode);
      notifier.toggleShowTitle(_showTitleInExport);
      notifier.toggleShowPer100gRow(_showPer100g);
      Navigator.pop(context);
      return;
    }

    final values = [_pCtrl.text, _fCtrl.text, _cCtrl.text]
        .map(CalculationEngine.parseInputDouble)
        .toList();
    // B1.2: сохранность 0 % физически невозможна (весь нутриент
    // исчез), поэтому нижняя граница — 1 %, как в валидаторе.
    if (values.any((v) => v == null || v < 1 || v > 100)) {
      setState(
        () => _retentionError = 'Введите каждый процент от 1 до 100.',
      );
      return;
    }

    final pVal = values[0]! / 100;
    final fVal = values[1]! / 100;
    final cVal = values[2]! / 100;
    final probedDish = current.copyWith(process: _process);
    final mass = _RecipeEditorScreenState._cookedMacroMass(
      probedDish,
      protein: pVal,
      fat: fVal,
      carbs: cVal,
    );
    if (mass > probedDish.effectiveYieldGrams) {
      setState(() =>
          _retentionError = 'При этих коэффициентах масса БЖУ после готовки '
              '${CalculationEngine.formatMacro(mass)} г превышает выход '
              '${CalculationEngine.formatGrams(probedDish.effectiveYieldGrams)} г. '
              'Увеличьте выход или уменьшите сохранность.');
      return;
    }

    if (_process != current.process) {
      notifier.setHeatProcess(_process);
    }
    notifier.setRetention(
      protein: pVal,
      fat: fVal,
      carbs: cVal,
    );
    notifier.setCategory(_category);
    notifier.setBlankMode(_blankMode);
    notifier.toggleShowTitle(_showTitleInExport);
    notifier.toggleShowPer100gRow(_showPer100g);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final legacy = _process.isLegacy;
    final processNote = LossClarityHints.forDishProcess(_process);
    final size = MediaQuery.sizeOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final denseDialog = textScale <= 1.2;
    final stackFooter =
        (size.width < 360 && textScale > 1.35) || size.width < 300;
    final stackRetentionFields = size.width < 360 || textScale > 1.35;

    final cancelBtn = TextButton(
      onPressed: () => Navigator.pop(context),
      child: const Text('Отмена'),
    );
    final applyBtn = FilledButton(
      onPressed: _apply,
      child: const Text('Применить', textAlign: TextAlign.center),
    );

    final dropdownMaxHeight = math.min(420.0, size.height * 0.65);
    return AppSheetScaffold(
      title: 'Параметры блюда и бланка',
      showHandle: true,
      showClose: true,
      bodyPadding:
          const EdgeInsets.fromLTRB(Space.x4, Space.x3, Space.x4, Space.x4),
      footer: stackFooter
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                applyBtn,
                const SizedBox(height: Space.x1),
                cancelBtn,
              ],
            )
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  cancelBtn,
                  const SizedBox(width: Space.x2),
                  Expanded(child: applyBtn),
                ],
              ),
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppField(
            label: 'Способ тепловой обработки',
            child: DropdownButtonFormField<HeatProcess>(
              key: const ValueKey('heat-process'),
              isDense: denseDialog,
              itemHeight: null,
              menuMaxHeight: dropdownMaxHeight,
              dropdownColor: p.surface,
              borderRadius: Radii.fieldAll,
              value: _process,
              isExpanded: true,
              decoration: InputDecoration(isDense: denseDialog),
              items: HeatProcess.values
                  .map(
                    (proc) => DropdownMenuItem(
                      value: proc,
                      child: Text(proc.titleLabel, softWrap: true),
                    ),
                  )
                  .toList(),
              onChanged: (proc) {
                if (proc == null) return;
                setState(() {
                  _process = proc;
                  _retentionError = null;
                  if (proc.isLegacy) {
                    if (widget.initialDish.process.isLegacy) {
                      _fillRetention(
                        widget.initialDish.retentionProtein,
                        widget.initialDish.retentionFat,
                        widget.initialDish.retentionCarbs,
                      );
                    } else {
                      _fillRetention(
                        kLegacyRetentionProtein,
                        kLegacyRetentionFat,
                        kLegacyRetentionCarbs,
                      );
                    }
                  }
                });
              },
            ),
          ),
          const SizedBox(height: Space.x1),
          Text(
            legacy
                ? 'Старый расчёт: одна тройка сохранности на всё '
                    'блюдо (по умолчанию 94/88/91\u202F%), выход = сумма '
                    'нетто, если вес готового блюда не указан.'
                : 'Потери белков, жиров и углеводов — по таблице '
                    'потерь для группы каждого продукта (МР\u00A02.3.0419-26). Вес готового блюда вводите сами.',
            key: const ValueKey('process-hint'),
            style: AppTypography.caption.copyWith(color: p.inkSecondary),
          ),
          const SizedBox(height: Space.x4),
          AppField(
            label: 'Категория блюда',
            child: DropdownButtonFormField<String?>(
              key: const ValueKey('dish-category-field'),
              isDense: denseDialog,
              itemHeight: null,
              menuMaxHeight: dropdownMaxHeight,
              dropdownColor: p.surface,
              borderRadius: Radii.fieldAll,
              value: _category,
              isExpanded: true,
              decoration: InputDecoration(isDense: denseDialog),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Без категории', softWrap: true),
                ),
                for (final item in DishCategories.all)
                  DropdownMenuItem<String?>(
                    value: item.id,
                    child: Text(item.label, softWrap: true),
                  ),
              ],
              onChanged: (cat) => setState(() => _category = cat),
            ),
          ),
          if (processNote != null) ...[
            const SizedBox(height: Space.x2),
            Container(
              key: const ValueKey('process-clarity-hint'),
              padding: const EdgeInsets.all(Space.x2),
              decoration: BoxDecoration(
                color: p.accentSoft,
                borderRadius: Radii.fieldAll,
              ),
              child: Text(
                processNote,
                style: AppTypography.caption.copyWith(color: p.ink),
              ),
            ),
          ],
          if (legacy) ...[
            const SizedBox(height: Space.x4),
            Text(
              'Коэффициенты сохранности нутриентов при готовке (%)',
              style: AppTypography.label.copyWith(color: p.ink),
            ),
            const SizedBox(height: Space.x1),
            Text(
              'Одна тройка на всё блюдо — так считались рецептуры '
              'до 03.11.2026. 94/88/91\u202F% — средние потери 6/12/9\u202F% '
              '(МР\u00A02.3.0419-26, прил. 5).',
              style: AppTypography.caption.copyWith(color: p.inkSecondary),
            ),
            const SizedBox(height: Space.x2),
            Wrap(
              spacing: Space.x2,
              runSpacing: Space.x2,
              children: [
                ActionChip(
                  label: const Text('Старый расчёт (94/88/91%)'),
                  onPressed: () => setState(
                    () => _fillRetention(
                      kLegacyRetentionProtein,
                      kLegacyRetentionFat,
                      kLegacyRetentionCarbs,
                    ),
                  ),
                ),
                ActionChip(
                  label: const Text('Без потерь (100%)'),
                  onPressed: () => setState(() => _fillRetention(1, 1, 1)),
                ),
              ],
            ),
            const SizedBox(height: Space.x3),
            if (stackRetentionFields) ...[
              AppField(
                label: 'Белки',
                child: TextField(
                  key: const ValueKey('retention-protein-field'),
                  controller: _pCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    suffixText: '%',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(height: Space.x2),
              AppField(
                label: 'Жиры',
                child: TextField(
                  controller: _fCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    suffixText: '%',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(height: Space.x2),
              AppField(
                label: 'Углеводы',
                child: TextField(
                  controller: _cCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    suffixText: '%',
                    isDense: true,
                  ),
                ),
              ),
            ] else
              Row(
                children: [
                  Expanded(
                    child: AppField(
                      label: 'Белки',
                      child: TextField(
                        key: const ValueKey('retention-protein-field'),
                        controller: _pCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          suffixText: '%',
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: AppField(
                      label: 'Жиры',
                      child: TextField(
                        controller: _fCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          suffixText: '%',
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: AppField(
                      label: 'Углеводы',
                      child: TextField(
                        controller: _cCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          suffixText: '%',
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            if (_retentionError != null) ...[
              const SizedBox(height: Space.x2),
              Text(
                _retentionError!,
                style: AppTypography.caption.copyWith(color: p.danger),
              ),
            ],
          ],
          Divider(color: p.divider, height: Space.x6),
          Text(
            'Настройки бланка',
            style: AppTypography.headline.copyWith(color: p.ink),
          ),
          const SizedBox(height: Space.x3),
          AppField(
            label: 'Режим бланка',
            child: DropdownButtonFormField<BlankMode>(
              isDense: denseDialog,
              itemHeight: null,
              menuMaxHeight: dropdownMaxHeight,
              dropdownColor: p.surface,
              borderRadius: Radii.fieldAll,
              value: _blankMode,
              isExpanded: true,
              decoration: InputDecoration(isDense: denseDialog),
              items: BlankMode.values
                  .map(
                    (mode) => DropdownMenuItem(
                      value: mode,
                      child: Text(mode.shortName, softWrap: true),
                    ),
                  )
                  .toList(),
              onChanged: (mode) {
                if (mode != null) {
                  setState(() => _blankMode = mode);
                }
              },
            ),
          ),
          const SizedBox(height: Space.x2),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            title: Text(
              'Название в шапке бланка',
              style: AppTypography.bodySm.copyWith(color: p.ink),
            ),
            value: _showTitleInExport,
            onChanged: (val) => setState(() => _showTitleInExport = val),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            title: Text(
              'Строка КБЖУ на 100 г в бланке',
              style: AppTypography.bodySm.copyWith(color: p.ink),
            ),
            subtitle: Text(
              'По умолчанию скрыта для 1:1 совпадения с типовым бланком',
              style: AppTypography.caption.copyWith(color: p.inkSecondary),
            ),
            value: _showPer100g,
            onChanged: (val) => setState(() => _showPer100g = val),
          ),
        ],
      ),
    );
  }
}

class _ScaleRecipeSheet extends StatefulWidget {
  final Dish dish;

  const _ScaleRecipeSheet({required this.dish});

  @override
  State<_ScaleRecipeSheet> createState() => _ScaleRecipeSheetState();
}

class _ScaleRecipeSheetState extends State<_ScaleRecipeSheet> {
  static const List<double> _presets = [0.5, 1.5, 2.0, 3.0, 5.0];
  static const List<int> _targetPresets = [500, 1000, 2000, 5000];

  late final TextEditingController _ctrl;
  late final TextEditingController _targetCtrl;
  bool _byTargetWeight = false;
  bool _targetYieldBasis = true;
  double _factor = 2.0;
  bool _scaleYield = true;
  String? _error;
  String? _targetError;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: '2');
    _targetYieldBasis = widget.dish.customYieldGrams != null &&
        widget.dish.customYieldGrams! >=
            CalculationValidation.minCustomYieldGrams;
    _targetCtrl = TextEditingController(text: '1000');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _targetCtrl.dispose();
    super.dispose();
  }

  void _selectPreset(double factor) {
    final text = CalculationEngine.formatGrams(factor);
    setState(() {
      _factor = factor;
      _error = null;
      _ctrl.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
  }

  void _selectTargetPreset(int grams) {
    final text = grams.toString();
    setState(() {
      _targetError = null;
      _targetCtrl.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final size = MediaQuery.sizeOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stackFooter =
        (size.width < 360 && textScale > 1.35) || size.width < 300;
    final rawNet = _RecipeEditorScreenState._safeGrams(
      () => widget.dish.totalRawNetGrams,
    );
    final hasCustomYield = widget.dish.customYieldGrams != null &&
        widget.dish.customYieldGrams! >=
            CalculationValidation.minCustomYieldGrams;
    final currentYield = widget.dish.customYieldGrams ?? 0.0;
    final useYieldBasis = hasCustomYield && _targetYieldBasis;
    final targetBaseGrams = useYieldBasis ? currentYield : rawNet;

    double? effectiveFactor;
    String? computedTargetError;
    if (_byTargetWeight) {
      final targetVal = CalculationEngine.parseInputDouble(_targetCtrl.text);
      if (targetBaseGrams <= 0) {
        computedTargetError = 'Нет базовой массы для расчёта';
      } else if (targetVal == null ||
          !targetVal.isFinite ||
          targetVal < 1 ||
          targetVal > CalculationValidation.maxCustomYieldGrams) {
        computedTargetError = 'Введите массу от 1 до 9\u202F999\u202F999 г';
      } else {
        final candidate = targetVal / targetBaseGrams;
        if (!candidate.isFinite || candidate < 0.01 || candidate > 1000) {
          computedTargetError = 'Множитель выходит за пределы 0,01–1000×';
        } else {
          effectiveFactor = candidate;
        }
      }
    } else {
      final parsed = CalculationEngine.parseInputDouble(_ctrl.text);
      if (parsed != null &&
          parsed.isFinite &&
          parsed >= 0.01 &&
          parsed <= 1000 &&
          _error == null) {
        effectiveFactor = parsed;
      }
    }

    final valid = effectiveFactor != null;
    final applyScaleYield =
        (_byTargetWeight && useYieldBasis) ? true : _scaleYield;

    final cancelBtn = TextButton(
      onPressed: () => Navigator.pop(context),
      child: const Text('Отмена'),
    );
    final applyBtn = FilledButton(
      key: const ValueKey('scale-apply-btn'),
      onPressed: valid
          ? () => Navigator.pop(
                context,
                (factor: effectiveFactor!, scaleYield: applyScaleYield),
              )
          : null,
      child: const Text('Применить масштаб', textAlign: TextAlign.center),
    );

    return AppSheetScaffold(
      title: 'Масштабировать веса',
      subtitle: 'Вес сырья меняется пропорционально.',
      showHandle: true,
      showClose: true,
      bodyPadding:
          const EdgeInsets.fromLTRB(Space.x4, Space.x3, Space.x4, Space.x4),
      footer: stackFooter
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                applyBtn,
                const SizedBox(height: Space.x1),
                cancelBtn,
              ],
            )
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  cancelBtn,
                  const SizedBox(width: Space.x2),
                  Expanded(child: applyBtn),
                ],
              ),
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            key: const ValueKey('scale-mode-segmented'),
            showSelectedIcon: false,
            style: AppSegmentedStyle.of(p, compact: true),
            segments: const [
              ButtonSegment<bool>(
                value: false,
                label: Text(
                  'Множитель',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ButtonSegment<bool>(
                value: true,
                label: Text(
                  'Целевой вес',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            selected: {_byTargetWeight},
            onSelectionChanged: (sel) {
              if (sel.isEmpty) return;
              AppHaptics.toggle();
              setState(() => _byTargetWeight = sel.first);
            },
          ),
          const SizedBox(height: Space.x3),
          if (!_byTargetWeight) ...[
            Wrap(
              spacing: Space.x2,
              runSpacing: Space.x1,
              children: [
                for (final preset in _presets)
                  ChoiceChip(
                    key: ValueKey('scale-preset-$preset'),
                    label: Text('×${CalculationEngine.formatGrams(preset)}'),
                    selected:
                        (_factor - preset).abs() < 0.001 && _error == null,
                    showCheckmark: false,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) => _selectPreset(preset),
                  ),
              ],
            ),
            const SizedBox(height: Space.x3),
            AppField(
              label: 'Множитель',
              child: TextField(
                key: const ValueKey('scale-factor-field'),
                controller: _ctrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: AppTypography.num.copyWith(color: p.ink),
                decoration: InputDecoration(
                  hintText: 'Например, 2 или 0,5',
                  suffixText: '×',
                  errorText: _error,
                ),
                onChanged: (text) {
                  final v = CalculationEngine.parseInputDouble(text);
                  setState(() {
                    if (v == null || !v.isFinite || v < 0.01 || v > 1000) {
                      _error = 'Введите множитель от 0,01 до 1000';
                    } else {
                      _factor = v;
                      _error = null;
                    }
                  });
                },
              ),
            ),
          ] else ...[
            if (hasCustomYield) ...[
              Wrap(
                spacing: Space.x2,
                runSpacing: Space.x1,
                children: [
                  ChoiceChip(
                    key: const ValueKey('scale-target-basis-yield'),
                    label: Text(
                      'Выход блюда (${CalculationEngine.formatGrams(currentYield)} г)',
                    ),
                    selected: _targetYieldBasis,
                    showCheckmark: false,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) => setState(() => _targetYieldBasis = true),
                  ),
                  ChoiceChip(
                    key: const ValueKey('scale-target-basis-raw'),
                    label: Text(
                      'Сырьё нетто (${CalculationEngine.formatGrams(rawNet)} г)',
                    ),
                    selected: !_targetYieldBasis,
                    showCheckmark: false,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) =>
                        setState(() => _targetYieldBasis = false),
                  ),
                ],
              ),
              const SizedBox(height: Space.x2),
            ] else
              Padding(
                padding: const EdgeInsets.only(bottom: Space.x2),
                child: Text(
                  'Пересчёт по нетто сырья (${CalculationEngine.formatGrams(rawNet)} г), так как выход не указан.',
                  style: AppTypography.caption.copyWith(color: p.inkSecondary),
                ),
              ),
            Wrap(
              spacing: Space.x2,
              runSpacing: Space.x1,
              children: [
                for (final preset in _targetPresets)
                  ChoiceChip(
                    key: ValueKey('scale-target-preset-$preset'),
                    label: Text('$preset г'),
                    selected: CalculationEngine.parseInputDouble(
                              _targetCtrl.text,
                            ) ==
                            preset.toDouble() &&
                        computedTargetError == null,
                    showCheckmark: false,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) => _selectTargetPreset(preset),
                  ),
              ],
            ),
            const SizedBox(height: Space.x3),
            AppField(
              label: useYieldBasis
                  ? 'Нужный вес готового блюда'
                  : 'Нужное сырьё нетто',
              child: TextField(
                key: const ValueKey('scale-target-field'),
                controller: _targetCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: AppTypography.num.copyWith(color: p.ink),
                decoration: InputDecoration(
                  hintText: 'Например, 1000',
                  suffixText: 'г',
                  errorText: _targetError ?? computedTargetError,
                ),
                onChanged: (_) => setState(() => _targetError = null),
              ),
            ),
          ],
          if (hasCustomYield && !(_byTargetWeight && useYieldBasis)) ...[
            const SizedBox(height: Space.x2),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              title: Text(
                'Менять и выход блюда',
                style: AppTypography.bodySm.copyWith(color: p.ink),
              ),
              value: _scaleYield,
              onChanged: (v) => setState(() => _scaleYield = v),
            ),
          ],
          if (valid && rawNet > 0) ...[
            const SizedBox(height: Space.x2),
            Container(
              padding: const EdgeInsets.all(Space.x3),
              decoration: BoxDecoration(
                color: p.sunken,
                borderRadius: Radii.fieldAll,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_byTargetWeight)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.x1),
                      child: Text(
                        'Коэффициент: ×${CalculationEngine.formatMacro(effectiveFactor)}',
                        key: const ValueKey('scale-computed-factor'),
                        style: AppTypography.numSm.copyWith(
                          color: p.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  Text(
                    'Сырьё нетто: ${UiFormat.grams(rawNet)} г → '
                    '${UiFormat.grams(CalculationMath.round1(rawNet * effectiveFactor))} г',
                    style: AppTypography.numSm.copyWith(color: p.ink),
                  ),
                  if (hasCustomYield && applyScaleYield)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.x1),
                      child: Text(
                        'Вес готового блюда: ${UiFormat.grams(currentYield)} г → '
                        '${UiFormat.grams(CalculationMath.round1(currentYield * effectiveFactor))} г',
                        style:
                            AppTypography.numSm.copyWith(color: p.inkSecondary),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
