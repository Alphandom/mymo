import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymo/data/csv.dart';
import 'package:mymo/data/database.dart';
import 'package:mymo/money.dart';

void main() {
  // La prueba de respaldo abre a propósito una segunda base, en otro archivo.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late Account cash;
  late Account bank;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    final accounts = await db.select(db.accounts).get();
    cash = accounts.firstWhere((a) => a.name == 'Efectivo');
    bank = accounts.firstWhere((a) => a.name == 'Banco');
  });
  tearDown(() => db.close());

  Future<void> add(
    MovementType type,
    int cents, {
    Currency currency = Currency.cop,
    int rate = 100,
    Account? to,
    DateTime? on,
    String note = '',
  }) => db.saveMovement(
    type: type,
    amountCents: cents,
    currency: currency,
    rateCents: rate,
    accountId: cash.id,
    toAccountId: to?.id,
    occurredOn: on ?? DateTime(2026, 12, 21),
    note: note,
  );

  Future<Map<String, int>> balances() async => {
    for (final b in await db.accountBalances().get())
      b.account.name: b.balanceCents,
  };

  test('saldos con gasto, ingreso, transferencia y saldo inicial', () async {
    await db.saveAccount(id: bank.id, name: 'Banco', initialCents: 1000);
    await add(MovementType.income, 10000);
    await add(MovementType.expense, 3000);
    await add(MovementType.transfer, 2000, to: bank);
    expect(await balances(), {'Efectivo': 5000, 'Banco': 3000});
  });

  test('se puede gastar sin tener dinero: el saldo queda negativo', () async {
    await add(MovementType.expense, 500);
    expect((await balances())['Efectivo'], -500);
  });

  test('el dólar congela su valor en COP y recuerda la tasa', () async {
    await add(MovementType.expense, 1000, currency: Currency.usd, rate: 400000);
    final saved = (await db.movementViews().getSingle()).movement;
    expect(saved.copCents, 4000000);
    expect(saved.amountCents, 1000);
    expect(await db.lastRate(Currency.usd), 400000);
    expect(await db.lastRate(Currency.eur), isNull);
  });

  test('borrar es reversible y queda pendiente de sincronizar', () async {
    await add(MovementType.expense, 500);
    final id = (await db.movementViews().getSingle()).movement.id;
    await db
        .update(db.movements)
        .write(const MovementsCompanion(synced: Value(true)));

    await db.setMovementDeleted(id, deleted: true);
    expect(await db.movementViews().get(), isEmpty);
    expect((await balances())['Efectivo'], 0);
    final row = await db.select(db.movements).getSingle();
    expect(row.synced, false);

    await db.setMovementDeleted(id, deleted: false);
    expect(await db.movementViews().get(), hasLength(1));
  });

  test('editar no duplica y marca como pendiente', () async {
    await add(MovementType.expense, 500);
    final before = (await db.movementViews().getSingle()).movement;
    await db
        .update(db.movements)
        .write(const MovementsCompanion(synced: Value(true)));
    await db.saveMovement(
      id: before.id,
      type: MovementType.income,
      amountCents: 700,
      currency: Currency.cop,
      rateCents: 100,
      accountId: bank.id,
      occurredOn: before.occurredOn,
    );
    final after = (await db.movementViews().getSingle()).movement;
    expect(after.id, before.id);
    expect(after.createdAt, before.createdAt);
    expect(after.synced, false);
    expect(await balances(), {'Efectivo': 0, 'Banco': 700});
  });

  test('el filtro por mes incluye el primer y el último día', () async {
    for (final day in [
      DateTime(2026, 11, 30),
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 31),
      DateTime(2027, 1, 1),
    ]) {
      await add(MovementType.expense, 100, on: day);
    }
    final december = await db
        .movementViews(month: DateTime(2026, 12, 15))
        .get();
    expect(december.map((v) => v.movement.occurredOn), [
      DateTime(2026, 12, 31),
      DateTime(2026, 12, 1),
    ]);
  });

  test('rechaza transferencias a la misma cuenta y montos en cero', () {
    expect(add(MovementType.transfer, 100, to: cash), throwsArgumentError);
    expect(add(MovementType.transfer, 100), throwsArgumentError);
    expect(add(MovementType.expense, 0), throwsArgumentError);
  });

  test('no borra una cuenta con movimientos', () async {
    await add(MovementType.expense, 100);
    expect(await db.deleteAccount(cash.id), false);
    expect(await db.deleteAccount(bank.id), true);
    expect((await balances()).keys, ['Efectivo']);
  });

  test('al borrar su categoría, el movimiento queda por asignar', () async {
    final category = (await db.activeCategories().get()).firstWhere(
      (c) => c.name == 'Mercado',
    );
    await db.saveMovement(
      type: MovementType.expense,
      amountCents: 100,
      currency: Currency.cop,
      rateCents: 100,
      accountId: cash.id,
      categoryId: category.id,
      occurredOn: DateTime(2026),
    );
    expect(await db.deleteCategory(category.id), 1);
    final moved = (await db.movementViews().getSingle()).movement;
    expect(moved.categoryId, unassignedExpenseId);
    expect(moved.synced, false);
    expect(
      (await db.activeCategories().get()).map((c) => c.id),
      isNot(contains(category.id)),
    );
  });

  test('CSV escapa comas, comillas y saltos de línea', () async {
    await add(
      MovementType.expense,
      1299,
      currency: Currency.usd,
      rate: 412345,
      note: 'café, "grande"\ncon leche',
    );
    final csv = movementsToCsv(await db.movementViews().get());
    expect(
      csv,
      contains(
        '2026-12-21,Gasto,12.99,USD,4123.45,53563.62,Efectivo,,,'
        '"café, ""grande""\ncon leche"\r\n',
      ),
    );
  });

  test('el respaldo es una base completa y utilizable', () async {
    await add(MovementType.expense, 500);
    final dir = await Directory.systemTemp.createTemp('mymo_test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/copia.sqlite');
    await db.backupTo(file.path);

    final copy = AppDatabase(NativeDatabase(file));
    addTearDown(copy.close);
    expect(await copy.movementViews().get(), hasLength(1));
    expect(await copy.accountBalances().get(), hasLength(2));
  });
}
