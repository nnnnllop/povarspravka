import 'dart:io' show FileSystemException;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:povarspravka/core/calculation/models/blank_mode.dart';
import 'package:povarspravka/core/calculation/models/heat_process.dart';
import 'package:povarspravka/core/calculation/models/ingredient.dart';
import 'package:povarspravka/core/calculation/models/product.dart';
import 'package:povarspravka/core/theme/app_theme.dart';
import 'package:povarspravka/data/repositories/favorite_products_repository.dart';
import 'package:povarspravka/presentation/providers/dish_provider.dart';
import 'package:povarspravka/presentation/providers/search_provider.dart';
import 'package:povarspravka/presentation/screens/blank_preview_screen.dart';
import 'package:povarspravka/presentation/screens/home_screen.dart';
import 'package:povarspravka/presentation/screens/recipe_editor_screen.dart';
import 'package:povarspravka/presentation/screens/search_product_modal.dart';
import 'package:povarspravka/presentation/widgets/calc_error_banner.dart';
import 'package:povarspravka/presentation/widgets/custom_numpad.dart';
import 'package:povarspravka/presentation/widgets/custom_product_form_sheet.dart';
import 'package:povarspravka/presentation/widgets/persistence_error_banner.dart';
import 'package:povarspravka/presentation/widgets/readable_layout.dart';
import 'package:povarspravka/presentation/widgets/dish_comparison_sheet.dart';
import 'package:povarspravka/presentation/widgets/ingredient_card.dart';

import 'reaudit_state_support.dart';

class _InMemoryFavorites extends FavoriteProductsRepository {
  @override
  Future<List<Product>> loadAll() async => const [];

  @override
  Future<void> saveAll(List<Product> products) async {}
}

double _singleLine(WidgetTester tester, Finder finder) {
  expect(finder, findsOneWidget);
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  expect(paragraph.didExceedMaxLines, isFalse);
  final painter = TextPainter(
    text: paragraph.text,
    textDirection: paragraph.textDirection,
    textScaler: paragraph.textScaler,
    maxLines: 1,
    textAlign: paragraph.textAlign,
    textHeightBehavior: paragraph.textHeightBehavior,
    textWidthBasis: paragraph.textWidthBasis,
    strutStyle: paragraph.strutStyle,
    locale: paragraph.locale,
  );
  try {
    painter.layout(maxWidth: paragraph.size.width + 0.01);
    expect(painter.didExceedMaxLines, isFalse);
    return paragraph.localToGlobal(Offset.zero).dy +
        painter.computeLineMetrics().single.baseline;
  } finally {
    painter.dispose();
  }
}

void _setScale(WidgetTester tester, double scale) {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void _expectWithin(Rect child, Rect viewport) {
  expect(child.top, greaterThanOrEqualTo(viewport.top - .1));
  expect(child.bottom, lessThanOrEqualTo(viewport.bottom + .1));
}

void _expectFirstLineIcon(WidgetTester tester, Finder icon, Finder label) {
  final paragraph = tester.renderObject<RenderParagraph>(label);
  final painter = TextPainter(
    text: paragraph.text,
    textDirection: paragraph.textDirection,
    textScaler: paragraph.textScaler,
    textHeightBehavior: paragraph.textHeightBehavior,
  )..layout(maxWidth: paragraph.size.width + .01);
  try {
    final line = painter.computeLineMetrics().first;
    final firstLine = tester.getTopLeft(label).dy +
        line.baseline +
        (line.descent - line.ascent) / 2;
    expect(tester.getCenter(icon).dy, closeTo(firstLine, 1.5));
  } finally {
    painter.dispose();
  }
}

List<String> _paintedLines(WidgetTester tester, Finder finder) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final value = paragraph.text.toPlainText();
  final painter = TextPainter(
    text: paragraph.text,
    textDirection: paragraph.textDirection,
    textScaler: paragraph.textScaler,
    maxLines: paragraph.maxLines,
    ellipsis: paragraph.overflow == TextOverflow.ellipsis ? '…' : null,
    strutStyle: paragraph.strutStyle,
    textHeightBehavior: paragraph.textHeightBehavior,
  )..layout(maxWidth: paragraph.size.width + .01);
  try {
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(painter.didExceedMaxLines, isFalse);
    final lines = <String>[];
    var cursor = 0;
    while (cursor < value.length) {
      final range = painter.getLineBoundary(TextPosition(offset: cursor));
      expect(range.end, greaterThan(cursor));
      lines.add(value.substring(range.start, range.end).trim());
      cursor = range.end;
      while (cursor < value.length && value[cursor] == '\n') {
        cursor++;
      }
    }
    return lines;
  } finally {
    painter.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    const fonts = {
      'Inter': [
        'assets/fonts/Inter-Regular.ttf',
        'assets/fonts/Inter-Medium.ttf',
        'assets/fonts/Inter-SemiBold.ttf',
        'assets/fonts/Inter-Bold.ttf',
      ],
      'JetBrainsMono': [
        'assets/fonts/JetBrainsMono-Medium.ttf',
        'assets/fonts/JetBrainsMono-SemiBold.ttf',
      ],
      'Arial': ['assets/fonts/arial.ttf', 'assets/fonts/arialbd.ttf'],
      'MaterialIcons': ['fonts/MaterialIcons-Regular.otf'],
    };
    for (final entry in fonts.entries) {
      final loader = FontLoader(entry.key);
      for (final asset in entry.value) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }
  });

  for (final dark in [false, true]) {
    testWidgets(
        'G01/G02/S01/S02/S03/G28: 320 dp ×2 numpad shows complete controls ($dark)',
        (tester) async {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(640, 1136);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late BuildContext host;
      await tester.pumpWidget(MaterialApp(
        theme: dark ? AppTheme.dark : AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Builder(builder: (context) {
          host = context;
          return const Scaffold();
        }),
      ));
      showModalBottomSheet<void>(
        context: host,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => CustomNumpadSheet(
          product: const Product(
            id: 1,
            code: '0470',
            name: 'Говядина лопаточная часть 1 категории охлаждённая',
            groupId: 2,
            source: 'skurikhin',
            wastePct: 26.4,
            protein: 18.8,
            fat: 12.4,
            carbs: 0,
            kcal: 187,
          ),
          initialGrams: 360,
          initialIsGross: true,
          isEditing: true,
          onConfirm: (_, __) {},
          onEditLoss: () {},
        ),
      );
      await tester.pumpAndSettle();
      Finder key(String value) => find.byKey(ValueKey(value));
      final keys = [
        for (final digit in ['1', '2', '3']) key('key-$digit')
      ];
      final firstRow = keys.map(tester.getRect).toList();
      final sheet = find.byType(CustomNumpadSheet);
      void expectUnclipped(Finder text) {
        expect(text, findsOneWidget);
        final r = tester.getRect(text);
        expect(r.top, greaterThanOrEqualTo(tester.getTopLeft(sheet).dy - 0.1));
        expect(r.bottom, lessThanOrEqualTo(firstRow.first.top + 0.1));
        expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
            isFalse);
        for (final scroll in find
            .ancestor(of: text, matching: find.byType(SingleChildScrollView))
            .evaluate()) {
          final viewport = tester
              .getRect(find.byElementPredicate((e) => identical(e, scroll)));
          expect(r.top, greaterThanOrEqualTo(viewport.top - 0.1));
          expect(r.bottom, lessThanOrEqualTo(viewport.bottom + 0.1));
        }
      }

      expectUnclipped(find.textContaining(RegExp(r'265[,.]?(?:0)?\s+г')));
      final mode = key('numpad-mode');
      final body = key('numpad-body-scroll');
      _expectWithin(tester.getRect(mode), tester.getRect(body));
      expect(tester.getSize(mode).height, greaterThanOrEqualTo(48));
      final close = find.byTooltip('Закрыть');
      final header = [key('numpad-full-name'), key('numpad-more-btn'), close];
      final headerRects = header.map(tester.getRect).toList();
      final presetParagraphs = [
        for (final amount in [10, 50, 100, 250]) find.text('+$amount г'),
      ];
      final baseline = _singleLine(tester, presetParagraphs.first);
      final presetHeight = tester.getSize(presetParagraphs.first).height;
      for (final preset in presetParagraphs) {
        expect(_singleLine(tester, preset), closeTo(baseline, 1));
        expect(tester.getSize(preset).height, closeTo(presetHeight, .1));
      }
      expect(key('waste-edit-toggle').hitTestable(), findsOneWidget);
      await tester.tap(key('waste-edit-toggle'));
      await tester.pumpAndSettle();
      for (final digit in ['1', '0', '0']) {
        await tester.tap(key('key-$digit'));
        await tester.pumpAndSettle();
      }
      expectUnclipped(find.textContaining(RegExp(r'0[–-]99,9\s*%')));
      expectUnclipped(find.textContaining(RegExp(r'0 до 99,9')));
      expect(keys.map(tester.getRect).toList(), firstRow);
      expect(header.map(tester.getRect).toList(), headerRects);
      for (final control in header)
        expect(control.hitTestable(), findsOneWidget);
      expect(tester.widget<Material>(key('waste-edit-done')).child,
          isA<InkWell>().having((i) => i.onTap, 'onTap', isNull));
      await tester.tap(key('waste-edit-cancel'));
      await tester.pumpAndSettle();
      expectUnclipped(find.textContaining(RegExp(r'265[,.]?(?:0)?\s+г')));
      await tester.tap(find.text('Нетто'));
      await tester.pumpAndSettle();
      expectUnclipped(key('numpad-conversion'));
      expect(header.map(tester.getRect).toList(), headerRects);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(360, 800), const Size(390, 844)]) {
    testWidgets('G11/G17: separate preset grids and steady 12 dp gap at $size',
        (tester) async {
      phoneSize(tester, size: size);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: CustomNumpadSheet(
            product: const Product(
              id: 2,
              code: '0801',
              name: 'Картофель продовольственный поздний',
              groupId: 8,
              source: 'skurikhin',
              wastePct: 20,
              protein: 2,
              fat: .4,
              carbs: 16.3,
              kcal: 77,
            ),
            initialGrams: 360,
            initialIsGross: true,
            onConfirm: (_, __) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final plate = tester.getRect(find.byType(WeightReadout));
      final presets = [
        for (final amount in [10, 50, 100, 250])
          tester.getRect(find.ancestor(
            of: find.text('+$amount г'),
            matching: find.byType(InkWell),
          )),
      ];
      for (final preset in presets) {
        expect(preset.top - plate.bottom, closeTo(12, .1));
        expect(preset.width, closeTo(presets.first.width, .1));
        expect(preset.height, closeTo(presets.first.height, .1));
      }
      final keypad = [
        for (final digit in ['1', '2', '3'])
          tester.getRect(find.byKey(ValueKey('key-$digit'))),
      ];
      expect(keypad.map((r) => r.top).toSet(), hasLength(1));
      expect(keypad.first.width, greaterThan(presets.first.width));
      final toggle = find.byKey(const ValueKey('numpad-extras-toggle'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final tiles = [
        for (final label in [
          'До 1 янв',
          'С 1 янв',
          'С 1 мар',
          'С 25 апр',
          'Молодой'
        ])
          tester.getRect(find.byKey(ValueKey('waste-$label'))),
      ];
      for (final tile in tiles) {
        expect(tile.width, closeTo(tiles.first.width, .1));
        expect(tile.height, closeTo(tiles.first.height, .1));
        expect(tile.height, greaterThanOrEqualTo(48));
      }
      expect(tiles[0].top, tiles[1].top);
      expect(tiles[0].top, tiles[2].top);
      expect(tiles[3].top, greaterThan(tiles[0].bottom));
      expect(tiles[3].top, tiles[4].top);
      expect(tiles[3].left, tiles[0].left);
      expect(tiles[4].left, tiles[1].left);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(360, 800), const Size(390, 844)]) {
    testWidgets('G12: the product card button stays 48 dp at $size',
        (tester) async {
      phoneSize(tester, size: size);
      const product = Product(
        id: 3,
        code: '010',
        name: 'Яблоко',
        groupId: 10,
        source: 'skurikhin',
        wastePct: 0,
        protein: .4,
        fat: .4,
        carbs: 9.8,
        kcal: 44.4,
      );
      var confirmed = false;
      for (final title in [
        'Омлет',
        'Котлеты мясорастительные с морковью и густым сливочным соусом',
      ]) {
        await tester.pumpWidget(ProviderScope(
          overrides: [
            productNutrientsProvider.overrideWith((ref, id) async => const []),
            favoriteProductsProvider.overrideWith(
                (ref) => FavoriteProductsNotifier(_InMemoryFavorites())),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
                body: ProductInfoCardSheet(
              product: product,
              onAddToRecipe: () => confirmed = true,
              targetDishTitle: title,
            )),
          ),
        ));
        await tester.pumpAndSettle();
        final label = find.text('Добавить в блюдо');
        _singleLine(tester, label);
        final button = find.byKey(const ValueKey('product-info-confirm'));
        expect(tester.getSize(button).height, 48);
        final context = find.text('Блюдо: $title');
        expect(tester.getRect(context).bottom,
            lessThan(tester.getRect(button).top));
        expect(find.descendant(of: button, matching: context), findsNothing);
      }
      await tester.tap(find.byKey(const ValueKey('product-info-confirm')));
      await tester.pumpAndSettle();
      expect(confirmed, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(360, 800), const Size(390, 844)]) {
    testWidgets('G15: comparison rows share their baselines at $size',
        (tester) async {
      phoneSize(tester, size: size);
      const longTitle =
          'Котлеты мясорастительные с морковью и густым сливочным соусом';
      await tester.pumpWidget(Harness().wrap(Scaffold(
          body: DishComparisonSheet(
        first: healthyDish(title: longTitle),
        second: healthyDish(id: 'other', title: 'Каша рисовая молочная'),
      ))));
      await tester.pumpAndSettle();
      final heights = <double>[];
      for (var i = 0; i < 5; i++) {
        final row = find.byKey(ValueKey('compare-metric-$i'));
        heights.add(tester.getSize(row).height);
        final cells = find.descendant(of: row, matching: find.byType(Text));
        expect(cells, findsNWidgets(4));
        final baseline = _singleLine(tester, cells.first);
        for (var col = 1; col < 4; col++) {
          expect(_singleLine(tester, cells.at(col)), closeTo(baseline, 1));
        }
      }
      expect(heights, everyElement(closeTo(heights.first, .1)));
      final balance = find.byKey(const ValueKey('compare-macro-balance-tile'));
      await tester.ensureVisible(balance);
      await tester.tap(balance);
      await tester.pumpAndSettle();
      final label = find.byKey(const ValueKey('compare-balance-name-1'));
      expect(tester.widget<Text>(label).data, '1 — $longTitle');
      expect(tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
          isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  for (final scale in [1.0, 1.15]) {
    testWidgets('R3-01: home title is complete at 360 dp ×$scale',
        (tester) async {
      phoneSize(tester, size: const Size(360, 800));
      _setScale(tester, scale);
      final saved = SavedDishesNotifier(RecordingStorage())
        ..setInitialDishes(
            [healthyDish(id: 'one'), healthyDish(id: 'two')], null);
      await tester.pumpWidget(Harness(saved: saved).wrap(const HomeScreen()));
      await tester.pumpAndSettle();
      final title = find.text('Поварская справка');
      expect(title, findsOneWidget);
      expect(tester.renderObject<RenderParagraph>(title).didExceedMaxLines,
          isFalse);
      for (final tooltip in ['Действия с библиотекой', 'Настройки и справка']) {
        final tip = find.byTooltip(tooltip);
        expect(tip, findsOneWidget);
        final target = find.ancestor(
          of: tip,
          matching: find.byWidgetPredicate(
            (w) => w is IconButton || w is PopupMenuButton,
          ),
        );
        final resolved = target.evaluate().isNotEmpty ? target.first : tip;
        expect(tester.getRect(resolved).right, lessThanOrEqualTo(360));
        expect(
            tester.getSize(resolved),
            greaterThanOrEqualTo(const Size(48, 48)));
      }
    });
  }

  testWidgets('R3-02/R3-12: large search name and macros are atomic',
      (tester) async {
    phoneSize(tester, size: const Size(320, 568), dpr: 2);
    _setScale(tester, 2);
    final repo = FakeProductRepo(results: const [
      Product(
        id: 12,
        code: '0801',
        name: 'Картофель продовольственный поздний',
        groupId: 8,
        source: 'skurikhin',
        wastePct: 20,
        protein: 2,
        fat: .4,
        carbs: 16.3,
        kcal: 77,
      )
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        productRepositoryProvider.overrideWithValue(repo),
        searchProvider.overrideWith((ref) => SearchNotifier(repo)),
        sourceCountsProvider.overrideWith((ref) async => const SourceCounts()),
        productNutrientsProvider
            .overrideWith((ref, id) async => const <ProductNutrient>[]),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const SearchProductModal(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, 'картофель');
    await tester.pumpAndSettle();
    final name = find.byWidgetPredicate((widget) =>
        widget is RichText && widget.text.toPlainText().contains('Картофель'));
    expect(name, findsOneWidget);
    final lines = _paintedLines(tester, name);
    expect(lines, isNotEmpty);
    expect(
        lines.every((line) =>
            !line.endsWith('прод') && !line.startsWith('овольственный')),
        isTrue);
    expect(find.byKey(const ValueKey('search-macros-12')), findsOneWidget);
    expect(find.byKey(const ValueKey('search-source-12')), findsOneWidget);
  });

  for (final scale in [1.0, 1.15]) {
    testWidgets('G03/G06: equal one-line home actions at 360 dp ×$scale',
        (tester) async {
      phoneSize(tester, size: const Size(360, 800));
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(Harness().wrap(const HomeScreen()));
      await tester.pumpAndSettle();

      final newLabel = find.descendant(
        of: find.byType(FilledButton),
        matching: find.text('Новый расчёт'),
      );
      final catalogLabel = find.descendant(
        of: find.byType(OutlinedButton),
        matching: find.text('Справочник'),
      );
      final firstBaseline = _singleLine(tester, newLabel);
      final secondBaseline = _singleLine(tester, catalogLabel);
      final first = tester.getSize(find.ancestor(
        of: newLabel,
        matching: find.byType(FilledButton),
      ));
      final second = tester.getSize(find.ancestor(
        of: catalogLabel,
        matching: find.byType(OutlinedButton),
      ));
      expect(first.width, closeTo(second.width, 1));
      expect(first.height, closeTo(second.height, 1));
      expect(first.height, greaterThanOrEqualTo(48));
      expect(firstBaseline, closeTo(secondBaseline, 1));
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(360, 800), const Size(390, 844)]) {
    testWidgets('G04/G05: home right keyline follows the cards at $size',
        (tester) async {
      phoneSize(tester, size: size);
      final dish =
          healthyDish(id: 'first', title: 'Борщ с говядиной и фасолью');
      final second = healthyDish(id: 'second');
      final notifier = DishNotifier(storage: RecordingStorage())
        ..loadDish(dish);
      final library = SavedDishesNotifier(RecordingStorage())
        ..setInitialDishes([dish, second], null);
      await tester.pumpWidget(
          Harness(dish: notifier, saved: library).wrap(const HomeScreen()));
      await tester.pumpAndSettle();

      final keyline = size.width - 32;
      for (final icon in [
        Icons.arrow_forward_rounded,
        Icons.settings_outlined,
        Icons.sort_rounded,
      ]) {
        final finder = find.byIcon(icon).first;
        expect(finder, findsOneWidget);
        expect(tester.getRect(finder).right, closeTo(keyline, 1),
            reason: '$icon');
      }
      final menuButtons = find.byWidgetPredicate((widget) =>
          widget is PopupMenuButton &&
          (widget.tooltip == 'Сортировка блюд' ||
              widget.tooltip == 'Действия с блюдом'));
      expect(menuButtons, findsNWidgets(3));
      for (var i = 0; i < 3; i++) {
        final target = menuButtons.at(i);
        expect(tester.getSize(target).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
      }
      final resume = find.textContaining('Продолжить:');
      expect(resume, findsOneWidget);
      expect(tester.getSize(resume).height, lessThanOrEqualTo(28));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'G07: selected actions stay visible without a duplicate hint at 320 dp ×2',
      (tester) async {
    phoneSize(tester, size: const Size(320, 568));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final library = SavedDishesNotifier(RecordingStorage())
      ..setInitialDishes([
        healthyDish(id: 'first'),
        healthyDish(id: 'second'),
        healthyDish(id: 'third'),
      ], null);
    await tester.pumpWidget(Harness(saved: library).wrap(const HomeScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-overflow-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-select-mode-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Выбрать все видимые'));
    await tester.pumpAndSettle();
    expect(find.text('Выбрано 3'), findsOneWidget);
    _singleLine(tester, find.text('Мои блюда'));
    expect(find.text('Готово для меню или экспорта'), findsNothing);
    expect(find.byKey(const ValueKey('selection-menu-btn')).hitTestable(),
        findsOneWidget);
    expect(find.byKey(const ValueKey('selection-export-btn')).hitTestable(),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('G09/G10: full title and standalone weight survive reordering',
      (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    const ingredient = Ingredient(
      id: 'beef',
      weightGrams: 360,
      isGross: true,
      product: Product(
          id: 1,
          code: '0470',
          name: 'Говядина лопаточная часть 1 категории охлаждённая',
          groupId: 2,
          source: 'skurikhin',
          wastePct: 26.4,
          protein: 18.8,
          fat: 12.4,
          carbs: 0,
          kcal: 187),
    );
    Future<void> render(int? dragIndex) => tester.pumpWidget(Harness().wrap(
          Scaffold(
              body: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                IngredientCard(
                    index: 1,
                    ingredient: ingredient,
                    dragHandleIndex: dragIndex,
                    onTap: () {},
                    onDelete: () {},
                    lossLabel: 'мясо · варка — Б 10 %, Ж 25 %, У 0 % (оценка)'),
              ])),
        ));
    final title = find.byKey(const ValueKey('ingredient-name-beef'));
    final net = find.text('Нетто 265\u00A0г');
    await render(null);
    await tester.pumpAndSettle();
    final titleRect = tester.getRect(title);
    expect(tester.getTopLeft(net).dx, titleRect.left);
    expect(tester.getTopLeft(net).dy, greaterThanOrEqualTo(titleRect.bottom + 4));
    expect(
        find.text('брутто\u00A0360\u00A0г (−26,4\u00A0%)'), findsOneWidget);
    expect(find.byKey(const ValueKey('ingredient-kcal-beef')), findsOneWidget);
    for (final atom in [
      'Б\u00A010\u00A0%',
      'Ж\u00A025\u00A0%',
      'У\u00A00\u00A0%'
    ]) {
      _singleLine(tester, find.text(atom));
    }
    final macros = ['Б\u00A010\u00A0%', 'Ж\u00A025\u00A0%', 'У\u00A00\u00A0%'];
    final firstBaseline = _singleLine(tester, find.text(macros.first));
    for (final value in macros) {
      expect(_singleLine(tester, find.text(value)), closeTo(firstBaseline, 1));
    }
    _expectFirstLineIcon(
        tester,
        find.byIcon(Icons.local_fire_department_outlined),
        find.text('мясо · варка'));
    expect(tester.getSize(find.byKey(const ValueKey('loss-beef'))).height,
        greaterThanOrEqualTo(48));
    await render(0);
    await tester.pumpAndSettle();
    expect(
        tester
            .renderObject<RenderParagraph>(
                find.descendant(of: title, matching: find.byType(RichText)))
            .didExceedMaxLines,
        isFalse);
    expect(find.byIcon(Icons.drag_indicator_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.15, 1.3]) {
    testWidgets('W01: entire collapsed energy unit at 360 dp ×$scale',
        (tester) async {
      phoneSize(tester, size: const Size(360, 800));
      _setScale(tester, scale);
      final notifier = DishNotifier(storage: RecordingStorage())
        ..loadDish(dishWith([
          for (var i = 0; i < 6; i++)
            Ingredient(id: 'i-$i', product: beet, weightGrams: 200),
        ], id: 'kcal', title: 'Длинное название блюда для редактора'));
      await tester
          .pumpWidget(Harness(dish: notifier).wrap(const RecipeEditorScreen()));
      await tester.pumpAndSettle();
      final scroll = find
          .descendant(
              of: find.byType(ReorderableListView),
              matching: find.byType(Scrollable))
          .first;
      await tester.drag(scroll, const Offset(0, -420));
      await tester.pumpAndSettle();
      final chip = find.byKey(const ValueKey('collapsed-kcal-value'));
      expect(tester.widget<Text>(chip).data, contains('ккал'));
      _singleLine(tester, chip);
      _expectWithin(tester.getRect(chip), tester.getRect(find.byType(AppBar)));
    });
  }

  testWidgets(
      'S05/G27: compact comparison shows its first metric and even segments',
      (tester) async {
    phoneSize(tester, size: const Size(320, 568));
    _setScale(tester, 2);
    const firstTitle = 'Борщ с говядиной и фасолью';
    const secondTitle =
        'Котлеты рубленые из индейки на пару с овощным гарниром';
    late BuildContext host;
    await tester.pumpWidget(Harness().wrap(Builder(builder: (context) {
      host = context;
      return const Scaffold();
    })));
    showModalBottomSheet<void>(
      context: host,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DishComparisonSheet(
        first: healthyDish(id: 'first', title: firstTitle),
        second: healthyDish(id: 'second', title: secondTitle),
      ),
    );
    await tester.pumpAndSettle();
    final area = tester.getRect(find.byType(SingleChildScrollView));
    for (final chrome in [
      find.text('1 — $firstTitle'),
      find.text('2 — $secondTitle'),
      find.byKey(const ValueKey('compare-metric-0'))
    ]) {
      _expectWithin(tester.getRect(chrome), area);
    }
    expect(_singleLine(tester, find.text('На 100\u00A0г')),
        closeTo(_singleLine(tester, find.text('Целиком')), 1));
  });

  for (final (size, scale) in [
    (const Size(360, 800), 1.3),
    (const Size(320, 568), 2.0)
  ]) {
    testWidgets(
        'W02/G30: full dish context and a fixed footer at $size ×$scale',
        (tester) async {
      phoneSize(tester, size: size);
      _setScale(tester, scale);
      Rect? firstButton;
      Rect? firstViewport;
      for (final title in [
        'Омлет',
        'Котлеты рубленые из индейки с морковью и густым сливочным соусом'
      ]) {
        await tester.pumpWidget(ProviderScope(
          overrides: [
            productNutrientsProvider.overrideWith((ref, id) async => const []),
            favoriteProductsProvider.overrideWith(
                (ref) => FavoriteProductsNotifier(_InMemoryFavorites()))
          ],
          child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                  body: ProductInfoCardSheet(
                product: const Product(
                    id: 3,
                    code: '010',
                    name: 'Яблоко',
                    groupId: 10,
                    source: 'skurikhin',
                    wastePct: 0,
                    protein: .4,
                    fat: .4,
                    carbs: 9.8,
                    kcal: 44.4),
                onAddToRecipe: () {},
                targetDishTitle: title,
              ))),
        ));
        await tester.pumpAndSettle();
        final button = find.byKey(const ValueKey('product-info-confirm'));
        final viewport = find.byType(SingleChildScrollView).first;
        final context = find.byKey(const ValueKey('product-info-dish-context'));
        firstButton ??= tester.getRect(button);
        firstViewport ??= tester.getRect(viewport);
        expect(tester.getRect(button), firstButton);
        expect(tester.getRect(viewport), firstViewport);
        expect(tester.getSize(button).height, closeTo(48, 1));
        expect(tester.widget<Text>(context).data, 'Блюдо: $title');
        expect(tester.renderObject<RenderParagraph>(context).didExceedMaxLines,
            isFalse);
        await tester.ensureVisible(context);
        await tester.pumpAndSettle();
        expect(tester.getRect(button), firstButton);
      }
    });
  }

  testWidgets('W03: carbohydrate label is untruncated at 360 dp',
      (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    await tester.pumpWidget(
        Harness().wrap(const Scaffold(body: CustomProductFormSheet())));
    await tester.pumpAndSettle();
    final label = find.text('Углеводы');
    await tester.ensureVisible(label);
    _singleLine(tester, label);
  });

  testWidgets('W08: home macros share a baseline at 360 dp ×1.15',
      (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    _setScale(tester, 1.15);
    final library = SavedDishesNotifier(RecordingStorage())
      ..setInitialDishes([healthyDish(id: 'macros')], null);
    await tester.pumpWidget(Harness(saved: library).wrap(const HomeScreen()));
    await tester.pumpAndSettle();
    final group = find.byWidgetPredicate(
        (widget) => widget is AtomicReadouts && widget.values.length == 3);
    final values = tester.widget<AtomicReadouts>(group).values;
    expect(values, hasLength(3));
    final baselines = [
      for (final v in values)
        _singleLine(tester, find.descendant(of: group, matching: find.text(v)))
    ];
    for (final baseline in baselines)
      expect(baseline, closeTo(baselines.first, 1));
  });

  testWidgets('R3-03/R3-04: wrapped metadata has no leading separator',
      (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    _setScale(tester, 1.3);
    final saved = SavedDishesNotifier(RecordingStorage())
      ..setInitialDishes([healthyDish(id: 'meta')], null);
    await tester.pumpWidget(Harness(saved: saved).wrap(const HomeScreen()));
    await tester.pumpAndSettle();
    final meta = find.byWidgetPredicate((widget) =>
        widget is AtomicReadouts && widget.values.contains('1 ингредиент'));
    expect(meta, findsOneWidget);
    for (final value in tester.widget<AtomicReadouts>(meta).values) {
      expect(value.trimLeft().startsWith('·'), isFalse);
    }
  });

  testWidgets('R3-04: ingredient metadata has no leading separator',
      (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    const ingredient = Ingredient(
      id: 'meta-i',
      product: Product(
          id: 700,
          code: 'm',
          name: 'Картофель',
          groupId: 8,
          source: 'skurikhin',
          wastePct: 20,
          protein: 2,
          fat: .4,
          carbs: 16.3,
          kcal: 77),
      weightGrams: 360,
      isGross: true,
    );
    await tester.pumpWidget(Harness().wrap(Scaffold(
        body: IngredientCard(
      index: 1,
      ingredient: ingredient,
      onTap: () {},
      onDelete: () {},
    ))));
    await tester.pumpAndSettle();
    final gross = find.byType(AtomicReadouts);
    expect(gross, findsOneWidget);
    expect(
        tester
            .widget<AtomicReadouts>(gross)
            .values
            .every((value) => !value.trimLeft().startsWith('·')),
        isTrue);
  });

  testWidgets('R3-05: drag handle follows the net row', (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    const ingredient = Ingredient(
      id: 'handle',
      product: Product(
          id: 701,
          code: 'h',
          name: 'Картофель',
          groupId: 8,
          source: 'skurikhin',
          wastePct: 20,
          protein: 2,
          fat: .4,
          carbs: 16.3,
          kcal: 77),
      weightGrams: 360,
      isGross: true,
    );
    await tester.pumpWidget(Harness().wrap(Scaffold(
        body: IngredientCard(
      index: 1,
      ingredient: ingredient,
      dragHandleIndex: 0,
      onTap: () {},
      onDelete: () {},
    ))));
    await tester.pumpAndSettle();
    final titleRow =
        tester.getRect(find.byKey(const ValueKey('ingredient-name-row-handle')));
    final handle = tester.getCenter(find.byIcon(Icons.drag_indicator_rounded));
    expect(handle.dy, closeTo(titleRow.center.dy, 1.5));
  });

  testWidgets('R3-13: inspector description has no leading dash',
      (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    final notifier = DishNotifier(storage: RecordingStorage())
      ..loadDish(healthyDish().copyWith(customYieldGrams: 140));
    await tester
        .pumpWidget(Harness(dish: notifier).wrap(const RecipeEditorScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Инспектор расчёта'));
    await tester.pumpAndSettle();
    final description =
        find.byKey(const ValueKey('inspector-yield-description'));
    expect(description, findsOneWidget);
    for (final line in _paintedLines(tester, description)) {
      expect(line.trimLeft().startsWith('-'), isFalse);
      expect(line.trimLeft().startsWith('—'), isFalse);
    }
  });
  testWidgets(
      'G25: persistence icon aligns to the first line of a wrapped message',
      (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    const message = 'Ошибка сохранения: изменения не сохранены на диск';
    await tester.pumpWidget(Harness().wrap(
        Scaffold(body: PersistenceErrorBanner(onRetry: () async => true))));
    await tester.pumpAndSettle();
    _expectFirstLineIcon(
        tester, find.byIcon(Icons.cloud_off), find.text(message));
  });

  testWidgets(
      'G21: editor order toggle leaves the ingredient and net row in place',
      (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    final dish = dishWith(const [
      Ingredient(id: 'first', product: potato, weightGrams: 360, isGross: true),
      Ingredient(id: 'second', product: beet, weightGrams: 200),
    ]);
    final notifier = DishNotifier(storage: RecordingStorage())..loadDish(dish);
    await tester
        .pumpWidget(Harness(dish: notifier).wrap(const RecipeEditorScreen()));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('toggle-reorder-btn'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    final card = find.ancestor(
        of: find.byKey(const ValueKey('ingredient-name-first')),
        matching: find.byType(IngredientCard));
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    final net =
        find.descendant(of: card, matching: find.textContaining('Нетто '));
    final height = tester.getSize(card).height;
    final offset = tester.getTopLeft(net).dy;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.drag_indicator_rounded), findsWidgets);
    expect(tester.getSize(card).height, closeTo(height, 1));
    expect(tester.getTopLeft(net).dy, closeTo(offset, 1));
  });

  testWidgets('G23: yield warning icon shares the first line centre',
      (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    final dish = healthyDish().copyWith(customYieldGrams: 4);
    final notifier = DishNotifier(storage: RecordingStorage())..loadDish(dish);
    await tester
        .pumpWidget(Harness(dish: notifier).wrap(const RecipeEditorScreen()));
    await tester.pumpAndSettle();
    final label = find.text('Выход меньше массы БЖУ');
    await tester.ensureVisible(label);
    _expectFirstLineIcon(
        tester, find.byIcon(Icons.warning_amber_rounded), label);
  });

  testWidgets('W05: inspector keeps each macro and unit in one run',
      (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    final dish = healthyDish()
        .copyWith(process: HeatProcess.boil, customYieldGrams: 140);
    final notifier = DishNotifier(storage: RecordingStorage())..loadDish(dish);
    await tester
        .pumpWidget(Harness(dish: notifier).wrap(const RecipeEditorScreen()));
    await tester.pumpAndSettle();
    final inspector = find.byTooltip('Инспектор расчёта');
    await tester.ensureVisible(inspector);
    await tester.tap(inspector);
    await tester.pumpAndSettle();
    final steps = find.byKey(const ValueKey('inspector-acc-steps'));
    await tester.ensureVisible(steps);
    await tester.tap(steps);
    await tester.pumpAndSettle();
    final total = find.byKey(const ValueKey('inspector-loss-total'));
    expect(
        find.descendant(of: total, matching: find.text('Итого после готовки')),
        findsOneWidget);
    for (final macro in ['Б', 'Ж', 'У']) {
      final value = find.descendant(
          of: total,
          matching:
              find.textContaining(RegExp('^$macro\u00A0[0-9,.]+\u00A0г\$')));
      _singleLine(tester, value);
    }
  });

  testWidgets('G16: dish settings field and close icon share a right keyline',
      (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    await tester.pumpWidget(Harness().wrap(const RecipeEditorScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Другие действия'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Параметры блюда и бланка'));
    await tester.pumpAndSettle();
    final close = find.descendant(
        of: find.byTooltip('Закрыть'),
        matching: find.byIcon(Icons.close_rounded));
    final field = find.descendant(
        of: find.byKey(const ValueKey('heat-process')),
        matching: find.byIcon(Icons.arrow_drop_down));
    expect(tester.getRect(close).right, closeTo(332, 1));
    expect(tester.getRect(field).right, closeTo(332, 1));
    expect(
        tester
            .getSize(
                find.ancestor(of: close, matching: find.byType(IconButton)))
            .height,
        greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });

  testWidgets('G08: editor dock has one baseline and 48 dp actions',
      (tester) async {
    phoneSize(tester, size: const Size(360, 800));
    final dish = DishNotifier(storage: RecordingStorage())
      ..loadDish(healthyDish());
    await tester
        .pumpWidget(Harness(dish: dish).wrap(const RecipeEditorScreen()));
    await tester.pumpAndSettle();

    final blank = find.descendant(
      of: find.byType(OutlinedButton),
      matching: find.text('Бланк'),
    );
    final add = find
        .descendant(
          of: find.byType(FilledButton),
          matching: find.text('Добавить продукт'),
        )
        .last;
    expect(_singleLine(tester, blank), closeTo(_singleLine(tester, add), 1));
    expect(
        tester
            .getSize(
                find.ancestor(of: blank, matching: find.byType(OutlinedButton)))
            .height,
        48);
    expect(
        tester
            .getSize(
                find.ancestor(of: add, matching: find.byType(FilledButton)))
            .height,
        48);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(360, 800), const Size(390, 844)]) {
    for (final mode in BlankMode.values) {
      testWidgets('G13: ${mode.name} and the count share a baseline at $size',
          (tester) async {
        phoneSize(tester, size: size);
        final dish = DishNotifier(storage: RecordingStorage())
          ..loadDish(healthyDish())
          ..setBlankMode(mode);
        await tester.pumpWidget(Harness(dish: dish).wrap(
          const BlankPreviewScreen(),
        ));
        await tester.pumpAndSettle();

        final label = _singleLine(tester, find.text(mode.shortName));
        final count = _singleLine(tester, find.text('1 ингредиент'));
        expect(label, closeTo(count, 1));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('G14: the error banner aligns and explains the fault at $size',
        (tester) async {
      phoneSize(tester, size: size);
      final dish = DishNotifier(storage: RecordingStorage())
        ..loadDish(uncalculableDish());
      await tester.pumpWidget(Harness(dish: dish).wrap(
        const BlankPreviewScreen(),
      ));
      await tester.pumpAndSettle();

      final banner = find.byType(CalcErrorBanner);
      final title = find.text('Проверьте параметры блюда');
      final detail = find.text('Укажите вес готового блюда от 1\u00A0г.');
      _singleLine(tester, title);
      _singleLine(tester, detail);
      expect(
          tester
              .getTopLeft(find.descendant(
                  of: banner, matching: find.byType(DecoratedBox)))
              .dx,
          16);
      expect(tester.getTopLeft(title).dx, inInclusiveRange(48, 52));
      expect(tester.getTopLeft(detail).dy - tester.getBottomLeft(title).dy, 4);
      expect(
          find.descendant(
              of: banner, matching: find.textContaining('Expected finite')),
          findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final dark in [false, true]) {
    testWidgets('R4-01: unfocused long dish title is complete at 320 dp ×2 '
        '(dark: $dark)', (tester) async {
      phoneSize(tester, size: const Size(320, 568), dpr: 2);
      _setScale(tester, 2);
      const title = 'Котлеты рубленые из индейки на пару с овощным гарниром';
      final notifier = DishNotifier(storage: RecordingStorage())
        ..loadDish(healthyDish(title: title));
      await tester.pumpWidget(ProviderScope(
        overrides: [dishProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          theme: dark ? AppTheme.dark : AppTheme.light,
          home: const RecipeEditorScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('editor-title-field'));
      expect(field, findsOneWidget);
      final editable = tester.allRenderObjects
          .whereType<RenderEditable>()
          .singleWhere((r) => r.text?.toPlainText() == title);
      expect(editable.hasFocus, isFalse);
      expect(editable.maxLines, isNull);
      // Длинное имя занимает больше двух строк и всё видно без прокрутки.
      expect(editable.size.height, greaterThan(2 * 48 + 1));
      final inner = tester.state<ScrollableState>(
          find.descendant(of: field, matching: find.byType(Scrollable)));
      expect(inner.position.maxScrollExtent, 0);
      final last = editable.getBoxesForSelection(TextSelection(
          baseOffset: title.length - 1, extentOffset: title.length));
      expect(last, isNotEmpty);
      expect(last.last.bottom, lessThanOrEqualTo(editable.size.height + .5));
      final rect = tester.getRect(field);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(568));
      expect(tester.takeException(), isNull);
    });
  }

  for (final (size, scale, diameter) in [
    (const Size(360, 800), 1.0, 20.0),
    (const Size(320, 568), 2.0, 40.0),
  ]) {
    testWidgets('R4-02: inspector step badges hold their digits at $size ×$scale',
        (tester) async {
      phoneSize(tester, size: size, dpr: 2);
      _setScale(tester, scale);
      final dish = healthyDish()
          .copyWith(process: HeatProcess.boil, customYieldGrams: 140);
      final notifier = DishNotifier(storage: RecordingStorage())
        ..loadDish(dish);
      await tester
          .pumpWidget(Harness(dish: notifier).wrap(const RecipeEditorScreen()));
      await tester.pumpAndSettle();
      final inspector = find.byTooltip('Инспектор расчёта');
      await tester.ensureVisible(inspector);
      await tester.pumpAndSettle();
      await tester.tap(inspector);
      await tester.pumpAndSettle();
      final steps = find.byKey(const ValueKey('inspector-acc-steps'));
      await tester.ensureVisible(steps);
      await tester.pumpAndSettle();
      await tester.tap(steps);
      await tester.pumpAndSettle();
      final badges = find.byWidgetPredicate((w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>)
              .value
              .startsWith('inspector-step-badge-'));
      expect(badges, findsWidgets);
      for (final badge in badges.evaluate()) {
        final scope = find.byElementPredicate((e) => identical(e, badge));
        final box = tester.getRect(scope);
        expect(box.width, closeTo(diameter, .01));
        expect(box.height, closeTo(diameter, .01));
        final digit = find.descendant(of: scope, matching: find.byType(Text));
        final paragraph = tester.renderObject<RenderParagraph>(digit);
        expect(paragraph.didExceedMaxLines, isFalse);
        final glyph = tester.getRect(digit);
        expect(box.height, greaterThanOrEqualTo(glyph.height));
        expect(glyph.top, greaterThanOrEqualTo(box.top - .01));
        expect(glyph.bottom, lessThanOrEqualTo(box.bottom + .01));
        expect(glyph.center.dx, closeTo(box.center.dx, .5));
        expect(glyph.center.dy, closeTo(box.center.dy, .5));
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final diskError in [false, true]) {
    testWidgets(
        'R4-03: home brand is complete at 320 dp ×2 (disk error: $diskError)',
        (tester) async {
      phoneSize(tester, size: const Size(320, 568), dpr: 2);
      _setScale(tester, 2);
      final saved = SavedDishesNotifier(RecordingStorage())
        ..setInitialDishes(
            diskError ? const [] : [healthyDish(id: 'one'), healthyDish(id: 'two')],
            null);
      await tester.pumpWidget(Harness(saved: saved).wrap(ProviderScope(
        overrides: [
          if (diskError)
            savedDishesErrorProvider
                .overrideWith((ref) => const FileSystemException('disk')),
        ],
        child: const HomeScreen(),
      )));
      await tester.pumpAndSettle();
      if (diskError) {
        expect(find.byType(PersistenceErrorBanner), findsOneWidget);
      }
      final title = find.text('Поварская справка');
      expect(title, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(title);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(paragraph.overflow, isNot(TextOverflow.ellipsis));
      // Бренд под AppBar, а не в его сжатом слоте.
      final bar = tester.getRect(find.byType(AppBar));
      final rect = tester.getRect(title);
      expect(rect.top, greaterThanOrEqualTo(bar.bottom - .1));
      expect(find.descendant(of: find.byType(AppBar), matching: title),
          findsNothing);
      final lines = _paintedLines(tester, title);
      expect(lines.join(' '), 'Поварская справка');
      for (final line in lines) {
        expect(line == 'Поварская' || line == 'справка' ||
            line == 'Поварская справка', isTrue, reason: line);
      }
      for (final tooltip in [
        if (!diskError) 'Действия с библиотекой',
        'Настройки и справка'
      ]) {
        final tip = find.byTooltip(tooltip);
        final target = find.ancestor(
          of: tip,
          matching: find.byWidgetPredicate(
            (w) => w is IconButton || w is PopupMenuButton,
          ),
        );
        final resolved = target.evaluate().isNotEmpty ? target.first : tip;
        expect(
            tester.getSize(resolved), greaterThanOrEqualTo(const Size(48, 48)));
      }
      expect(tester.getRect(find.byIcon(Icons.settings_outlined)).right,
          closeTo(320 - 32, 1));
      expect(tester.takeException(), isNull);
    });
  }
}
