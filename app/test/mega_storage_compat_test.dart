import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:povarspravka/core/calculation/models/heat_process.dart';
import 'package:povarspravka/core/theme/app_theme.dart';
import 'package:povarspravka/data/repositories/dish_storage_repository.dart';
import 'package:povarspravka/presentation/providers/dish_provider.dart';
import 'package:povarspravka/presentation/screens/recipe_editor_screen.dart';
import 'package:povarspravka/presentation/widgets/swipe_delete_tile.dart';
import 'culinary_logic_test.dart' show beet, fixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('MEGA legacy JSON migrates without library loss', () async {
    final dir = await Directory.systemTemp.createTemp('mega_legacy_');
    try {
      final file = File('${dir.path}/povarspravka_user_dishes.json');
      final dish = fixture(100);
      await file.writeAsString(jsonEncode({
        'activeDraft': dish.toJson(),
        'savedDishes': [dish.toJson()]
      }));
      final s = DishStorageRepository(storageDirectory: dir);
      final legacy = await s.loadAll();
      expect(legacy.savedDishes.single.toJson(), dish.toJson());
      await s.saveAll(
          activeDraft: legacy.activeDraft, savedDishes: legacy.savedDishes);
      final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(raw['storageVersion'], 1);
      expect(raw['crc32'], isA<int>());
      final reopened =
          await DishStorageRepository(storageDirectory: dir).loadAll();
      expect(reopened.savedDishes.single.toJson(), dish.toJson());
    } finally {
      await dir.delete(recursive: true);
    }
  });
  testWidgets('MEGA five UI swipes leave an empty zero-yield recipe',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final n = DishNotifier();
    // Старый расчёт (legacy): выход = сумма нетто, после удаления всего — 0 г.
    n.setHeatProcess(HeatProcess.legacy);
    for (var i = 0; i < 5; i++) {
      n.addIngredient(beet, 100);
    }
    await tester.pumpWidget(ProviderScope(
        overrides: [dishProvider.overrideWith((ref) => n)],
        child: MaterialApp(
            theme: AppTheme.light, home: const RecipeEditorScreen())));
    await tester.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      final firstId = n.state.ingredients.first.id;
      final anyCard = find.byType(SwipeDeleteTile);
      if (anyCard.evaluate().isEmpty) {
        await tester.scrollUntilVisible(anyCard, 200,
            scrollable: find.byType(Scrollable).first);
      }
      final card = anyCard.first;
      // Bring the card into the viewport above the fixed bottom dock.
      await Scrollable.ensureVisible(tester.element(card), alignment: 0.2);
      await tester.pumpAndSettle();
      expect(card.hitTestable(), findsOneWidget);
      await tester.drag(card, const Offset(-140, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('swipe-delete-$firstId')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(n.state.ingredients, hasLength(4 - i));
    }
    expect(n.state.ingredients, isEmpty);
    expect(n.state.effectiveYieldGrams, 0);
    expect(find.text('Выход готового блюда: 0 г'), findsOneWidget);
    await n.flushPendingSaves();
  });
  testWidgets(
      'MEGA new dish: five UI swipes leave an empty recipe without weight',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final n = DishNotifier();
    expect(n.state.process, HeatProcess.cold);
    for (var i = 0; i < 5; i++) {
      n.addIngredient(beet, 100);
    }
    await tester.pumpWidget(ProviderScope(
        overrides: [dishProvider.overrideWith((ref) => n)],
        child: MaterialApp(
            theme: AppTheme.light, home: const RecipeEditorScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Укажите вес готового блюда'), findsOneWidget,
        reason:
            'новый расчёт не подставляет сумму нетто вместо веса готового блюда');
    for (var i = 0; i < 5; i++) {
      final firstId = n.state.ingredients.first.id;
      // Поле веса и подсказка нового расчёта видны всегда — список
      // может начинаться ниже края экрана 390×844, прокручиваем к нему.
      final anyCard = find.byType(SwipeDeleteTile);
      if (anyCard.evaluate().isEmpty) {
        await tester.scrollUntilVisible(anyCard, 200,
            scrollable: find.byType(Scrollable).first);
      }
      final card = anyCard.first;
      // Bring the card into the viewport above the fixed bottom dock.
      await Scrollable.ensureVisible(tester.element(card), alignment: 0.2);
      await tester.pumpAndSettle();
      expect(card.hitTestable(), findsOneWidget);
      await tester.drag(card, const Offset(-140, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('swipe-delete-$firstId')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(n.state.ingredients, hasLength(4 - i));
    }
    expect(n.state.ingredients, isEmpty);
    expect(n.state.effectiveYieldGrams, 0);
    final noWeight = find.byKey(const ValueKey('actual-yield'));
    if (noWeight.evaluate().isEmpty) {
      await tester.scrollUntilVisible(noWeight, -200,
          scrollable: find.byType(Scrollable).first);
    }
    expect(
      find.descendant(of: noWeight, matching: find.text('—\u00A0г')),
      findsOneWidget,
    );
    await n.flushPendingSaves();
  });
}
