import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../finance.dart';
import '../money.dart';

part 'database.g.dart';

const _uuid = Uuid();

enum MovementType { expense, income, transfer }

enum CategoryKind { expense, income }

enum InvestmentType {
  cdt,
  highYield,
  fund,
  other,
  loan;

  bool get isLoan => this == loan;

  /// Los que tienen fecha de vencimiento (en "Otro" y préstamos es opcional).
  bool get hasMaturity => this == cdt || this == other || this == loan;

  /// Un fondo no tiene tasa: su valor sube o baja.
  bool get hasRate => this != fund;
}

enum Payout { atMaturity, monthly }

/// Categoría fija para intereses y rendimientos.
const returnsCategoryId = 'rendimientos';

/// Categorías fijas "Por asignar": reciben los movimientos de una categoría
/// borrada hasta que se reasignen. No se ofrecen al registrar.
const unassignedExpenseId = 'por-asignar-gasto';
const unassignedIncomeId = 'por-asignar-ingreso';
const unassignedIds = {unassignedExpenseId, unassignedIncomeId};

String unassignedIdFor(CategoryKind kind) =>
    kind == CategoryKind.income ? unassignedIncomeId : unassignedExpenseId;

/// Instantes en milisegundos UTC: ordenables y sin zona horaria.
class EpochMillis extends TypeConverter<DateTime, int> {
  const EpochMillis();

  @override
  DateTime fromSql(int fromDb) =>
      DateTime.fromMillisecondsSinceEpoch(fromDb, isUtc: true);

  @override
  int toSql(DateTime value) => value.millisecondsSinceEpoch;
}

/// Día de calendario como "2026-12-21", para que la fecha de una compra no
/// cambie al viajar a otra zona horaria.
class CalendarDay extends TypeConverter<DateTime, String> {
  const CalendarDay();

  @override
  DateTime fromSql(String fromDb) => DateTime.parse(fromDb);

  @override
  String toSql(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}

/// Columnas que necesita la sincronización con el servidor (fase 2).
/// Nada se borra físicamente: [deletedAt] marca el borrado.
mixin SyncColumns on Table {
  TextColumn get id => text().clientDefault(() => _uuid.v4())();
  IntColumn get createdAt => integer()
      .map(const EpochMillis())
      .clientDefault(() => DateTime.now().millisecondsSinceEpoch)();
  IntColumn get updatedAt => integer()
      .map(const EpochMillis())
      .clientDefault(() => DateTime.now().millisecondsSinceEpoch)();
  IntColumn get deletedAt => integer().map(const EpochMillis()).nullable()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Las cuentas se llevan en COP.
@DataClassName('Account')
class Accounts extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 60)();
  IntColumn get initialCents => integer().withDefault(const Constant(0))();
}

@DataClassName('Category')
class Categories extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 60)();
  TextColumn get kind => textEnum<CategoryKind>()();

  /// Categoría madre; null en las de primer nivel. Las subcategorías heredan
  /// el tipo (gasto o ingreso) de su madre.
  TextColumn get parentId => text().nullable().references(Categories, #id)();
}

@DataClassName('Movement')
@TableIndex(name: 'movements_occurred_on', columns: {#occurredOn})
class Movements extends Table with SyncColumns {
  TextColumn get type => textEnum<MovementType>()();

  /// Monto en centavos de [currency], siempre positivo.
  IntColumn get amountCents => integer()();
  TextColumn get currency => textEnum<Currency>()();

  /// Centavos de COP por unidad de [currency] ese día (100 para COP).
  IntColumn get rateCents => integer()();

  /// Valor en COP congelado con la tasa de ese día.
  IntColumn get copCents => integer()();

  TextColumn get accountId => text().references(Accounts, #id)();

  /// Cuenta destino; solo en transferencias.
  TextColumn get toAccountId => text().nullable().references(Accounts, #id)();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get occurredOn => text().map(const CalendarDay())();
}

/// Ficha de una inversión o préstamo. El dinero vive en una cuenta propia
/// ([accountId]): abrirla es una transferencia y los intereses son ingresos.
@DataClassName('Investment')
class Investments extends Table with SyncColumns {
  TextColumn get accountId => text().references(Accounts, #id).unique()();
  TextColumn get type => textEnum<InvestmentType>()();

  /// Banco, entidad o persona.
  TextColumn get counterparty => text().withDefault(const Constant(''))();

  /// Tasa efectiva anual en centésimas de punto (12,5 % → 1250).
  IntColumn get rateBp => integer().nullable()();

  /// Inicio del plazo actual: cambia al renovar.
  TextColumn get startOn => text().map(const CalendarDay())();
  TextColumn get maturityOn => text().map(const CalendarDay()).nullable()();

  /// Solo en CDT.
  TextColumn get payout => textEnum<Payout>().nullable()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get closedOn => text().map(const CalendarDay()).nullable()();
}

/// Tablas que se sincronizan, en orden: cada una solo apunta a las anteriores.
const syncTables = ['accounts', 'categories', 'investments', 'movements'];

class MovementView {
  const MovementView(
    this.movement,
    this.account,
    this.toAccount,
    this.category,
  );

  final Movement movement;
  final Account account;
  final Account? toAccount;
  final Category? category;
}

class AccountBalance {
  const AccountBalance(
    this.account,
    this.balanceCents, {
    this.returnsCents = 0,
    this.investment,
  });

  final Account account;
  final int balanceCents;

  /// Ingresos menos gastos registrados en la cuenta: en una inversión, sus
  /// rendimientos.
  final int returnsCents;
  final Investment? investment;

  bool get isInvestment => investment != null;
  bool get isOpen => investment?.closedOn == null;

  /// Lo que se aportó: el saldo sin los rendimientos.
  int get principalCents => balanceCents - returnsCents;
}

@DriftDatabase(tables: [Accounts, Categories, Movements, Investments])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 4;

  /// Cada cambio de tablas sube [schemaVersion] y agrega su paso en
  /// onUpgrade, para que la base del celular se transforme sin perder datos.

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _seed();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(investments);
        await _seedReturnsCategory();
      }
      if (from < 3) {
        await m.addColumn(categories, categories.parentId);
      }
      // Antes de la 2 la tabla se acaba de crear ya con la forma nueva.
      if (from >= 2 && from < 4) await _migrateTermToMaturity(m);
    },
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // Idempotente: asegura las categorías del sistema en bases de cualquier
      // versión, sin depender de una migración.
      await _seedSystemCategories();
    },
  );

  /// v4: el plazo en meses pasa a ser una fecha de vencimiento, y se agrega
  /// la nota.
  Future<void> _migrateTermToMaturity(Migrator m) async {
    await m.addColumn(investments, investments.maturityOn);
    await m.addColumn(investments, investments.note);
    const day = CalendarDay();
    final rows = await customSelect(
      'SELECT id, start_on, term_months FROM investments '
      'WHERE term_months IS NOT NULL',
    ).get();
    for (final row in rows) {
      final maturity = addMonths(
        day.fromSql(row.read<String>('start_on')),
        row.read<int>('term_months'),
      );
      await customStatement(
        'UPDATE investments SET maturity_on = ? WHERE id = ?',
        [day.toSql(maturity), row.read<String>('id')],
      );
    }
    // Reconstruye la tabla sin la columna vieja term_months.
    await m.alterTable(TableMigration(investments));
  }

  Future<void> _seed() async {
    const expense = [
      'Mercado',
      'Restaurantes',
      'Transporte',
      'Vivienda',
      'Servicios',
      'Salud',
      'Entretenimiento',
      'Ropa',
      'Educación',
      'Viajes',
      'Otros gastos',
    ];
    const income = ['Salario', 'Ventas', 'Otros ingresos'];
    await batch((b) {
      b.insertAll(accounts, [
        AccountsCompanion.insert(name: 'Efectivo'),
        AccountsCompanion.insert(name: 'Banco'),
      ]);
      b.insertAll(categories, [
        for (final name in expense)
          CategoriesCompanion.insert(name: name, kind: CategoryKind.expense),
        for (final name in income)
          CategoriesCompanion.insert(name: name, kind: CategoryKind.income),
      ]);
    });
    await _seedReturnsCategory();
  }

  Future<void> _seedSystemCategories() async {
    for (final (id, kind) in [
      (unassignedExpenseId, CategoryKind.expense),
      (unassignedIncomeId, CategoryKind.income),
    ]) {
      await into(categories).insert(
        CategoriesCompanion.insert(
          id: Value(id),
          name: 'Por asignar',
          kind: kind,
        ),
        mode: InsertMode.insertOrIgnore,
      );
    }
  }

  Future<void> _seedReturnsCategory() => into(categories).insert(
    CategoriesCompanion.insert(
      id: const Value(returnsCategoryId),
      name: 'Rendimientos',
      kind: CategoryKind.income,
    ),
    mode: InsertMode.insertOrIgnore,
  );

  // --- Movimientos ---

  /// Crea el movimiento, o lo actualiza si llega [id].
  Future<void> saveMovement({
    String? id,
    required MovementType type,
    required int amountCents,
    required Currency currency,
    required int rateCents,
    required String accountId,
    String? toAccountId,
    String? categoryId,
    String note = '',
    required DateTime occurredOn,
  }) async {
    final isTransfer = type == MovementType.transfer;
    final rate = currency == Currency.cop ? 100 : rateCents;
    if (amountCents <= 0 || rate <= 0) {
      throw ArgumentError('El monto y la tasa deben ser mayores que cero');
    }
    if (isTransfer && (toAccountId == null || toAccountId == accountId)) {
      throw ArgumentError('La transferencia necesita dos cuentas distintas');
    }
    final copCents = toCopCents(amountCents, rate);
    if (copCents == null || copCents == 0) {
      throw ArgumentError('El valor en COP está fuera de rango');
    }

    final row = MovementsCompanion(
      type: Value(type),
      amountCents: Value(amountCents),
      currency: Value(currency),
      rateCents: Value(rate),
      copCents: Value(copCents),
      accountId: Value(accountId),
      toAccountId: Value(isTransfer ? toAccountId : null),
      categoryId: Value(isTransfer ? null : categoryId),
      note: Value(note.trim()),
      occurredOn: Value(occurredOn),
    );
    if (id == null) {
      await into(movements).insert(row);
    } else {
      await (update(movements)..where((m) => m.id.equals(id))).write(
        row.copyWith(
          updatedAt: Value(DateTime.now()),
          synced: const Value(false),
        ),
      );
    }
  }

  Future<void> setMovementDeleted(String id, {required bool deleted}) {
    final now = DateTime.now();
    return (update(movements)..where((m) => m.id.equals(id))).write(
      MovementsCompanion(
        deletedAt: Value(deleted ? now : null),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
  }

  /// Movimientos del mes de [month], o todos si es null; recientes primero.
  Selectable<MovementView> movementViews({
    DateTime? month,
    String? accountId,
    Set<String>? categoryIds,
  }) {
    final from = alias(accounts, 'from_account');
    final to = alias(accounts, 'to_account');
    final query =
        select(movements).join([
            innerJoin(from, from.id.equalsExp(movements.accountId)),
            leftOuterJoin(to, to.id.equalsExp(movements.toAccountId)),
            leftOuterJoin(
              categories,
              categories.id.equalsExp(movements.categoryId),
            ),
          ])
          ..where(movements.deletedAt.isNull())
          ..orderBy([
            OrderingTerm.desc(movements.occurredOn),
            OrderingTerm.desc(movements.createdAt),
          ]);
    if (categoryIds != null) {
      query.where(movements.categoryId.isIn(categoryIds));
    }
    if (accountId != null) {
      query.where(
        movements.accountId.equals(accountId) |
            movements.toAccountId.equals(accountId),
      );
    }
    if (month != null) {
      const day = CalendarDay();
      query.where(
        movements.occurredOn.isBetweenValues(
          day.toSql(DateTime(month.year, month.month)),
          day.toSql(DateTime(month.year, month.month + 1, 0)),
        ),
      );
    }
    return query.map(
      (row) => MovementView(
        row.readTable(movements),
        row.readTable(from),
        row.readTableOrNull(to),
        row.readTableOrNull(categories),
      ),
    );
  }

  /// Última tasa usada para [currency], para sugerirla en el formulario.
  Future<int?> lastRate(Currency currency) async {
    final row =
        await (select(movements)
              ..where(
                (m) => m.currency.equalsValue(currency) & m.deletedAt.isNull(),
              )
              ..orderBy([(m) => OrderingTerm.desc(m.updatedAt)])
              ..limit(1))
            .getSingleOrNull();
    return row?.rateCents;
  }

  // --- Cuentas ---

  Selectable<AccountBalance> accountBalances() {
    // Columnas de la ficha con prefijo "i.", para leerlas aparte de la cuenta.
    final investmentColumns = [
      for (final c in investments.$columns) 'i."${c.name}" AS "i.${c.name}"',
    ].join(', ');
    return customSelect(
      '''
      SELECT a.*, $investmentColumns,
        a.initial_cents + COALESCE((
          SELECT SUM(CASE
            WHEN m.type = 'income' OR m.to_account_id = a.id THEN m.cop_cents
            ELSE -m.cop_cents END)
          FROM movements m
          WHERE m.deleted_at IS NULL
            AND (m.account_id = a.id OR m.to_account_id = a.id)
        ), 0) AS balance,
        COALESCE((
          SELECT SUM(CASE m.type
            WHEN 'income' THEN m.cop_cents
            WHEN 'expense' THEN -m.cop_cents
            ELSE 0 END)
          FROM movements m
          WHERE m.deleted_at IS NULL AND m.account_id = a.id
        ), 0) AS returns
      FROM accounts a
      LEFT JOIN investments i ON i.account_id = a.id AND i.deleted_at IS NULL
      WHERE a.deleted_at IS NULL
      ORDER BY a.created_at, a.name
      ''',
      readsFrom: {accounts, movements, investments},
    ).map(
      (row) => AccountBalance(
        accounts.map(row.data),
        row.read<int>('balance'),
        returnsCents: row.read<int>('returns'),
        investment: row.data['i.id'] == null
            ? null
            : investments.map(row.data, tablePrefix: 'i'),
      ),
    );
  }

  Future<void> saveAccount({
    String? id,
    required String name,
    required int initialCents,
  }) async {
    final row = AccountsCompanion(
      name: Value(name.trim()),
      initialCents: Value(initialCents),
    );
    if (id == null) {
      await into(accounts).insert(row);
    } else {
      await (update(accounts)..where((a) => a.id.equals(id))).write(
        row.copyWith(
          updatedAt: Value(DateTime.now()),
          synced: const Value(false),
        ),
      );
    }
  }

  /// Borra la cuenta solo si no tiene movimientos; devuelve si la borró.
  Future<bool> deleteAccount(String id) => transaction(() async {
    final used =
        await (select(movements)
              ..where(
                (m) =>
                    m.deletedAt.isNull() &
                    (m.accountId.equals(id) | m.toAccountId.equals(id)),
              )
              ..limit(1))
            .getSingleOrNull();
    if (used != null) return false;
    final now = DateTime.now();
    await (update(accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    return true;
  });

  // --- Categorías ---

  Selectable<Category> activeCategories() => select(categories)
    ..where((c) => c.deletedAt.isNull())
    ..orderBy([(c) => OrderingTerm.asc(c.name)]);

  /// Todas las categorías, también las borradas: los movimientos viejos las
  /// siguen nombrando.
  Selectable<Category> allCategories() => select(categories);

  /// Crea una categoría (subcategoría de [parentId] si se pasa) o renombra la
  /// que tenga [id].
  Future<void> saveCategory({
    String? id,
    required String name,
    required CategoryKind kind,
    String? parentId,
  }) async {
    if (name.trim().isEmpty) throw ArgumentError('Escribe un nombre');
    final now = DateTime.now();
    if (id != null) {
      await (update(categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          name: Value(name.trim()),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
      return;
    }
    var effectiveKind = kind;
    if (parentId != null) {
      final parent = await (select(
        categories,
      )..where((c) => c.id.equals(parentId))).getSingle();
      effectiveKind = parent.kind;
    }
    await into(categories).insert(
      CategoriesCompanion.insert(
        name: name.trim(),
        kind: effectiveKind,
        parentId: Value(parentId),
      ),
    );
  }

  /// Borra la categoría y todas sus subcategorías. Los movimientos viejos las
  /// conservan.
  ///
  /// Sus movimientos pasan a "Por asignar" para que se reasignen a mano.
  /// Devuelve cuántos movimientos se movieron.
  Future<int> deleteCategory(String id) {
    if (unassignedIds.contains(id) || id == returnsCategoryId) {
      throw ArgumentError('Esta categoría es del sistema');
    }
    return transaction(() async {
      final category = await (select(
        categories,
      )..where((c) => c.id.equals(id))).getSingle();
      final now = DateTime.now().millisecondsSinceEpoch;
      final moved = await customUpdate(
        '''
        WITH RECURSIVE $_branch
        UPDATE movements SET category_id = ?2, updated_at = ?3, synced = 0
        WHERE category_id IN branch AND deleted_at IS NULL
        ''',
        variables: [
          Variable.withString(id),
          Variable.withString(unassignedIdFor(category.kind)),
          Variable.withInt(now),
        ],
        updates: {movements},
        updateKind: UpdateKind.update,
      );
      await customUpdate(
        '''
        WITH RECURSIVE $_branch
        UPDATE categories SET deleted_at = ?2, updated_at = ?2, synced = 0
        WHERE id IN branch AND deleted_at IS NULL
        ''',
        variables: [Variable.withString(id), Variable.withInt(now)],
        updates: {categories},
        updateKind: UpdateKind.update,
      );
      return moved;
    });
  }

  /// La categoría ?1 y todas sus descendientes, como tabla `branch`.
  static const _branch = '''
    branch(id) AS (
      SELECT ?1
      UNION SELECT c.id FROM categories c JOIN branch ON c.parent_id = branch.id
    )''';

  /// Movimientos activos en la categoría [id] o en sus descendientes.
  Future<int> countMovementsInBranch(String id) => customSelect(
    '''
    WITH RECURSIVE $_branch
    SELECT COUNT(*) AS n FROM movements
    WHERE category_id IN branch AND deleted_at IS NULL
    ''',
    variables: [Variable.withString(id)],
    readsFrom: {movements, categories},
  ).map((r) => r.read<int>('n')).getSingle();

  /// Asigna la categoría [categoryId] (o ninguna) a un movimiento.
  Future<void> assignCategory(String movementId, String? categoryId) =>
      (update(movements)..where((m) => m.id.equals(movementId))).write(
        MovementsCompanion(
          categoryId: Value(categoryId),
          updatedAt: Value(DateTime.now()),
          synced: const Value(false),
        ),
      );

  /// Ids de las categorías usadas más recientemente, de la más nueva a la
  /// más vieja.
  Future<List<String>> recentCategoryIds({int limit = 8}) => customSelect(
    '''
    SELECT category_id FROM movements
    WHERE deleted_at IS NULL AND category_id IS NOT NULL
    GROUP BY category_id
    ORDER BY MAX(occurred_on) DESC, MAX(created_at) DESC
    LIMIT ?
    ''',
    variables: [Variable.withInt(limit)],
    readsFrom: {movements},
  ).map((r) => r.read<String>('category_id')).get();

  /// Total en COP por categoría (null = sin categoría) de los movimientos de
  /// [type] en el mes de [month].
  Selectable<(String?, int)> categoryTotals(DateTime month, MovementType type) {
    const day = CalendarDay();
    return customSelect(
      '''
      SELECT category_id, SUM(cop_cents) AS total FROM movements
      WHERE deleted_at IS NULL AND type = ? AND occurred_on BETWEEN ? AND ?
      GROUP BY category_id
      ''',
      variables: [
        Variable.withString(type.name),
        Variable.withString(day.toSql(DateTime(month.year, month.month))),
        Variable.withString(
          day.toSql(DateTime(month.year, month.month + 1, 0)),
        ),
      ],
      readsFrom: {movements},
    ).map((r) => (r.readNullable<String>('category_id'), r.read<int>('total')));
  }

  // --- Inversiones y préstamos ---

  /// Crea la inversión con su cuenta, o la edita si llega [accountId].
  ///
  /// Al crearla, [amountCents] sale de [fromAccountId] como transferencia; si
  /// [fromAccountId] es null, se toma como dinero que ya estaba invertido.
  Future<String> saveInvestment({
    String? accountId,
    required String name,
    required InvestmentType type,
    String counterparty = '',
    int? rateBp,
    required DateTime startOn,
    DateTime? maturityOn,
    Payout? payout,
    String note = '',
    int amountCents = 0,
    String? fromAccountId,
  }) => transaction(() async {
    if (name.trim().isEmpty) throw ArgumentError('Escribe un nombre');
    if (rateBp != null && (rateBp < 0 || rateBp > 100000)) {
      throw ArgumentError('La tasa está fuera de rango');
    }
    final maturity = type.hasMaturity ? maturityOn : null;
    if (maturity != null && !maturity.isAfter(startOn)) {
      throw ArgumentError('El vencimiento debe ser después del inicio');
    }
    if (type == InvestmentType.cdt && (rateBp == null || maturity == null)) {
      throw ArgumentError('Un CDT necesita tasa y vencimiento');
    }
    final isCdt = type == InvestmentType.cdt;
    final terms = InvestmentsCompanion(
      type: Value(type),
      counterparty: Value(counterparty.trim()),
      rateBp: Value(type.hasRate ? rateBp : null),
      startOn: Value(startOn),
      maturityOn: Value(maturity),
      payout: Value(isCdt ? payout ?? Payout.atMaturity : null),
      note: Value(note.trim()),
    );

    if (accountId != null) {
      final now = DateTime.now();
      await (update(accounts)..where((a) => a.id.equals(accountId))).write(
        AccountsCompanion(
          name: Value(name.trim()),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
      await (update(
        investments,
      )..where((i) => i.accountId.equals(accountId))).write(
        terms.copyWith(updatedAt: Value(now), synced: const Value(false)),
      );
      return accountId;
    }

    if (amountCents <= 0) {
      throw ArgumentError('El monto debe ser mayor que cero');
    }
    final account = await into(accounts).insertReturning(
      AccountsCompanion.insert(
        name: name.trim(),
        initialCents: Value(fromAccountId == null ? amountCents : 0),
      ),
    );
    await into(investments)
        .insert(terms.copyWith(accountId: Value(account.id)));
    if (fromAccountId != null) {
      await saveMovement(
        type: MovementType.transfer,
        amountCents: amountCents,
        currency: Currency.cop,
        rateCents: 100,
        accountId: fromAccountId,
        toAccountId: account.id,
        occurredOn: startOn,
        note: 'Apertura',
      );
    }
    return account.id;
  });

  /// Registra intereses o rendimientos (positivo) o una pérdida (negativo).
  Future<void> recordReturn(
    String accountId,
    int cents,
    DateTime day, {
    String note = '',
  }) async {
    if (cents == 0) return;
    await saveMovement(
      type: cents > 0 ? MovementType.income : MovementType.expense,
      amountCents: cents.abs(),
      currency: Currency.cop,
      rateCents: 100,
      accountId: accountId,
      categoryId: cents > 0 ? returnsCategoryId : null,
      note: note.isEmpty && cents < 0 ? 'Pérdida de valor' : note,
      occurredOn: day,
    );
  }

  /// Renueva al vencer: registra los intereses del plazo que termina (que
  /// quedan invertidos) y empieza un plazo nuevo el día [on].
  Future<void> renewInvestment(
    String accountId, {
    required DateTime on,
    required int interestCents,
    required DateTime maturityOn,
    int? rateBp,
  }) => transaction(() async {
    if (!maturityOn.isAfter(on)) {
      throw ArgumentError('El vencimiento debe ser después de la renovación');
    }
    if (rateBp != null && (rateBp < 0 || rateBp > 100000)) {
      throw ArgumentError('La tasa está fuera de rango');
    }
    await recordReturn(
      accountId,
      interestCents,
      on,
      note: 'Intereses al renovar',
    );
    await (update(
      investments,
    )..where((i) => i.accountId.equals(accountId))).write(
      InvestmentsCompanion(
        startOn: Value(on),
        maturityOn: Value(maturityOn),
        rateBp: Value(rateBp),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
  });

  /// Liquida: pasa [receivedCents] a [toAccountId] y cierra la inversión.
  ///
  /// La diferencia con el saldo se registra como rendimiento (o pérdida, por
  /// ejemplo una retención o lo que no se pagó de un préstamo).
  Future<void> liquidateInvestment(
    String accountId, {
    required String toAccountId,
    required int receivedCents,
    required DateTime on,
  }) => transaction(() async {
    if (receivedCents < 0) throw ArgumentError('Valor no válido');
    final balance = (await accountBalances().get()).firstWhere(
      (b) => b.account.id == accountId,
    );
    await recordReturn(
      accountId,
      receivedCents - balance.balanceCents,
      on,
      note: 'Ajuste al liquidar',
    );
    if (receivedCents > 0) {
      await saveMovement(
        type: MovementType.transfer,
        amountCents: receivedCents,
        currency: Currency.cop,
        rateCents: 100,
        accountId: accountId,
        toAccountId: toAccountId,
        occurredOn: on,
        note: 'Liquidación',
      );
    }
    await (update(
      investments,
    )..where((i) => i.accountId.equals(accountId))).write(
      InvestmentsCompanion(
        closedOn: Value(on),
        updatedAt: Value(DateTime.now()),
        synced: const Value(false),
      ),
    );
  });

  // --- Sincronización ---

  /// Filas con cambios sin subir, con los nombres de columna de SQL.
  Future<List<Map<String, Object?>>> pendingRows(String table) async {
    _checkSyncTable(table);
    final rows = await customSelect('SELECT * FROM $table WHERE synced = 0')
        .get();
    return [for (final r in rows) r.data];
  }

  Future<int> pendingCount() async {
    var total = 0;
    for (final table in syncTables) {
      total += await customSelect(
        'SELECT COUNT(*) AS n FROM $table WHERE synced = 0',
      ).map((r) => r.read<int>('n')).getSingle();
    }
    return total;
  }

  /// Marca la fila como subida, salvo que haya cambiado mientras se subía.
  Future<void> markSynced(String table, String id, int updatedAtMillis) {
    _checkSyncTable(table);
    return customUpdate(
      'UPDATE $table SET synced = 1 WHERE id = ? AND updated_at = ?',
      variables: [Variable.withString(id), Variable.withInt(updatedAtMillis)],
      updates: {_tableByName(table)},
      updateKind: UpdateKind.update,
    );
  }

  /// Guarda filas que llegaron del servidor. Una fila con cambios locales sin
  /// subir y más nueva que la del servidor se conserva (gana el último cambio).
  Future<void> applyRemote(
    String table,
    List<Map<String, Object?>> rows,
  ) async {
    _checkSyncTable(table);
    if (rows.isEmpty) return;
    final columns = (await customSelect(
      'SELECT name FROM pragma_table_info(?)',
      variables: [Variable.withString(table)],
    ).get()).map((r) => r.read<String>('name')).toList();
    final names = columns.join(', ');
    final marks = List.filled(columns.length, '?').join(', ');
    final updates = [
      for (final c in columns)
        if (c != 'id') '$c = excluded.$c',
    ].join(', ');
    await transaction(() async {
      // Las llaves foráneas se revisan al final: una subcategoría puede
      // llegar antes que su madre.
      await customStatement('PRAGMA defer_foreign_keys = ON');
      for (final row in rows) {
        await customStatement(
          'INSERT INTO $table ($names) VALUES ($marks) '
          'ON CONFLICT(id) DO UPDATE SET $updates '
          'WHERE $table.synced = 1 OR excluded.updated_at >= $table.updated_at',
          [for (final c in columns) c == 'synced' ? 1 : row[c]],
        );
      }
    });
    notifyUpdates({TableUpdate.onTable(_tableByName(table))});
  }

  /// Categorías que la app necesita siempre; no toca las que ya existan.
  Future<void> ensureSystemCategories() async {
    await _seedSystemCategories();
    await _seedReturnsCategory();
  }

  /// Si hay datos propios: movimientos o inversiones. Las cuentas y
  /// categorías iniciales no cuentan.
  Future<bool> hasUserData() async {
    final n = await customSelect(
      'SELECT (SELECT COUNT(*) FROM movements) + '
      '(SELECT COUNT(*) FROM investments) AS n',
    ).map((r) => r.read<int>('n')).getSingle();
    return n > 0;
  }

  /// Borra todo lo del celular y deja la base como recién instalada.
  Future<void> wipeLocalData({bool reseed = true}) => transaction(() async {
    for (final table in syncTables.reversed) {
      await customStatement('DELETE FROM $table');
    }
    if (reseed) {
      await _seed();
      await _seedSystemCategories();
    }
    notifyUpdates({
      for (final t in syncTables) TableUpdate.onTable(_tableByName(t)),
    });
  });

  TableInfo<Table, Object?> _tableByName(String name) =>
      allTables.firstWhere((t) => t.actualTableName == name);

  static void _checkSyncTable(String table) {
    if (!syncTables.contains(table)) throw ArgumentError('Tabla: $table');
  }

  /// Copia íntegra de la base en [path], que no debe existir.
  Future<void> backupTo(String path) =>
      customStatement('VACUUM INTO ?', [path]);
}
