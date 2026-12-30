import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymo/data/database.dart';
import 'package:mymo/ui/investments.dart';

void main() {
  // Las pruebas de migración abren bases adicionales a propósito.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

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
        maturityOn: DateTime(2027, 6, 21),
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
      maturityOn: DateTime(2027),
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

  test('liquidar un préstamo pasa el dinero a la cuenta y lo cierra', () async {
    final loan = await db.saveInvestment(
      name: 'Préstamo a Juan',
      type: InvestmentType.loan,
      counterparty: 'Juan',
      startOn: DateTime(2026),
      amountCents: 50000,
      fromAccountId: bankId,
    );
    // Juan pagó 52.000: 2.000 de intereses.
    await db.liquidateInvestment(
      loan,
      toAccountId: bankId,
      receivedCents: 52000,
      on: DateTime(2026, 2),
    );
    final closed = await balanceOf(loan);
    expect(closed.isOpen, false);
    expect(closed.investment!.closedOn, DateTime(2026, 2));
    expect(closed.balanceCents, 0);
    expect(closed.returnsCents, 2000);
    expect((await balanceOf(bankId)).balanceCents, 2000);
  });

  test('liquidar por menos del saldo registra la pérdida', () async {
    final fund = await db.saveInvestment(
      name: 'FIC',
      type: InvestmentType.fund,
      startOn: DateTime(2026),
      amountCents: 100000,
    );
    await db.liquidateInvestment(
      fund,
      toAccountId: bankId,
      receivedCents: 97000,
      on: DateTime(2026, 6),
    );
    final closed = await balanceOf(fund);
    expect(closed.balanceCents, 0);
    expect(closed.returnsCents, -3000);
    expect((await balanceOf(bankId)).balanceCents, 97000);
  });

  test('renovar deja los intereses invertidos y empieza otro plazo', () async {
    final cdt = await db.saveInvestment(
      name: 'CDT',
      type: InvestmentType.cdt,
      rateBp: 1000,
      startOn: DateTime(2026),
      maturityOn: DateTime(2026, 7),
      amountCents: 1000000,
    );
    await db.renewInvestment(
      cdt,
      on: DateTime(2026, 7),
      interestCents: 48000,
      maturityOn: DateTime(2027),
      rateBp: 950,
    );
    final b = await balanceOf(cdt);
    expect(b.balanceCents, 1048000);
    expect(b.returnsCents, 48000);
    expect(b.investment!.startOn, DateTime(2026, 7));
    expect(b.investment!.maturityOn, DateTime(2027));
    expect(b.investment!.rateBp, 950);
    expect(
      db.renewInvestment(
        cdt,
        on: DateTime(2027),
        interestCents: 0,
        maturityOn: DateTime(2027),
      ),
      throwsArgumentError,
    );
  });

  test('estima intereses del plazo actual, sin contar los ya registrados', () {
    Investment cdt({Payout payout = Payout.atMaturity}) => Investment(
      id: 'i',
      createdAt: DateTime(0),
      updatedAt: DateTime(0),
      synced: false,
      accountId: 'a',
      type: InvestmentType.cdt,
      counterparty: '',
      rateBp: 1000,
      startOn: DateTime(2026),
      maturityOn: DateTime(2027),
      payout: payout,
      note: '',
    );
    // 1.000.000 al 10 % EA por un año: 100.000 de intereses.
    final e = InvestmentEstimate(cdt(), 100000000, 0);
    expect(e.termInterest, 10000000);
    expect(e.accruedTo(DateTime(2030)), 10000000); // no pasa del vencimiento
    expect(e.suggestedReturn(DateTime(2027)), 10000000);

    // Ya se registraron 40.000: quedan 60.000, y el capital base no cambia.
    final partial = InvestmentEstimate(cdt(), 104000000, 4000000);
    expect(partial.baseCents, 100000000);
    expect(partial.pending(DateTime(2027)), 6000000);

    final monthly = InvestmentEstimate(
      cdt(payout: Payout.monthly),
      100000000,
      0,
    );
    expect(monthly.suggestedReturn(DateTime(2026, 2)), 797400); // en pesos
  });

  test('editar cambia la ficha y el nombre, no el dinero', () async {
    final cdt = await db.saveInvestment(
      name: 'CDT',
      type: InvestmentType.cdt,
      rateBp: 1000,
      maturityOn: DateTime(2026, 4),
      startOn: DateTime(2026),
      amountCents: 100000,
    );
    await db.saveInvestment(
      accountId: cdt,
      name: 'CDT renovado',
      type: InvestmentType.cdt,
      rateBp: 1100,
      maturityOn: DateTime(2026, 7),
      payout: Payout.monthly,
      note: 'Banco X',
      startOn: DateTime(2026),
    );
    final b = await balanceOf(cdt);
    expect(b.account.name, 'CDT renovado');
    expect(b.investment!.rateBp, 1100);
    expect(b.investment!.payout, Payout.monthly);
    expect(b.investment!.maturityOn, DateTime(2026, 7));
    expect(b.investment!.note, 'Banco X');
    expect(b.balanceCents, 100000);
  });

  test(
    'el pago mensual y el vencimiento solo aplican donde tienen sentido',
    () async {
      final fund = await db.saveInvestment(
        name: 'Bolsillo',
        type: InvestmentType.highYield,
        rateBp: 900,
        maturityOn: DateTime(2027),
        payout: Payout.monthly,
        startOn: DateTime(2026),
        amountCents: 100,
      );
      final i = (await balanceOf(fund)).investment!;
      expect(i.maturityOn, isNull);
      expect(i.payout, isNull);
      expect(i.rateBp, 900);

      final other = await db.saveInvestment(
        name: 'Acciones',
        type: InvestmentType.other,
        startOn: DateTime(2026),
        amountCents: 100,
      );
      expect((await balanceOf(other)).investment!.type, InvestmentType.other);
    },
  );

  test(
    'rechaza un CDT sin tasa o vencimiento, o que vence antes de empezar',
    () {
      expect(
        db.saveInvestment(
          name: 'CDT',
          type: InvestmentType.cdt,
          startOn: DateTime(2026),
          amountCents: 100,
        ),
        throwsArgumentError,
      );
      expect(
        db.saveInvestment(
          name: 'CDT',
          type: InvestmentType.cdt,
          rateBp: 1000,
          startOn: DateTime(2026),
          maturityOn: DateTime(2026),
          amountCents: 100,
        ),
        throwsArgumentError,
      );
    },
  );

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
    expect(version, 4);

    // La tabla nueva funciona sobre la base migrada.
    await old.saveInvestment(
      name: 'CDT',
      type: InvestmentType.cdt,
      rateBp: 1000,
      maturityOn: DateTime(2026, 4),
      startOn: DateTime(2026),
      amountCents: 1000,
      fromAccountId: 'a1',
    );
    expect((await old.accountBalances().get()), hasLength(2));
  });

  test('migra la versión 3: el plazo en meses pasa a fecha', () async {
    final schema = File('test/fixtures/schema_v3.sql').readAsStringSync();
    final old = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          if (raw.userVersion != 0) return;
          raw.execute(schema);
          raw.execute('''
            INSERT INTO accounts VALUES ('a1', 0, 0, NULL, 0, 'CDT', 100000);
            INSERT INTO accounts VALUES ('a2', 0, 0, NULL, 0, 'Bolsillo', 500);
            INSERT INTO investments VALUES ('i1', 0, 0, NULL, 0, 'a1', 'cdt',
              'Banco X', 1100, '2026-01-31', 1, 'monthly', NULL);
            INSERT INTO investments VALUES ('i2', 0, 0, NULL, 0, 'a2',
              'highYield', '', 900, '2026-01-01', NULL, NULL, NULL);
          ''');
        },
      ),
    );
    addTearDown(old.close);

    final investments = {
      for (final b in await old.accountBalances().get())
        b.account.name: b.investment!,
    };
    // 31 de enero + 1 mes = 28 de febrero, como lo calculaba la app.
    expect(investments['CDT']!.maturityOn, DateTime(2026, 2, 28));
    expect(investments['CDT']!.payout, Payout.monthly);
    expect(investments['CDT']!.counterparty, 'Banco X');
    expect(investments['CDT']!.note, '');
    expect(investments['Bolsillo']!.maturityOn, isNull);

    final columns = await old
        .customSelect('PRAGMA table_info(investments)')
        .map((r) => r.read<String>('name'))
        .get();
    expect(columns, isNot(contains('term_months')));
    expect(columns, containsAll(['maturity_on', 'note']));

    // Misma tabla que en una base nueva.
    Future<String> tableSql(AppDatabase d) => d
        .customSelect(
          "SELECT sql FROM sqlite_master WHERE name = 'investments'",
        )
        .map((r) => r.read<String>('sql'))
        .getSingle();
    expect(await tableSql(old), await tableSql(db));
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
