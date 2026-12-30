import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymo/data/category_tree.dart';
import 'package:mymo/data/csv.dart';
import 'package:mymo/data/database.dart';
import 'package:mymo/money.dart';

void main() {
  // Las pruebas de migración abren bases adicionales a propósito.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late String cashId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    cashId = (await db.select(db.accounts).get()).first.id;
  });
  tearDown(() => db.close());

  Future<String> add(String name, {String? parent}) async {
    await db.saveCategory(
      name: name,
      kind: CategoryKind.expense,
      parentId: parent,
    );
    return (await db.allCategories().get()).lastWhere((c) => c.name == name).id;
  }

  Future<void> spend(int cents, String categoryId, DateTime day) =>
      db.saveMovement(
        type: MovementType.expense,
        amountCents: cents,
        currency: Currency.cop,
        rateCents: 100,
        accountId: cashId,
        categoryId: categoryId,
        occurredOn: day,
      );

  Future<CategoryTree> tree() async =>
      CategoryTree(await db.allCategories().get());

  test('tres niveles: Transporte › Moto › Gasolina', () async {
    final transport = await add('Transporte');
    final moto = await add('Moto', parent: transport);
    await add('Carro', parent: transport);
    final fuel = await add('Gasolina', parent: moto);
    await add('Parqueadero', parent: moto);

    final t = await tree();
    expect(t.path(fuel), 'Transporte › Moto › Gasolina');
    expect(t.children(moto).map((c) => c.name), ['Gasolina', 'Parqueadero']);
    final flat = [
      for (final (c, depth) in t.flatten(CategoryKind.expense))
        if (t.lineage(c.id).first.id == transport) '${'-' * depth}${c.name}',
    ];
    expect(flat, [
      'Transporte',
      '-Carro',
      '-Moto',
      '--Gasolina',
      '--Parqueadero',
    ]);
  });

  test('una subcategoría hereda el tipo de su madre', () async {
    final salary = (await db.allCategories().get()).firstWhere(
      (c) => c.name == 'Salario',
    );
    await db.saveCategory(
      name: 'Bonos',
      kind: CategoryKind.expense, // se ignora
      parentId: salary.id,
    );
    final bonus = (await db.allCategories().get()).firstWhere(
      (c) => c.name == 'Bonos',
    );
    expect(bonus.kind, CategoryKind.income);
  });

  test('los totales del mes suben de hija a madre', () async {
    final transport = await add('Transporte');
    final moto = await add('Moto', parent: transport);
    final fuel = await add('Gasolina', parent: moto);
    final parts = await add('Repuestos', parent: moto);
    final bus = await add('Bus', parent: transport);

    await spend(50000, fuel, DateTime(2026, 11, 3));
    await spend(200000, parts, DateTime(2026, 11, 20));
    await spend(10000, bus, DateTime(2026, 11, 21));
    await spend(40000, fuel, DateTime(2026, 12, 2));

    Future<Map<String, int>> month(int m) async {
      final rows = await db
          .categoryTotals(DateTime(2026, m), MovementType.expense)
          .get();
      return (await tree()).rollUp({for (final (id, c) in rows) id!: c});
    }

    final november = await month(11);
    expect(november[transport], 260000);
    expect(november[moto], 250000);
    expect(november[parts], 200000);

    // En diciembre no hubo repuestos: no aparece.
    final december = await month(12);
    expect(december[transport], 40000);
    expect(december.containsKey(parts), false);
  });

  test(
    'borrar una categoría borra sus subcategorías, no las vecinas',
    () async {
      final transport = await add('Transporte');
      final moto = await add('Moto', parent: transport);
      final fuel = await add('Gasolina', parent: moto);
      final car = await add('Carro', parent: transport);
      await spend(100, fuel, DateTime(2026, 12));
      await spend(300, car, DateTime(2026, 12, 2));

      // El gasto de Gasolina (nieta de Transporte) se mueve; el de Carro no.
      expect(await db.deleteCategory(moto), 1);
      final active = {for (final c in await db.activeCategories().get()) c.id};
      expect(active.containsAll([transport, car]), true);
      expect(active.intersection({moto, fuel}), isEmpty);

      final byCategory = {
        for (final v in await db.movementViews().get())
          v.movement.amountCents: v.movement.categoryId,
      };
      expect(byCategory, {100: unassignedExpenseId, 300: car});
    },
  );

  test('por asignar: se reasigna y deja de aparecer', () async {
    final moto = await add('Moto');
    final parts = await add('Repuestos', parent: moto);
    final maintenance = await add('Mantenimiento', parent: moto);
    await spend(80000, parts, DateTime(2026, 11, 5));
    await spend(20000, parts, DateTime(2026, 11, 9));
    expect(await db.countMovementsInBranch(moto), 2);

    expect(await db.deleteCategory(parts), 2);
    final pending = await db.movementViews(categoryIds: unassignedIds).get();
    expect(pending, hasLength(2));
    expect(pending.first.category?.name, 'Por asignar');

    await db.assignCategory(pending.first.movement.id, maintenance);
    await db.assignCategory(pending.last.movement.id, maintenance);
    expect(await db.movementViews(categoryIds: unassignedIds).get(), isEmpty);

    final november = await db
        .categoryTotals(DateTime(2026, 11), MovementType.expense)
        .get();
    expect(november, [(maintenance, 100000)]);
  });

  test('un ingreso va a "Por asignar" de ingresos', () async {
    await db.saveCategory(name: 'Freelance', kind: CategoryKind.income);
    final freelance = (await db.allCategories().get()).firstWhere(
      (c) => c.name == 'Freelance',
    );
    await db.saveMovement(
      type: MovementType.income,
      amountCents: 500,
      currency: Currency.cop,
      rateCents: 100,
      accountId: cashId,
      categoryId: freelance.id,
      occurredOn: DateTime(2026, 12),
    );
    await db.deleteCategory(freelance.id);
    expect(
      (await db.movementViews().getSingle()).movement.categoryId,
      unassignedIncomeId,
    );
  });

  test('las categorías del sistema no se borran ni se ofrecen', () async {
    expect(() => db.deleteCategory(unassignedExpenseId), throwsArgumentError);
    expect(() => db.deleteCategory(returnsCategoryId), throwsArgumentError);
    final offered = (await tree())
        .flatten(CategoryKind.expense)
        .map((e) => e.$1.id);
    expect(offered, isNot(contains(unassignedExpenseId)));
  });

  test('recientes: primero la última usada', () async {
    final a = await add('A');
    final b = await add('B');
    await spend(100, a, DateTime(2026, 11));
    await spend(100, b, DateTime(2026, 12));
    expect(await db.recentCategoryIds(), [b, a]);
  });

  test('el CSV usa la ruta completa', () async {
    final transport = await add('Transporte');
    final bus = await add('Bus', parent: transport);
    await spend(2900, bus, DateTime(2026, 12, 1));
    final csv = movementsToCsv(await db.movementViews().get(), await tree());
    expect(csv, contains(',Transporte › Bus,'));
  });

  test('un ciclo en los datos no cuelga la app', () {
    Category c(String id, String parent) => Category(
      id: id,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      synced: false,
      name: id,
      kind: CategoryKind.expense,
      parentId: parent,
    );
    final t = CategoryTree([c('a', 'b'), c('b', 'a')]);
    expect(t.path('a'), 'b › a');
    expect(t.rollUp({'a': 1}), {'b': 1, 'a': 1});
  });

  test('migra la versión 2 sin perder datos', () async {
    final schema = File('test/fixtures/schema_v2.sql').readAsStringSync();
    final old = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          if (raw.userVersion != 0) return;
          raw.execute(schema);
          raw.execute('''
            INSERT INTO accounts VALUES ('a1', 0, 0, NULL, 0, 'Efectivo', 0);
            INSERT INTO categories VALUES ('c1', 0, 0, NULL, 0, 'Transporte', 'expense');
            INSERT INTO movements VALUES ('m1', 0, 0, NULL, 0, 'expense',
              5000, 'cop', 100, 5000, 'a1', NULL, 'c1', '', '2026-12-20');
            INSERT INTO investments VALUES ('i1', 0, 0, NULL, 0, 'a1', 'cdt',
              'Banco', 1100, '2026-12-01', 6, 'atMaturity', NULL);
          ''');
        },
      ),
    );
    addTearDown(old.close);

    final transport = (await old.allCategories().get()).firstWhere(
      (c) => c.id == 'c1',
    );
    expect(transport.parentId, isNull);
    // Las categorías del sistema existen también en bases migradas.
    expect(
      (await old.allCategories().get()).map((c) => c.id),
      containsAll(unassignedIds),
    );
    expect(
      (await old.movementViews().getSingle()).category?.name,
      'Transporte',
    );
    expect((await old.accountBalances().get()).single.investment?.rateBp, 1100);

    await old.saveCategory(
      name: 'Moto',
      kind: CategoryKind.expense,
      parentId: 'c1',
    );
    final t = CategoryTree(await old.allCategories().get());
    final moto = t.byId.values.firstWhere((c) => c.name == 'Moto');
    expect(t.path(moto.id), 'Transporte › Moto');
  });
}
