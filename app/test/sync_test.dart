import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymo/data/database.dart';
import 'package:mymo/money.dart';
import 'package:mymo/sync/sync_engine.dart';

/// Servidor en memoria con las reglas que importan de Supabase: una fila por
/// (owner_id, id) y synced_at sellado en cada escritura.
class FakeRemote implements SyncRemote {
  final tables = <String, Map<String, Map<String, Object?>>>{};
  var _clock = DateTime.utc(2026, 12, 29, 12);
  var failNextUpsert = false;
  var upserts = 0;

  /// Filas de [owner] en [table].
  List<Map<String, Object?>> rows(String table, String owner) => [
    for (final r in (tables[table] ?? {}).values)
      if (r['owner_id'] == owner) r,
  ];

  String? currentOwner;

  @override
  Future<void> upsert(String table, List<Map<String, Object?>> rows) async {
    if (failNextUpsert) {
      failNextUpsert = false;
      throw Exception('Sin conexión');
    }
    upserts += rows.length;
    for (final row in rows) {
      _clock = _clock.add(const Duration(milliseconds: 10));
      final key = '${row['owner_id']}/${row['id']}';
      (tables[table] ??= {})[key] = {
        ...row,
        'synced_at': _clock.toIso8601String(),
      };
    }
  }

  @override
  Future<List<Map<String, Object?>>> changedSince(
    String table,
    String? since, {
    required int offset,
    required int limit,
  }) async {
    final all =
        rows(table, currentOwner!)
            .where(
              (r) =>
                  since == null ||
                  !DateTime.parse(r['synced_at']! as String)
                      .isBefore(DateTime.parse(since)),
            )
            .toList()
          ..sort(
            (a, b) => (a['synced_at']! as String).compareTo(
              b['synced_at']! as String,
            ),
          );
    return all.skip(offset).take(limit).map(Map.of).toList();
  }

  @override
  Future<bool> hasAny(String table) async =>
      rows(table, currentOwner!).isNotEmpty;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  const ana = '11111111-1111-1111-1111-111111111111';
  const beto = '22222222-2222-2222-2222-222222222222';

  late FakeRemote remote;
  final open = <AppDatabase>[];

  setUp(() => remote = FakeRemote()..currentOwner = ana);
  tearDown(() async {
    for (final db in open) {
      await db.close();
    }
    open.clear();
  });

  /// Un celular: su base y su sincronización.
  Future<SyncEngine> phone({
    String user = ana,
    AppDatabase? db,
    KeyValueStore? store,
    int pageSize = 500,
  }) async {
    final base = db ?? AppDatabase(NativeDatabase.memory());
    if (db == null) open.add(base);
    final engine = SyncEngine(
      db: base,
      remote: remote,
      store: store ?? MemoryKeyValueStore(),
      userId: user,
      pageSize: pageSize,
    );
    await engine.prepare();
    return engine;
  }

  Future<String> firstAccount(AppDatabase db) async =>
      (await db.select(db.accounts).get()).first.id;

  Future<void> spend(AppDatabase db, int pesos, {String note = ''}) async =>
      db.saveMovement(
        type: MovementType.expense,
        amountCents: pesos * 100,
        currency: Currency.cop,
        rateCents: 100,
        accountId: await firstAccount(db),
        note: note,
        occurredOn: DateTime(2026, 12, 28),
      );

  Future<List<Movement>> movementsOf(AppDatabase db) =>
      db.select(db.movements).get();

  test('convierte fechas entre milisegundos e ISO', () {
    final local = {
      'id': 'x',
      'created_at': 1798600661489,
      'updated_at': 1798600661489,
      'deleted_at': null,
      'synced': 0,
      'name': 'Efectivo',
    };
    final remoteRow = toRemoteRow(local, ana);
    expect(remoteRow['owner_id'], ana);
    expect(remoteRow.containsKey('synced'), isFalse);
    expect(
      DateTime.parse(remoteRow['created_at']! as String),
      DateTime.fromMillisecondsSinceEpoch(1798600661489, isUtc: true),
    );
    expect(remoteRow['created_at'], endsWith('Z'));
    final back = toLocalRow({
      ...remoteRow,
      'created_at': (remoteRow['created_at']! as String).replaceFirst(
        'Z',
        '+00:00',
      ),
      'updated_at': (remoteRow['updated_at']! as String).replaceFirst(
        'Z',
        '+00:00',
      ),
      'synced_at': '2026-12-30T00:37:42.000001+00:00',
    });
    expect(back, {...local}..remove('synced'));
  });

  test('sube lo pendiente una sola vez', () async {
    final a = await phone();
    await spend(a.db, 25000);
    expect(await a.db.pendingCount(), greaterThan(0));

    final pushed = await a.sync();
    expect(pushed, greaterThan(0));
    expect(await a.db.pendingCount(), 0);
    expect(remote.rows('movements', ana), hasLength(1));
    expect(remote.rows('movements', ana).single['amount_cents'], 2500000);

    expect(await a.sync(), 0);
  });

  test('un celular nuevo recibe todo sin duplicar lo inicial', () async {
    final a = await phone();
    await a.db.saveCategory(name: 'Moto', kind: CategoryKind.expense);
    await spend(a.db, 12000, note: 'Gasolina');
    await a.sync();
    final accountsOnServer = remote.rows('accounts', ana).length;

    final b = await phone();
    await b.sync();
    final moves = await movementsOf(b.db);
    expect(moves.single.note, 'Gasolina');
    expect(moves.single.synced, isTrue);
    expect(await b.db.select(b.db.accounts).get(), hasLength(accountsOnServer));
    expect(
      (await b.db.allCategories().get()).where((c) => c.name == 'Moto'),
      hasLength(1),
    );
    // Las cuentas iniciales de B no se subieron: el servidor no cambió.
    expect(remote.rows('accounts', ana), hasLength(accountsOnServer));
    expect(await b.db.pendingCount(), 0);
  });

  test('si el celular ya tenía movimientos, se combinan', () async {
    final a = await phone();
    await spend(a.db, 1000, note: 'de A');
    await a.sync();

    final bDb = AppDatabase(NativeDatabase.memory());
    open.add(bDb);
    await spend(bDb, 2000, note: 'de B');
    final b = await phone(db: bDb);
    await b.sync();
    expect((await movementsOf(bDb)).map((m) => m.note), {'de A', 'de B'});

    await a.sync();
    expect((await movementsOf(a.db)).map((m) => m.note), {'de A', 'de B'});
  });

  test('gana el cambio más reciente', () async {
    final a = await phone();
    await spend(a.db, 1000, note: 'original');
    await a.sync();
    final b = await phone();
    await b.sync();
    final id = (await movementsOf(a.db)).single.id;

    Future<void> edit(AppDatabase db, String note) async => db.saveMovement(
      id: id,
      type: MovementType.expense,
      amountCents: 100000,
      currency: Currency.cop,
      rateCents: 100,
      accountId: await firstAccount(db),
      note: note,
      occurredOn: DateTime(2026, 12, 28),
    );

    await edit(a.db, 'de A');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await edit(b.db, 'de B, después');
    await b.sync();
    // A tiene su cambio sin subir, pero es más viejo: lo reemplaza el de B.
    await a.sync();
    expect((await movementsOf(a.db)).single.note, 'de B, después');
    expect(remote.rows('movements', ana).single['note'], 'de B, después');

    // Y al revés: el cambio local más nuevo se conserva y se sube.
    await edit(b.db, 'B otra vez');
    await b.sync();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await edit(a.db, 'A, lo último');
    await a.sync();
    expect((await movementsOf(a.db)).single.note, 'A, lo último');
    await b.sync();
    expect((await movementsOf(b.db)).single.note, 'A, lo último');
  });

  test('los borrados también viajan', () async {
    final a = await phone();
    await spend(a.db, 1000);
    await a.sync();
    final b = await phone();
    await b.sync();

    final id = (await movementsOf(a.db)).single.id;
    await a.db.setMovementDeleted(id, deleted: true);
    await a.sync();
    await b.sync();
    expect((await movementsOf(b.db)).single.deletedAt, isNotNull);
    expect(await b.db.movementViews().get(), isEmpty);
  });

  test('si falla la red, lo pendiente sigue pendiente', () async {
    final a = await phone();
    await spend(a.db, 1000);
    remote.failNextUpsert = true;
    await expectLater(a.sync(), throwsException);
    expect(await a.db.pendingCount(), greaterThan(0));

    await a.sync();
    expect(await a.db.pendingCount(), 0);
  });

  test('un cambio mientras se sube queda pendiente', () async {
    final a = await phone();
    await spend(a.db, 1000, note: 'antes');
    final row = (await a.db.pendingRows('movements')).single;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await a.db.saveMovement(
      id: row['id']! as String,
      type: MovementType.expense,
      amountCents: 200000,
      currency: Currency.cop,
      rateCents: 100,
      accountId: await firstAccount(a.db),
      note: 'después',
      occurredOn: DateTime(2026, 12, 28),
    );
    // Se marca con la fecha que tenía al leerla: no coincide.
    await a.db.markSynced(
      'movements',
      row['id']! as String,
      row['updated_at']! as int,
    );
    expect(await a.db.pendingCount(), greaterThan(0));
  });

  test('baja por páginas y acepta hijas antes que madres', () async {
    final a = await phone();
    String? parent;
    for (var i = 0; i < 7; i++) {
      await a.db.saveCategory(
        name: 'Nivel $i',
        kind: CategoryKind.expense,
        parentId: parent,
      );
      parent = (await a.db.allCategories().get())
          .lastWhere((c) => c.name == 'Nivel $i')
          .id;
    }
    await a.sync();
    // El servidor las entrega de la más nueva a la más vieja.
    final cats = remote.tables['categories']!;
    final reversed = cats.entries.toList().reversed.toList();
    var stamp = DateTime.utc(2027);
    cats
      ..clear()
      ..addEntries([
        for (final e in reversed)
          MapEntry(e.key, {
            ...e.value,
            'synced_at': (stamp = stamp.add(
              const Duration(seconds: 1),
            )).toIso8601String(),
          }),
      ]);

    final b = await phone(pageSize: 3);
    await b.sync();
    final names = (await b.db.allCategories().get()).map((c) => c.name);
    expect(names, containsAll([for (var i = 0; i < 7; i++) 'Nivel $i']));
  });

  test('otra persona en el mismo celular no ve los datos anteriores', () async {
    final store = MemoryKeyValueStore();
    final a = await phone(store: store);
    await spend(a.db, 1000, note: 'de Ana');
    await a.sync();

    remote.currentOwner = beto;
    final b = await phone(user: beto, db: a.db, store: store);
    await b.sync();
    expect(await movementsOf(a.db), isEmpty);
    expect(await a.db.select(a.db.accounts).get(), isNotEmpty);
    expect(remote.rows('movements', beto), isEmpty);
    expect(remote.rows('movements', ana), hasLength(1));
  });

  test('las categorías del sistema siempre quedan', () async {
    final a = await phone();
    await a.sync();
    // Un servidor con solo una cuenta, sin categorías del sistema.
    remote.tables['categories']!.clear();
    final b = await phone();
    await b.sync();
    final ids = (await b.db.allCategories().get()).map((c) => c.id);
    expect(ids, containsAll([returnsCategoryId, ...unassignedIds]));
  });
}
