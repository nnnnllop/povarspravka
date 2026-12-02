import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/calculation/calculation_engine.dart';
import '../../core/calculation/models/dish.dart';
import '../../core/calculation/models/heat_process.dart';
import '../../core/calculation/models/product.dart';
import '../../core/theme/app_haptics.dart';
import '../../core/theme/app_space.dart';
import '../../core/theme/app_typography.dart';
import '../../data/repositories/backup_file_service.dart';
import '../../data/repositories/backup_service.dart';
import '../../data/repositories/custom_products_repository.dart';
import '../providers/dish_provider.dart';
import '../providers/search_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/app_buttons.dart';
import '../widgets/app_field.dart';
import '../widgets/app_sheet.dart';
import '../widgets/readable_layout.dart';
import '../widgets/batch_export_sheet.dart';
import '../widgets/dish_comparison_sheet.dart';
import '../widgets/instrument_widgets.dart';
import '../widgets/menu_builder_sheet.dart';
import '../widgets/persistence_error_banner.dart';
import '../widgets/share_recipe_sheet.dart';
import 'recipe_editor_screen.dart';
import 'search_product_modal.dart';

/// Главный экран: активный черновик, библиотека «Мои блюда» и нижний док
/// («Новый расчёт» и «Справочник»). Допущения вынесены в шторку «Как считается».
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

enum _LibrarySort {
  newest('Недавно изменённые'),
  title('По названию (А–Я)'),
  kcalDesc('По ккал: сначала больше'),
  kcalAsc('По ккал: сначала меньше');

  final String label;
  const _LibrarySort(this.label);
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final TextEditingController _librarySearchCtrl = TextEditingController();
  bool _librarySearchOpen = false;
  String _libraryQuery = '';
  String? _selectedCategory;
  _LibrarySort _librarySort = _LibrarySort.newest;
  bool _selectionMode = false;
  final Set<String> _selectedDishIds = <String>{};

  void _toggleDishSelection(String dishId) {
    AppHaptics.toggle();
    setState(() {
      _selectionMode = true;
      if (!_selectedDishIds.add(dishId)) {
        _selectedDishIds.remove(dishId);
      }
    });
  }

  void _enterSelectionMode() {
    AppHaptics.toggle();
    setState(() {
      _selectionMode = true;
      _selectedDishIds.clear();
    });
  }

  void _startSelection(String dishId) {
    AppHaptics.toggle();
    setState(() {
      _selectionMode = true;
      _selectedDishIds.add(dishId);
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedDishIds.clear();
    });
  }

  @override
  void dispose() {
    _librarySearchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final activeDish = ref.watch(dishProvider);
    final savedDishes = ref.watch(savedDishesProvider);
    final recoveryNotice = ref.watch(storageRecoveryNoticeProvider);
    final compatibilityNotice = ref.watch(storageCompatibilityNoticeProvider);
    final persistenceError = ref.watch(persistenceErrorProvider);
    final isLoadError = ref.watch(persistenceIsLoadErrorProvider);
    final savedDishesError = ref.watch(savedDishesErrorProvider);
    final dishById = <String, Dish>{for (final d in savedDishes) d.id: d};
    final width = MediaQuery.sizeOf(context).width;
    final gutter = Space.gutter(width);
    final listHPad = math.max(gutter, (width - Space.maxWidth) / 2);
    final hasActiveDraft =
        activeDish.ingredients.isNotEmpty || activeDish.title.trim().isNotEmpty;

    final usedCategoryIds = <String>{
      for (final d in savedDishes)
        if (d.category != null) d.category!,
    };
    final usedCategories = [
      for (final item in DishCategories.all)
        if (usedCategoryIds.contains(item.id)) item,
    ];
    final activeCategoryFilter = (_selectedCategory != null &&
            usedCategoryIds.contains(_selectedCategory))
        ? _selectedCategory
        : null;

    final showSearchToggle = savedDishes.length >= 2;
    final showSearchInput = _librarySearchOpen ||
        savedDishes.length >= 6 ||
        _libraryQuery.isNotEmpty;
    final normQuery = CustomProductsRepository.normalizeText(_libraryQuery);
    final filteredDishes = savedDishes.where((d) {
      if (activeCategoryFilter != null && d.category != activeCategoryFilter) {
        return false;
      }
      if (normQuery.isEmpty) return true;
      final t = d.title.trim().isEmpty
          ? 'блюдо без названия'
          : CustomProductsRepository.normalizeText(d.title);
      return t.contains(normQuery);
    }).toList();

    String sortKey(Dish d) {
      final raw =
          d.title.trim().isEmpty ? 'блюдо без названия' : d.title.trim();
      return raw.toLowerCase().replaceAll('ё', 'е\u0001');
    }

    if (_librarySort == _LibrarySort.title) {
      filteredDishes.sort((a, b) => sortKey(a).compareTo(sortKey(b)));
    } else if (_librarySort == _LibrarySort.kcalDesc ||
        _librarySort == _LibrarySort.kcalAsc) {
      final asc = _librarySort == _LibrarySort.kcalAsc;
      final kcalById = <String, double>{
        for (final d in filteredDishes)
          d.id: (() {
            final c = CalculationEngine.tryCalculate(d);
            return (c != null && c.hasYield) ? c.per100gKcal : -1.0;
          })(),
      };
      filteredDishes.sort((a, b) {
        final ka = kcalById[a.id] ?? -1.0;
        final kb = kcalById[b.id] ?? -1.0;
        // Блюда без выхода всегда внизу списка.
        if (ka < 0 && kb < 0) return sortKey(a).compareTo(sortKey(b));
        if (ka < 0) return 1;
        if (kb < 0) return -1;
        final cmp = asc ? ka.compareTo(kb) : kb.compareTo(ka);
        if (cmp != 0) return cmp;
        return sortKey(a).compareTo(sortKey(b));
      });
    } else {
      filteredDishes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    }

    final liveIds = {for (final d in savedDishes) d.id};
    _selectedDishIds.removeWhere((id) => !liveIds.contains(id));
    final selectedDishes = [
      for (final id in _selectedDishIds)
        if (dishById[id] != null) dishById[id]!,
    ];
    final isSelecting = _selectionMode || selectedDishes.isNotEmpty;
    final visibleIds = {for (final d in filteredDishes) d.id};
    final hiddenSelectedCount =
        selectedDishes.where((d) => !visibleIds.contains(d.id)).length;
    final allVisibleSelected =
        visibleIds.isNotEmpty && visibleIds.every(_selectedDishIds.contains);
    final compactSelectionActions = AppLayout.isNarrow(width) ||
        AppLayout.isLargeText(MediaQuery.textScalerOf(context).scale(1.0));

    final titleStyle = AppTypography.title.copyWith(color: p.ink);
    final titlePainter = TextPainter(
      text: TextSpan(text: 'Поварская справка', style: titleStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width - Space.x8 - IconSizes.lg - Space.x1);
    final titleHeight = titlePainter.height;
    final titleLines = titlePainter.computeLineMetrics();
    // При переносе бренда значок держит центр первой строки, а не блока.
    final titleWraps = titleLines.length > 1;
    final glyphTopInset = titleWraps
        ? ((titleLines.first.height - IconSizes.lg) / 2)
            .clamp(0.0, double.infinity)
        : 0.0;
    // Ширина бренда одной строкой (без переноса) против слота в AppBar.
    final titleOverflowsBar =
        titlePainter.maxIntrinsicWidth + IconSizes.lg + Space.x1 >
            width -
                Space.x4 -
                Space.x5 -
                kMinTapTarget * (savedDishes.length >= 2 ? 2 : 1);
    // R3-01: 350–360 dp; R4-03: узкий экран (<360 dp) с крупным текстом —
    // бренд уходит отдельной строкой под кнопки и переносится по словам.
    // В режиме выбора шапку занимает «Выбрано N», бренда там нет.
    final separateTitle = titleOverflowsBar &&
        ((width >= 350 && width <= 360) ||
            (!isSelecting &&
                AppLayout.isNarrow(width) &&
                AppLayout.isLargeText(
                    MediaQuery.textScalerOf(context).scale(1.0))));
    titlePainter.dispose();

    return PopScope(
      canPop: !isSelecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && isSelecting) {
          _exitSelectionMode();
        }
      },
      child: Scaffold(
        backgroundColor: p.canvas,
        appBar: isSelecting
            ? AppBar(
                toolbarHeight: kToolbarHeight,
                backgroundColor: p.surface,
                foregroundColor: p.ink,
                shape: Border(bottom: BorderSide(color: p.divider)),
                leading: IconButton(
                  key: const ValueKey('selection-close-btn'),
                  tooltip: 'Отменить выбор',
                  icon: Icon(Icons.close_rounded, color: p.ink),
                  onPressed: _exitSelectionMode,
                ),
                title: Semantics(
                  liveRegion: true,
                  child: Text(
                    hiddenSelectedCount > 0
                        ? 'Выбрано ${selectedDishes.length} · скрыто $hiddenSelectedCount'
                        : 'Выбрано ${selectedDishes.length}',
                    style: AppTypography.headline.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                actions: [
                  if (selectedDishes.isNotEmpty &&
                      (allVisibleSelected ||
                          visibleIds.isEmpty ||
                          hiddenSelectedCount > 0))
                    compactSelectionActions
                        ? IconButton(
                            key: const ValueKey('selection-clear-all-btn'),
                            tooltip: 'Снять всё',
                            icon: Icon(
                              Icons.layers_clear_rounded,
                              color: p.inkSecondary,
                            ),
                            onPressed: () {
                              AppHaptics.toggle();
                              setState(() => _selectedDishIds.clear());
                            },
                          )
                        : TextButton(
                            key: const ValueKey('selection-clear-all-btn'),
                            onPressed: () {
                              AppHaptics.toggle();
                              setState(() => _selectedDishIds.clear());
                            },
                            child: const Text('Снять всё'),
                          )
                  else if (!allVisibleSelected && visibleIds.isNotEmpty)
                    compactSelectionActions
                        ? IconButton(
                            key: const ValueKey('selection-toggle-all-btn'),
                            tooltip: 'Выбрать все видимые',
                            icon: Icon(Icons.select_all_rounded,
                                color: p.accent),
                            onPressed: () {
                              AppHaptics.toggle();
                              setState(() {
                                _selectedDishIds.addAll(visibleIds);
                              });
                            },
                          )
                        : TextButton(
                            key: const ValueKey('selection-toggle-all-btn'),
                            onPressed: () {
                              AppHaptics.toggle();
                              setState(() {
                                _selectedDishIds.addAll(visibleIds);
                              });
                            },
                            child: Text(
                              'Выбрать всё',
                              style: TextStyle(color: p.accent),
                            ),
                          ),
                ],
              )
            : AppBar(
                toolbarHeight: kToolbarHeight,
                titleSpacing: Space.x2,
                title: Row(
                  children: [
                    if (!separateTitle) ...[
                      const AppScaleGlyph(size: IconSizes.lg),
                      const SizedBox(width: Space.x1),
                      Expanded(
                        child: Text('Поварская справка', style: titleStyle),
                      ),
                    ],
                  ],
                ),
                bottom: null,
                actions: [
                  if (savedDishes.length >= 2)
                    PopupMenuButton<String>(
                      key: const ValueKey('home-overflow-btn'),
                      tooltip: 'Действия с библиотекой',
                      icon: Icon(Icons.more_vert_rounded, color: p.inkSecondary),
                      onSelected: (_) => _enterSelectionMode(),
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          key: ValueKey('home-select-mode-btn'),
                          value: 'select',
                          child: Text('Выбрать блюда'),
                        ),
                      ],
                    ),
                  IconButton(
                    tooltip: 'Настройки и справка',
                    icon: Icon(Icons.settings_outlined, color: p.inkSecondary),
                    onPressed: () => _showHowItWorks(context),
                  ),
                  const SizedBox(width: Space.x5),
                ],
              ),
        body: Column(
          children: [
            if (separateTitle)
              SizedBox(
                height: titleHeight + Space.x2,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                      Space.x4, 0, Space.x4, Space.x2),
                  child: Row(
                    crossAxisAlignment: titleWraps
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(top: glyphTopInset),
                        child: const AppScaleGlyph(size: IconSizes.lg),
                      ),
                      const SizedBox(width: Space.x1),
                      Expanded(
                        child: Text('Поварская справка', style: titleStyle),
                      ),
                    ],
                  ),
                ),
              ),
            if (persistenceError != null || savedDishesError != null)
              AppContentFrame(
                child: PersistenceErrorBanner(
                  margin:
                      EdgeInsets.fromLTRB(gutter, Space.x2, gutter, Space.x2),
                  icon: isLoadError && persistenceError != null
                      ? Icons.error_outline_rounded
                      : Icons.cloud_off,
                  message: isLoadError && persistenceError != null
                      ? 'Библиотека не открылась.\nДанные на месте.'
                      : 'Ошибка сохранения: изменения не сохранены на диск',
                  onRetry: () async {
                    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
                    var ok = true;
                    if (ref.read(persistenceErrorProvider) != null) {
                      ok = await ref
                              .read(dishProvider.notifier)
                              .retryPersistence() &&
                          ok;
                    }
                    if (ref.read(savedDishesErrorProvider) != null) {
                      ok = await ref
                              .read(savedDishesProvider.notifier)
                              .retryLastOperation() &&
                          ok;
                    }
                    return ok;
                  },
                ),
              ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                    listHPad,
                    MediaQuery.sizeOf(context).height <= 400 ? 0 : Space.x2,
                    listHPad,
                    Space.x6),
                children: [
                  if (recoveryNotice != null) ...[
                    _NoticeBanner(
                      bannerKey: const Key('storage-recovery-banner'),
                      icon: Icons.restore_rounded,
                      message: recoveryNotice,
                      onDismiss: () => ref
                          .read(storageRecoveryNoticeProvider.notifier)
                          .state = null,
                    ),
                    const SizedBox(height: Space.x3),
                  ],
                  if (compatibilityNotice != null) ...[
                    _NoticeBanner(
                      bannerKey: const Key('storage-compatibility-banner'),
                      icon: Icons.info_outline_rounded,
                      message: compatibilityNotice,
                      onDismiss: () => ref
                          .read(storageCompatibilityNoticeProvider.notifier)
                          .state = null,
                    ),
                    const SizedBox(height: Space.x3),
                  ],
                  if (hasActiveDraft && !isSelecting) ...[
                    _ActiveDraftCard(
                      dish: activeDish,
                      onOpen: () => _openEditor(context),
                    ),
                    SizedBox(
                        height: MediaQuery.sizeOf(context).height <= 400
                            ? Space.x2
                            : Space.x4),
                  ],

                  // ── Мои блюда ────────────────────────────────────────────────
                  _SectionHeader(
                    title: 'Мои блюда',
                    countBadge: isSelecting || savedDishes.isEmpty
                        ? null
                        : (filteredDishes.length == savedDishes.length
                            ? '${savedDishes.length}'
                            : '${filteredDishes.length} из ${savedDishes.length}'),
                    onSearchToggle: showSearchToggle && savedDishes.length < 6
                        ? () {
                            setState(() {
                              _librarySearchOpen = !_librarySearchOpen;
                              if (!_librarySearchOpen) {
                                _librarySearchCtrl.clear();
                                _libraryQuery = '';
                              }
                            });
                          }
                        : null,
                    searchActive: _librarySearchOpen,
                    sortControl: savedDishes.length >= 2
                        ? PopupMenuButton<_LibrarySort>(
                            key: const ValueKey('home-library-sort-btn'),
                            tooltip: 'Сортировка блюд',
                            position: PopupMenuPosition.under,
                            initialValue: _librarySort,
                            onSelected: (sort) {
                              AppHaptics.toggle();
                              setState(() => _librarySort = sort);
                            },
                            icon: Icon(
                              Icons.sort_rounded,
                              size: IconSizes.xs,
                              color: _librarySort != _LibrarySort.newest
                                  ? p.accent
                                  : p.inkSecondary,
                            ),
                            itemBuilder: (_) => [
                              for (final option in _LibrarySort.values)
                                PopupMenuItem<_LibrarySort>(
                                  value: option,
                                  child: Row(
                                    children: [
                                      Icon(
                                        option == _librarySort
                                            ? Icons.check_rounded
                                            : Icons.circle,
                                        size: option == _librarySort ? 18 : 0,
                                        color: p.accent,
                                      ),
                                      if (option == _librarySort)
                                        const SizedBox(width: Space.x2),
                                      Expanded(child: Text(option.label)),
                                    ],
                                  ),
                                ),
                            ],
                          )
                        : null,
                    categoryControl:
                        AppLayout.isShort(MediaQuery.sizeOf(context).height) &&
                                usedCategories.isNotEmpty
                            ? PopupMenuButton<String>(
                                tooltip: 'Категория',
                                icon: Icon(Icons.filter_list_rounded,
                                    color: p.inkSecondary),
                                initialValue: activeCategoryFilter ?? '',
                                onSelected: (value) {
                                  AppHaptics.toggle();
                                  setState(() => _selectedCategory =
                                      value.isEmpty ? null : value);
                                },
                                itemBuilder: (_) => [
                                  const PopupMenuItem(
                                      value: '', child: Text('Все')),
                                  for (final cat in usedCategories)
                                    PopupMenuItem(
                                        value: cat.id, child: Text(cat.label)),
                                ],
                              )
                            : null,
                  ),
                  if (!AppLayout.isShort(MediaQuery.sizeOf(context).height) &&
                      usedCategories.isNotEmpty) ...[
                    const SizedBox(height: Space.x2),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            key: const ValueKey('home-cat-all'),
                            label: const Text('Все'),
                            selected: activeCategoryFilter == null,
                            showCheckmark: false,
                            clipBehavior: Clip.antiAlias,
                            materialTapTargetSize: MaterialTapTargetSize.padded,
                            onSelected: (_) {
                              AppHaptics.toggle();
                              setState(() => _selectedCategory = null);
                            },
                          ),
                          for (final cat in usedCategories) ...[
                            const SizedBox(width: Space.x2),
                            ChoiceChip(
                              key: ValueKey('home-cat-${cat.id}'),
                              label: Text(cat.label),
                              selected: activeCategoryFilter == cat.id,
                              showCheckmark: false,
                              clipBehavior: Clip.antiAlias,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                              onSelected: (_) {
                                AppHaptics.toggle();
                                setState(() {
                                  _selectedCategory =
                                      activeCategoryFilter == cat.id
                                          ? null
                                          : cat.id;
                                });
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (showSearchInput && savedDishes.isNotEmpty) ...[
                    const SizedBox(height: Space.x2),
                    TextField(
                      key: const ValueKey('home-library-search'),
                      controller: _librarySearchCtrl,
                      autofocus: _librarySearchOpen,
                      onChanged: (v) => setState(() => _libraryQuery = v),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Поиск по моим блюдам…',
                        prefixIcon: Icon(Icons.search_rounded,
                            size: IconSizes.md, color: p.inkMuted),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: Radii.fieldAll,
                          borderSide: BorderSide(color: p.accent, width: 1.5),
                        ),
                        suffixIcon: _libraryQuery.isNotEmpty
                            ? IconButton(
                                tooltip: 'Очистить поиск',
                                icon: Icon(Icons.close_rounded,
                                    size: IconSizes.btn, color: p.inkMuted),
                                onPressed: () {
                                  _librarySearchCtrl.clear();
                                  setState(() => _libraryQuery = '');
                                },
                              )
                            : null,
                      ),
                    ),
                  ],
                  const SizedBox(height: Space.x2),
                  if (savedDishes.isEmpty &&
                      !(isLoadError && persistenceError != null))
                    _EmptyLibrary(palette: p)
                  else if (savedDishes.isNotEmpty && filteredDishes.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(Space.x4),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: Radii.cardAll,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _libraryQuery.trim().isNotEmpty
                                  ? 'По запросу «${_libraryQuery.trim()}» блюд не найдено'
                                  : 'В выбранной категории блюд не найдено',
                              style: AppTypography.bodySm
                                  .copyWith(color: p.inkSecondary),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              _librarySearchCtrl.clear();
                              setState(() {
                                _libraryQuery = '';
                                _selectedCategory = null;
                              });
                            },
                            child: const Text('Сбросить'),
                          ),
                        ],
                      ),
                    )
                  else
                    for (var i = 0; i < filteredDishes.length; i++)
                      _SavedDishCard(
                        dish: filteredDishes[i],
                        isFirst: i == 0,
                        isLast: i == filteredDishes.length - 1,
                        isSelecting: isSelecting,
                        isSelected:
                            _selectedDishIds.contains(filteredDishes[i].id),
                        onToggleSelect: () =>
                            _toggleDishSelection(filteredDishes[i].id),
                        onStartSelect: () =>
                            _startSelection(filteredDishes[i].id),
                      ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: isSelecting
            ? _SelectionDock(
                selectedCount: selectedDishes.length,
                onCompare: selectedDishes.length == 2
                    ? () => DishComparisonSheet.show(
                          context,
                          first: selectedDishes[0],
                          second: selectedDishes[1],
                        )
                    : null,
                onMenu: selectedDishes.isNotEmpty
                    ? () => MenuBuilderSheet.show(
                          context,
                          dishes: selectedDishes,
                        )
                    : null,
                onExport: selectedDishes.isNotEmpty
                    ? () => BatchExportSheet.show(
                          context,
                          dishes: selectedDishes,
                        )
                    : null,
                onDelete: selectedDishes.isNotEmpty
                    ? () => _deleteSelectedDishes(context, selectedDishes)
                    : null,
              )
            : _HomeDock(
                onNewCalculation: () => _newCalculation(context, ref),
                onCatalog: () => _openCatalog(context),
              ),
      ),
    );
  }

  void _openEditor(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const RecipeEditorScreen()),
    );
  }

  Future<void> _newCalculation(BuildContext context, WidgetRef ref) async {
    AppHaptics.commit();
    final notifier = ref.read(dishProvider.notifier);
    if (notifier.isDirty) {
      final ok = await _confirmReplaceDirtyDraft(context, ref);
      if (!ok || !context.mounted) return;
    } else if (ref.read(dishProvider).ingredients.isNotEmpty) {
      // Чистый активный черновик с составом фиксируем в библиотеке перед новым.
      try {
        await notifier.saveCurrentToLibrary();
      } catch (_) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Не удалось сохранить текущий расчёт. Повторите попытку.',
            ),
          ),
        );
        return;
      }
    }
    notifier.createNewDish();
    if (!context.mounted) return;
    _openEditor(context);
  }

  void _openCatalog(BuildContext context) {
    SearchProductModal.show(
      context,
      mode: SearchMode.browseCatalog,
      onAddedFromCatalog: () => _openEditor(context),
    );
  }

  Future<void> _deleteSelectedDishes(
    BuildContext context,
    List<Dish> selected,
  ) async {
    if (selected.isEmpty) return;
    final p = Palette.of(context);
    final count = selected.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить ${pluralDishes(count)}?'),
        content: Text(
          count == 1
              ? 'Блюдо «${selected.first.title.trim().isEmpty ? 'Блюдо без названия' : selected.first.title.trim()}» '
                  'будет удалено из списка. Действие можно отменить.'
              : 'Выбранные рецепты ($count) будут удалены из «Моих блюд». '
                  'Действие можно отменить.',
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton(
                  key: const ValueKey('confirm-bulk-delete-btn'),
                  onPressed: () => Navigator.pop(ctx, true),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.danger,
                    side: BorderSide(color: p.danger),
                  ),
                  child: const Text('Удалить'),
                ),
                const SizedBox(height: Space.x1),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Отмена'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final allBefore = ref.read(savedDishesProvider);
    final ids = {for (final d in selected) d.id};
    final removedIndexed = <(int, Dish)>[];
    for (var i = 0; i < allBefore.length; i++) {
      if (ids.contains(allBefore[i].id)) {
        removedIndexed.add((i, allBefore[i]));
      }
    }

    final savedNotifier = ref.read(savedDishesProvider.notifier);
    final dishNotifier = ref.read(dishProvider.notifier);
    final activeDish = ref.read(dishProvider);
    final activeWasRemoved = ids.contains(activeDish.id);
    final messenger = ScaffoldMessenger.of(context);

    try {
      await savedNotifier.deleteDishes(ids);
      if (activeWasRemoved) {
        dishNotifier.createNewDish();
      }
      if (!mounted) return;
      AppHaptics.commit();
      setState(() {
        _selectionMode = false;
        _selectedDishIds.clear();
      });
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Удалено: ${pluralDishes(removedIndexed.length)}'),
            action: SnackBarAction(
              label: 'Отменить',
              onPressed: () {
                savedNotifier.restoreDishes(removedIndexed).then<void>((_) {
                  if (activeWasRemoved) {
                    dishNotifier.loadDish(activeDish);
                  }
                }, onError: (Object _) {});
              },
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      AppHaptics.error();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              friendlyErrorMessage(e, prefix: 'Не удалось удалить блюда'),
            ),
          ),
        );
    }
  }

  /// Допущения, режимы бланка и форматы экспорта — по требованию.
  /// На первом экране они были справочной стеной, которая отодвигала
  /// сохранённые блюда вниз (аудит P1-7).
  void _showHowItWorks(BuildContext context) {
    final container = ProviderScope.containerOf(context, listen: false);
    String? sheetNotice;
    var sheetNoticeIsError = false;
    var activeTab = 0; // 0 = Настройки, 1 = Справка
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      builder: (ctx) => UncontrolledProviderScope(
        container: container,
        child: StatefulBuilder(
          builder: (sheetBuildCtx, setSheetState) => Consumer(
            builder: (sheetCtx, sheetRef, _) {
              final p = Palette.of(sheetCtx);
              final settings = sheetRef.watch(appSettingsProvider);
              final savedDishes = sheetRef.watch(savedDishesProvider);
              final customProducts = sheetRef.watch(customProductsProvider);
              final favoriteProducts = sheetRef.watch(favoriteProductsProvider);
              final savedCount = savedDishes.length;
              final customCount = customProducts.length;
              final favoriteCount = favoriteProducts.length;
              final hasBackupData =
                  savedCount > 0 || customCount > 0 || favoriteCount > 0;
              final mq = MediaQuery.of(sheetCtx);
              final stackBackupTop = AppLayout.shouldStackActions(
                mq.size.width,
                mq.textScaler.scale(1.0),
              );

              final shareBackupBtn = FilledButton.icon(
                key: const ValueKey('backup-share-btn'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, kMinTapTarget),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                onPressed: !hasBackupData
                    ? null
                    : () async {
                        try {
                          await BackupService.shareBackupFile(
                            savedDishes: savedDishes,
                            customProducts: customProducts,
                            favoriteProducts: favoriteProducts,
                          );
                        } catch (e) {
                          if (!sheetCtx.mounted) return;
                          setSheetState(() {
                            sheetNoticeIsError = true;
                            sheetNotice = friendlyErrorMessage(
                              e,
                              prefix: 'Не удалось выгрузить копию',
                            );
                          });
                        }
                      },
                icon: const Icon(
                  Icons.ios_share_rounded,
                  size: IconSizes.btn,
                ),
                label: const Text(
                  'Поделиться файлом',
                  textAlign: TextAlign.center,
                ),
              );

              final copyBackupBtn = OutlinedButton.icon(
                key: const ValueKey('backup-copy-btn'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, kMinTapTarget),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                onPressed: !hasBackupData
                    ? null
                    : () async {
                        final json = BackupService.encodeBackup(
                          savedDishes: savedDishes,
                          customProducts: customProducts,
                          favoriteProducts: favoriteProducts,
                        );
                        await Clipboard.setData(
                          ClipboardData(text: json),
                        );
                        AppHaptics.commit();
                        if (!sheetCtx.mounted) return;
                        setSheetState(() {
                          sheetNoticeIsError = false;
                          sheetNotice = 'JSON резервной копии скопирован';
                        });
                      },
                icon: const Icon(
                  Icons.copy_all_rounded,
                  size: IconSizes.btn,
                ),
                label: const Text(
                  'Скопировать JSON',
                  textAlign: TextAlign.center,
                ),
              );

              final restoreBackupBtn = SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('backup-restore-btn'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, kMinTapTarget),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  onPressed: () {
                    Navigator.pop(sheetCtx);
                    if (!context.mounted) return;
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      showDragHandle: false,
                      backgroundColor: Colors.transparent,
                      builder: (restoreCtx) => UncontrolledProviderScope(
                        container: container,
                        child: const _RestoreBackupSheet(),
                      ),
                    );
                  },
                  icon: const Icon(
                    Icons.restore_rounded,
                    size: IconSizes.btn,
                  ),
                  label: const Text('Восстановить из копии'),
                ),
              );

              return AppSheetScaffold(
                title: 'Настройки и справка',
                softBottomEdge: true,
                subtitle: 'Версия ${BackupService.appVersionLabel}',
                showHandle: true,
                showClose: true,
                maxHeightFactor: 0.9,
                noticeText: sheetNotice,
                noticeIsError: sheetNoticeIsError,
                bodyPadding: const EdgeInsets.fromLTRB(
                  Space.x4,
                  Space.x4,
                  Space.x4,
                  Space.x6,
                ),
                headerExtra: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x4,
                    0,
                    Space.x4,
                    Space.x2,
                  ),
                  child: SegmentedButton<int>(
                    key: const ValueKey('settings-help-tabs'),
                    showSelectedIcon: false,
                    style: AppSegmentedStyle.of(p, compact: true),
                    segments: const [
                      ButtonSegment<int>(
                        value: 0,
                        label: Text(
                          'Настройки',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ButtonSegment<int>(
                        value: 1,
                        label: Text(
                          'Справка',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    selected: {activeTab},
                    onSelectionChanged: (sel) {
                      if (sel.isEmpty) return;
                      AppHaptics.toggle();
                      setSheetState(() => activeTab = sel.first);
                    },
                  ),
                ),
                child: activeTab == 0
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.palette_outlined,
                                size: IconSizes.btn,
                                color: p.accent,
                              ),
                              const SizedBox(width: Space.x2),
                              Expanded(
                                child: Text(
                                  'Оформление и отклик',
                                  style: AppTypography.headline
                                      .copyWith(color: p.ink),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: Space.x2),
                          Builder(
                            builder: (segCtx) {
                              final segMq = MediaQuery.of(segCtx);
                              final wrapThemeChips =
                                  AppLayout.isNarrow(segMq.size.width) ||
                                      AppLayout.isLargeText(
                                          segMq.textScaler.scale(1.0));
                              void selectTheme(ThemeMode mode) {
                                AppHaptics.toggle();
                                sheetRef
                                    .read(appSettingsProvider.notifier)
                                    .setThemeMode(mode);
                              }

                              if (wrapThemeChips) {
                                return Wrap(
                                  key: const ValueKey('theme-mode-segmented'),
                                  spacing: Space.x2,
                                  runSpacing: Space.x2,
                                  children: [
                                    for (final (mode, label) in const [
                                      (ThemeMode.system, 'Авто'),
                                      (ThemeMode.light, 'Светлая'),
                                      (ThemeMode.dark, 'Тёмная'),
                                    ])
                                      ChoiceChip(
                                        label: Text(label),
                                        selected: settings.themeMode == mode,
                                        showCheckmark: false,
                                        onSelected: (_) => selectTheme(mode),
                                      ),
                                  ],
                                );
                              }

                              return SegmentedButton<ThemeMode>(
                                key: const ValueKey('theme-mode-segmented'),
                                showSelectedIcon: false,
                                style: AppSegmentedStyle.of(p, compact: true),
                                segments: const [
                                  ButtonSegment<ThemeMode>(
                                    value: ThemeMode.system,
                                    label: Text(
                                      'Авто',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ButtonSegment<ThemeMode>(
                                    value: ThemeMode.light,
                                    label: Text(
                                      'Светлая',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ButtonSegment<ThemeMode>(
                                    value: ThemeMode.dark,
                                    label: Text(
                                      'Тёмная',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                selected: {settings.themeMode},
                                onSelectionChanged: (sel) {
                                  if (sel.isEmpty) return;
                                  selectTheme(sel.first);
                                },
                              );
                            },
                          ),
                          const SizedBox(height: Space.x2),
                          SwitchListTile.adaptive(
                            key: const ValueKey('haptics-switch'),
                            contentPadding: EdgeInsets.zero,
                            value: settings.hapticsEnabled,
                            title: Text(
                              'Тактильный отклик',
                              style: AppTypography.body.copyWith(color: p.ink),
                            ),
                            subtitle: Text(
                              'Лёгкая вибрация при выборе продуктов и нажатии кнопок',
                              style: AppTypography.bodySm
                                  .copyWith(color: p.inkSecondary),
                            ),
                            onChanged: (enabled) async {
                              await sheetRef
                                  .read(appSettingsProvider.notifier)
                                  .setHapticsEnabled(enabled);
                              if (enabled) AppHaptics.toggle();
                            },
                          ),
                          Divider(color: p.divider, height: Space.x5),
                          Row(
                            children: [
                              Icon(
                                Icons.local_fire_department_outlined,
                                size: IconSizes.btn,
                                color: p.accent,
                              ),
                              const SizedBox(width: Space.x2),
                              Expanded(
                                child: Text(
                                  'Расчёт по умолчанию',
                                  style: AppTypography.headline
                                      .copyWith(color: p.ink),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: Space.x2),
                          AppField(
                            label: 'Способ тепловой обработки для новых блюд',
                            child: DropdownButtonFormField<HeatProcess>(
                              key: const ValueKey('default-process-dropdown'),
                              value: settings.defaultProcess,
                              isExpanded: true,
                              itemHeight: null,
                              menuMaxHeight: math.min(
                                420.0,
                                MediaQuery.sizeOf(sheetCtx).height * 0.55,
                              ),
                              dropdownColor: p.surface,
                              borderRadius: Radii.fieldAll,
                              decoration: const InputDecoration(isDense: true),
                              items: HeatProcess.values
                                  .map(
                                    (proc) => DropdownMenuItem<HeatProcess>(
                                      value: proc,
                                      child: Text(
                                        proc.titleLabel,
                                        softWrap: true,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (proc) async {
                                if (proc == null) return;
                                AppHaptics.toggle();
                                await sheetRef
                                    .read(appSettingsProvider.notifier)
                                    .setDefaultProcess(proc);
                              },
                            ),
                          ),
                          const SizedBox(height: Space.x1),
                          Text(
                            'Применяется только к новым расчётам. Открытые и сохранённые блюда не меняются.',
                            style: AppTypography.caption
                                .copyWith(color: p.inkSecondary),
                          ),
                          Divider(color: p.divider, height: Space.x5),
                          Row(
                            children: [
                              Icon(
                                Icons.backup_outlined,
                                size: IconSizes.btn,
                                color: p.accent,
                              ),
                              const SizedBox(width: Space.x2),
                              Expanded(
                                child: Text(
                                  'Резервная копия данных',
                                  style: AppTypography.headline
                                      .copyWith(color: p.ink),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: Space.x1),
                          Text(
                            favoriteCount > 0
                                ? 'Блюд: $savedCount · Своих: $customCount · Избранных: $favoriteCount'
                                : 'Блюд в библиотеке: $savedCount · Своих продуктов: $customCount',
                            key: const ValueKey('backup-counts-text'),
                            style: AppTypography.bodySm
                                .copyWith(color: p.inkSecondary),
                          ),
                          const SizedBox(height: Space.x3),
                          if (stackBackupTop) ...[
                            shareBackupBtn,
                            const SizedBox(height: Space.x2),
                            copyBackupBtn,
                          ] else
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: shareBackupBtn),
                                  const SizedBox(width: Space.x2),
                                  Expanded(child: copyBackupBtn),
                                ],
                              ),
                            ),
                          const SizedBox(height: Space.x2),
                          restoreBackupBtn,
                        ],
                      )
                    : _buildHelpTabContent(sheetCtx, p),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHelpTabContent(BuildContext sheetCtx, Palette p) {
    Widget accordion({
      Key? tileKey,
      required IconData icon,
      required String title,
      required List<Widget> children,
      Color? iconColor,
    }) {
      return Theme(
        data: Theme.of(sheetCtx).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: tileKey,
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: Space.x3),
          initiallyExpanded: false,
          leading: Icon(
            icon,
            size: IconSizes.btn,
            color: iconColor ?? p.accent,
          ),
          title: Text(
            title,
            style: AppTypography.label.copyWith(color: p.ink),
          ),
          children: children,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Как считается · Справочники',
          style: AppTypography.headline.copyWith(color: p.ink),
        ),
        const SizedBox(height: Space.x1),
        Text(
          'Справочник Скурихина (2002) · Немецкий справочник BLS 4.0. '
          'Всё считается на устройстве, без интернета.',
          style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
        ),
        const SizedBox(height: Space.x3),
        const AppWarningCallout(
          key: ValueKey('loss-coefficient-warning'),
          text:
              'Коэффициенты потерь взяты из открытых источников. Это не ГОСТ.',
        ),
        Divider(color: p.divider, height: Space.x5),
        accordion(
          tileKey: const ValueKey('energy-formula-expansion'),
          icon: Icons.functions_rounded,
          title: 'Формула энергетической ценности',
          children: [
            _HelpBullet(
              palette: p,
              lead: 'Белки и углеводы:',
              body: '1 г = 4,0 ккал.',
            ),
            const SizedBox(height: Space.x1),
            _HelpBullet(
              palette: p,
              lead: 'Жиры:',
              body: '1 г = 9,0 ккал.',
            ),
            const SizedBox(height: Space.x2),
            Text.rich(
              TextSpan(
                style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
                children: [
                  TextSpan(
                    text: 'ЭЦ = Б × 4 + Ж × 9 + У × 4. ',
                    style: TextStyle(color: p.ink, fontWeight: FontWeight.w600),
                  ),
                  const TextSpan(
                    text:
                        'Считается по готовым БЖУ; алкоголь, клетчатка и органические\u00A0кислоты не учитываются.',
                  ),
                ],
              ),
            ),
          ],
        ),
        Divider(color: p.divider, height: Space.x2),
        accordion(
          tileKey: const ValueKey('heat-loss-expansion'),
          icon: Icons.thermostat_rounded,
          title: 'Потери при тепловой обработке',
          children: [
            _HelpBullet(
              palette: p,
              lead: 'Без нагрева потерь нет:',
              body:
                  'потери БЖУ зависят от группы продукта и способа обработки (МР\u00A02.3.0419-26).',
            ),
            const SizedBox(height: Space.x1),
            _HelpBullet(
              palette: p,
              lead: 'Выход вводит повар:',
              body: 'без указания веса итог считается на всё блюдо.',
            ),
            const SizedBox(height: Space.x1),
            _HelpBullet(
              palette: p,
              lead: 'Старый расчёт (94/88/91\u00A0%):',
              body: 'сохранён для совместимости с прежними рецептурами.',
            ),
          ],
        ),
        Divider(color: p.divider, height: Space.x2),
        accordion(
          tileKey: const ValueKey('assumptions-expansion'),
          icon: Icons.fact_check_outlined,
          title: 'Ключевые допущения',
          children: [
            _HelpBullet(
              palette: p,
              lead: 'Овощи и крупы:',
              body: 'считаются без слива отвара (слив увеличивает потери).',
            ),
            const SizedBox(height: Space.x1),
            _HelpBullet(
              palette: p,
              lead: 'Бульон:',
              body:
                  'оценочный переход нутриентов в жидкость. Если гуща остаётся в блюде — выберите «Варка».',
            ),
            const SizedBox(height: Space.x1),
            _HelpBullet(
              palette: p,
              lead: 'Жарка:',
              body: 'учитывается 50\u00A0% добавленного жира (МР\u00A02.3.0419-26).',
            ),
          ],
        ),
        Divider(color: p.divider, height: Space.x2),
        accordion(
          tileKey: const ValueKey('blank-modes-expansion'),
          icon: Icons.splitscreen_rounded,
          title: 'Два режима бланка',
          children: [
            _BlankModesPreview(palette: p),
            const SizedBox(height: Space.x2),
            _HelpBullet(
              palette: p,
              lead: 'Бланк с крестом (учебный):',
              body:
                  'диагональный крест в колонке ккал сырья, калорийность только после готовки.',
            ),
            const SizedBox(height: Space.x1),
            _HelpBullet(
              palette: p,
              lead: 'Подробный расчёт:',
              body: 'калории рассчитаны и показаны для каждого продукта.',
            ),
          ],
        ),
        Divider(color: p.divider, height: Space.x2),
        accordion(
          tileKey: const ValueKey('export-formats-expansion'),
          icon: Icons.file_download_outlined,
          title: 'Форматы экспорта',
          children: [
            _HelpBullet(
              palette: p,
              lead: 'PDF и Excel (.xlsx):',
              body:
                  'доступны для одного блюда и в пакетном экспорте нескольких блюд (Excel — с живыми формулами).',
            ),
            const SizedBox(height: Space.x1),
            _HelpBullet(
              palette: p,
              lead: 'Word (.docx):',
              body:
                  'формируется для одного блюда из экрана «Бланк» и открывается через «Поделиться».',
            ),
          ],
        ),
        Divider(color: p.divider, height: Space.x2),
        accordion(
          tileKey: const ValueKey('tech-info-expansion'),
          icon: Icons.folder_open_rounded,
          iconColor: p.inkSecondary,
          title: 'Технические сведения',
          children: [
            _StorageLocationBlock(palette: p),
          ],
        ),
      ],
    );
  }
}

enum _HomeDraftChoice { stay, discard, save }

Future<bool> _confirmReplaceDirtyDraft(
  BuildContext context,
  WidgetRef ref,
) async {
  final p = Palette.of(context);
  final notifier = ref.read(dishProvider.notifier);
  final canSave = ref.read(dishProvider).ingredients.isNotEmpty;
  final choice = await showDialog<_HomeDraftChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        canSave ? 'Сохранить текущее блюдо?' : 'Заменить открытый черновик?',
      ),
      content: Text(
        canSave
            ? 'В открытом блюде есть несохранённые правки. '
                'Сохранить их в «Мои блюда» перед переходом?'
            : 'В открытом черновике есть несохранённые правки. '
                'Если продолжить без сохранения, они пропадут.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, _HomeDraftChoice.stay),
          child: const Text('Отмена'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, _HomeDraftChoice.discard),
          style: TextButton.styleFrom(foregroundColor: p.danger),
          child: const Text('Не сохранять'),
        ),
        if (canSave)
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _HomeDraftChoice.save),
            child: const Text('Сохранить и продолжить'),
          ),
      ],
    ),
  );
  if (choice == null || choice == _HomeDraftChoice.stay) {
    return false;
  }
  if (choice == _HomeDraftChoice.discard) {
    notifier.discardChanges();
    return true;
  }
  try {
    await notifier.saveCurrentToLibrary();
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, prefix: 'Не удалось сохранить расчёт'),
          ),
        ),
      );
    }
    return false;
  }
}

/// Информационный баннер хранилища (восстановление из копии или совместимость).
class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({
    required this.bannerKey,
    required this.icon,
    required this.message,
    required this.onDismiss,
  });

  final Key bannerKey;
  final IconData icon;
  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: bannerKey,
        padding: const EdgeInsets.all(Space.x3),
        decoration: BoxDecoration(
          color: p.accentSoft,
          borderRadius: Radii.cardAll,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: p.accent),
                const SizedBox(width: Space.x2),
                Expanded(
                  child: Text(
                    message,
                    style: AppTypography.bodySm.copyWith(color: p.ink),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onDismiss,
                child: const Text('Понятно'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Шторка восстановления сохранённых рецептов и своих продуктов из JSON-копии.
class _RestoreBackupSheet extends ConsumerStatefulWidget {
  const _RestoreBackupSheet();

  @override
  ConsumerState<_RestoreBackupSheet> createState() =>
      _RestoreBackupSheetState();
}

class _RestoreBackupSheetState extends ConsumerState<_RestoreBackupSheet> {
  final TextEditingController _jsonCtrl = TextEditingController();
  ParsedBackup? _parsed;
  String? _parseError;
  bool _busy = false;
  bool _reading = false;

  @override
  void dispose() {
    _jsonCtrl.dispose();
    super.dispose();
  }

  void _onRawChanged(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _parsed = null;
        _parseError = null;
      });
      return;
    }
    try {
      final parsed = BackupService.parseBackup(trimmed);
      setState(() {
        _parsed = parsed;
        _parseError = null;
      });
    } on FormatException catch (e) {
      final msg = e.message;
      final isRussian = RegExp(r'[А-Яа-яЁё]').hasMatch(msg);
      setState(() {
        _parsed = null;
        _parseError = isRussian
            ? msg
            : 'Не удалось разобрать JSON: проверьте, что текст скопирован целиком';
      });
    } catch (_) {
      setState(() {
        _parsed = null;
        _parseError = 'Не удалось разобрать JSON резервной копии';
      });
    }
  }

  Future<void> _pickFile() async {
    if (_busy || _reading) return;
    setState(() => _reading = true);
    try {
      final text = await BackupFileService().pickJson();
      if (!mounted || text == null) return;
      _jsonCtrl.text = text;
      _onRawChanged(text);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _parsed = null;
        _parseError = e is FormatException
            ? 'Не удалось прочитать файл: нужен JSON в UTF-8, не более 2 МБ'
            : e is PlatformException && e.message != null
                ? e.message
                : 'Не удалось выбрать файл. Вставьте JSON из буфера или введите текст.';
      });
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (!mounted) return;
    if (text.trim().isEmpty) {
      setState(() {
        _parseError = 'Буфер обмена пуст';
      });
      return;
    }
    _jsonCtrl.text = text;
    _onRawChanged(text);
  }

  Future<void> _applyRestore({required bool replaceExisting}) async {
    final parsed = _parsed;
    if (parsed == null || _busy || _reading) return;
    // Lock inputs while confirming as well as applying. No repository writes
    // occur before the explicit choice, including merge imports.
    setState(() => _busy = true);
    final currentDishes = List<Dish>.from(ref.read(savedDishesProvider));
    final currentProducts =
        List<Product>.from(ref.read(customProductsProvider));
    final currentFavs = List<Product>.from(ref.read(favoriteProductsProvider));
    {
      final p = Palette.of(context);
      final zeroDishesNote = replaceExisting && parsed.savedDishes.isEmpty &&
              currentDishes.isNotEmpty
          ? '\n\nВнимание: в копии нет ни одного блюда — текущая библиотека будет очищена.'
          : '';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(replaceExisting
              ? 'Заменить библиотеку?'
              : 'Добавить данные из копии?'),
          content: Text(
            replaceExisting
                ? 'Сейчас: блюд ${currentDishes.length}, своих продуктов ${currentProducts.length}.\n'
                    'После замены: блюд ${parsed.savedDishes.length}, своих продуктов ${parsed.customProducts.length}.'
                    '$zeroDishesNote'
                : 'Добавить блюд: ${parsed.savedDishes.length}, своих продуктов: ${parsed.customProducts.length}, '
                    'избранных: ${parsed.favoriteProducts.length}?\n'
                    'Текущие данные сохранятся. Отличающиеся рецепты с тем же ID будут добавлены отдельно.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              key: const ValueKey('backup-confirm-btn'),
              onPressed: () => Navigator.pop(ctx, true),
              style: replaceExisting
                  ? FilledButton.styleFrom(backgroundColor: p.danger,
                      foregroundColor: p.onAccent)
                  : null,
              child: Text(replaceExisting ? 'Заменить' : 'Добавить'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (confirmed != true) {
        setState(() => _busy = false);
        return;
      }
    }

    var dishesApplied = false;
    var productsApplied = false;
    try {
      final dishesAdded =
          await ref.read(savedDishesProvider.notifier).importDishes(
                parsed.savedDishes,
                replaceExisting: replaceExisting,
              );
      dishesApplied = true;
      final productsAdded =
          await ref.read(customProductsProvider.notifier).importProducts(
                parsed.customProducts,
                replaceExisting: replaceExisting,
              );
      productsApplied = true;
      final favoritesAdded = parsed.favoriteProducts.isNotEmpty
          ? await ref.read(favoriteProductsProvider.notifier).importFavorites(
                parsed.favoriteProducts,
                replaceExisting: replaceExisting,
              )
          : 0;
      AppHaptics.commit();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.pop(context);
      final favPart = favoritesAdded > 0
          ? ', избранных ${replaceExisting ? favoritesAdded : '+$favoritesAdded'}'
          : '';
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              replaceExisting
                  ? 'Библиотека заменена: блюд $dishesAdded, своих продуктов $productsAdded$favPart'
                  : 'Добавлено: блюд +$dishesAdded, своих продуктов +$productsAdded$favPart',
            ),
          ),
        );
    } catch (e) {
      if (productsApplied) {
        await ref
            .read(customProductsProvider.notifier)
            .importProducts(currentProducts, replaceExisting: true)
            .then<void>((_) {}, onError: (Object _) {});
      }
      if (dishesApplied) {
        await ref
            .read(savedDishesProvider.notifier)
            .importDishes(currentDishes, replaceExisting: true)
            .then<void>((_) {}, onError: (Object _) {});
      }
      if (replaceExisting && parsed.favoriteProducts.isNotEmpty) {
        await ref
            .read(favoriteProductsProvider.notifier)
            .importFavorites(currentFavs, replaceExisting: true)
            .then<void>((_) {}, onError: (Object _) {});
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _parseError = friendlyErrorMessage(
          e,
          prefix: 'Не удалось восстановить данные',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final parsed = _parsed;
    final hasItems = parsed != null &&
        (parsed.savedDishes.isNotEmpty ||
            parsed.customProducts.isNotEmpty ||
            parsed.favoriteProducts.isNotEmpty);

    return PopScope(
      canPop: !_busy,
      child: AppSheetScaffold(
      title: 'Восстановление из копии',
      subtitle: 'Выберите .json-файл или вставьте JSON резервной копии.',
      onClose: _busy ? () {} : () => Navigator.pop(context),
      bodyPadding:
          const EdgeInsets.fromLTRB(Space.x4, Space.x3, Space.x4, Space.x4),
      footer: AppSheetActions(
        primary: FilledButton(
          key: const ValueKey('backup-merge-btn'),
          onPressed: (!hasItems || _busy || _reading)
              ? null
              : () => _applyRestore(replaceExisting: false),
          child: const Text('Добавить к текущим'),
        ),
        secondary: OutlinedButton(
          key: const ValueKey('backup-replace-btn'),
          style: OutlinedButton.styleFrom(
            foregroundColor: p.danger,
            side: BorderSide(
              color: (!hasItems || _busy || _reading)
                  ? p.borderStatic
                  : p.danger,
            ),
          ),
          onPressed: (!hasItems || _busy || _reading)
              ? null
              : () => _applyRestore(replaceExisting: true),
          child: const Text('Заменить библиотеку'),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            key: const ValueKey('backup-pick-file-btn'),
            onPressed: _busy || _reading ? null : _pickFile,
            icon: const Icon(Icons.file_open_outlined, size: IconSizes.btn),
            label: Text(_reading ? 'Чтение файла…' : 'Выбрать файл (.json)'),
          ),
          const SizedBox(height: Space.x3),
          Text(
            'JSON в UTF-8, не более 2 МБ. Можно также вставить текст из буфера или ввести его ниже.',
            style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
          ),
          const SizedBox(height: Space.x3),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('backup-paste-btn'),
              onPressed: _busy || _reading ? null : _pasteFromClipboard,
              icon:
                  const Icon(Icons.content_paste_rounded, size: IconSizes.btn),
              label: const Text('Вставить из буфера'),
            ),
          ),
          const SizedBox(height: Space.x3),
          AppField(
            label: 'JSON резервной копии',
            child: TextField(
              key: const ValueKey('backup-json-field'),
              enabled: !_busy && !_reading,
              controller: _jsonCtrl,
              minLines: 4,
              maxLines: 7,
              onChanged: _onRawChanged,
              style: AppTypography.numSm.copyWith(color: p.ink),
              decoration: InputDecoration(
                hintText: '{"format": "povarspravka-backup", ...}',
                errorText: _parseError,
              ),
            ),
          ),
          if (parsed != null) ...[
            const SizedBox(height: Space.x3),
            DecoratedBox(
              key: const ValueKey('backup-preview-card'),
              decoration: BoxDecoration(
                color: p.sunken,
                borderRadius: Radii.cardAll,
                border: Border.all(color: p.borderStatic),
              ),
              child: Padding(
                padding: Space.card,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasItems
                          ? 'Готово к восстановлению'
                          : 'Копия не содержит блюд и продуктов',
                      style: AppTypography.label.copyWith(color: p.ink),
                    ),
                    const SizedBox(height: Space.x1),
                    Text(
                      parsed.favoriteProducts.isNotEmpty
                          ? 'Блюд: ${parsed.savedDishes.length} · '
                              'Своих продуктов: ${parsed.customProducts.length} · '
                              'Избранных: ${parsed.favoriteProducts.length}'
                          : 'Блюд: ${parsed.savedDishes.length} · '
                              'Своих продуктов: ${parsed.customProducts.length}',
                      style:
                          AppTypography.bodySm.copyWith(color: p.inkSecondary),
                    ),
                    if (parsed.exportedAt != null) ...[
                      const SizedBox(height: Space.x1),
                      Text(
                        'Создана: ${UiFormat.dateTimeRu(parsed.exportedAt!)}',
                        style:
                            AppTypography.caption.copyWith(color: p.inkMuted),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
      ),
    );
  }
}

/// IO-07: отображение каталога и файла хранения рецептов в справке.
class _StorageLocationBlock extends ConsumerWidget {
  final Palette palette;

  const _StorageLocationBlock({required this.palette});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = palette;
    final fileName = ref.read(dishStorageRepositoryProvider).storageFileName;
    final dirAsync = ref.watch(storageDirectoryPathProvider);
    return Padding(
      key: const ValueKey('storage-location-block'),
      padding: const EdgeInsets.only(top: Space.x1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.folder_open_rounded, size: 18, color: p.inkSecondary),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Text(
                  'Папка хранения данных',
                  style: AppTypography.label.copyWith(color: p.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.x1),
          Text(
            'Файл рецептов: $fileName',
            style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
          ),
          const SizedBox(height: Space.x1),
          dirAsync.when(
            loading: () => Text(
              'Определение каталога хранения…',
              style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
            ),
            error: (_, __) => Text(
              'Каталог хранения недоступен на этой платформе.',
              style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
            ),
            data: (dirPath) {
              if (dirPath == null || dirPath.trim().isEmpty) {
                return Text(
                  'Каталог хранения недоступен в текущей среде запуска.',
                  style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SelectableText(
                    dirPath,
                    key: const ValueKey('storage-dir-path'),
                    style: AppTypography.numSm.copyWith(color: p.ink),
                  ),
                  const SizedBox(height: Space.x1),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      key: const ValueKey('copy-storage-dir-btn'),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: dirPath));
                        if (!context.mounted) return;
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                          const SnackBar(
                            content: Text('Путь к папке скопирован'),
                          ),
                        );
                      },
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, kMinTapTarget),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Скопировать путь'),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Пункт списка справки с настоящим висячим отступом и полужирным лидом (S04-1).
class _HelpBullet extends StatelessWidget {
  final Palette palette;
  final String lead;
  final String body;

  const _HelpBullet({
    required this.palette,
    required this.lead,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: Space.x2),
          child: Text('•',
              style: AppTypography.bodySm
                  .copyWith(color: p.accent, fontWeight: FontWeight.w700)),
        ),
        Expanded(
          child: Text.rich(
            TextSpan(
              style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
              children: [
                TextSpan(
                  text: '$lead ',
                  style: TextStyle(color: p.ink, fontWeight: FontWeight.w600),
                ),
                TextSpan(text: body),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Две компактные схематичные мини-карточки для сравнения режимов бланка (S05-1).
class _BlankModesPreview extends StatelessWidget {
  final Palette palette;
  const _BlankModesPreview({required this.palette});

  @override
  Widget build(BuildContext context) {
    final p = palette;
    Widget miniCard({
      required Key cardKey,
      required String caption,
      required bool withCross,
    }) {
      return Container(
        key: cardKey,
        padding: const EdgeInsets.all(Space.x2),
        decoration: BoxDecoration(
          color: p.sunken,
          borderRadius: Radii.fieldAll,
          border: Border.all(color: p.borderStatic),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: Space.x10 + Space.x4,
              child: CustomPaint(
                painter: _MiniBlankSchematicPainter(
                  palette: p,
                  withCross: withCross,
                ),
              ),
            ),
            const SizedBox(height: Space.x2),
            Text(
              caption,
              textAlign: TextAlign.center,
              style: AppTypography.caption.copyWith(
                color: p.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: miniCard(
            cardKey: const ValueKey('help-blank-cross-preview'),
            caption: 'Бланк с крестом',
            withCross: true,
          ),
        ),
        const SizedBox(width: Space.x2),
        Expanded(
          child: miniCard(
            cardKey: const ValueKey('help-blank-detailed-preview'),
            caption: 'Подробный расчёт',
            withCross: false,
          ),
        ),
      ],
    );
  }
}

class _MiniBlankSchematicPainter extends CustomPainter {
  final Palette palette;
  final bool withCross;

  const _MiniBlankSchematicPainter({
    required this.palette,
    required this.withCross,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final borderPaint = Paint()
      ..color = palette.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final fillPaint = Paint()..color = palette.surface;
    final rect = Rect.fromLTWH(0, 0, size.width, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(Space.x1)),
      fillPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(Space.x1)),
      borderPaint,
    );
    final headerH = size.height * 0.25;
    final totalY = size.height * 0.78;
    final kcalX = size.width * 0.72;
    canvas.drawLine(Offset(0, headerH), Offset(size.width, headerH), borderPaint);
    canvas.drawLine(Offset(0, totalY), Offset(size.width, totalY), borderPaint);
    canvas.drawLine(Offset(kcalX, 0), Offset(kcalX, size.height), borderPaint);

    final rowPaint = Paint()
      ..color = palette.inkMuted.withOpacity(0.45)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final frac in [0.42, 0.56, 0.68]) {
      final y = size.height * frac;
      canvas.drawLine(Offset(Space.x2, y), Offset(kcalX - Space.x2, y), rowPaint);
      if (!withCross) {
        canvas.drawLine(
          Offset(kcalX + Space.x1, y),
          Offset(size.width - Space.x1, y),
          Paint()
            ..color = palette.accent
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    if (withCross) {
      final crossPaint = Paint()
        ..color = palette.accent
        ..strokeWidth = 1.5;
      canvas.drawLine(
          Offset(kcalX + 2, headerH + 2), Offset(size.width - 2, totalY - 2), crossPaint);
      canvas.drawLine(
          Offset(size.width - 2, headerH + 2), Offset(kcalX + 2, totalY - 2), crossPaint);
    }
    final summaryPaint = Paint()
      ..color = palette.accent
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(kcalX + Space.x1, (totalY + size.height) / 2),
      Offset(size.width - Space.x1, (totalY + size.height) / 2),
      summaryPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniBlankSchematicPainter oldDelegate) =>
      oldDelegate.withCross != withCross ||
      oldDelegate.palette.isDark != palette.isDark;
}

/// Строка активного расчёта: единственный «продолжить» на экране.
class _ActiveDraftCard extends StatelessWidget {
  final Dish dish;
  final VoidCallback onOpen;

  const _ActiveDraftCard({
    required this.dish,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final title = dish.title.trim().isEmpty
        ? (dish.ingredients.isEmpty ? 'Новый расчёт' : 'Черновик')
        : dish.title.trim();
    final label = 'Продолжить: $title';

    return TactilePress(
      child: GroupedSurface(
        key: const ValueKey('active-draft-card'),
        onTap: onOpen,
        padding: const EdgeInsets.symmetric(
          horizontal: Space.x4,
          vertical: Space.x3,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kMinTapTarget - Space.x6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label.copyWith(color: p.ink),
                ),
              ),
              const SizedBox(width: Space.x2),
              Icon(Icons.arrow_forward_rounded,
                  size: IconSizes.xs, color: p.accent),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String? countBadge;
  final VoidCallback? onSearchToggle;
  final bool searchActive;
  final Widget? sortControl;
  final Widget? categoryControl;

  const _SectionHeader({
    required this.title,
    this.countBadge,
    this.onSearchToggle,
    this.searchActive = false,
    this.sortControl,
    this.categoryControl,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final heading = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            title,
            style: AppTypography.headline.copyWith(color: p.ink),
          ),
        ),
        if (countBadge != null) ...[
          const SizedBox(width: Space.x2),
          Container(
            key: const ValueKey('home-dish-count-badge'),
            padding: const EdgeInsets.symmetric(
              horizontal: Space.x2,
              vertical: Space.x1 / 2,
            ),
            decoration: BoxDecoration(
              color: p.sunken,
              borderRadius: Radii.chipAll,
            ),
            child: Text(
              countBadge!,
              style: AppTypography.numSm.copyWith(color: p.inkSecondary),
            ),
          ),
        ],
      ],
    );
    final stacked = MediaQuery.textScalerOf(context).scale(1) >= 1.6;
    final controls = <Widget>[
      if (onSearchToggle != null) ...[
        const SizedBox(width: Space.x1),
        IconButton(
          key: const ValueKey('home-library-search-toggle'),
          tooltip: searchActive ? 'Закрыть поиск' : 'Поиск по моим блюдам',
          onPressed: onSearchToggle,
          icon: Icon(
            searchActive ? Icons.close_rounded : Icons.search_rounded,
            size: IconSizes.md,
            color: searchActive ? p.accent : p.inkSecondary,
          ),
        ),
      ],
      if (sortControl != null) ...[
        const SizedBox(width: Space.x1),
        sortControl!,
      ],
      if (categoryControl != null) categoryControl!,
    ];
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading,
          if (controls.isNotEmpty)
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: controls,
            )
        ],
      );
    }
    return Row(children: [Expanded(child: heading), ...controls]);
  }
}

class _EmptyLibrary extends StatelessWidget {
  final Palette palette;

  const _EmptyLibrary({required this.palette});

  @override
  Widget build(BuildContext context) {
    return GroupedSurface(
      padding: const EdgeInsets.all(Space.x4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: palette.accentSoft,
              borderRadius: Radii.fieldAll,
            ),
            child: const Center(child: AppScaleGlyph(size: 20)),
          ),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Здесь будут ваши блюда',
                  style: AppTypography.label.copyWith(color: palette.ink),
                ),
                const SizedBox(height: Space.x1),
                Text(
                  'Сохранённые рецепты появятся на этом экране — к ним можно вернуться в любой момент.',
                  style: AppTypography.bodySm
                      .copyWith(color: palette.inkSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Карточка сохранённого блюда: сгруппированная строка `R = 20 dp`.
class _SavedDishCard extends ConsumerWidget {
  final Dish dish;
  final bool isFirst;
  final bool isLast;
  final bool isSelecting;
  final bool isSelected;
  final VoidCallback? onToggleSelect;
  final VoidCallback? onStartSelect;

  const _SavedDishCard({
    required this.dish,
    this.isFirst = true,
    this.isLast = true,
    this.isSelecting = false,
    this.isSelected = false,
    this.onToggleSelect,
    this.onStartSelect,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    // STATE-01: карточка сохранённого блюда тоже не имеет права ронять экран.
    final calc = CalculationEngine.tryCalculate(dish);
    final title =
        dish.title.trim().isEmpty ? 'Блюдо без названия' : dish.title.trim();
    final categoryLabel = DishCategories.labelOf(dish.category);

    final energy = calc == null
        ? null
        : Text(
            calc.hasYield
                ? '${UiFormat.kcal(calc.per100gKcal)} / 100 г'
                : '${UiFormat.kcal(calc.cookedKcal)} на всё блюдо',
            style: AppTypography.numSm
                .copyWith(color: p.ink, fontWeight: FontWeight.w700),
          );
    final count = dish.ingredients.length;
    final countLabel = pluralIngredients(count);
    final ingredientCount =
        count == 1 ? countLabel : countLabel.replaceFirst(' ', '\u00A0');
    final metaStyle = AppTypography.caption.copyWith(color: p.inkMuted);
    final macroStyle = AppTypography.numSm.copyWith(color: p.inkSecondary);

    return Semantics(
      selected: isSelected,
      checked: isSelecting ? isSelected : null,
      child: TactilePress(
        child: Container(
          margin: const EdgeInsets.only(bottom: Space.x3),
          decoration: BoxDecoration(
            color: isSelected ? p.accentSoft : p.surface,
            borderRadius: Radii.cardAll,
            border: Border.all(
              color: isSelected ? p.accent : p.borderStatic,
              width: isSelected ? 1.5 : (p.isDark ? 1.25 : 1),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onLongPress: isSelecting ? onToggleSelect : onStartSelect,
              onTap: () async {
                if (isSelecting) {
                  onToggleSelect?.call();
                  return;
                }
                final notifier = ref.read(dishProvider.notifier);
                if (notifier.isDirty) {
                  final ok = await _confirmReplaceDirtyDraft(context, ref);
                  if (!ok || !context.mounted) return;
                } else if (notifier.hasUnsavedDraftContent) {
                  try {
                    await notifier.saveCurrentToLibrary();
                  } catch (_) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Не удалось сохранить текущий черновик. Повторите попытку.',
                        ),
                      ),
                    );
                    return;
                  }
                }
                if (!context.mounted) return;
                notifier.loadDish(dish);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const RecipeEditorScreen()),
                );
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.x4,
                  Space.x2,
                  Space.x1,
                  Space.x3,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: Space.x1),
                            child: Text(
                              title,
                              style: AppTypography.headline.copyWith(
                                color: p.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: kMinTapTarget,
                          height: kMinTapTarget,
                          child: isSelecting
                              ? Center(
                                  child: Container(
                                    width: Space.x6,
                                    height: Space.x6,
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? p.accent
                                          : Colors.transparent,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color:
                                            isSelected ? p.accent : p.border,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: isSelected
                                        ? Icon(
                                            Icons.check_rounded,
                                            size: IconSizes.xs,
                                            color: p.onAccent,
                                          )
                                        : null,
                                  ),
                                )
                              : PopupMenuButton<String>(
                                  tooltip: 'Действия с блюдом',
                                  position: PopupMenuPosition.under,
                                  icon: Icon(Icons.more_vert_rounded,
                                      color: p.inkMuted),
                                  onSelected: (value) async {
                                    final notifier = ref
                                        .read(savedDishesProvider.notifier);
                                    if (value == 'select') {
                                      onStartSelect?.call();
                                      return;
                                    }
                                    if (value == 'share') {
                                      await ShareRecipeSheet.show(
                                        context,
                                        dish: dish,
                                        customProducts: ref
                                            .read(customProductsProvider),
                                      );
                                      return;
                                    }
                                    if (value == 'category') {
                                      final chosen = await _pickDishCategory(
                                          context, dish);
                                      if (chosen == null || !context.mounted) {
                                        return;
                                      }
                                      final nextCat =
                                          chosen.isEmpty ? null : chosen;
                                      try {
                                        await notifier.setDishCategory(
                                            dish.id, nextCat);
                                        if (ref.read(dishProvider).id ==
                                            dish.id) {
                                          ref
                                              .read(dishProvider.notifier)
                                              .setCategory(nextCat);
                                        }
                                      } catch (e) {
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                friendlyErrorMessage(
                                                  e,
                                                  prefix:
                                                      'Не удалось обновить категорию',
                                                ),
                                              ),
                                            ),
                                          );
                                        }
                                      }
                                      return;
                                    }
                                    if (value == 'delete') {
                                      final confirmed = await showDialog<bool>(
                                        context: context,
                                        builder: (ctx) => AlertDialog(
                                          title: const Text('Удалить блюдо?'),
                                          content: Text(
                                            'Блюдо «$title» будет удалено из «Моих блюд».',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(ctx, false),
                                              child: const Text('Отмена'),
                                            ),
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(ctx, true),
                                              style: TextButton.styleFrom(
                                                foregroundColor: p.danger,
                                              ),
                                              child: const Text('Удалить'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (confirmed != true ||
                                          !context.mounted) {
                                        return;
                                      }
                                    }
                                    try {
                                      if (value == 'copy') {
                                        await notifier.duplicateDish(dish);
                                      }
                                      if (value == 'delete') {
                                        final dishNotifier =
                                            ref.read(dishProvider.notifier);
                                        final activeDish =
                                            ref.read(dishProvider);
                                        final wasActive =
                                            activeDish.id == dish.id;
                                        final messenger =
                                            ScaffoldMessenger.of(context);
                                        await notifier.deleteDish(dish.id);
                                        if (wasActive) {
                                          dishNotifier.createNewDish();
                                        }
                                        if (!context.mounted) return;
                                        messenger
                                          ..hideCurrentSnackBar()
                                          ..showSnackBar(
                                            SnackBar(
                                              content: Text('Удалено: $title'),
                                              action: SnackBarAction(
                                                label: 'Отменить',
                                                onPressed: () {
                                                  notifier
                                                      .saveDish(dish)
                                                      .then<void>((_) {
                                                    if (wasActive) {
                                                      dishNotifier
                                                          .loadDish(activeDish);
                                                    }
                                                  }, onError: (Object _) {});
                                                },
                                              ),
                                            ),
                                          );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              friendlyErrorMessage(
                                                e,
                                                prefix:
                                                    'Не удалось выполнить действие',
                                              ),
                                            ),
                                          ),
                                        );
                                      }
                                    }
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: 'select',
                                      child: Text(
                                          'Выбрать для меню / экспорта'),
                                    ),
                                    PopupMenuItem(
                                      value: 'share',
                                      child: Text('Поделиться рецептом'),
                                    ),
                                    PopupMenuItem(
                                      value: 'category',
                                      child: Text('Категория'),
                                    ),
                                    PopupMenuItem(
                                      value: 'copy',
                                      child: Text('Дублировать'),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text('Удалить'),
                                    ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: Space.x3),
                      child: Wrap(
                        spacing: Space.x2,
                        runSpacing: Space.x1,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          AtomicReadouts(
                            [
                              if (categoryLabel != null) categoryLabel,
                              ingredientCount,
                              calc == null
                                  ? 'Ошибка расчёта'
                                  : calc.hasYield
                                      ? 'Выход ${UiFormat.grams(calc.yieldGrams)}\u00A0г'
                                      : 'Выход не указан',
                            ],
                            style: metaStyle,
                            runSpacing: Space.x1,
                          ),
                          if (energy != null) energy,
                        ],
                      ),
                    ),
                    if (calc != null) ...[
                      const SizedBox(height: Space.x1),
                      Padding(
                        padding: const EdgeInsets.only(right: Space.x3),
                        child: AtomicReadouts([
                          'Б\u00A0${CalculationEngine.formatMacro(calc.hasYield ? calc.per100gProtein : calc.cookedProtein)}\u00A0г',
                          'Ж\u00A0${CalculationEngine.formatMacro(calc.hasYield ? calc.per100gFat : calc.cookedFat)}\u00A0г',
                          'У\u00A0${CalculationEngine.formatMacro(calc.hasYield ? calc.per100gCarbs : calc.cookedCarbs)}\u00A0г',
                        ], style: macroStyle),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Быстрый выбор категории блюда из меню карточки на главном экране.
/// Возвращает `''` для «Без категории», id категории или `null` при отмене.
Future<String?> _pickDishCategory(BuildContext context, Dish dish) {
  final p = Palette.of(context);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    builder: (ctx) => AppSheetScaffold(
      title: 'Категория блюда',
      showHandle: true,
      maxHeightFactor: 0.75,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Без категории'),
            trailing: dish.category == null
                ? Icon(Icons.check_rounded, color: p.accent)
                : null,
            onTap: () => Navigator.pop(ctx, ''),
          ),
          for (final item in DishCategories.all)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item.label),
              trailing: dish.category == item.id
                  ? Icon(Icons.check_rounded, color: p.accent)
                  : null,
              onTap: () => Navigator.pop(ctx, item.id),
            ),
        ],
      ),
    ),
  );
}

/// Нижний док главного экрана в режиме выбора блюд: Сравнить, Меню, Экспорт, Удалить.
class _SelectionDock extends StatelessWidget {
  final int selectedCount;
  final VoidCallback? onCompare;
  final VoidCallback? onMenu;
  final VoidCallback? onExport;
  final VoidCallback? onDelete;

  const _SelectionDock({
    required this.selectedCount,
    required this.onCompare,
    required this.onMenu,
    required this.onExport,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stackActions = AppLayout.shouldStackActions(width, textScale);
    final compactDock =
        AppLayout.isShort(size.height) || (stackActions && size.height < 640);

    final String hint = switch (selectedCount) {
      0 => 'Выберите блюда из списка',
      1 => 'Ещё одно блюдо для сравнения',
      2 => 'Можно сравнить блюда',
      _ => 'Готово для меню, экспорта или удаления',
    };

    Widget buildAction({
      required Key buttonKey,
      required IconData icon,
      required String label,
      required VoidCallback? onTap,
      bool primary = false,
      bool danger = false,
      bool horizontal = false,
    }) {
      final enabled = onTap != null;
      final bg = !enabled
          ? p.sunken.withOpacity(0.55)
          : danger
              ? p.dangerSoft
              : (primary ? p.accent : p.sunken);
      final fg = !enabled
          ? p.inkMuted
          : danger
              ? p.danger
              : (primary ? p.onAccent : p.ink);

      return TactilePress(
        enabled: enabled,
        child: Semantics(
          button: true,
          enabled: enabled,
          label: label,
          child: Material(
            key: buttonKey,
            color: bg,
            borderRadius: Radii.fieldAll,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              borderRadius: Radii.fieldAll,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: kMinTapTarget),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.x1,
                    vertical: Space.x2,
                  ),
                  child: ExcludeSemantics(
                    child: horizontal
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(icon, size: IconSizes.md, color: fg),
                              const SizedBox(width: Space.x2),
                              Flexible(
                                child: Text(
                                  label,
                                  maxLines: 2,
                                  textAlign: TextAlign.center,
                                  style:
                                      AppTypography.label.copyWith(color: fg),
                                ),
                              ),
                            ],
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(icon, size: IconSizes.md, color: fg),
                              const SizedBox(height: Space.x1),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  textAlign: TextAlign.center,
                                  style: AppTypography.caption.copyWith(
                                    color: fg,
                                    fontWeight: FontWeight.w600,
                                  ),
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
      );
    }

    final comparePrimary = selectedCount == 2;
    final Widget actionsBlock = stackActions
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              buildAction(
                buttonKey: const ValueKey('selection-compare-btn'),
                icon: Icons.compare_arrows_rounded,
                label: 'Сравнить',
                onTap: onCompare,
                primary: comparePrimary,
                horizontal: true,
              ),
              const SizedBox(height: Space.x1),
              buildAction(
                buttonKey: const ValueKey('selection-menu-btn'),
                icon: Icons.restaurant_rounded,
                label: 'Меню',
                onTap: onMenu,
                horizontal: true,
              ),
              const SizedBox(height: Space.x1),
              buildAction(
                buttonKey: const ValueKey('selection-export-btn'),
                icon: Icons.ios_share_rounded,
                label: 'Экспорт',
                onTap: onExport,
                primary: !comparePrimary,
                horizontal: true,
              ),
              const SizedBox(height: Space.x1),
              buildAction(
                buttonKey: const ValueKey('selection-delete-btn'),
                icon: Icons.delete_outline_rounded,
                label: 'Удалить',
                onTap: onDelete,
                danger: true,
                horizontal: true,
              ),
            ],
          )
        : Row(
            children: [
              Expanded(
                child: buildAction(
                  buttonKey: const ValueKey('selection-compare-btn'),
                  icon: Icons.compare_arrows_rounded,
                  label: 'Сравнить',
                  onTap: onCompare,
                  primary: comparePrimary,
                ),
              ),
              const SizedBox(width: Space.x2),
              Expanded(
                child: buildAction(
                  buttonKey: const ValueKey('selection-menu-btn'),
                  icon: Icons.restaurant_rounded,
                  label: 'Меню',
                  onTap: onMenu,
                ),
              ),
              const SizedBox(width: Space.x2),
              Expanded(
                child: buildAction(
                  buttonKey: const ValueKey('selection-export-btn'),
                  icon: Icons.ios_share_rounded,
                  label: 'Экспорт',
                  onTap: onExport,
                  primary: !comparePrimary,
                ),
              ),
              const SizedBox(width: Space.x2),
              Expanded(
                child: buildAction(
                  buttonKey: const ValueKey('selection-delete-btn'),
                  icon: Icons.delete_outline_rounded,
                  label: 'Удалить',
                  onTap: onDelete,
                  danger: true,
                ),
              ),
            ],
          );

    return AppBottomBar(
      floating: !compactDock,
      padding: compactDock
          ? EdgeInsets.symmetric(
              horizontal: Space.gutter(width),
              vertical: Space.x1,
            )
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (textScale < 1.75 || selectedCount < 2)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x2,
                Space.x1,
                Space.x2,
                Space.x2,
              ),
              child: Text(
                hint,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.caption.copyWith(color: p.inkSecondary),
              ),
            ),
          actionsBlock,
        ],
      ),
    );
  }
}

/// Нижний док главного экрана: парящая капсула с главным действием и базой.
class _HomeDock extends StatelessWidget {
  final VoidCallback onNewCalculation;
  final VoidCallback onCatalog;

  const _HomeDock({
    required this.onNewCalculation,
    required this.onCatalog,
  });

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stackVertically = AppLayout.shouldStackActions(width, textScale) ||
        (width <= 380 && textScale >= 1.25);
    final compactDock = stackVertically && size.height < 640;
    final showIcons = stackVertically || (width > 390 && textScale <= 1.15);

    Widget buildBtnChild(IconData icon, String label) {
      if (!showIcons) return Text(label, textAlign: TextAlign.center);
      return Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: IconSizes.md),
          const SizedBox(width: Space.x2),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      );
    }

    final newBtn = FilledButton(
      onPressed: onNewCalculation,
      child: buildBtnChild(Icons.add_rounded, 'Новый расчёт'),
    );
    final catalogBtn = OutlinedButton(
      onPressed: onCatalog,
      child: buildBtnChild(Icons.menu_book_outlined, 'Справочник'),
    );

    return AppBottomBar(
      floating: !compactDock,
      padding: compactDock
          ? EdgeInsets.symmetric(
              horizontal: Space.gutter(width),
              vertical: Space.x1,
            )
          : null,
      child: stackVertically
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                newBtn,
                SizedBox(height: compactDock ? Space.x1 : Space.x2),
                catalogBtn,
              ],
            )
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: newBtn),
                  const SizedBox(width: Space.x2),
                  Expanded(child: catalogBtn),
                ],
              ),
            ),
    );
  }
}
