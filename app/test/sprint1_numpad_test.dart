import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:povarspravka/core/calculation/models/product.dart';
import 'package:povarspravka/core/theme/app_space.dart';
import 'package:povarspravka/core/theme/app_theme.dart';
import 'package:povarspravka/presentation/widgets/app_buttons.dart';
import 'package:povarspravka/presentation/widgets/app_sheet.dart';
import 'package:povarspravka/presentation/widgets/custom_numpad.dart';
import 'package:povarspravka/presentation/widgets/instrument_widgets.dart';

const _potato = Product(
  id: 1,
  code: 'potato',
  name: 'Картофель',
  groupId: 1,
  source: 'bls',
  protein: 2,
  fat: 1,
  carbs: 17,
  kcal: 120, // 4/9/4 gives 85, deliberately different from the table.
  wastePct: 25,
  measures: [
    ProductMeasure(id: 1, productId: 1, name: 'Порция', grams: 150),
    ProductMeasure(id: 2, productId: 1, name: 'Тарелка', grams: 250),
  ],
);

Finder _key(String name) => find.byKey(ValueKey(name));

Future<void> _pump(
  WidgetTester tester,
  Widget sheet, {
  bool dark = false,
  Size size = const Size(390, 844),
  double scale = 1,
  bool modal = false,
  bool? externalHandle,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
    theme: dark ? AppTheme.dark : AppTheme.light,
    builder: (context, child) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Scaffold(
      body: modal
          ? Builder(builder: (context) {
              return TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: externalHandle,
                  builder: (_) => sheet,
                ),
                child: const Text('Открыть'),
              );
            })
          : Align(alignment: Alignment.bottomCenter, child: sheet),
    ),
  ));
  if (modal) await tester.tap(find.text('Открыть'));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

SimpleGramsNumpadSheet _simple({
  double? initial,
  double min = 1,
  ValueChanged<double>? confirm,
}) =>
    SimpleGramsNumpadSheet(
      title: 'Выход блюда',
      initialGrams: initial,
      minGrams: min,
      onConfirm: confirm ?? (_) {},
    );

CustomNumpadSheet _custom({
  double initial = 1234,
  Product product = _potato,
  bool gross = false,
  void Function(double, bool)? confirm,
}) =>
    CustomNumpadSheet(
      product: product,
      initialGrams: initial,
      initialIsGross: gross,
      onConfirm: confirm ?? (_, __) {},
    );

void _expectKeyGeometry(WidgetTester tester) {
  for (var digit = 0; digit <= 9; digit++) {
    expect(_key('key-$digit'), findsOneWidget);
    expect(_key('key-$digit').hitTestable(), findsOneWidget);
  }
  final comma = tester.getRect(_key('key-,'));
  final zero = tester.getRect(_key('key-0'));
  final backspace = tester.getRect(_key('key-backspace'));
  expect(comma.center.dy, closeTo(zero.center.dy, .1));
  expect(backspace.center.dy, closeTo(zero.center.dy, .1));
  expect(comma.right, lessThan(zero.left));
  expect(zero.right, lessThan(backspace.left));
  expect(comma.width, closeTo(zero.width, .1));
  expect(backspace.width, closeTo(zero.width, .1));
  expect(comma.top, greaterThan(tester.getRect(_key('key-9')).bottom));
  expect(tester.getRect(_key('numpad-confirm')).top,
      greaterThan(backspace.bottom));
  expect(_key('key-⌫'), findsOneWidget);
  expect(_key('key-C'), findsOneWidget);
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Inter');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
    }
    await loader.load();
  });

  for (final dark in [false, true]) {
    final theme = dark ? 'dark' : 'light';
    final palette = Palette(dark);

    testWidgets('S14-1/V24-1 $theme: neutral until invalid interaction',
        (tester) async {
      await _pump(tester, _simple(), dark: dark);
      final hint = find.text('Введите массу готового блюда в граммах');
      expect(hint, findsOneWidget);
      expect(tester.widget<Text>(hint).style!.color, palette.slabSecondary);
      expect(find.textContaining('Введите от'), findsNothing);
      final confirm = find.descendant(
          of: _key('numpad-confirm'), matching: find.byType(InkWell));
      expect(tester.widget<InkWell>(confirm).onTap, isNull);
      final slab = find.descendant(
          of: find.byType(WeightReadout),
          matching: find.byType(InstrumentSlab));
      final surface =
          find.descendant(of: slab, matching: find.byType(DecoratedBox)).first;
      expect(
          (tester.widget<DecoratedBox>(surface).decoration as BoxDecoration)
              .color,
          palette.slab);

      await tester.tap(_key('key-0'));
      await tester.pumpAndSettle();
      final error = find.text('Введите от 1 до 9 999 999 г');
      expect(error, findsOneWidget);
      expect(tester.widget<Text>(error).style!.color, palette.slabDanger);
      expect(hint, findsNothing);
      await tester.tap(_key('key-5'));
      await tester.pumpAndSettle();
      expect(error, findsNothing);
      expect(tester.widget<InkWell>(confirm).onTap, isNotNull);
      await tester.tap(_key('key-C'));
      await tester.pumpAndSettle();
      expect(error, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('S14-1 $theme: invalid initial value is not a user error',
        (tester) async {
      await _pump(tester, _simple(initial: 50, min: 100), dark: dark);
      expect(find.textContaining('Введите от'), findsNothing);
      expect(tester.widget<WeightReadout>(find.byType(WeightReadout)).valueText,
          '50');
      await tester.tap(_key('key-backspace'));
      await tester.pumpAndSettle();
      expect(find.text('Введите от 100 до 9 999 999 г'), findsOneWidget);
    });

    for (final custom in [false, true]) {
      testWidgets('S14-3 $theme: shared key positions custom=$custom',
          (tester) async {
        await _pump(tester, custom ? _custom() : _simple(), dark: dark);
        _expectKeyGeometry(tester);
        expect(find.byType(AppSheetHeader), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('V24-2 $theme: one calculated header, source behind info',
        (tester) async {
      await _pump(tester, _custom(), dark: dark);
      expect(find.textContaining('85,0 ккал / 100 г'), findsOneWidget);
      expect(find.textContaining('по источнику'), findsNothing);
      expect(find.textContaining('120'), findsNothing);
      expect(_key('numpad-kcal-header'), findsOneWidget);
      await tester.tap(_key('numpad-kcal-info'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('4/9/4'), findsOneWidget);
      expect(find.textContaining('120,0 ккал'), findsOneWidget);
      expect(find.textContaining('белки × 4 + жиры × 9 + углеводы × 4'),
          findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Закрыть'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining('120'), findsNothing);
    });
  }

  testWidgets('S14-3: preserved initial mass confirms without replacement',
      (tester) async {
    double? confirmed;
    await _pump(
        tester, _simple(initial: 12345.6, confirm: (v) => confirmed = v),
        modal: true);
    expect(find.text('12 345,6'), findsOneWidget);
    expect(tester.widget<WeightReadout>(find.byType(WeightReadout)).valueText,
        '12345,6');
    await tester.tap(_key('numpad-confirm'));
    await tester.pumpAndSettle();
    expect(confirmed, 12345.6);
    expect(find.byType(SimpleGramsNumpadSheet), findsNothing);
  });

  testWidgets('V24-1: grouping is display-only, including unfinished comma',
      (tester) async {
    await _pump(tester, _simple());
    for (final digit in ['1', '2', '3', '4', ',']) {
      await tester.tap(_key('key-$digit'));
      await tester.pump();
    }
    expect(find.text('1 234,'), findsOneWidget);
    expect(tester.widget<WeightReadout>(find.byType(WeightReadout)).valueText,
        '1234,');
    await tester.tap(_key('key-5'));
    await tester.pumpAndSettle();
    expect(find.text('1 234,5'), findsOneWidget);
    await tester.tap(_key('key-backspace'));
    await tester.pumpAndSettle();
    expect(find.text('1 234,'), findsOneWidget);
    await tester.longPress(_key('key-backspace'));
    await tester.pumpAndSettle();
    expect(tester.widget<WeightReadout>(find.byType(WeightReadout)).valueText,
        '0');
  });

  testWidgets('S14-3: ingredient initial value, mode math and waste done key',
      (tester) async {
    double? confirmed;
    bool? isGross;
    await _pump(
        tester,
        _custom(
            initial: 1500,
            confirm: (v, g) {
              confirmed = v;
              isGross = g;
            }),
        modal: true);
    var readout = tester.widget<WeightReadout>(find.byType(WeightReadout));
    expect(readout.valueText, '1500,0');
    expect(find.text('1 500,0'), findsOneWidget);
    await tester.tap(find.text('Брутто'));
    await tester.pumpAndSettle();
    readout = tester.widget<WeightReadout>(find.byType(WeightReadout));
    expect(readout.valueText, '2000');
    await tester.tap(_key('waste-edit-toggle'));
    await tester.pumpAndSettle();
    expect(_key('waste-edit-done'), findsOneWidget);
    expect(_key('numpad-confirm'), findsNothing);
    for (final digit in ['2', '0']) {
      await tester.tap(_key('key-$digit'));
      await tester.pump();
    }
    await tester.tap(_key('waste-edit-done'));
    await tester.pumpAndSettle();
    expect(_key('numpad-confirm'), findsOneWidget);
    await tester.tap(_key('numpad-confirm'));
    await tester.pumpAndSettle();
    expect(confirmed, 2000);
    expect(isGross, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final (size, scale) in [
    (const Size(390, 844), 1.0),
    (const Size(320, 568), 1.0),
    (const Size(740, 360), 1.0),
    (const Size(320, 568), 2.0),
  ]) {
    testWidgets(
        'V24-3: one pinned readout while season scrolls at $size x$scale',
        (tester) async {
      final product = _potato.copyWith(measures: [
        for (var i = 1; i <= 10; i++)
          ProductMeasure(
              id: i, productId: 1, name: 'Порция №$i', grams: i * 50),
      ]);
      await _pump(tester, _custom(product: product), size: size, scale: scale);
      final scroll = _key('numpad-body-scroll');
      final toggle = _key('numpad-extras-toggle');
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.byType(WeightReadout), findsOneWidget);
      expect(find.descendant(of: scroll, matching: find.byType(WeightReadout)),
          findsNothing);
      final before = tester.getRect(find.byType(WeightReadout));
      expect(before.top, greaterThanOrEqualTo(0));
      expect(before.bottom, lessThanOrEqualTo(size.height));
      expect(_key('key-C').hitTestable(), findsOneWidget);
      final position = tester
          .state<ScrollableState>(
              find.descendant(of: scroll, matching: find.byType(Scrollable)))
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      await tester.drag(scroll, const Offset(0, -1000));
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));
      expect(tester.getRect(find.byType(WeightReadout)), before);
      expect(find.byType(WeightReadout), findsOneWidget);
      await tester.ensureVisible(_key('waste-Молодой'));
      await tester.tap(_key('waste-Молодой'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(WeightReadout)), before);
      expect(tester.widget<WeightReadout>(find.byType(WeightReadout)).valueText,
          '1234,0');
      expect(tester.takeException(), isNull);
    });
  }

  for (final externalHandle in <bool?>[null, true, false]) {
    testWidgets(
        'Part A: shared modal header, no duplicate handle ($externalHandle)',
        (tester) async {
      await _pump(tester, _simple(),
          modal: true, externalHandle: externalHandle);
      final header = tester.widget<AppSheetHeader>(find.byType(AppSheetHeader));
      // null follows AppTheme's existing showDragHandle: true.
      expect(header.showHandle, externalHandle == false);
      expect(find.byTooltip('Закрыть'), findsOneWidget);
      final sheet = tester.getRect(find.byType(SimpleGramsNumpadSheet));
      final confirm = tester.getRect(_key('numpad-confirm'));
      expect(sheet.height, lessThan(700));
      expect(confirm.bottom, lessThanOrEqualTo(sheet.bottom));
      final readout = tester.getRect(find.byType(WeightReadout));
      final firstKey = tester.getRect(_key('key-1'));
      expect(firstKey.top - readout.bottom, lessThan(100));
      await tester.tap(find.byTooltip('Закрыть'));
      await tester.pumpAndSettle();
      expect(find.byType(SimpleGramsNumpadSheet), findsNothing);
    });
  }

  test('UiFormat preserves decimal editing text and groups maximum grams', () {
    expect(UiFormat.numberText('1234567,'), '1 234 567,');
    expect(UiFormat.numberText('1234,50'), '1 234,50');
    expect(UiFormat.grams(9999999), '9 999 999');
  });
}
