import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymo/data/database.dart';
import 'package:mymo/main.dart';
import 'package:mymo/money.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    await initializeDateFormatting('es_CO');
    Intl.defaultLocale = 'es_CO';
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
  });
  tearDown(() => db.close());

  Future<void> start(WidgetTester tester) async {
    // Pantalla angosta, como la de un celular pequeño.
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MymoApp(db: db));
    await tester.pumpAndSettle();
  }

  Future<void> openForm(WidgetTester tester) async {
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, Finder field, String option) async {
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester, [String label = 'Guardar']) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(name),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) =>
      tester.scrollUntilVisible(
        finder,
        100,
        scrollable: find.byType(Scrollable).first,
      );

  testWidgets('registra un gasto en COP, lo borra y lo deshace', (
    tester,
  ) async {
    await start(tester);
    expect(find.text('Sin movimientos este mes'), findsOneWidget);

    await openForm(tester);
    await tester.enterText(find.byKey(const Key('amount')), '25.000');
    await save(tester);

    expect(find.text(r'-$ 25.000'), findsOneWidget); // saldo total
    expect(find.text(r'$ 25.000'), findsWidgets); // gastos del mes

    await tab(tester, 'Movimientos');
    expect(find.text(r'-$ 25.000'), findsOneWidget);
    expect(find.textContaining('Hoy · '), findsOneWidget);

    await tester.drag(find.byType(Dismissible), const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(find.text('Sin movimientos este mes'), findsOneWidget);

    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(find.byType(Dismissible), findsOneWidget);
  });

  testWidgets('un gasto en USD pide tasa y la sugiere la próxima vez', (
    tester,
  ) async {
    await start(tester);
    await openForm(tester);
    await tester.enterText(find.byKey(const Key('amount')), '12.99');
    await choose(tester, find.byKey(const Key('currency')), 'USD');
    await save(tester);
    expect(find.text('Valor no válido'), findsOneWidget); // falta la tasa

    await tester.enterText(find.byKey(const Key('rate')), '4.000');
    await tester.pump();
    expect(find.text(r'= $ 51.960 COP'), findsOneWidget);
    await save(tester);
    await tab(tester, 'Movimientos');
    expect(find.text('USD 12,99'), findsOneWidget);
    expect(find.text(r'-$ 51.960'), findsOneWidget);

    await openForm(tester);
    await choose(tester, find.byKey(const Key('currency')), 'USD');
    expect(find.widgetWithText(TextFormField, '4.000'), findsOneWidget);
  });

  testWidgets('una transferencia exige otra cuenta y no cuenta como gasto', (
    tester,
  ) async {
    await start(tester);
    await openForm(tester);
    await tester.tap(find.text('Transferencia'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '10000');
    await save(tester);
    expect(find.text('Elige la cuenta destino'), findsOneWidget);

    final from = (await db.accountBalances().get()).first.account.name;
    final to = from == 'Banco' ? 'Efectivo' : 'Banco';
    await choose(tester, find.byKey(const Key('toAccount')), to);
    await save(tester);
    expect(find.text(r'$ 0'), findsNWidgets(3)); // saldo, ingresos y gastos
    expect(find.text('Sin gastos este mes'), findsOneWidget);

    await tab(tester, 'Movimientos');
    expect(find.text('Transferencia entre cuentas'), findsOneWidget);
    expect(find.text('$from → $to'), findsOneWidget);
  });

  testWidgets('cuentas y categorías se pueden crear', (tester) async {
    await start(tester);
    await tester.tap(find.byTooltip('Cuentas'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nueva cuenta'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Tarjeta');
    await tester.enterText(find.byType(TextFormField).last, '-150.000');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Tarjeta'), findsOneWidget);
    expect(find.widgetWithText(ListTile, r'-$ 150.000'), findsOneWidget);
    expect(find.text('3 activas'), findsOneWidget);

    await back(tester);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Categorías'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nueva categoría').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Mascotas');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Mascotas'), findsOneWidget);
  });

  testWidgets('abre un CDT, ve su vencimiento, registra intereses y liquida', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.byTooltip('Inversiones y préstamos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nueva'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('amount')), '1.000.000');
    await tester.enterText(find.byKey(const Key('name')), 'CDT prueba');
    await scrollTo(tester, find.byKey(const Key('rate')));
    await tester.enterText(find.byKey(const Key('rate')), '12');
    await tester.pump();
    expect(find.text('= 0,95 % mensual'), findsOneWidget);

    // Sin vencimiento no se guarda un CDT.
    await save(tester, 'Guardar inversión');
    await scrollTo(tester, find.text('180 días'));
    expect(find.text('Un CDT necesita vencimiento'), findsOneWidget);
    await tester.tap(find.text('180 días'));
    await tester.pumpAndSettle();
    await save(tester, 'Guardar inversión');

    expect(find.text('CDT prueba'), findsOneWidget);
    expect(find.text('Vence el', findRichText: true), findsNothing);
    expect(find.textContaining('en 180 días'), findsOneWidget);
    expect(find.text('12 % EA'), findsOneWidget);
    // Total invertido, capital aportado y la tarjeta.
    expect(find.text(r'$ 1.000.000'), findsNWidgets(3));

    await tester.tap(find.text('CDT prueba'));
    await tester.pumpAndSettle();
    expect(find.text('Renovar'), findsOneWidget);
    await tester.tap(find.text('Rendimiento'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('dialogAmount')), '50.000');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text(r'$ 1.050.000'), findsOneWidget);
    expect(find.text(r'+$ 50.000'), findsWidgets);
    await scrollTo(tester, find.text('Intereses del plazo'));
    await scrollTo(tester, find.text('Apertura de CDT'));

    // En el inicio, el total no cambió por abrir el CDT: solo por el interés.
    await back(tester);
    await back(tester);
    expect(find.text(r'$ 50.000'), findsWidgets);
    expect(
      find.text(r'Incluye $ 1.050.000 en inversiones y préstamos'),
      findsOneWidget,
    );

    // Liquidarlo devuelve el dinero a la cuenta de origen y lo cierra.
    await tester.tap(find.byTooltip('Inversiones y préstamos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CDT prueba'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Liquidar'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '1.050.000'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Liquidar'));
    await tester.pumpAndSettle();
    expect(find.text('Liquidar'), findsNothing);
    await scrollTo(tester, find.text('Liquidación'));
    await back(tester);
    expect(find.text('Cerradas'), findsOneWidget);
    await back(tester);
    expect(find.textContaining('Incluye'), findsNothing);
  });

  testWidgets('crea Vehículos › Moto › Gasolina, la usa y ve el total', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Categorías'));
    await tester.pumpAndSettle();

    Future<void> create(String name, {String? under}) async {
      if (under == null) {
        await tester.tap(find.byTooltip('Nueva categoría').first);
      } else {
        await scrollTo(tester, find.byTooltip('Opciones de $under').first);
        await tester.tap(find.byTooltip('Opciones de $under').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Agregar subcategoría'));
      }
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), name);
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }

    await create('Vehículos');
    await create('Moto', under: 'Vehículos');
    await create('Gasolina', under: 'Moto');
    await back(tester);

    await openForm(tester);
    await tester.enterText(find.byKey(const Key('amount')), '20.000');
    await tester.tap(find.byKey(const Key('category')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('categorySearch')), 'gaso');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vehículos › Moto › Gasolina'));
    await tester.pumpAndSettle();
    expect(find.text('Vehículos › Moto › Gasolina'), findsOneWidget);
    await save(tester);

    // Resumen: la dona y los gastos puntuales.
    expect(find.text('Distribución de gastos'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    await scrollTo(tester, find.text('Vehículos › Moto › Gasolina'));
    expect(find.text('Nuevo'), findsOneWidget); // no hubo gasto el mes pasado

    await tester.tap(find.text('Gastos'));
    await tester.pumpAndSettle();
    for (final name in ['Vehículos', 'Moto', 'Gasolina']) {
      expect(find.text(name), findsOneWidget);
    }
    // Total del mes y los 3 niveles.
    expect(find.text(r'$ 20.000'), findsNWidgets(4));
    await tester.tap(find.text('Ingresos'));
    await tester.pumpAndSettle();
    expect(find.text('Sin ingresos este mes'), findsOneWidget);

    // La próxima vez aparece en Recientes; también se elige nivel por nivel.
    await back(tester);
    await openForm(tester);
    await tester.tap(find.byKey(const Key('category')));
    await tester.pumpAndSettle();
    expect(find.text('Recientes'), findsOneWidget);
    final levels = find.byType(DropdownButtonFormField<String?>);
    await choose(tester, levels.at(0), 'Vehículos');
    expect(find.text('Solo Vehículos (sin subcategoría)'), findsOneWidget);
    await choose(tester, levels.at(1), 'Moto');
    expect(find.text('Subcategoría de segundo nivel'), findsOneWidget);
    await tester.tap(find.text('Usar esta categoría'));
    await tester.pumpAndSettle();
    expect(find.text('Vehículos › Moto'), findsOneWidget);
  });

  testWidgets('borra Repuestos con gastos y los reasigna desde el inicio', (
    tester,
  ) async {
    await db.saveCategory(name: 'Moto', kind: CategoryKind.expense);
    final moto = (await db.allCategories().get()).firstWhere(
      (c) => c.name == 'Moto',
    );
    for (final name in ['Repuestos', 'Mantenimiento']) {
      await db.saveCategory(
        name: name,
        kind: CategoryKind.expense,
        parentId: moto.id,
      );
    }
    final parts = (await db.allCategories().get()).firstWhere(
      (c) => c.name == 'Repuestos',
    );
    final cash = (await db.accountBalances().get()).first.account;
    await db.saveMovement(
      type: MovementType.expense,
      amountCents: 8000000,
      currency: Currency.cop,
      rateCents: 100,
      accountId: cash.id,
      categoryId: parts.id,
      note: 'llanta',
      occurredOn: DateTime.now(),
    );

    await start(tester);
    expect(find.textContaining('por asignar'), findsNothing);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Categorías'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byTooltip('Opciones de Repuestos').first);
    await tester.tap(find.byTooltip('Opciones de Repuestos').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('pasarán a "Por asignar"'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Borrar'));
    await tester.pumpAndSettle();
    expect(find.text('Repuestos'), findsNothing);
    expect(find.text('Por asignar'), findsNothing); // no se ofrece

    await back(tester);
    expect(find.text('1 movimiento por asignar'), findsOneWidget);
    await tab(tester, 'Movimientos');
    expect(find.text('Por asignar'), findsOneWidget); // título del gasto
    await tab(tester, 'Resumen');

    await tester.tap(find.text('1 movimiento por asignar'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('llanta'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('categorySearch')), 'mant');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Moto › Mantenimiento'));
    await tester.pumpAndSettle();
    expect(find.text('No queda nada por asignar'), findsOneWidget);

    await back(tester);
    expect(find.text('1 movimiento por asignar'), findsNothing);
    await tab(tester, 'Movimientos');
    expect(find.text('Moto › Mantenimiento'), findsOneWidget);
  });
}
