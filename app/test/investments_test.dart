import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymo/data/database.dart';

void main() {
  late AppDatabase db;
  late String bankId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    bankId = (await db.select(db.accounts).get())
        .firstWhere((a) => a.name == 'Banco')
        .id;
  });
  tearDown(() => db.close());

  Future<AccountBalance> balanceOf(String id) async =>
      (await db.accountBalances().get()).firstWhere((b) => b.account.id == id);

  test(
    'abrir un CDT desde el banco es una transferencia, no un gasto',
    () async {
      final cdt = await db.saveInvestment(
        name: 'CDT 6 meses',
        type: InvestmentType.cdt,
        counterparty: 'Banco X',
        rateBp: 1150,
        termMonths: 6,
        startOn: DateTime(2026, 12, 23),
        amountCents: 1000000000,
        fromAccountId: bankId,
      );
      expect((await balanceOf(bankId)).balanceCents, -1000000000);
      final investment = await balanceOf(cdt);
      expect(investment.balanceCents, 1000000000);
      expect(investment.principalCents, 1000000000);
      expect(investment.investment!.payout, Payout.atMaturity);
      expect(investment.investment!.counterparty, 'Banco X');

      final opening = (await db.movementViews(accountId: cdt).getSingle());
      expect(opening.movement.type, MovementType.transfer);
      // El total no cambia: el dinero solo se movió.
      final total = (await db.accountBalances().get()).fold(
        0,
        (sum, b) => sum + b.balanceCents,
      );
      expect(total, 0);
    },
  );

  test('los intereses suben el saldo como rendimiento', () async {
    final cdt = await db.saveInvestment(
      name: 'CDT',
      type: InvestmentType.cdt,
      rateBp: 1200,
      termMonths: 12,
      startOn: DateTime(2026),
      amountCents: 100000,
    );
    await db.recordReturn(cdt, 12000, DateTime(2027));
    final b = await balanceOf(cdt);
    expect(b.balanceCents, 112000);
    expect(b.returnsCents, 12000);
    expect(b.principalCents, 100000);
    final income = (await db.movementViews(accountId: cdt).getSingle());
    expect(income.category?.id, returnsCategoryId);
  });

  test('un fondo puede perder valor', () async {
    final fund = await db.saveInvestment(
      name: 'FIC',
      type: InvestmentType.fund,
      rateBp: 900, // un fondo no tiene tasa: se ignora
      startOn: DateTime(2026),
      amountCents: 100000,
    );
    await db.recordReturn(fund, -2500, DateTime(2026, 6));
    final b = await balanceOf(fund);
    expect(b.balanceCents, 97500);
    expect(b.returnsCents, -2500);
    expect(b.investment!.rateBp, isNull);
  });

  test('solo se cierra con saldo en cero', () async {
    final loan = await db.saveInvestment(
      name: 'Préstamo a Juan',
      type: InvestmentType.loan,
      counterparty: 'Juan',
      startOn: DateTime(2026),
      amountCents: 50000,
      fromAccountId: bankId,
    );
    expect(await db.closeInvestment(loan, DateTime(2026, 2)), false);
    expect((await balanceOf(loan)).isOpen, true);

    await db.saveMovement(
      type: MovementType.transfer,
      amountCents: 50000,
      currency: .cop,
      rateCents: 100,
      accountId: loan,
      toAccountId: bankId,
      occurredOn: DateTime(2026, 2),
    );
    expect(await db.closeInvestment(loan, DateTime(2026, 2)), true);
    final closed = await balanceOf(loan);
    expect(closed.isOpen, false);
    expect(closed.investment!.closedOn, DateTime(2026, 2));
  });

  test('editar cambia la ficha y el nombre, no el dinero', () async {
    final cdt = await db.saveInvestment(
      name: 'CDT',
      type: InvestmentType.cdt,
      rateBp: 1000,
      termMonths: 3,
      startOn: DateTime(2026),
      amountCents: 100000,
    );
    await db.saveInvestment(
      accountId: cdt,
      name: 'CDT renovado',
      type: InvestmentType.cdt,
      rateBp: 1100,
      termMonths: 6,
      payout: Payout.monthly,
      startOn: DateTime(2026),
    );
    final b = await balanceOf(cdt);
    expect(b.account.name, 'CDT renovado');
    expect(b.investment!.rateBp, 1100);
    expect(b.investment!.payout, Payout.monthly);
    expect(b.balanceCents, 100000);
  });

  test('rechaza un CDT sin tasa o plazo', () {
    expect(
      db.saveInvestment(
        name: 'CDT',
        type: InvestmentType.cdt,
        startOn: DateTime(2026),
        amountCents: 100,
      ),
      throwsArgumentError,
    );
  });

  test('migra una base de la versión 1 sin perder datos', () async {
    final schema = File('test/fixtures/schema_v1.sql').readAsStringSync();
    final old = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          // Solo la primera vez: crea la base tal como la dejó la versión 1.
          if (raw.userVersion != 0) return;
          raw.execute(schema);
          raw.execute('''
            INSERT INTO accounts VALUES ('a1', 0, 0, NULL, 0, 'Efectivo', 5000);
            INSERT INTO categories VALUES ('c1', 0, 0, NULL, 0, 'Mercado', 'expense');
            INSERT INTO movements VALUES ('m1', 0, 0, NULL, 0, 'expense',
              1200, 'cop', 100, 1200, 'a1', NULL, 'c1', 'pan', '2026-12-20');
          ''');
        },
      ),
    );
    addTearDown(old.close);

    final balances = await old.accountBalances().get();
    expect(balances.single.account.name, 'Efectivo');
    expect(balances.single.balanceCents, 3800);
    expect(balances.single.isInvestment, false);
    final movement = await old.movementViews().getSingle();
    expect(movement.category?.name, 'Mercado');
    expect(movement.movement.note, 'pan');

    final categories = await old.activeCategories().get();
    expect(categories.map((c) => c.id), contains(returnsCategoryId));
    final version = await old
        .customSelect('PRAGMA user_version')
        .map((r) => r.read<int>('user_version'))
        .getSingle();
    expect(version, 2);

    // La tabla nueva funciona sobre la base migrada.
    await old.saveInvestment(
      name: 'CDT',
      type: InvestmentType.cdt,
      rateBp: 1000,
      termMonths: 3,
      startOn: DateTime(2026),
      amountCents: 1000,
      fromAccountId: 'a1',
    );
    expect((await old.accountBalances().get()), hasLength(2));
  });

  test('una base nueva queda igual a una migrada', () async {
    final fresh = await db
        .customSelect(
          "SELECT sql FROM sqlite_master WHERE name = 'investments'",
        )
        .map((r) => r.read<String>('sql'))
        .getSingle();
    expect(fresh, contains('"account_id" TEXT NOT NULL UNIQUE'));
    expect(
      (await db.activeCategories().get()).where(
        (c) => c.id == returnsCategoryId,
      ),
      hasLength(1),
    );
  });
}
