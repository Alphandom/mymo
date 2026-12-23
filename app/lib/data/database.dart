import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../money.dart';

part 'database.g.dart';

const _uuid = Uuid();

enum MovementType { expense, income, transfer }

enum CategoryKind { expense, income }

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
  const AccountBalance(this.account, this.balanceCents);

  final Account account;
  final int balanceCents;
}

@DriftDatabase(tables: [Accounts, Categories, Movements])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _seed();
    },
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );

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
  }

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
  Selectable<MovementView> movementViews([DateTime? month]) {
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

  Selectable<AccountBalance> accountBalances() =>
      customSelect(
        '''
    SELECT a.*, a.initial_cents + COALESCE((
      SELECT SUM(CASE
        WHEN m.type = 'income' OR m.to_account_id = a.id THEN m.cop_cents
        ELSE -m.cop_cents END)
      FROM movements m
      WHERE m.deleted_at IS NULL
        AND (m.account_id = a.id OR m.to_account_id = a.id)
    ), 0) AS balance
    FROM accounts a
    WHERE a.deleted_at IS NULL
    ORDER BY a.created_at, a.name
    ''',
        readsFrom: {accounts, movements},
      ).map(
        (row) =>
            AccountBalance(accounts.map(row.data), row.read<int>('balance')),
      );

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

  Future<void> saveCategory({
    String? id,
    required String name,
    required CategoryKind kind,
  }) async {
    final row = CategoriesCompanion(
      name: Value(name.trim()),
      kind: Value(kind),
    );
    if (id == null) {
      await into(categories).insert(row);
    } else {
      await (update(categories)..where((c) => c.id.equals(id))).write(
        row.copyWith(
          updatedAt: Value(DateTime.now()),
          synced: const Value(false),
        ),
      );
    }
  }

  /// Deja de ofrecer la categoría; los movimientos viejos la conservan.
  Future<void> deleteCategory(String id) {
    final now = DateTime.now();
    return (update(categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
  }

  /// Copia íntegra de la base en [path], que no debe existir.
  Future<void> backupTo(String path) =>
      customStatement('VACUUM INTO ?', [path]);
}
