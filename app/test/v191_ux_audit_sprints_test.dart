import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:povarspravka/core/calculation/models/blank_mode.dart';
import 'package:povarspravka/core/calculation/models/dish.dart';
import 'package:povarspravka/core/calculation/models/ingredient.dart';
import 'package:povarspravka/core/calculation/models/product.dart';
import 'package:povarspravka/core/theme/app_theme.dart';
import 'package:povarspravka/data/repositories/custom_products_repository.dart';
import 'package:povarspravka/data/repositories/dish_storage_repository.dart';
import 'package:povarspravka/data/repositories/favorite_products_repository.dart';
import 'package:povarspravka/data/repositories/product_repository.dart';
import 'package:povarspravka/presentation/providers/dish_provider.dart';
import 'package:povarspravka/presentation/providers/search_provider.dart';
import 'package:povarspravka/presentation/screens/blank_preview_screen.dart';
import 'package:povarspravka/presentation/screens/home_screen.dart';
import 'package:povarspravka/presentation/screens/recipe_editor_screen.dart';
import 'package:povarspravka/presentation/screens/search_product_modal.dart';
import 'package:povarspravka/presentation/widgets/batch_export_sheet.dart';
import 'package:povarspravka/presentation/widgets/custom_numpad.dart';
import 'package:povarspravka/presentation/widgets/custom_product_form_sheet.dart';
import 'package:povarspravka/presentation/widgets/dish_comparison_sheet.dart';
import 'package:povarspravka/presentation/widgets/menu_builder_sheet.dart';

const _carrot = Product(
  id: 101,
  code: '0101',
  name: 'Морковь столовая',
  groupId: 1,
  source: 'skurikhin',
  protein: 1.3,
  fat: 0.1,
  carbs: 6.9,
  kcal: 35,
  wastePct: 20,
);

const _water = Product(
  id: 102,
  code: '0102',
  name: 'Питьевая вода',
  groupId: 2,
  source: 'supplement',
  protein: 0,
  fat: 0,
  carbs: 0,
  kcal: 0,
  wastePct: 0,
);

class _MemStorage extends DishStorageRepository {
  DishStorageData data;
  _MemStorage({DishStorageData? initial})
      : data = initial ?? const DishStorageData();
  @override
  Future<DishStorageData> loadAll() async => data;
  @override
  Future<void> saveAll({
    required Dish? activeDraft,
    required List<Dish> savedDishes,
  }) async {
    data = DishStorageData(activeDraft: activeDraft, savedDishes: savedDishes);
  }
}

class _MemCustomRepo extends CustomProductsRepository {
  List<Product> items = [];
  @override
  Future<List<Product>> loadAll() async => List.of(items);
  @override
  Future<void> saveAll(List<Product> products) async {
    items = List.of(products);
  }
}

class _MemFavRepo extends FavoriteProductsRepository {
  List<Product> items = [];
  @override
  Future<List<Product>> loadAll() async => List.of(items);
  @override
  Future<void> saveAll(List<Product> products) async {
    items = List.of(products);
  }
}

class _FakeProductRepo extends ProductRepository {
  final List<Product> products;
  _FakeProductRepo(this.products);

  @override
  Future<List<Product>> searchProducts({
    required String query,
    int? groupId,
    String? source,
    bool? isDish,
    int limit = 50,
  }) async {
    return products.where((p) {
      if (source != null && p.source != source) return false;
      if (groupId != null && p.groupId != groupId) return false;
      if (isDish != null && p.isDishOnly != isDish) return false;
      if (query.trim().isNotEmpty &&
          !p.name.toLowerCase().contains(query.trim().toLowerCase())) {
        return false;
      }
      return true;
    }).toList();
  }

  @override
  Future<Map<String, int>> getCountBySource({bool? isDish}) async =>
      {'skurikhin': 1, 'bls': 0, 'supplement': 1};

  @override
  Future<List<FoodGroup>> getFoodGroups({bool? isDish}) async => const [
        FoodGroup(id: 1, code: '1', name: 'Овощи'),
        FoodGroup(id: 2, code: '2', name: 'Напитки'),
      ];

  @override
  Future<List<ProductNutrient>> getNutrientsForProduct(int productId) async =>
      const [];
}

Widget _wrap(
  Widget home, {
  DishStorageData? storage,
  List<Product> products = const [_carrot, _water],
  bool dark = false,
}) {
  return ProviderScope(
    overrides: [
      dishStorageRepositoryProvider
          .overrideWithValue(_MemStorage(initial: storage)),
      productRepositoryProvider.overrideWithValue(_FakeProductRepo(products)),
      customProductsRepositoryProvider.overrideWithValue(_MemCustomRepo()),
      favoriteProductsRepositoryProvider.overrideWithValue(_MemFavRepo()),
    ],
    child: MaterialApp(
      theme: dark ? AppTheme.dark : AppTheme.light,
      home: home,
    ),
  );
}

void main() {
  testWidgets('Settings & Help tabs, no Понятно button, schematic previews',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(const HomeScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Настройки и справка'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings-help-tabs')), findsOneWidget);
    expect(find.text('Понятно'), findsNothing);
    expect(find.text('Поделиться файлом'), findsOneWidget);
    expect(find.text('Восстановить из копии'), findsOneWidget);

    await tester.tap(find.text('Справка'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('loss-coefficient-warning')),
        findsOneWidget);
    expect(find.text('Формула энергетической ценности'), findsOneWidget);
    expect(find.text('Два режима бланка'), findsOneWidget);

    await tester.tap(find.text('Два режима бланка'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('help-blank-cross-preview')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('help-blank-detailed-preview')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home: count badge, book icon, hide active draft in multi-select',
      (tester) async {
    tester.view.physicalSize = const Size(412, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final d1 = Dish(
      id: 'd1',
      title: 'Крылышки',
      customYieldGrams: 510,
      ingredients: const [
        Ingredient(id: 'i1', product: _carrot, weightGrams: 100),
      ],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final d2 = Dish(
      id: 'd2',
      title: 'Салат',
      customYieldGrams: 300,
      ingredients: const [
        Ingredient(id: 'i2', product: _water, weightGrams: 300),
      ],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await tester.pumpWidget(_wrap(
      const HomeScreen(),
      storage: DishStorageData(activeDraft: d1, savedDishes: [d1, d2]),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-dish-count-badge')), findsOneWidget);
    expect(find.byIcon(Icons.menu_book_outlined), findsOneWidget);
    expect(find.byKey(const ValueKey('active-draft-card')), findsOneWidget);

    // Enter multi-select: active draft hides, "Выбрать всё" is a text button.
    await tester.tap(find.byKey(const ValueKey('home-overflow-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-select-mode-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('active-draft-card')), findsNothing);
    expect(find.text('Выбрать всё'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RecipeEditor: empty Blank disabled, Save label, semi-finished warning',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(const RecipeEditorScreen()));
    await tester.pumpAndSettle();

    // Empty state has single primary CTA (no duplicate bottom dock).
    expect(find.byKey(const ValueKey('empty-state-add-product-btn')),
        findsOneWidget);
    expect(find.text('Добавить продукт'), findsOneWidget);
    expect(find.text('Бланк'), findsNothing);
    expect(find.byTooltip('Сохранено'), findsOneWidget);

    // Add carrot 52 g gross (41.6 g net) and huge yield 5768 g -> anomalous warning.
    final container = ProviderScope.containerOf(
        tester.element(find.byType(RecipeEditorScreen)));
    container
        .read(dishProvider.notifier)
        .addIngredient(_carrot, 52, isGross: true);
    container.read(dishProvider.notifier).setCustomYield(5768);
    await tester.pumpAndSettle();

    expect(find.text('Бланк'), findsOneWidget);
    expect(find.text('Сохранить'), findsOneWidget);
    expect(find.text('5 768\u00A0г'), findsOneWidget);

    // Open semi-finished sheet via overflow menu.
    await tester.tap(find.byTooltip('Другие действия'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить как полуфабрикат'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('semi-finished-yield-warning')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DishComparison, MenuBuilder, BatchExport & BlankPreview contracts',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final unnamed = Dish(
      id: 'u1',
      title: '',
      customYieldGrams: 200,
      ingredients: const [
        Ingredient(id: 'i1', product: _carrot, weightGrams: 200),
      ],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final named = Dish(
      id: 'n1',
      title: 'Крылышки',
      blankMode: BlankMode.photoCross,
      customYieldGrams: 510,
      ingredients: const [
        Ingredient(id: 'i2', product: _carrot, weightGrams: 500),
      ],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    // 1. DishComparison: real fallback name & units in row labels.
    await tester.pumpWidget(_wrap(Scaffold(
      body: DishComparisonSheet(first: named, second: unnamed),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Белки, г'), findsOneWidget);
    expect(find.text('Энергия, ккал'), findsOneWidget);
    expect(find.textContaining('Блюдо без названия'), findsWidgets);

    // 2. MenuBuilder: share button & clickable portion affordance.
    await tester.pumpWidget(_wrap(Scaffold(
      body: MenuBuilderSheet(dishes: [named, unnamed]),
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-share-text-btn')), findsOneWidget);
    expect(find.textContaining('Шаг − / + : 50 г'), findsWidgets);

    // 3. BatchExport: blank mode toggle & .docx note.
    await tester.pumpWidget(_wrap(Scaffold(
      body: BatchExportSheet(dishes: [named, unnamed]),
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('batch-blank-mode-toggle')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('batch-docx-note')), findsOneWidget);

    // 4. BlankPreview: explicit Export label, true fit-to-width (<100%), zoom toggle.
    await tester.pumpWidget(_wrap(
      const BlankPreviewScreen(),
      storage: DishStorageData(activeDraft: named, savedDishes: [named]),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('blank-export-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('blank-zoom-fit-btn')), findsOneWidget);
    expect(find.byIcon(Icons.arrow_drop_down_rounded), findsOneWidget);
    // On 390 dp phone, 820 dp table must fit-to-width (~43 %), not fake 100 %.
    final zoomText =
        tester.widget<Text>(find.byKey(const ValueKey('blank-zoom'))).data!;
    expect(zoomText, isNot('Масштаб 100\u202F%'));
    expect(find.text('100\u202F%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('blank-zoom-fit-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Масштаб 100\u202F%'), findsOneWidget);
    expect(find.text('По ширине'), findsOneWidget);

    // 5. SimpleGramsNumpadSheet: C button disabled when value is 0.
    await tester.pumpWidget(_wrap(Scaffold(
      body: SimpleGramsNumpadSheet(
        title: 'Выход блюда',
        onConfirm: (_) {},
      ),
    )));
    await tester.pumpAndSettle();
    final clearInk = tester.widget<InkWell>(
      find.descendant(
        of: find.byKey(const ValueKey('key-C')),
        matching: find.byType(InkWell),
      ),
    );
    expect(clearInk.onTap, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SearchProductModal: Favorites chip, 2x2 filters & catalog context',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final active = Dish(
      id: 'a1',
      title: 'Борщ',
      ingredients: const [
        Ingredient(id: 'i1', product: _carrot, weightGrams: 100),
      ],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await tester.pumpWidget(_wrap(
      const SearchProductModal(mode: SearchMode.browseCatalog),
      storage: DishStorageData(activeDraft: active, savedDishes: [active]),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('search-type-favorites')), findsOneWidget);

    // Open product info from catalog -> target dish context visible in footer.
    await tester.tap(find.text('Питьевая вода'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('product-info-dish-context')),
        findsOneWidget);
    expect(find.text('Блюдо: «Борщ»'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Follow-up audit: single sticky ingredients header, footer count, BJU suffixes',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fiveDish = Dish(
      id: 'd-five',
      title: 'Свиные крылышки',
      customYieldGrams: 510,
      ingredients: [
        for (var i = 0; i < 6; i++)
          Ingredient(
            id: 'ing-$i',
            product: i.isEven ? _carrot : _water,
            weightGrams: 100 + i * 10,
          ),
      ],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    // P0-1: At every scroll step, strictly ONE visible 'Ингредиенты · 6' header.
    await tester.pumpWidget(_wrap(
      const RecipeEditorScreen(),
      storage: DishStorageData(activeDraft: fiveDish, savedDishes: [fiveDish]),
    ));
    await tester.pumpAndSettle();

    int visibleHeaders() => find
        .text('Ингредиенты', skipOffstage: true)
        .evaluate()
        .where((e) {
          var visible = true;
          e.visitAncestorElements((anc) {
            if (anc.widget is Visibility && !(anc.widget as Visibility).visible) {
              visible = false;
              return false;
            }
            return true;
          });
          return visible;
        })
        .length;

    expect(visibleHeaders(), 1);
    expect(find.bySemanticsLabel('Ингредиенты · 6'), findsOneWidget);
    for (var step = 0; step < 5; step++) {
      await tester.drag(find.byType(ReorderableListView), const Offset(0, -110));
      await tester.pumpAndSettle();
      expect(visibleHeaders(), 1, reason: 'step $step must never duplicate header');
    }

    // P1-5: Search footer says 'Выбрано: 6 продуктов' instead of 'Выберите продукт'.
    await tester.pumpWidget(_wrap(
      const SearchProductModal(mode: SearchMode.pickForRecipe),
      storage: DishStorageData(activeDraft: fiveDish, savedDishes: [fiveDish]),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Выбрано: 6 продуктов'), findsOneWidget);
    expect(find.text('Выберите продукт'), findsNothing);

    // P1-7: Empty CustomProductFormSheet always renders 'г' suffixes on B/J/U.
    await tester.pumpWidget(_wrap(const Scaffold(body: CustomProductFormSheet())));
    await tester.pumpAndSettle();
    expect(find.text('г'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });
}
