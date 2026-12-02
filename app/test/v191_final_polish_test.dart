import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:povarspravka/core/calculation/models/dish.dart';
import 'package:povarspravka/core/calculation/models/heat_process.dart';
import 'package:povarspravka/core/calculation/models/ingredient.dart';
import 'package:povarspravka/core/calculation/models/product.dart';
import 'package:povarspravka/core/theme/app_space.dart';
import 'package:povarspravka/core/theme/app_theme.dart';
import 'package:povarspravka/data/repositories/app_settings_repository.dart';
import 'package:povarspravka/data/repositories/custom_products_repository.dart';
import 'package:povarspravka/data/repositories/dish_storage_repository.dart';
import 'package:povarspravka/data/repositories/favorite_products_repository.dart';
import 'package:povarspravka/data/repositories/product_repository.dart';
import 'package:povarspravka/presentation/providers/dish_provider.dart';
import 'package:povarspravka/presentation/providers/search_provider.dart';
import 'package:povarspravka/presentation/providers/settings_provider.dart';
import 'package:povarspravka/presentation/screens/home_screen.dart';
import 'package:povarspravka/presentation/screens/recipe_editor_screen.dart';
import 'package:povarspravka/presentation/screens/search_product_modal.dart';
import 'package:povarspravka/presentation/widgets/app_buttons.dart';
import 'package:povarspravka/presentation/widgets/swipe_delete_tile.dart';

import 'support/reference_db.dart';

const _shpek = Product(
  id: 101,
  code: 'S1',
  name: 'Шпик свиной',
  nameNorm: 'шпик свиной',
  groupId: 2,
  source: 'skurikhin',
  wastePct: 0,
  protein: 1.4,
  fat: 92.8,
  carbs: 0,
  kcal: 840.8,
);

const _water = Product(
  id: 102,
  code: 'W1',
  name: 'Питьевая вода',
  nameNorm: 'питьевая вода',
  groupId: 12,
  source: 'bls',
  wastePct: 0,
  protein: 0,
  fat: 0,
  carbs: 0,
  kcal: 0,
);

const _apricot = Product(
  id: 103,
  code: 'A1',
  name: 'Абрикосы',
  nameNorm: 'абрикосы',
  groupId: 8,
  source: 'skurikhin',
  wastePct: 14,
  protein: 0.9,
  fat: 0.1,
  carbs: 9.0,
  kcal: 40.5,
);

const _banana = Product(
  id: 104,
  code: 'B1',
  name: 'Бананы',
  nameNorm: 'бананы',
  groupId: 8,
  source: 'skurikhin',
  wastePct: 40,
  protein: 1.5,
  fat: 0.5,
  carbs: 21.0,
  kcal: 94.5,
);

const _carrot = Product(
  id: 105,
  code: 'M1',
  name: 'Морковь столовая',
  nameNorm: 'морковь столовая',
  groupId: 7,
  source: 'skurikhin',
  wastePct: 20,
  protein: 1.3,
  fat: 0.1,
  carbs: 6.9,
  kcal: 33.7,
);

const _apple = Product(
  id: 106,
  code: 'Y1',
  name: 'Яблоки свежие',
  nameNorm: 'яблоки свежие',
  groupId: 8,
  source: 'skurikhin',
  wastePct: 12,
  protein: 0.4,
  fat: 0.4,
  carbs: 9.8,
  kcal: 44.4,
);

class _MemStorage extends DishStorageRepository {
  DishStorageData data;
  _MemStorage([DishStorageData? initial])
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

class _MemSettings extends AppSettingsRepository {
  AppSettings stored = const AppSettings();
  _MemSettings();

  @override
  Future<AppSettings> load() async => stored;

  @override
  Future<void> save(AppSettings settings) async {
    stored = settings;
  }
}

class _MemCustomRepo extends CustomProductsRepository {
  @override
  Future<List<Product>> loadAll() async => const [];

  @override
  Future<void> saveAll(List<Product> products) async {}
}

class _MemFavRepo extends FavoriteProductsRepository {
  @override
  Future<List<Product>> loadAll() async => const [];

  @override
  Future<void> saveAll(List<Product> products) async {}
}

class _AlphaFakeProductRepo extends ProductRepository {
  final List<Product> products;
  int browseCalls = 0;
  String? lastFromLetter;

  _AlphaFakeProductRepo(this.products);

  @override
  Future<Database> get database =>
      Future<Database>.error(UnsupportedError('in-memory fake'));

  @override
  Future<List<FoodGroup>> getFoodGroups({bool? isDish}) async => const [
        FoodGroup(id: 2, code: '2', name: 'Мясо'),
        FoodGroup(id: 7, code: '7', name: 'Овощи'),
        FoodGroup(id: 8, code: '8', name: 'Фрукты'),
        FoodGroup(id: 12, code: '12', name: 'Напитки'),
      ];

  @override
  Future<int> getTotalCount({bool? isDish, String? source}) async =>
      products.length;

  @override
  Future<Map<String, int>> getCountBySource({bool? isDish}) async => {
        'skurikhin': products.where((p) => p.source == 'skurikhin').length,
        'bls': products.where((p) => p.source == 'bls').length,
      };

  @override
  Future<List<Product>> searchProducts({
    String query = '',
    int? groupId,
    String? source,
    bool? isDish,
    int limit = 60,
  }) async {
    final q = query.trim().toLowerCase();
    return products
        .where((p) => q.isEmpty || p.name.toLowerCase().contains(q))
        .take(limit)
        .toList();
  }

  @override
  Future<List<Product>> browseProducts({
    int? groupId,
    String? source,
    bool? isDish,
    String? fromLetter,
    int limit = 80,
    int offset = 0,
  }) async {
    browseCalls++;
    lastFromLetter = fromLetter;
    return super.browseProducts(
      groupId: groupId,
      source: source,
      isDish: isDish,
      fromLetter: fromLetter,
      limit: limit,
      offset: offset,
    );
  }
}

class _RealRefDbRepo extends ProductRepository {
  Database? _roDb;

  @override
  Future<Database> get database async =>
      _roDb ??= await openReferenceDbReadOnly();

  Future<void> close() async {
    await _roDb?.close();
    _roDb = null;
  }
}

Widget _wrap(
  Widget home, {
  DishStorageRepository? storage,
  AppSettingsRepository? settingsRepo,
  ProductRepository? productRepo,
  bool dark = false,
}) {
  final store = storage ?? _MemStorage();
  final settings = settingsRepo ?? _MemSettings();
  final repo = productRepo ??
      _AlphaFakeProductRepo(const [
        _apricot,
        _banana,
        _carrot,
        _water,
        _shpek,
        _apple,
      ]);
  return ProviderScope(
    overrides: [
      dishStorageRepositoryProvider.overrideWithValue(store),
      appSettingsRepositoryProvider.overrideWithValue(settings),
      productRepositoryProvider.overrideWithValue(repo),
      customProductsRepositoryProvider.overrideWithValue(_MemCustomRepo()),
      favoriteProductsRepositoryProvider.overrideWithValue(_MemFavRepo()),
    ],
    child: MaterialApp(
      theme: dark ? AppTheme.dark : AppTheme.light,
      home: home,
    ),
  );
}

Dish _dish(String id, String title, {HeatProcess process = HeatProcess.cold}) =>
    Dish(
      id: id,
      title: title,
      process: process,
      customYieldGrams: 200,
      ingredients: const [
        Ingredient(id: 'ing-1', product: _shpek, weightGrams: 100),
      ],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('1. HomeScreen bulk delete works for 1 and 2+ recipes with Undo',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final d1 = _dish('d1', 'Борщ');
    final d2 = _dish('d2', 'Окрошка');
    final d3 = _dish('d3', 'Плов');
    final store = _MemStorage(DishStorageData(
      savedDishes: [d1, d2, d3],
      activeDraft: d1,
    ));

    await tester.pumpWidget(_wrap(const HomeScreen(), storage: store));
    await tester.pumpAndSettle();

    // Войти в мультивыбор через долгое нажатие на 1 блюдо.
    await tester.longPress(find.text('Борщ'));
    await tester.pumpAndSettle();

    final delBtn = find.byKey(const ValueKey('selection-delete-btn'));
    expect(delBtn, findsOneWidget);

    // Удаление 1 выбранного блюда + отмена через Undo.
    await tester.tap(delBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('confirm-bulk-delete-btn')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-bulk-delete-btn')));
    await tester.pumpAndSettle();

    final container =
        ProviderScope.containerOf(tester.element(find.byType(HomeScreen)));
    expect(container.read(savedDishesProvider).map((d) => d.id), ['d2', 'd3']);
    expect(find.text('Отменить'), findsOneWidget);

    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(container.read(savedDishesProvider).length, 3);

    // Выбор 2 блюд и одновременное удаление.
    await tester.longPress(find.text('Борщ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Окрошка'));
    await tester.pumpAndSettle();
    expect(find.text('Выбрано 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('selection-delete-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-bulk-delete-btn')));
    await tester.pumpAndSettle();

    expect(container.read(savedDishesProvider).map((d) => d.id), ['d3']);
    expect(store.data.savedDishes.map((d) => d.id), ['d3']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      '2. SwipeDeleteTile reveals trash button without instant delete, deletes only on tap',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final dish = Dish(
      id: 'swipe-dish',
      title: 'Салат',
      customYieldGrams: 200,
      ingredients: const [
        Ingredient(id: 'i-shpek', product: _shpek, weightGrams: 100),
        Ingredient(id: 'i-water', product: _water, weightGrams: 100),
      ],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final store = _MemStorage(DishStorageData(
      savedDishes: [dish],
      activeDraft: dish,
    ));

    await tester.pumpWidget(_wrap(const RecipeEditorScreen(), storage: store));
    await tester.pumpAndSettle();

    final listScrollable = find
        .descendant(
          of: find.byType(ReorderableListView),
          matching: find.byType(Scrollable),
        )
        .first;
    final firstName = find.byKey(const ValueKey('ingredient-name-i-shpek'));
    await tester.scrollUntilVisible(firstName, 200, scrollable: listScrollable);
    await tester.pumpAndSettle();
    final firstTile = find.ancestor(
      of: firstName,
      matching: find.byType(SwipeDeleteTile),
    );

    // Сильный свайп влево не должен сразу удалять ингредиент.
    await tester.drag(firstTile, const Offset(-260, 0));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
        tester.element(find.byType(RecipeEditorScreen)));
    expect(container.read(dishProvider).ingredients.length, 2);

    // Кнопка корзины видна и удаляет только по явному нажатию.
    final trashBtn = find.byKey(const ValueKey('swipe-delete-i-shpek'));
    expect(trashBtn, findsOneWidget);
    await tester.tap(trashBtn);
    await tester.pumpAndSettle();

    expect(container.read(dishProvider).ingredients.map((i) => i.id),
        ['i-water']);
    expect(find.text('Отменить'), findsOneWidget);

    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(container.read(dishProvider).ingredients.length, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      '3. Default heat process in Settings applies ONLY to new recipes, leaving existing untouched',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Обратная совместимость JSON без defaultProcess.
    final legacy = AppSettings.fromJson(const {'themeMode': 'dark'});
    expect(legacy.defaultProcess, HeatProcess.cold);
    final roundTrip = AppSettings.fromJson(
      const AppSettings(defaultProcess: HeatProcess.bake).toJson(),
    );
    expect(roundTrip.defaultProcess, HeatProcess.bake);

    final existing = _dish('existing', 'Холодник', process: HeatProcess.cold);
    final store = _MemStorage(DishStorageData(
      savedDishes: [existing],
      activeDraft: existing,
    ));
    final settingsRepo = _MemSettings();

    await tester.pumpWidget(_wrap(
      const HomeScreen(),
      storage: store,
      settingsRepo: settingsRepo,
    ));
    await tester.pumpAndSettle();

    // Открываем «Настройки и справка».
    await tester.tap(find.byTooltip('Настройки и справка'));
    await tester.pumpAndSettle();

    final dropdown = find.byKey(const ValueKey('default-process-dropdown'));
    await tester.ensureVisible(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(dropdown);
    await tester.pumpAndSettle();

    // Выбираем «Варка».
    await tester.tap(find.text(HeatProcess.boil.titleLabel).last);
    await tester.pumpAndSettle();

    final container =
        ProviderScope.containerOf(tester.element(find.byType(HomeScreen)));
    expect(container.read(appSettingsProvider).defaultProcess, HeatProcess.boil);
    expect(settingsRepo.stored.defaultProcess, HeatProcess.boil);

    // Существующий черновик и сохранённое блюдо НЕ изменились!
    expect(container.read(dishProvider).process, HeatProcess.cold);
    expect(container.read(savedDishesProvider).single.process, HeatProcess.cold);

    // А новый расчёт получает выбранную по умолчанию «Варку».
    container.read(dishProvider.notifier).createNewDish();
    expect(container.read(dishProvider).process, HeatProcess.boil);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      '4. Redesigned IngredientCard: 2-decimal B/J/U, kcal on title row, Без БЖУ, compact saved icon, pill Порядок',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final dish = Dish(
      id: 'redesign-dish',
      title: 'Свиные крылышки',
      customYieldGrams: 510,
      ingredients: const [
        Ingredient(id: 'ing-shpek', product: _shpek, weightGrams: 100),
        Ingredient(
            id: 'ing-carrot', product: _carrot, weightGrams: 100, isGross: true),
        Ingredient(id: 'ing-water', product: _water, weightGrams: 200),
      ],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final store = _MemStorage(DishStorageData(
      savedDishes: [dish],
      activeDraft: dish,
    ));

    await tester.pumpWidget(_wrap(
      const RecipeEditorScreen(),
      storage: store,
      dark: true,
    ));
    await tester.pumpAndSettle();

    // Нет плавающей иконки карандаша на строках ингредиентов.
    final listScroll = find
        .descendant(
          of: find.byType(ReorderableListView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ingredient-name-ing-shpek')),
      200,
      scrollable: listScroll,
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ingredient-name-ing-shpek')),
        matching: find.byIcon(Icons.edit_outlined),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(SwipeDeleteTile),
        matching: find.byIcon(Icons.edit_outlined),
      ),
      findsNothing,
    );

    // В сохранённом состоянии в AppBar — компактная галочка, не длинное слово «Сохранено».
    expect(find.byKey(const ValueKey('save-recipe-btn')), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.text('Сохранено'), findsNothing);

    // Кнопка «Порядок» оформлена пилюлей с иконкой swap_vert.
    expect(find.byIcon(Icons.swap_vert_rounded), findsWidgets);

    // 2 знака после запятой для Б/Ж/У шпика (100 г: Б 1,40 г, Ж 92,80 г, У 0,00 г).
    expect(find.textContaining('1,40'), findsWidgets);
    expect(find.textContaining('92,80'), findsWidgets);
    expect(find.textContaining('0,00'), findsWidgets);
    expect(find.byKey(const ValueKey('ingredient-kcal-ing-shpek')),
        findsOneWidget);

    // Объединённая строка нетто + брутто/отходы для моркови.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ingredient-name-ing-water')),
      200,
      scrollable: listScroll,
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('брутто\u00A0100\u00A0г'), findsOneWidget);
    // Нулевая вода показывает «Без БЖУ».
    expect(find.byKey(const ValueKey('ingredient-zero-macros-ing-water')),
        findsOneWidget);
    expect(find.text('Без БЖУ'), findsOneWidget);

    // Сжатый чип калорий в AppBar содержит вес блюда (510 г).
    expect(find.byKey(const ValueKey('collapsed-kcal-value')), findsOneWidget);
    final collapsed = tester
        .widget<Text>(find.byKey(const ValueKey('collapsed-kcal-value')))
        .data!;
    expect(collapsed, contains('510'));
    expect(tester.takeException(), isNull);
  });

  test('5a. ProductRepository real SQLite reference.db A-Z letters & pagination',
      () async {
    final repo = _RealRefDbRepo();
    try {
      final letters = await repo.getAvailableLetters();
      expect(letters.length, greaterThanOrEqualTo(25));
      expect(letters.first, 'А');
      expect(letters.contains('Ш'), isTrue);
      expect(letters.last, 'Я');

      // Переход к букве «Ш» на реальной 8261-строчной базе.
      final fromSh = await repo.browseProducts(fromLetter: 'Ш', limit: 30);
      expect(fromSh, isNotEmpty);
      final firstNorm = (fromSh.first.nameNorm ?? fromSh.first.name).toLowerCase();
      expect(firstNorm.startsWith('ш'), isTrue,
          reason: 'Первый продукт после прыжка на «Ш» должен начинаться на ш, получено: ${fromSh.first.name}');

      // Пагинация offset/limit без пересечений.
      final page1 = await repo.browseProducts(fromLetter: 'А', limit: 40, offset: 0);
      final page2 = await repo.browseProducts(fromLetter: 'А', limit: 40, offset: 40);
      expect(page1.length, 40);
      expect(page2.length, 40);
      final ids1 = page1.map((p) => p.id).toSet();
      final ids2 = page2.map((p) => p.id).toSet();
      expect(ids1.intersection(ids2), isEmpty);
    } finally {
      await repo.close();
    }
  });

  testWidgets(
      '5b & 6. SearchProductModal A-Z scroller works in both modes and filter pills clip press inside visible pill',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _AlphaFakeProductRepo(const [
      _apricot,
      _banana,
      _carrot,
      _water,
      _shpek,
      _apple,
    ]);

    for (final mode in [SearchMode.browseCatalog, SearchMode.pickForRecipe]) {
      await tester.pumpWidget(_wrap(
        Scaffold(body: SearchProductModal(mode: mode)),
        productRepo: repo,
      ));
      await tester.pumpAndSettle();

      // А–Я скроллер доступен в обоих режимах (справочник и выбор для блюда).
      final scroller = find.byKey(const ValueKey('catalog-alphabet-scroller'));
      expect(scroller, findsOneWidget);

      // Нажимаем на нижнюю часть рейла (буква Я/Ш) → появляется баннер буквы.
      final rect = tester.getRect(scroller);
      await tester.tapAt(Offset(rect.center.dx, rect.bottom - 10));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('active-letter-banner')), findsOneWidget);

      // Сброс буквы возвращает к началу.
      await tester.tap(find.byKey(const ValueKey('active-letter-reset-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('active-letter-banner')), findsNothing);
    }

    // Проверка п. 6: все чипы фильтров построены на AppPillTap — зона касания >= 48 dp,
    // а внутри нет вложенного InkWell, вылезающего за пределы видимой пилюли.
    final pills = find.byType(AppPillTap);
    expect(pills, findsWidgets);
    for (final pillElem in pills.evaluate()) {
      final pillFinder = find.byWidget(pillElem.widget);
      final size = tester.getSize(pillFinder);
      expect(size.height, greaterThanOrEqualTo(kMinTapTarget));
      expect(
        find.descendant(of: pillFinder, matching: find.byType(InkWell)),
        findsNothing,
      );
      final visibleBox = find.descendant(
        of: pillFinder,
        matching: find.byType(AnimatedContainer),
      );
      expect(visibleBox, findsOneWidget);
      expect(tester.getSize(visibleBox).height, lessThan(size.height));
    }
    expect(tester.takeException(), isNull);
  });
}
