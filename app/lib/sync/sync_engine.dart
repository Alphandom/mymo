/// Sincronización con el servidor. El celular es la fuente para escribir: todo
/// se guarda primero en SQLite y aquí se sube y se baja cuando hay internet.
///
/// Cada ciclo baja primero lo que cambió en el servidor y luego sube lo
/// pendiente. Ante un conflicto gana el cambio más reciente (updated_at).
library;

import '../data/database.dart';

/// El servidor, visto desde la sincronización.
abstract class SyncRemote {
  /// Crea o reemplaza filas, ya en el formato del servidor.
  Future<void> upsert(String table, List<Map<String, Object?>> rows);

  /// Filas con synced_at >= [since] (todas si es null), en orden de
  /// synced_at, de [offset] en adelante y como mucho [limit].
  Future<List<Map<String, Object?>>> changedSince(
    String table,
    String? since, {
    required int offset,
    required int limit,
  });

  /// Si el usuario ya tiene filas en [table].
  Future<bool> hasAny(String table);
}

/// Datos pequeños que deben sobrevivir entre aperturas de la app.
abstract class KeyValueStore {
  Future<String?> get(String key);
  Future<void> set(String key, String value);
  Future<void> remove(String key);
}

class MemoryKeyValueStore implements KeyValueStore {
  final values = <String, String>{};

  @override
  Future<String?> get(String key) async => values[key];

  @override
  Future<void> set(String key, String value) async => values[key] = value;

  @override
  Future<void> remove(String key) async => values.remove(key);
}

const _timestampColumns = {'created_at', 'updated_at', 'deleted_at'};

/// Fila local (milisegundos, columna synced) a fila del servidor.
Map<String, Object?> toRemoteRow(Map<String, Object?> local, String ownerId) =>
    {
      'owner_id': ownerId,
      for (final MapEntry(:key, :value) in local.entries)
        if (key != 'synced')
          key: _timestampColumns.contains(key) && value is int
              ? DateTime.fromMillisecondsSinceEpoch(
                  value,
                  isUtc: true,
                ).toIso8601String()
              : value,
    };

/// Fila del servidor a fila local.
Map<String, Object?> toLocalRow(Map<String, Object?> remote) => {
  for (final MapEntry(:key, :value) in remote.entries)
    if (key != 'owner_id' && key != 'synced_at')
      key: _timestampColumns.contains(key) && value is String
          ? DateTime.parse(value).millisecondsSinceEpoch
          : value,
};

class SyncEngine {
  SyncEngine({
    required this.db,
    required this.remote,
    required this.store,
    required this.userId,
    this.pageSize = 500,
  });

  final AppDatabase db;
  final SyncRemote remote;
  final KeyValueStore store;
  final String userId;
  final int pageSize;

  static const ownerKey = 'sync.owner';
  String _cursorKey(String table) => 'sync.$userId.$table';

  /// Antes de sincronizar por primera vez con [userId] en este celular.
  ///
  /// * Si los datos locales eran de otra persona, se borran.
  /// * Si el usuario ya tiene datos en el servidor y aquí solo están las
  ///   cuentas y categorías iniciales, estas se descartan para no
  ///   duplicarlas: todo llega del servidor.
  Future<void> prepare() async {
    final owner = await store.get(ownerKey);
    if (owner != null && owner != userId) {
      await db.wipeLocalData();
      for (final table in syncTables) {
        await store.remove('sync.$owner.$table');
      }
    }
    final firstTime = await store.get(_cursorKey(syncTables.first)) == null;
    if (firstTime &&
        !await db.hasUserData() &&
        await remote.hasAny(syncTables.first)) {
      await db.wipeLocalData(reseed: false);
    }
    await store.set(ownerKey, userId);
  }

  /// Un ciclo completo: baja y luego sube. Devuelve cuántas filas subió.
  Future<int> sync() async {
    await pull();
    await db.ensureSystemCategories();
    return push();
  }

  /// Cuánto antes del cursor se vuelve a pedir: una escritura que tardó en
  /// confirmarse puede quedar con un synced_at algo anterior al último visto.
  static const overlap = Duration(seconds: 5);

  Future<void> pull() async {
    for (final table in syncTables) {
      final cursor = await store.get(_cursorKey(table));
      final since = cursor == null
          ? null
          : DateTime.parse(cursor).toUtc().subtract(overlap).toIso8601String();
      final rows = <Map<String, Object?>>[];
      for (var offset = 0; ; offset += pageSize) {
        final page = await remote.changedSince(
          table,
          since,
          offset: offset,
          limit: pageSize,
        );
        rows.addAll(page);
        if (page.length < pageSize) break;
      }
      if (rows.isEmpty) continue;
      await db.applyRemote(table, [for (final r in rows) toLocalRow(r)]);
      final last = rows
          .map((r) => r['synced_at']! as String)
          .reduce((a, b) => _later(a, b));
      if (cursor == null || _later(last, cursor) == last) {
        await store.set(_cursorKey(table), last);
      }
    }
  }

  Future<int> push() async {
    var pushed = 0;
    for (final table in syncTables) {
      final pending = await db.pendingRows(table);
      for (var i = 0; i < pending.length; i += pageSize) {
        final batch = pending.skip(i).take(pageSize).toList();
        await remote.upsert(table, [
          for (final row in batch) toRemoteRow(row, userId),
        ]);
        for (final row in batch) {
          await db.markSynced(
            table,
            row['id']! as String,
            row['updated_at']! as int,
          );
        }
        pushed += batch.length;
      }
    }
    return pushed;
  }

  static String _later(String a, String b) =>
      DateTime.parse(a).isAfter(DateTime.parse(b)) ? a : b;
}
