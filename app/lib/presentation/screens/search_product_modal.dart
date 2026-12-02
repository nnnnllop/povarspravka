import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/calculation/calculation_engine.dart';
import '../../core/calculation/calculation_validation.dart';
import '../../core/calculation/models/ingredient.dart';
import '../../core/calculation/models/product.dart';
import '../../core/calculation/models/source_label.dart';
import '../../core/theme/app_haptics.dart';
import '../../core/theme/app_space.dart';
import '../../core/theme/app_typography.dart';
import '../../data/repositories/custom_products_repository.dart';
import '../../data/repositories/product_repository.dart' show FoodGroup;
import '../providers/dish_provider.dart';
import '../providers/search_provider.dart';
import '../widgets/app_buttons.dart';
import '../widgets/app_sheet.dart';
import '../widgets/readable_layout.dart';
import '../widgets/custom_numpad.dart';
import '../widgets/custom_product_form_sheet.dart';

enum SearchMode {
  pickForRecipe,
  browseCatalog,
  replaceIngredient,
}

/// Метка готового блюда в списке и карточке продукта.
class _DishBadge extends StatelessWidget {
  final Palette palette;
  const _DishBadge(this.palette);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x2,
        vertical: Space.x1,
      ),
      decoration: BoxDecoration(
        color: palette.sunken,
        borderRadius: Radii.chipAll,
      ),
      child: Text(
        'Готовое блюдо',
        style: AppTypography.caption.copyWith(color: palette.inkSecondary),
      ),
    );
  }
}

/// Быстрый поиск и добавление продукта в расчёт.
///
/// Открывается как просторный полноэкранный диалог без вложенной «матрёшки»
/// листов и без принудительного автофокуса, чтобы можно было сразу выбрать
/// продукт из недавних или начать поиск.
class SearchProductModal extends ConsumerStatefulWidget {
  final SearchMode mode;
  final VoidCallback? onAddedFromCatalog;
  final bool autofocusSearch;
  final String? replacingName;

  const SearchProductModal({
    super.key,
    this.mode = SearchMode.pickForRecipe,
    this.onAddedFromCatalog,
    this.autofocusSearch = false,
    this.replacingName,
  });

  static Future<void> show(
    BuildContext context, {
    SearchMode mode = SearchMode.pickForRecipe,
    VoidCallback? onAddedFromCatalog,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => SearchProductModal(
          mode: mode,
          onAddedFromCatalog: onAddedFromCatalog,
          autofocusSearch: false,
        ),
      ),
    );
  }

  /// Открывает поиск в режиме одиночного выбора для замены продукта в строке.
  static Future<Product?> pickReplacement(
    BuildContext context, {
    String? replacingName,
  }) {
    return Navigator.of(context).push<Product>(
      MaterialPageRoute<Product>(
        fullscreenDialog: true,
        builder: (_) => SearchProductModal(
          mode: SearchMode.replaceIngredient,
          replacingName: replacingName,
          autofocusSearch: false,
        ),
      ),
    );
  }

  @override
  ConsumerState<SearchProductModal> createState() => _SearchProductModalState();
}

class _SearchProductModalState extends ConsumerState<SearchProductModal> {
  static const String _allSourcesValue = 'all';

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _listScrollCtrl = ScrollController();
  late final SearchNotifier _searchNotifier;
  bool _didResetOnExit = false;
  String? _lastAddedSummary;
  int? _invalidProductId;
  String? _activeAlphaLetter;
  Timer? _alphaDebounce;

  bool get _isReplaceMode => widget.mode == SearchMode.replaceIngredient;
  bool get _resetsFiltersOnExit => widget.mode != SearchMode.browseCatalog;

  void _onListScroll() {
    if (!_listScrollCtrl.hasClients) return;
    final pos = _listScrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 300) {
      _searchNotifier.loadMore();
    }
  }

  @override
  void initState() {
    super.initState();
    _searchNotifier = ref.read(searchProvider.notifier);
    _searchCtrl.text = ref.read(searchProvider).query;
    _listScrollCtrl.addListener(_onListScroll);
    final defaultIsDish =
        widget.mode == SearchMode.browseCatalog ? null : false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchNotifier.setIsDishFilter(defaultIsDish);
    });
  }

  @override
  void dispose() {
    _alphaDebounce?.cancel();
    _listScrollCtrl.removeListener(_onListScroll);
    if (!_didResetOnExit && _resetsFiltersOnExit) {
      _didResetOnExit = true;
      Future.microtask(() {
        _searchNotifier.resetFilters(
          clearQuery: true,
          clearSource: true,
          clearGroup: true,
          clearIsDish: true,
          clearOnlyFavorites: true,
        );
      });
    }
    _searchCtrl.dispose();
    _listScrollCtrl.dispose();
    super.dispose();
  }

  void _resetOnPickExit() {
    if (_didResetOnExit || !_resetsFiltersOnExit) return;
    _didResetOnExit = true;
    _searchNotifier.resetFilters(
      clearQuery: true,
      clearSource: true,
      clearGroup: true,
      clearIsDish: true,
      clearOnlyFavorites: true,
    );
  }

  void _closeModal([Product? replacement]) {
    FocusManager.instance.primaryFocus?.unfocus();
    _resetOnPickExit();
    if (Navigator.canPop(context)) {
      Navigator.pop(context, replacement);
    }
  }

  @override
  Widget build(BuildContext context) {
    final searchState = ref.watch(searchProvider);
    final recentProducts = ref.watch(recentProductsProvider);
    final filteredFavorites = ref.watch(filteredFavoritesProvider);
    final allFavorites = ref.watch(favoriteProductsProvider);
    final favoriteIds = {for (final item in allFavorites) item.id};
    final effectiveOnlyFavorites =
        searchState.onlyFavorites && allFavorites.isNotEmpty;
    final dish = ref.watch(dishProvider);
    final p = Palette.of(context);
    final isCatalog = widget.mode == SearchMode.browseCatalog;
    final media = MediaQuery.of(context);
    final shortLandscape = media.size.height < 460;

    final ingredientsByProductId = <int, List<Ingredient>>{};
    for (final ing in dish.ingredients) {
      ingredientsByProductId.putIfAbsent(ing.product.id, () => []).add(ing);
    }

    final isUnfilteredBrowse =
        searchState.query.trim().isEmpty && searchState.selectedGroupId == null;
    final hasChoices = effectiveOnlyFavorites
        ? filteredFavorites.isNotEmpty
        : searchState.results.isNotEmpty ||
            (isUnfilteredBrowse &&
                (recentProducts.isNotEmpty || filteredFavorites.isNotEmpty));
    final listContent = _buildListContent(
      context,
      p: p,
      searchState: searchState,
      onlyFavorites: effectiveOnlyFavorites,
      favoriteProducts: filteredFavorites,
      favoriteIds: favoriteIds,
      recentProducts: recentProducts,
      ingredientsByProductId: ingredientsByProductId,
      isCatalog: isCatalog,
      sliver: shortLandscape,
    );

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          FocusManager.instance.primaryFocus?.unfocus();
          _resetOnPickExit();
        }
      },
      child: Material(
        color: p.surface,
        child: Padding(
          padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: Space.maxWidth),
                child: Column(
                  children: [
                    _buildTopSearchBar(context, p, isCatalog),
                    if (_isReplaceMode &&
                        widget.replacingName != null &&
                        widget.replacingName!.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                            Space.x4, 0, Space.x4, Space.x1),
                        child: Row(
                          children: [
                            Icon(Icons.swap_horiz_rounded,
                                size: IconSizes.xs, color: p.accent),
                            const SizedBox(width: Space.x1),
                            Expanded(
                              child: Text(
                                'Замена продукта «${widget.replacingName!.trim()}» — вес и обработка сохранятся',
                                style: AppTypography.caption
                                    .copyWith(color: p.accent),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (!shortLandscape)
                      _buildFilterStrip(context, p, isCatalog),
                    Divider(height: 1, color: p.divider),
                    Container(
                      width: double.infinity,
                      color: p.sunken,
                      padding: const EdgeInsets.symmetric(
                        horizontal: Space.x4,
                        vertical: Space.x1,
                      ),
                      child: Text(
                        'КБЖУ на 100\u00A0г · формула\u00A04/9/4',
                        style:
                            AppTypography.caption.copyWith(color: p.inkMuted),
                      ),
                    ),
                    if (shortLandscape)
                      Expanded(
                        child: CustomScrollView(
                          slivers: [
                            SliverToBoxAdapter(
                              child: _buildFilterStrip(context, p, isCatalog),
                            ),
                            listContent,
                          ],
                        ),
                      )
                    else
                      Expanded(child: listContent),
                    if (widget.mode == SearchMode.pickForRecipe)
                      _buildFooterDock(context, p, dish.ingredients.length,
                          hasChoices: hasChoices),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopSearchBar(BuildContext context, Palette p, bool isCatalog) {
    return Padding(
      padding:
          const EdgeInsets.fromLTRB(Space.x2, Space.x2, Space.x4, Space.x1),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.close_rounded, color: p.inkSecondary),
            tooltip: 'Закрыть',
            constraints: const BoxConstraints(
              minWidth: kMinTapTarget,
              minHeight: kMinTapTarget,
            ),
            onPressed: _closeModal,
          ),
          const SizedBox(width: Space.x1),
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              autofocus: widget.autofocusSearch,
              textInputAction: TextInputAction.search,
              onChanged: (val) {
                setState(() => _invalidProductId = null);
                ref.read(searchProvider.notifier).search(val);
              },
              decoration: InputDecoration(
                isDense: true,
                hintText: _isReplaceMode ? 'Новый продукт' : 'Найти продукт',
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: IconSizes.md,
                  color: p.inkMuted,
                ),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Очистить запрос',
                        constraints: const BoxConstraints(
                          minWidth: kMinTapTarget,
                          minHeight: kMinTapTarget,
                        ),
                        icon: Icon(
                          Icons.close_rounded,
                          size: IconSizes.btn,
                          color: p.inkMuted,
                        ),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _invalidProductId = null);
                          ref
                              .read(searchProvider.notifier)
                              .search('', immediate: true);
                        },
                      )
                    : null,
              ),
            ),
          ),
          const SizedBox(width: Space.x1),
          IconButton(
            key: const ValueKey('create-custom-product-btn'),
            tooltip: 'Создать свой продукт',
            constraints: const BoxConstraints(
              minWidth: kMinTapTarget,
              minHeight: kMinTapTarget,
            ),
            icon: Icon(Icons.add_circle_outline_rounded, color: p.accent),
            onPressed: () =>
                _openCustomProductForm(initialName: _searchCtrl.text.trim()),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterStrip(BuildContext context, Palette p, bool isCatalog) {
    final searchState = ref.watch(searchProvider);
    final favCount = ref.watch(favoriteProductsProvider).length;
    final selectedIsDish = searchState.selectedIsDish;
    final onlyFav = searchState.onlyFavorites && favCount > 0;
    final activeExtraCount = (searchState.selectedSource != null ? 1 : 0) +
        (searchState.selectedGroupId != null ? 1 : 0) +
        (onlyFav ? 1 : 0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x1),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(right: Space.x1),
              child: Row(
                children: [
                  _FilterPill(
                    key: const ValueKey('search-type-all'),
                    label: 'Все',
                    selected: selectedIsDish == null,
                    compact: true,
                    palette: p,
                    onTap: () {
                      AppHaptics.toggle();
                      ref.read(searchProvider.notifier).setIsDishFilter(null);
                    },
                  ),
                  const SizedBox(width: Space.x1),
                  _FilterPill(
                    label: 'Продукты',
                    selected: selectedIsDish == false,
                    compact: true,
                    palette: p,
                    onTap: () {
                      AppHaptics.toggle();
                      ref.read(searchProvider.notifier).setIsDishFilter(false);
                    },
                  ),
                  const SizedBox(width: Space.x1),
                  _FilterPill(
                    label: 'Готовые',
                    selected: selectedIsDish == true,
                    compact: true,
                    palette: p,
                    onTap: () {
                      AppHaptics.toggle();
                      ref.read(searchProvider.notifier).setIsDishFilter(true);
                    },
                  ),
                  if (favCount > 0 || isCatalog) ...[
                    const SizedBox(width: Space.x1),
                    _FilterPill(
                      key: const ValueKey('search-type-favorites'),
                      label: favCount > 0 ? '★ Избранное · $favCount' : '★ Избранное',
                      selected: onlyFav,
                      compact: true,
                      palette: p,
                      onTap: () {
                        AppHaptics.toggle();
                        ref.read(searchProvider.notifier).toggleOnlyFavorites();
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          Container(
            width: 1,
            height: Space.x6,
            margin: const EdgeInsets.symmetric(horizontal: Space.x2),
            color: p.divider,
          ),
          _FilterPill(
            key: const ValueKey('search-filters-btn'),
            label: activeExtraCount > 0
                ? 'Фильтры · $activeExtraCount'
                : 'Фильтры',
            trailingIcon: Icons.tune_rounded,
            selected: activeExtraCount > 0,
            outlined: true,
            compact: true,
            palette: p,
            onTap: () => _openFiltersSheet(context),
          ),
        ],
      ),
    );
  }

  Future<void> _openFiltersSheet(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Consumer(
        builder: (sheetCtx, sheetRef, _) {
          final p = Palette.of(sheetCtx);
          final st = sheetRef.watch(searchProvider);
          final counts = sheetRef.watch(sourceCountsProvider).maybeWhen(
                data: (value) => value,
                orElse: () => const SourceCounts(),
              );
          final groups = sheetRef.watch(foodGroupsProvider).maybeWhen(
                data: (value) => value,
                orElse: () => const <FoodGroup>[],
              );
          final favCount = sheetRef.watch(favoriteProductsProvider).length;
          FoodGroup? selectedGroup;
          if (st.selectedGroupId != null) {
            for (final g in groups) {
              if (g.id == st.selectedGroupId) {
                selectedGroup = g;
                break;
              }
            }
          }
          final hasExtra = st.selectedSource != null ||
              st.selectedGroupId != null ||
              (st.onlyFavorites && favCount > 0);

          final totalSources =
              counts.skurikhin + counts.bls + counts.supplement + counts.custom;
          final sourceCells = <Widget>[
            _FilterPill(
              label: totalSources > 0
                  ? 'Все базы · ${_spaced(totalSources)}'
                  : 'Все базы',
              selected: st.selectedSource == null,
              expand: true,
              palette: p,
              onTap: () {
                AppHaptics.toggle();
                sheetRef
                    .read(searchProvider.notifier)
                    .setSourceFilter(_allSourcesValue);
              },
            ),
            for (final (code, count) in [
              ('skurikhin', counts.skurikhin),
              ('bls', counts.bls),
              if (counts.supplement > 0) ('supplement', counts.supplement),
            ])
              _FilterPill(
                label: count > 0
                    ? '${code == 'supplement' ? 'Доп. продукты' : SourceLabel.of(code)} · ${_spaced(count)}'
                    : (code == 'supplement'
                        ? 'Доп. продукты'
                        : SourceLabel.of(code)),
                selected: st.selectedSource == code,
                expand: true,
                palette: p,
                onTap: () {
                  AppHaptics.toggle();
                  sheetRef.read(searchProvider.notifier).setSourceFilter(
                        st.selectedSource == code ? _allSourcesValue : code,
                      );
                },
              ),
            if (counts.custom > 0)
              _FilterPill(
                key: const ValueKey('custom-source-pill'),
                label: 'Свои · ${counts.custom}',
                selected: st.selectedSource == 'custom',
                expand: true,
                palette: p,
                onTap: () {
                  AppHaptics.toggle();
                  sheetRef.read(searchProvider.notifier).setSourceFilter(
                        st.selectedSource == 'custom'
                            ? _allSourcesValue
                            : 'custom',
                      );
                },
              ),
          ];

          return AppSheetScaffold(
            title: 'Фильтры справочника',
            showHandle: true,
            showClose: true,
            maxHeightFactor: 0.85,
            trailing: hasExtra
                ? TextButton(
                    onPressed: () {
                      AppHaptics.toggle();
                      sheetRef.read(searchProvider.notifier).resetFilters(
                            clearQuery: false,
                            clearSource: true,
                            clearGroup: true,
                            clearIsDish: false,
                            clearOnlyFavorites: true,
                          );
                    },
                    child: const Text('Сбросить'),
                  )
                : null,
            bodyPadding: const EdgeInsets.fromLTRB(
              Space.x4,
              Space.x3,
              Space.x4,
              Space.x4,
            ),
            footer: SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('filters-apply-btn'),
                onPressed: () => Navigator.pop(sheetCtx),
                child: const Text('Готово'),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Источник',
                  style: AppTypography.label.copyWith(color: p.inkSecondary),
                ),
                const SizedBox(height: Space.x2),
                for (var i = 0; i < sourceCells.length; i += 2) ...[
                  if (i > 0) const SizedBox(height: Space.x2),
                  Row(
                    children: [
                      Expanded(child: sourceCells[i]),
                      const SizedBox(width: Space.x2),
                      Expanded(
                        child: i + 1 < sourceCells.length
                            ? sourceCells[i + 1]
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ],
                if (favCount > 0) ...[
                  const SizedBox(height: Space.x4),
                  Text(
                    'Подборка',
                    style: AppTypography.label.copyWith(color: p.inkSecondary),
                  ),
                  const SizedBox(height: Space.x2),
                  _FilterPill(
                    key: const ValueKey('favorites-filter-pill'),
                    label: '★ Избранное · $favCount',
                    selected: st.onlyFavorites,
                    expand: true,
                    palette: p,
                    onTap: () {
                      AppHaptics.toggle();
                      sheetRef
                          .read(searchProvider.notifier)
                          .toggleOnlyFavorites();
                    },
                  ),
                ],
                if (groups.isNotEmpty) ...[
                  const SizedBox(height: Space.x4),
                  Text(
                    'Категория продукта',
                    style: AppTypography.label.copyWith(color: p.inkSecondary),
                  ),
                  const SizedBox(height: Space.x2),
                  _FilterPill(
                    key: const ValueKey('group-filter-pill'),
                    label: selectedGroup?.name ?? 'Все категории',
                    trailingIcon: Icons.expand_more_rounded,
                    selected: st.selectedGroupId != null,
                    expand: true,
                    palette: p,
                    onTap: () => _openGroupPicker(groups, st.selectedGroupId),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildListContent(
    BuildContext context, {
    required Palette p,
    required SearchState searchState,
    required bool onlyFavorites,
    required List<Product> favoriteProducts,
    required Set<int> favoriteIds,
    required List<Product> recentProducts,
    required Map<int, List<Ingredient>> ingredientsByProductId,
    required bool isCatalog,
    required bool sliver,
  }) {
    if (onlyFavorites) {
      if (favoriteProducts.isEmpty) {
        final emptyFav = Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.x4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.star_outline_rounded,
                  size: Space.x10,
                  color: p.inkMuted,
                ),
                const SizedBox(height: Space.x2),
                Text(
                  'В избранном нет подходящих продуктов',
                  textAlign: TextAlign.center,
                  style: AppTypography.headline.copyWith(color: p.ink),
                ),
                const SizedBox(height: Space.x2),
                TextButton(
                  onPressed: () =>
                      ref.read(searchProvider.notifier).setOnlyFavorites(false),
                  child: const Text('Показать весь справочник'),
                ),
              ],
            ),
          ),
        );
        return sliver
            ? SliverFillRemaining(hasScrollBody: false, child: emptyFav)
            : emptyFav;
      }
      final favEntries = <_SearchListEntry>[
        const _SearchSectionHeader('Избранное'),
        for (final prod in favoriteProducts) _SearchProductEntry(prod),
      ];
      if (sliver) {
        return SliverPadding(
          padding: const EdgeInsets.only(bottom: Space.x4),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, idx) => _buildEntry(
                context,
                p,
                favEntries[idx],
                favoriteIds: favoriteIds,
                ingredientsByProductId: ingredientsByProductId,
                highlightQuery: searchState.query,
                isCatalog: isCatalog,
                showTypeBadge: searchState.selectedIsDish == null,
              ),
              childCount: favEntries.length,
            ),
          ),
        );
      }
      return ListView.builder(
        padding: const EdgeInsets.only(bottom: Space.x4),
        itemCount: favEntries.length,
        itemBuilder: (context, idx) => _buildEntry(
          context,
          p,
          favEntries[idx],
          favoriteIds: favoriteIds,
          ingredientsByProductId: ingredientsByProductId,
          highlightQuery: searchState.query,
          isCatalog: isCatalog,
          showTypeBadge: searchState.selectedIsDish == null,
        ),
      );
    }

    final isUnfilteredBrowse = searchState.query.trim().isEmpty &&
        searchState.selectedGroupId == null &&
        searchState.activeLetter == null;
    final showFavorites = isUnfilteredBrowse && favoriteProducts.isNotEmpty;
    final showRecent = isUnfilteredBrowse && recentProducts.isNotEmpty;

    if (searchState.isLoading &&
        searchState.results.isEmpty &&
        !showFavorites &&
        !showRecent) {
      const loader = Center(child: CircularProgressIndicator.adaptive());
      return sliver
          ? const SliverFillRemaining(hasScrollBody: false, child: loader)
          : loader;
    }

    if (searchState.results.isEmpty && !showFavorites && !showRecent) {
      final empty = _buildEmptyState(context, p, searchState);
      return sliver
          ? SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.all(Space.x4),
                child: empty,
              ),
            )
          : empty;
    }

    final entries = <_SearchListEntry>[];

    if (showFavorites || showRecent) {
      final pinnedIds = <int>{};
      if (showFavorites) {
        entries.add(const _SearchSectionHeader('Избранное'));
        for (final product in favoriteProducts) {
          if (pinnedIds.add(product.id)) {
            entries.add(_SearchProductEntry(product));
          }
        }
      }
      final unpinnedRecent =
          recentProducts.where((item) => !pinnedIds.contains(item.id)).toList();
      if (unpinnedRecent.isNotEmpty) {
        entries.add(const _SearchSectionHeader('Недавние и частые'));
        for (final product in unpinnedRecent) {
          pinnedIds.add(product.id);
          entries.add(_SearchProductEntry(product));
        }
      }
      final remaining = searchState.results
          .where((item) => !pinnedIds.contains(item.id))
          .toList();
      if (remaining.isNotEmpty) {
        entries.add(_SearchSectionHeader(searchState.selectedIsDish == true
            ? 'Готовые блюда'
            : 'Весь справочник'));
        for (final product in remaining) {
          entries.add(_SearchProductEntry(product));
        }
      }
    } else {
      if (searchState.activeLetter != null) {
        entries.add(_SearchLetterBanner(searchState.activeLetter!));
      }
      for (final product in searchState.results) {
        entries.add(_SearchProductEntry(product));
      }
    }
    if (searchState.isLoadingMore) {
      entries.add(const _SearchLoadingMore());
    } else if (searchState.query.trim().isNotEmpty &&
        searchState.results.length >= 60) {
      entries.add(const _SearchTruncatedNote());
    }

    if (sliver) {
      return SliverPadding(
        padding: const EdgeInsets.only(bottom: Space.x4),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, idx) => _buildEntry(
              context,
              p,
              entries[idx],
              favoriteIds: favoriteIds,
              ingredientsByProductId: ingredientsByProductId,
              highlightQuery: searchState.query,
              isCatalog: isCatalog,
              showTypeBadge: searchState.selectedIsDish == null,
            ),
            childCount: entries.length,
          ),
        ),
      );
    }

    final availableLetters = ref.watch(availableLettersProvider).maybeWhen(
          data: (letters) => letters,
          orElse: () => const <String>[],
        );
    final showAlphaRail = !sliver &&
        searchState.query.trim().isEmpty &&
        availableLetters.length >= 3;

    final listWidget = Scrollbar(
      controller: _listScrollCtrl,
      child: ListView.builder(
        controller: _listScrollCtrl,
        padding: EdgeInsets.fromLTRB(
          0,
          0,
          showAlphaRail ? Space.x6 : 0,
          Space.x4,
        ),
        itemCount: entries.length,
        itemBuilder: (context, idx) => _buildEntry(
          context,
          p,
          entries[idx],
          favoriteIds: favoriteIds,
          ingredientsByProductId: ingredientsByProductId,
          highlightQuery: searchState.query,
          isCatalog: isCatalog,
          showTypeBadge: searchState.selectedIsDish == null,
        ),
      ),
    );

    if (!showAlphaRail) return listWidget;

    final railSlots = <String>['↑', ...availableLetters];

    void selectRailSlot(String slot, {required bool immediate}) {
      final isTop = slot == '↑';
      final nextBubble = isTop ? null : slot;
      if (_activeAlphaLetter != nextBubble) {
        AppHaptics.key();
        setState(() => _activeAlphaLetter = nextBubble);
      }
      _alphaDebounce?.cancel();
      void commit() {
        if (!mounted) return;
        _searchNotifier.jumpToLetter(isTop ? null : slot).then((_) {
          if (mounted && _listScrollCtrl.hasClients) {
            _listScrollCtrl.jumpTo(0);
          }
        });
      }

      if (immediate) {
        commit();
      } else {
        _alphaDebounce = Timer(const Duration(milliseconds: 45), commit);
      }
    }

    final currentLetter = _activeAlphaLetter ?? searchState.activeLetter;

    return Stack(
      children: [
        listWidget,
        Positioned(
          top: Space.x1,
          bottom: Space.x1,
          right: Space.x1 / 2,
          width: Space.x6,
          child: Semantics(
            label: 'Быстрый переход по алфавиту',
            child: LayoutBuilder(
              builder: (ctx, box) {
                void handleOffset(double dy, {required bool immediate}) {
                  if (box.maxHeight <= 0) return;
                  final idx = ((dy / box.maxHeight) * railSlots.length)
                      .floor()
                      .clamp(0, railSlots.length - 1);
                  selectRailSlot(railSlots[idx], immediate: immediate);
                }

                return GestureDetector(
                  key: const ValueKey('catalog-alphabet-scroller'),
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (d) =>
                      handleOffset(d.localPosition.dy, immediate: false),
                  onVerticalDragUpdate: (d) =>
                      handleOffset(d.localPosition.dy, immediate: false),
                  onVerticalDragEnd: (_) {
                    final chosen = _activeAlphaLetter;
                    setState(() => _activeAlphaLetter = null);
                    if (chosen != null) {
                      _alphaDebounce?.cancel();
                      _searchNotifier.jumpToLetter(chosen).then((_) {
                        if (mounted && _listScrollCtrl.hasClients) {
                          _listScrollCtrl.jumpTo(0);
                        }
                      });
                    }
                  },
                  onTapDown: (d) =>
                      handleOffset(d.localPosition.dy, immediate: true),
                  onTapUp: (_) => setState(() => _activeAlphaLetter = null),
                  onTapCancel: () => setState(() => _activeAlphaLetter = null),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final slot in railSlots)
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              slot,
                              style: AppTypography.caption.copyWith(
                                color: (slot != '↑' && currentLetter == slot)
                                    ? p.accent
                                    : p.inkMuted,
                                fontWeight:
                                    (slot != '↑' && currentLetter == slot)
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        if (_activeAlphaLetter != null)
          Center(
            child: IgnorePointer(
              child: Container(
                width: Space.x10 + Space.x4,
                height: Space.x10 + Space.x4,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.accent,
                  borderRadius: Radii.cardAll,
                ),
                child: Text(
                  _activeAlphaLetter!,
                  style: AppTypography.title.copyWith(color: p.onAccent),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildEmptyState(
      BuildContext context, Palette p, SearchState searchState) {
    final hasFilters = searchState.query.trim().isNotEmpty ||
        searchState.selectedSource != null ||
        searchState.selectedGroupId != null ||
        searchState.selectedIsDish != null ||
        searchState.onlyFavorites;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.x4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off_rounded, size: Space.x10, color: p.inkMuted),
            const SizedBox(height: Space.x2),
            Text(
              'Ничего не найдено',
              textAlign: TextAlign.center,
              style: AppTypography.headline.copyWith(color: p.ink),
            ),
            const SizedBox(height: Space.x1),
            Text(
              'Проверьте запрос или сбросьте фильтры.',
              textAlign: TextAlign.center,
              style: AppTypography.bodySm.copyWith(color: p.inkMuted),
            ),
            if (hasFilters) ...[
              const SizedBox(height: Space.x3),
              TextButton(
                onPressed: () {
                  _searchCtrl.clear();
                  ref.read(searchProvider.notifier).resetFilters(
                        clearQuery: true,
                        clearSource: true,
                        clearGroup: true,
                        clearIsDish: true,
                        clearOnlyFavorites: true,
                      );
                },
                child: const Text('Сбросить фильтры'),
              ),
            ],
            const SizedBox(height: Space.x2),
            OutlinedButton.icon(
              onPressed: () =>
                  _openCustomProductForm(initialName: searchState.query.trim()),
              icon: const Icon(Icons.add_rounded, size: IconSizes.btn),
              label: const Text('Создать свой продукт'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEntry(
    BuildContext context,
    Palette p,
    _SearchListEntry entry, {
    required Set<int> favoriteIds,
    required Map<int, List<Ingredient>> ingredientsByProductId,
    required bool isCatalog,
    required bool showTypeBadge,
    String highlightQuery = '',
  }) {
    if (entry is _SearchSectionHeader) {
      return Padding(
        padding:
            const EdgeInsets.fromLTRB(Space.x4, Space.x3, Space.x4, Space.x1),
        child: Text(
          entry.title,
          style: AppTypography.caption.copyWith(
            color: p.inkMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }
    if (entry is _SearchLetterBanner) {
      return Padding(
        padding:
            const EdgeInsets.fromLTRB(Space.x4, Space.x2, Space.x4, Space.x1),
        child: Row(
          children: [
            Text(
              'С буквы «${entry.letter}»',
              key: const ValueKey('active-letter-banner'),
              style: AppTypography.label.copyWith(color: p.accent),
            ),
            const Spacer(),
            TextButton(
              key: const ValueKey('active-letter-reset-btn'),
              onPressed: () {
                AppHaptics.toggle();
                _searchNotifier.jumpToLetter(null).then((_) {
                  if (mounted && _listScrollCtrl.hasClients) {
                    _listScrollCtrl.jumpTo(0);
                  }
                });
              },
              style: TextButton.styleFrom(
                minimumSize: const Size(0, kMinTapTarget),
                padding: const EdgeInsets.symmetric(horizontal: Space.x2),
              ),
              child: Text(
                'К началу',
                style: AppTypography.caption.copyWith(color: p.inkSecondary),
              ),
            ),
          ],
        ),
      );
    }
    if (entry is _SearchLoadingMore) {
      return const Padding(
        padding: EdgeInsets.all(Space.x4),
        child: Center(
          child: SizedBox(
            width: Space.x5,
            height: Space.x5,
            child: CircularProgressIndicator.adaptive(strokeWidth: 2),
          ),
        ),
      );
    }
    if (entry is _SearchTruncatedNote) {
      return Padding(
        padding:
            const EdgeInsets.fromLTRB(Space.x4, Space.x3, Space.x4, Space.x2),
        child: Text(
          'Показаны первые 60 — уточните запрос или выберите категорию',
          textAlign: TextAlign.center,
          style: AppTypography.caption.copyWith(color: p.inkMuted),
        ),
      );
    }

    final product = (entry as _SearchProductEntry).product;
    final valid = _isValid(product);
    final isFavorite = favoriteIds.contains(product.id);
    final existingList = (isCatalog || _isReplaceMode)
        ? const <Ingredient>[]
        : (ingredientsByProductId[product.id] ?? const <Ingredient>[]);
    final alreadyInDish = existingList.isNotEmpty;
    final singleExisting =
        existingList.length == 1 ? existingList.single : null;

    final String? inDishBadgeText;
    if (!alreadyInDish) {
      inDishBadgeText = null;
    } else if (singleExisting != null) {
      final netStr = CalculationEngine.formatNetGrams(
        singleExisting.netGramsRounded,
        singleExisting.product.wastePct,
      );
      inDishBadgeText = singleExisting.isGross
          ? 'В блюде: $netStr г нетто (брутто ${CalculationEngine.formatGrams(singleExisting.weightGrams)} г)'
          : 'В блюде: $netStr г нетто';
    } else {
      final totalNet =
          existingList.fold<double>(0.0, (sum, ing) => sum + ing.netGrams);
      inDishBadgeText =
          'В блюде: ${existingList.length} поз. (${CalculationEngine.formatGrams(totalNet)} г нетто)';
    }

    final showInvalidInline = !valid && _invalidProductId == product.id;
    final largeText =
        AppLayout.isLargeText(MediaQuery.textScalerOf(context).scale(1));
    final subtitleStyle = AppTypography.caption.copyWith(
      color: valid ? p.inkMuted : p.danger,
    );

    final sourceText = product.sourceLabel;
    final subtitle = valid
        ? '${CalculationEngine.formatKcal(UiFormat.productKcal(product))} ккал · '
            'Б\u00A0${CalculationEngine.formatMacro(product.protein)}\u00A0г · '
            'Ж\u00A0${CalculationEngine.formatMacro(product.fat)}\u00A0г · '
            'У\u00A0${CalculationEngine.formatMacro(product.carbs)}\u00A0г · '
            '${sourceText.replaceAll(' ', '\u00A0')}'
        : isCatalog
            ? 'Нет корректных данных БЖУ · нажмите для просмотра'
            : 'Нет корректных данных БЖУ · только для справки';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              if (!valid && !isCatalog) {
                AppHaptics.error();
                setState(() => _invalidProductId = product.id);
              } else if (_isReplaceMode) {
                AppHaptics.commit();
                _closeModal(product);
              } else if (isCatalog) {
                AppHaptics.key();
                _openProductInfoCard(product);
              } else if (existingList.length > 1) {
                AppHaptics.key();
                setState(() => _invalidProductId = null);
                _pickExistingOrAdd(product, existingList);
              } else {
                AppHaptics.key();
                setState(() => _invalidProductId = null);
                _openWeightPicker(product, existing: singleExisting);
              }
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Space.minRowHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    Space.x4, Space.x2, Space.x1, Space.x2),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Wrap(
                            spacing: Space.x2,
                            runSpacing: Space.x1,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (isFavorite)
                                Semantics(
                                  label: 'Избранное',
                                  child: Icon(
                                    Icons.star_rounded,
                                    size: IconSizes.xs,
                                    color: p.accent,
                                  ),
                                ),
                              _HighlightedProductName(
                                name: product.name,
                                query: highlightQuery,
                                baseStyle: (largeText
                                        ? AppTypography.caption
                                        : AppTypography.body)
                                    .copyWith(
                                  color: valid ? p.ink : p.inkSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                                highlightColor: p.accent,
                              ),
                              if (inDishBadgeText != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: Space.x2,
                                    vertical: Space.x1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.accentSoft,
                                    borderRadius: Radii.chipAll,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.check_circle_rounded,
                                        size: IconSizes.xs,
                                        color: p.accent,
                                      ),
                                      const SizedBox(width: Space.x1),
                                      Flexible(
                                        child: Text(
                                          inDishBadgeText,
                                          style: AppTypography.caption.copyWith(
                                            color: p.accent,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (showTypeBadge && product.isDishOnly)
                                _DishBadge(p),
                            ],
                          ),
                          const SizedBox(height: Space.x1),
                          if (largeText && valid) ...[
                            Wrap(
                              spacing: Space.x2,
                              runSpacing: Space.x1,
                              children: [
                                Text(
                                  '${CalculationEngine.formatKcal(UiFormat.productKcal(product))} ккал',
                                  style: subtitleStyle,
                                ),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Row(
                                    key:
                                        ValueKey('search-macros-${product.id}'),
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (final value in [
                                        'Б ${CalculationEngine.formatMacro(product.protein)} г',
                                        'Ж ${CalculationEngine.formatMacro(product.fat)} г',
                                        'У ${CalculationEngine.formatMacro(product.carbs)} г',
                                      ]) ...[
                                        if (!value.startsWith('Б'))
                                          Text(' · ', style: subtitleStyle),
                                        Text(value,
                                            style: subtitleStyle,
                                            softWrap: false),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                      subtitle
                                          .substring(
                                              subtitle.lastIndexOf('· ') + 2)
                                          .replaceAll(' ', ' '),
                                      key: ValueKey(
                                          'search-source-${product.id}'),
                                      style: subtitleStyle),
                                ),
                                if (isCatalog)
                                  Icon(Icons.chevron_right_rounded,
                                      size: IconSizes.md, color: p.inkMuted)
                                else
                                  IconButton(
                                    tooltip: 'Сведения о продукте',
                                    icon: Icon(Icons.info_outline_rounded,
                                        size: IconSizes.md, color: p.inkMuted),
                                    onPressed: () => _openProductInfoCard(
                                        product,
                                        existing: singleExisting),
                                  ),
                              ],
                            ),
                          ] else if (valid)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Wrap(
                                  spacing: Space.x2,
                                  runSpacing: Space.x1,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      '${CalculationEngine.formatKcal(UiFormat.productKcal(product))} ккал',
                                      style: AppTypography.caption.copyWith(
                                        color: p.ink,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'Б\u00A0${CalculationEngine.formatMacro(product.protein)}\u00A0г · '
                                      'Ж\u00A0${CalculationEngine.formatMacro(product.fat)}\u00A0г · '
                                      'У\u00A0${CalculationEngine.formatMacro(product.carbs)}\u00A0г',
                                      style: subtitleStyle,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: Space.x1),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: Space.x2,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.sunken,
                                    borderRadius: Radii.chipAll,
                                  ),
                                  child: Text(
                                    sourceText,
                                    style: AppTypography.caption.copyWith(
                                      color: p.sourceInk,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else
                            Text(subtitle,
                                style: subtitleStyle,
                                maxLines: largeText ? null : 2,
                                overflow:
                                    largeText ? null : TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                    if (!largeText && isCatalog)
                      Padding(
                        padding:
                            const EdgeInsets.symmetric(horizontal: Space.x2),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: IconSizes.md,
                          color: p.inkMuted,
                        ),
                      )
                    else if (!largeText)
                      Padding(
                        padding: const EdgeInsets.only(right: Space.x1),
                        child: IconButton(
                          tooltip: 'Сведения о продукте',
                          constraints: const BoxConstraints(
                            minWidth: kMinTapTarget,
                            minHeight: kMinTapTarget,
                          ),
                          icon: Icon(
                            Icons.info_outline_rounded,
                            size: IconSizes.md,
                            color: p.inkMuted,
                          ),
                          onPressed: () => _openProductInfoCard(
                            product,
                            existing: singleExisting,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (showInvalidInline)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x2),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                  horizontal: Space.x3, vertical: Space.x2),
              decoration: BoxDecoration(
                color: p.dangerSoft,
                borderRadius: Radii.fieldAll,
              ),
              child: Text(
                'Продукт «${product.name}» недоступен для расчёта: '
                'сумма БЖУ в исходных данных превышает 100 г.',
                style: AppTypography.caption.copyWith(color: p.danger),
              ),
            ),
          ),
        Divider(
          height: 1,
          indent: Space.x4,
          endIndent: Space.x4,
          color: p.divider,
        ),
      ],
    );
  }

  static String _pluralProducts(int n) {
    final mod100 = n % 100;
    final mod10 = n % 10;
    if (mod100 >= 11 && mod100 <= 14) return '$n продуктов';
    if (mod10 == 1) return '$n продукт';
    if (mod10 >= 2 && mod10 <= 4) return '$n продукта';
    return '$n продуктов';
  }

  Widget _buildFooterDock(BuildContext context, Palette p, int ingredientCount,
      {required bool hasChoices}) {
    final statusText = _lastAddedSummary ??
        (ingredientCount > 0
            ? 'Выбрано: ${_pluralProducts(ingredientCount)}'
            : (hasChoices ? 'Выберите продукт' : null));

    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.divider)),
      ),
      child: Padding(
        padding:
            const EdgeInsets.fromLTRB(Space.x4, Space.x2, Space.x4, Space.x2),
        child: Row(
          children: [
            if (_lastAddedSummary != null) ...[
              Icon(
                Icons.check_circle_rounded,
                size: IconSizes.btn,
                color: p.accent,
              ),
              const SizedBox(width: Space.x2),
            ],
            if (statusText != null) ...[
              Expanded(
                child: Text(
                  statusText,
                  style: AppTypography.bodySm.copyWith(
                    color: _lastAddedSummary != null ? p.ink : p.inkSecondary,
                    fontWeight: _lastAddedSummary != null
                        ? FontWeight.w500
                        : FontWeight.w400,
                  ),
                ),
              ),
              const SizedBox(width: Space.x3),
            ] else
              const Spacer(),
            FilledButton(
              key: const ValueKey('search-done-btn'),
              onPressed: ingredientCount > 0 ? _closeModal : null,
              child: Text(
                  ingredientCount > 0 ? 'Готово · $ingredientCount' : 'Готово'),
            ),
          ],
        ),
      ),
    );
  }

  bool _isValid(Product product) {
    try {
      CalculationValidation.product(product);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _openWeightPicker(
    Product product, {
    Ingredient? existing,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    Product activeProduct = existing?.product ?? product;
    bool confirmed = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: MediaQuery.sizeOf(context).height >= 460,
      backgroundColor: Palette.of(context).surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet)),
      ),
      builder: (_) => CustomNumpadSheet(
        key: ValueKey('numpad-${product.id}'),
        product: activeProduct,
        initialGrams: existing?.weightGrams ?? 100,
        initialIsGross:
            existing?.isGross ?? (!product.isDishOnly && product.wastePct > 0),
        isEditing: existing != null,
        onProductUpdated: (updated) {
          activeProduct = updated;
        },
        onDelete: existing != null
            ? () {
                ref.read(dishProvider.notifier).removeIngredient(existing.id);
                if (!mounted) return;
                setState(() {
                  _lastAddedSummary = 'Удалено: ${product.name}';
                });
              }
            : null,
        onAddAsNewRow:
            existing != null && widget.mode == SearchMode.pickForRecipe
                ? (grams, isGross) {
                    confirmed = true;
                    _addToRecipe(
                      activeProduct,
                      grams,
                      isGross,
                      recentProduct: product,
                    );
                  }
                : null,
        onConfirm: (grams, isGross) {
          confirmed = true;
          if (existing != null) {
            _updateInRecipe(
              existing.id,
              activeProduct,
              grams,
              isGross,
              recentProduct: product,
            );
          } else {
            _addToRecipe(
              activeProduct,
              grams,
              isGross,
              recentProduct: product,
            );
          }
        },
      ),
    );

    if (!mounted || !confirmed) return;
    if (widget.mode == SearchMode.browseCatalog) {
      _closeModal();
      widget.onAddedFromCatalog?.call();
    }
  }

  void _addToRecipe(
    Product product,
    double grams,
    bool isGross, {
    Product? recentProduct,
  }) {
    ref.read(dishProvider.notifier).addIngredient(
          product,
          grams,
          isGross: isGross,
        );
    recordRecentProduct(ref, recentProduct ?? product);
    if (!mounted) return;
    setState(() {
      _lastAddedSummary =
          'Добавлено: ${product.name} · ${CalculationEngine.formatGrams(grams)} г';
    });
  }

  void _updateInRecipe(
    String ingredientId,
    Product product,
    double grams,
    bool isGross, {
    Product? recentProduct,
  }) {
    ref.read(dishProvider.notifier).updateIngredient(
          ingredientId,
          grams,
          isGross: isGross,
          product: product,
        );
    recordRecentProduct(ref, recentProduct ?? product);
    if (!mounted) return;
    setState(() {
      _lastAddedSummary =
          'Обновлено: ${product.name} · ${CalculationEngine.formatGrams(grams)} г';
    });
  }

  Future<void> _openGroupPicker(
    List<FoodGroup> groups,
    int? selectedGroupId,
  ) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final chosen = await showModalBottomSheet<int?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      builder: (_) => _GroupPickerSheet(
        groups: groups,
        selectedGroupId: selectedGroupId,
      ),
    );
    if (!mounted || chosen == null) return;
    AppHaptics.toggle();
    ref
        .read(searchProvider.notifier)
        .setGroupFilter(chosen < 0 ? null : chosen);
  }

  Future<void> _pickExistingOrAdd(
    Product product,
    List<Ingredient> existingList,
  ) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final p = Palette.of(context);
    final selected = await showModalBottomSheet<Object?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => AppSheetScaffold(
        title: product.name,
        subtitle: 'Продукт уже добавлен в блюдо',
        showHandle: true,
        showClose: true,
        maxHeightFactor: 0.75,
        bodyPadding: EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Divider(height: 1, color: p.divider),
            for (var i = 0; i < existingList.length; i++) ...[
              ListTile(
                leading: Icon(Icons.edit_outlined, color: p.inkSecondary),
                title: Text(
                  'Изменить позицию ${i + 1} · '
                  '${CalculationEngine.formatGrams(existingList[i].weightGrams)} г'
                  '${existingList[i].isGross ? ' брутто' : ''}',
                ),
                onTap: () => Navigator.pop(sheetCtx, existingList[i]),
              ),
              Divider(height: 1, color: p.divider),
            ],
            ListTile(
              leading: Icon(Icons.add_rounded, color: p.accent),
              title: Text(
                'Добавить ещё раз',
                style: AppTypography.label.copyWith(color: p.accent),
              ),
              onTap: () => Navigator.pop(sheetCtx, true),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null) return;
    if (selected is Ingredient) {
      await _openWeightPicker(product, existing: selected);
    } else if (selected == true) {
      await _openWeightPicker(product);
    }
  }

  Future<void> _openCustomProductForm({
    Product? existing,
    String initialName = '',
  }) async {
    final saved = await CustomProductFormSheet.show(
      context,
      initial: existing,
      initialName: initialName,
    );
    if (!mounted || saved == null) return;
    if (existing != null) {
      ref.read(dishProvider.notifier).replaceProductSnapshots(saved);
      await ref
          .read(favoriteProductsProvider.notifier)
          .syncCustomProduct(saved);
    } else if (_isReplaceMode) {
      AppHaptics.commit();
      _closeModal(saved);
    } else if (widget.mode == SearchMode.pickForRecipe) {
      await _openWeightPicker(saved);
    }
  }

  void _openProductInfoCard(Product product, {Ingredient? existing}) {
    FocusManager.instance.primaryFocus?.unfocus();
    final isCustom = product.source.trim().toLowerCase() == 'custom';
    final dish = ref.read(dishProvider);
    final dishTitle = dish.title.trim();
    final hasActiveDish =
        dish.ingredients.isNotEmpty || dishTitle.isNotEmpty;
    final String? resolvedTargetTitle = _isReplaceMode
        ? null
        : (widget.mode == SearchMode.browseCatalog
            ? (hasActiveDish
                ? (dishTitle.isNotEmpty
                    ? '«$dishTitle»'
                    : 'Открытый черновик')
                : 'Новый расчёт')
            : (existing == null && dishTitle.isNotEmpty ? dishTitle : null));
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => ProductInfoCardSheet(
        product: product,
        actionLabel: _isReplaceMode ? 'Выбрать для замены' : null,
        targetDishTitle: resolvedTargetTitle,
        onAddAnotherRow:
            widget.mode == SearchMode.pickForRecipe && existing != null
                ? () {
                    Navigator.pop(sheetCtx);
                    _openWeightPicker(product);
                  }
                : null,
        onAddToRecipe: () {
          Navigator.pop(sheetCtx);
          if (_isReplaceMode) {
            AppHaptics.commit();
            _closeModal(product);
          } else {
            _openWeightPicker(
              product,
              existing:
                  widget.mode == SearchMode.pickForRecipe ? existing : null,
            );
          }
        },
        onEditCustom: isCustom
            ? () {
                Navigator.pop(sheetCtx);
                _openCustomProductForm(existing: product);
              }
            : null,
        onDeleteCustom: isCustom
            ? () async {
                final sp = Palette.of(sheetCtx);
                final confirmed = await showDialog<bool>(
                  context: sheetCtx,
                  builder: (dCtx) => AlertDialog(
                    title: const Text('Удалить свой продукт?'),
                    content: Text(
                      'Продукт «${product.name}» будет удалён из справочника. '
                      'В уже сохранённых блюдах расчёт сохранится.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dCtx, false),
                        child: const Text('Отмена'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(dCtx, true),
                        style: TextButton.styleFrom(foregroundColor: sp.danger),
                        child: const Text('Удалить'),
                      ),
                    ],
                  ),
                );
                if (confirmed != true) return;
                if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                if (!mounted) return;
                await ref
                    .read(customProductsProvider.notifier)
                    .deleteProduct(product.id);
                await ref
                    .read(favoriteProductsProvider.notifier)
                    .removeById(product.id);
                removeRecentProduct(ref, product.id);
              }
            : null,
      ),
    );
  }

  /// 6 402 → «6 402» (узкий неразрывный пробел — не разрывается переносом).
  static String _spaced(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('\u2009');
      buf.write(s[i]);
    }
    return buf.toString();
  }
}

sealed class _SearchListEntry {
  const _SearchListEntry();
}

class _SearchSectionHeader extends _SearchListEntry {
  final String title;
  const _SearchSectionHeader(this.title);
}

class _SearchProductEntry extends _SearchListEntry {
  final Product product;
  const _SearchProductEntry(this.product);
}

class _SearchTruncatedNote extends _SearchListEntry {
  const _SearchTruncatedNote();
}

class _SearchLetterBanner extends _SearchListEntry {
  final String letter;
  const _SearchLetterBanner(this.letter);
}

class _SearchLoadingMore extends _SearchListEntry {
  const _SearchLoadingMore();
}

class _FilterPill extends StatelessWidget {
  final String label;
  final IconData? trailingIcon;
  final bool selected;
  final bool outlined;
  final bool expand;
  final bool compact;
  final Palette palette;
  final VoidCallback onTap;

  const _FilterPill({
    super.key,
    required this.label,
    this.trailingIcon,
    required this.selected,
    this.outlined = false,
    this.expand = false,
    this.compact = false,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? palette.accent
        : (outlined ? palette.surface : palette.sunken);
    final overlay = selected
        ? palette.onAccent.withOpacity(0.16)
        : palette.ink.withOpacity(palette.isDark ? 0.14 : 0.08);
    return Semantics(
      selected: selected,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: expand ? double.infinity : 220,
        ),
        child: AppPillTap(
          onTap: onTap,
          backgroundColor: bg,
          borderColor: outlined
              ? (selected ? palette.accent : palette.border)
              : null,
          pressOverlayColor: overlay,
          borderRadius: Radii.chipAll,
          expand: expand,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? Space.x2 : Space.x3,
            vertical: Space.x2,
          ),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: expand
                ? MainAxisAlignment.spaceBetween
                : MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: AppTypography.label.copyWith(
                    color: selected ? palette.onAccent : palette.inkSecondary,
                  ),
                ),
              ),
              if (trailingIcon != null) ...[
                const SizedBox(width: Space.x1),
                Icon(
                  trailingIcon,
                  size: IconSizes.xs,
                  color: selected ? palette.onAccent : palette.inkSecondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HighlightedProductName extends StatelessWidget {
  final String name;
  final String query;
  final TextStyle baseStyle;
  final Color highlightColor;

  const _HighlightedProductName({
    required this.name,
    required this.query,
    required this.baseStyle,
    required this.highlightColor,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final paragraphStyle =
          DefaultTextStyle.of(context).style.merge(baseStyle);
      final largeText =
          AppLayout.isLargeText(MediaQuery.textScalerOf(context).scale(1));
      final visibleName = largeText
          ? wordWrappedName(
              context,
              name,
              paragraphStyle.copyWith(fontWeight: FontWeight.w700),
              constraints.maxWidth)
          : balancedName(context, name, paragraphStyle, constraints.maxWidth,
              measureBold: query.trim().isNotEmpty);
      final child = _highlight(visibleName, largeText: largeText);
      if (!largeText) return child;
      final scale = MediaQuery.textScalerOf(context).scale(1) * .9;
      return MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child,
      );
    });
  }

  Widget _highlight(String visibleName, {required bool largeText}) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return Text(
        visibleName,
        style: baseStyle,
        semanticsLabel: name,
        maxLines: largeText ? null : 2,
        overflow: largeText ? null : TextOverflow.ellipsis,
      );
    }

    final lowerName = name.toLowerCase();
    final tokens = trimmed
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) {
      return Text(
        visibleName,
        style: baseStyle,
        semanticsLabel: name,
        maxLines: largeText ? null : 2,
        overflow: largeText ? null : TextOverflow.ellipsis,
      );
    }

    final spans = <TextSpan>[];
    var cursor = 0;
    while (cursor < visibleName.length) {
      var bestStart = visibleName.length;
      var bestLen = 0;
      for (final tok in tokens) {
        final idx = lowerName.indexOf(tok, cursor);
        if (idx >= 0 &&
            (idx < bestStart || (idx == bestStart && tok.length > bestLen))) {
          bestStart = idx;
          bestLen = tok.length;
        }
      }
      if (bestLen == 0) {
        spans.add(
            TextSpan(text: visibleName.substring(cursor), style: baseStyle));
        break;
      }
      if (bestStart > cursor) {
        spans.add(TextSpan(
            text: visibleName.substring(cursor, bestStart), style: baseStyle));
      }
      spans.add(TextSpan(
        text: visibleName.substring(bestStart, bestStart + bestLen),
        style: baseStyle.copyWith(
          color: highlightColor,
          fontWeight: FontWeight.w700,
        ),
      ));
      cursor = bestStart + bestLen;
    }

    return Text.rich(
      TextSpan(children: spans),
      semanticsLabel: name,
      maxLines: largeText ? null : 2,
      overflow: largeText ? null : TextOverflow.ellipsis,
    );
  }
}

/// Счётчики продуктов по источникам для сегментированного фильтра.
class SourceCounts {
  final int skurikhin;
  final int bls;

  /// Приправы и питьевая вода, которых нет в книге (дефект D3).
  final int supplement;
  final int custom;
  const SourceCounts({
    this.skurikhin = 0,
    this.bls = 0,
    this.supplement = 0,
    this.custom = 0,
  });
}

final sourceCountsProvider = FutureProvider<SourceCounts>((ref) async {
  final repo = ref.watch(productRepositoryProvider);
  final customCount =
      ref.watch(customProductsProvider.select((list) => list.length));
  // Дефект D3: раньше здесь считалось `!isSkurikhin`, и `supplement`
  // («Дополнено») попадал в счётчик BLS. Теперь — по фактическому источнику.
  final bySource = await repo.getCountBySource();
  return SourceCounts(
    skurikhin: bySource['skurikhin'] ?? 0,
    bls: bySource['bls'] ?? 0,
    supplement: bySource['supplement'] ?? 0,
    custom: customCount,
  );
});

/// Карточка состава продукта (справочник). API не изменён — её проверяют
/// тесты (`ProductInfoCardSheet(product:, onAddToRecipe:)` и текст про
/// «доступен только для справки»).
class ProductInfoCardSheet extends ConsumerWidget {
  final Product product;
  final VoidCallback onAddToRecipe;
  final VoidCallback? onAddAnotherRow;
  final VoidCallback? onEditCustom;
  final VoidCallback? onDeleteCustom;
  final String? actionLabel;
  final String? targetDishTitle;

  const ProductInfoCardSheet({
    super.key,
    required this.product,
    required this.onAddToRecipe,
    this.onAddAnotherRow,
    this.onEditCustom,
    this.onDeleteCustom,
    this.actionLabel,
    this.targetDishTitle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final nutrientsAsync = ref.watch(productNutrientsProvider(product.id));
    final isFavorite = ref.watch(
      favoriteProductsProvider.select(
        (items) => items.any((item) => item.id == product.id),
      ),
    );

    bool isValid = true;
    try {
      CalculationValidation.product(product);
    } catch (_) {
      isValid = false;
    }

    final hasCustomActions = onEditCustom != null || onDeleteCustom != null;
    final subtitleParts = <String>[
      product.sourceLabel,
      'Код: ${product.code}',
      if (product.pageNum != null && product.pageNum! > 0)
        'Стр. ${product.pageNum}',
    ];
    final chemRows = <(String, String)>[
      ('Вода', '${CalculationEngine.formatMacro(product.water)} г'),
      (
        'Пищевые волокна (клетчатка)',
        '${CalculationEngine.formatMacro(product.fiber)} г',
      ),
      ('Зола', '${CalculationEngine.formatMacro(product.ash)} г'),
      if (product.sugars > 0)
        (
          'Моно- и дисахариды (сахара)',
          '${CalculationEngine.formatMacro(product.sugars)} г',
        ),
      if (product.starch > 0)
        ('Крахмал', '${CalculationEngine.formatMacro(product.starch)} г'),
      if (product.organicAcids > 0)
        (
          'Органические кислоты',
          '${CalculationEngine.formatMacro(product.organicAcids)} г',
        ),
      if (product.sfa > 0)
        (
          'Насыщенные жирные кислоты',
          '${CalculationEngine.formatMacro(product.sfa)} г',
        ),
      if (product.pufa > 0)
        (
          'Полиненасыщенные жирные кислоты',
          '${CalculationEngine.formatMacro(product.pufa)} г',
        ),
      if (product.chol > 0)
        ('Холестерин', '${CalculationEngine.formatGrams(product.chol)} мг'),
      (
        'Отходы при холодной обработке',
        '${CalculationEngine.formatWastePercent(product.wastePct)} %',
      ),
    ];

    final media = MediaQuery.of(context);
    final compact = media.size.width < 360 &&
        AppLayout.isTightSheet(media.size.height, media.textScaler.scale(1));
    return AppSheetScaffold(
      title: product.name,
      compactTitle: compact,
      fullWidthTitle: hasCustomActions,
      subtitle: compact ? null : subtitleParts.join(' · '),
      showHandle: true,
      maxHeightFactor: 0.9,
      pinFooter: true,
      softBottomEdge: true,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isValid)
            IconButton(
              key: const ValueKey('toggle-favorite-btn'),
              icon: Icon(
                isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                color: isFavorite ? p.accent : p.inkSecondary,
              ),
              tooltip:
                  isFavorite ? 'Убрать из избранного' : 'Добавить в избранное',
              constraints: const BoxConstraints(
                minWidth: kMinTapTarget,
                minHeight: kMinTapTarget,
              ),
              onPressed: () async {
                AppHaptics.toggle();
                await ref
                    .read(favoriteProductsProvider.notifier)
                    .toggleFavorite(product);
              },
            ),
          if (hasCustomActions)
            PopupMenuButton<String>(
              key: const ValueKey('product-info-more-btn'),
              tooltip: 'Действия с продуктом',
              icon: Icon(Icons.more_vert_rounded, color: p.inkSecondary),
              onSelected: (value) {
                if (value == 'edit') {
                  onEditCustom?.call();
                } else if (value == 'delete') {
                  onDeleteCustom?.call();
                }
              },
              itemBuilder: (_) => [
                if (onEditCustom != null)
                  const PopupMenuItem<String>(
                    key: ValueKey('product-info-edit-btn'),
                    value: 'edit',
                    child: Row(
                      children: [
                        Icon(Icons.edit_outlined, size: IconSizes.btn),
                        SizedBox(width: Space.x2),
                        Expanded(child: Text('Редактировать продукт')),
                      ],
                    ),
                  ),
                if (onDeleteCustom != null)
                  PopupMenuItem<String>(
                    key: const ValueKey('product-info-delete-btn'),
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          size: IconSizes.btn,
                          color: p.danger,
                        ),
                        const SizedBox(width: Space.x2),
                        Expanded(
                          child: Text(
                            'Удалить продукт',
                            style: TextStyle(color: p.danger),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            )
          else
            IconButton(
              icon: const Icon(Icons.close_rounded),
              tooltip: 'Закрыть',
              constraints: const BoxConstraints(
                minWidth: kMinTapTarget,
                minHeight: kMinTapTarget,
              ),
              onPressed: () {
                if (Navigator.canPop(context)) Navigator.pop(context);
              },
            ),
        ],
      ),
      headerExtra: product.isDishOnly
          ? Align(
              alignment: Alignment.centerLeft,
              child: _DishBadge(p),
            )
          : null,
      bodyPadding: const EdgeInsets.fromLTRB(
        Space.x4,
        Space.x3,
        Space.x4,
        Space.x4,
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ElevatedButton.icon(
            key: const ValueKey('product-info-confirm'),
            onPressed: isValid ? onAddToRecipe : null,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, kMinTapTarget),
              padding: const EdgeInsets.symmetric(
                horizontal: Space.x3,
                vertical: Space.x1,
              ),
            ),
            icon: const Icon(
              Icons.add_circle_outline_rounded,
              size: IconSizes.md,
            ),
            label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                isValid
                    ? (actionLabel ?? 'Добавить в блюдо')
                    : 'Недоступно для расчёта',
                softWrap: false,
                maxLines: 1,
                textAlign: TextAlign.center,
              ),
            ),
          ),
          if (isValid && onAddAnotherRow != null) ...[
            const SizedBox(height: Space.x2),
            OutlinedButton.icon(
              key: const ValueKey('info-add-new-row-btn'),
              onPressed: onAddAnotherRow,
              icon: const Icon(
                Icons.playlist_add_rounded,
                size: IconSizes.btn,
              ),
              label: const Text('Добавить ещё строкой'),
            ),
          ],
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isValid) ...[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.x3,
                vertical: Space.x2,
              ),
              decoration: BoxDecoration(
                color: p.dangerSoft,
                borderRadius: Radii.fieldAll,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: p.danger,
                    size: IconSizes.btn,
                  ),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: Text(
                      'Сумма нутриентов в исходных данных превышает 100 г '
                      '(${CalculationEngine.formatMacro(product.protein + product.fat + product.carbs)} г). '
                      'Продукт доступен только для справки.',
                      style: AppTypography.caption.copyWith(color: p.danger),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.x3),
          ],
          _buildMacroStrip(p, compact: compact),
          if (compact && subtitleParts.isNotEmpty) ...[
            const SizedBox(height: Space.x4),
            Text(subtitleParts.join(' · '),
                style: AppTypography.caption.copyWith(color: p.inkSecondary)),
          ],
          if (isValid && targetDishTitle != null) ...[
            const SizedBox(height: Space.x3),
            Text(
              'Блюдо: $targetDishTitle',
              key: const ValueKey('product-info-dish-context'),
              style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
            ),
          ],
          Divider(height: Space.x6, color: p.divider),
          _kvSection(
            p,
            'Химический состав и технологические показатели',
            chemRows,
            separateChemRows:
                media.size.width <= 380 && media.textScaler.scale(1) >= 1.25,
          ),
          if (product.calculationMeasures.isNotEmpty) ...[
            Divider(height: Space.x6, color: p.divider),
            _kvSection(
              p,
              'Масса в бытовых мерах и штуках',
              product.calculationMeasures
                  .map((m) =>
                      (m.name, '${CalculationEngine.formatGrams(m.grams)} г'))
                  .toList(),
            ),
          ],
          nutrientsAsync.when(
            data: (nutrients) {
              if (nutrients.isEmpty) return const SizedBox.shrink();
              final minerals = nutrients.where((n) => n.isMineral).toList();
              final vitamins = nutrients.where((n) => n.isVitamin).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (minerals.isNotEmpty) ...[
                    Divider(height: Space.x6, color: p.divider),
                    _kvSection(
                      p,
                      'Минеральные вещества (на 100 г)',
                      minerals
                          .map((m) => (
                                m.name,
                                '${CalculationEngine.formatMacro(m.value)} ${m.unit}',
                              ))
                          .toList(),
                    ),
                  ],
                  if (vitamins.isNotEmpty) ...[
                    Divider(height: Space.x6, color: p.divider),
                    _kvSection(
                      p,
                      'Витамины (на 100 г)',
                      vitamins
                          .map((v) => (
                                v.name,
                                '${CalculationEngine.formatMacro(v.value)} ${v.unit}',
                              ))
                          .toList(),
                    ),
                  ],
                ],
              );
            },
            loading: () => const Padding(
              padding: EdgeInsets.all(Space.x4),
              child: Center(child: CircularProgressIndicator.adaptive()),
            ),
            error: (_, __) => const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(Palette p, String text) => Text(
        text,
        style: AppTypography.label.copyWith(color: p.ink),
      );

  Widget _buildMacroStrip(Palette p, {required bool compact}) {
    final calcKcal = UiFormat.productKcal(product);
    final sourceNote = UiFormat.sourceKcalFootnote(product);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          compact
              ? 'КБЖУ на 100\u00A0г'
              : 'Пищевая ценность на 100 г съедобной части',
          style: AppTypography.caption.copyWith(color: p.inkMuted),
        ),
        const SizedBox(height: Space.x2),
        if (compact)
          Wrap(
            spacing: Space.x3,
            runSpacing: Space.x2,
            children: [
              InlineMacroCell(
                type: NutrientType.protein,
                label: 'Белки',
                value: CalculationEngine.formatMacro(product.protein),
                unit: 'г',
                stacked: true,
              ),
              InlineMacroCell(
                type: NutrientType.fat,
                label: 'Жиры',
                value: CalculationEngine.formatMacro(product.fat),
                unit: 'г',
                stacked: true,
              ),
              InlineMacroCell(
                type: NutrientType.carbs,
                label: 'Углеводы',
                value: CalculationEngine.formatMacro(product.carbs),
                unit: 'г',
                stacked: true,
              ),
              InlineMacroCell(
                type: NutrientType.kcal,
                label: 'Энергия',
                value: CalculationEngine.formatKcal(calcKcal),
                unit: 'ккал',
                stacked: true,
              ),
            ],
          )
        else
          Row(
            children: [
              Expanded(
                child: InlineMacroCell(
                  type: NutrientType.protein,
                  label: 'Белки',
                  value: CalculationEngine.formatMacro(product.protein),
                  unit: 'г',
                  stacked: true,
                ),
              ),
              Expanded(
                child: InlineMacroCell(
                  type: NutrientType.fat,
                  label: 'Жиры',
                  value: CalculationEngine.formatMacro(product.fat),
                  unit: 'г',
                  stacked: true,
                ),
              ),
              Expanded(
                child: InlineMacroCell(
                  type: NutrientType.carbs,
                  label: 'Углеводы',
                  value: CalculationEngine.formatMacro(product.carbs),
                  unit: 'г',
                  stacked: true,
                ),
              ),
              Expanded(
                child: InlineMacroCell(
                  type: NutrientType.kcal,
                  label: 'Энергия',
                  value: CalculationEngine.formatKcal(calcKcal),
                  unit: 'ккал',
                  stacked: true,
                ),
              ),
            ],
          ),
        if (sourceNote != null) ...[
          const SizedBox(height: Space.x2),
          Text(
            '${sourceNote.replaceFirst('по источнику ', 'По источнику: ')}\u00A0ккал',
            style: AppTypography.caption.copyWith(color: p.inkMuted),
          ),
          Text(
            'Расчёт: ${CalculationEngine.formatKcal(calcKcal)}\u00A0ккал\u00A0(4/9/4)',
            style: AppTypography.caption.copyWith(color: p.inkMuted),
          ),
        ],
      ],
    );
  }

  Widget _kvSection(Palette p, String title, List<(String, String)> rows,
      {bool separateChemRows = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(p, title),
        const SizedBox(height: Space.x2),
        for (var i = 0; i < rows.length; i++) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.x1),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    rows[i].$1,
                    style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
                  ),
                ),
                const SizedBox(width: Space.x3),
                Text(
                  rows[i].$2,
                  textAlign: TextAlign.end,
                  style: AppTypography.numSm.copyWith(color: p.ink),
                ),
              ],
            ),
          ),
          if (i < rows.length - 1) Divider(height: 1, color: p.divider),
          if (separateChemRows && i == 2 && i < rows.length - 1)
            const SizedBox(height: Space.x3),
        ],
      ],
    );
  }
}

class _GroupPickerSheet extends StatefulWidget {
  final List<FoodGroup> groups;
  final int? selectedGroupId;

  const _GroupPickerSheet({
    required this.groups,
    required this.selectedGroupId,
  });

  @override
  State<_GroupPickerSheet> createState() => _GroupPickerSheetState();
}

class _GroupPickerSheetState extends State<_GroupPickerSheet> {
  final TextEditingController _ctrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final showSearch = widget.groups.length >= 8;
    final norm = CustomProductsRepository.normalizeText(_query);
    final filtered = norm.isEmpty
        ? widget.groups
        : widget.groups
            .where((g) =>
                CustomProductsRepository.normalizeText(g.name).contains(norm))
            .toList();

    return AppSheetScaffold(
      title: 'Категория продуктов',
      showHandle: true,
      showClose: true,
      maxHeightFactor: 0.78,
      scrollable: false,
      bodyPadding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showSearch)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.x4, Space.x2, Space.x4, Space.x2),
              child: TextField(
                key: const ValueKey('group-filter-search'),
                controller: _ctrl,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Поиск категории…',
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: IconSizes.md,
                    color: p.inkMuted,
                  ),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: 'Очистить',
                          icon: Icon(
                            Icons.close_rounded,
                            size: IconSizes.btn,
                            color: p.inkMuted,
                          ),
                          onPressed: () {
                            _ctrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                ),
              ),
            ),
          Divider(height: 1, color: p.divider),
          Flexible(
            child: filtered.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(Space.x4),
                    child: Text(
                      'Категория не найдена',
                      textAlign: TextAlign.center,
                      style:
                          AppTypography.bodySm.copyWith(color: p.inkSecondary),
                    ),
                  )
                : ListView(
                    shrinkWrap: true,
                    children: [
                      if (norm.isEmpty) ...[
                        ListTile(
                          title: const Text('Все категории'),
                          trailing: widget.selectedGroupId == null
                              ? Icon(Icons.check_rounded, color: p.accent)
                              : null,
                          onTap: () => Navigator.pop(context, -1),
                        ),
                        Divider(height: 1, color: p.divider),
                      ],
                      for (final g in filtered) ...[
                        ListTile(
                          title: Text(g.name),
                          trailing: widget.selectedGroupId == g.id
                              ? Icon(Icons.check_rounded, color: p.accent)
                              : null,
                          onTap: () => Navigator.pop(context, g.id),
                        ),
                        Divider(height: 1, color: p.divider),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
