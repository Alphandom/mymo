import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import 'sync_engine.dart';

enum SyncPhase { idle, syncing, error }

class SyncStatus {
  const SyncStatus(this.phase, {this.lastSync, this.error});

  final SyncPhase phase;
  final DateTime? lastSync;
  final String? error;
}

/// Decide cuándo sincronizar: al empezar, al volver a la app, unos segundos
/// después de cada cambio local y cuando se pide a mano.
class SyncService with WidgetsBindingObserver {
  SyncService(this.engine, {this.delay = const Duration(seconds: 3)});

  final SyncEngine engine;
  final Duration delay;
  final status = ValueNotifier(const SyncStatus(SyncPhase.idle));

  AppDatabase get _db => engine.db;
  StreamSubscription<void>? _changes;
  Timer? _timer;
  Future<void>? _running;
  var _again = false;
  var _ready = false;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    _changes = _db.tableUpdates().listen((_) => _schedule());
    await syncNow();
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changes?.cancel();
    _timer?.cancel();
    status.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) syncNow();
  }

  void _schedule() {
    // Las escrituras de la propia sincronización no cuentan; lo que se
    // escriba mientras tanto se revisa al terminar.
    if (_running != null) {
      _again = true;
      return;
    }
    _timer?.cancel();
    _timer = Timer(delay, syncNow);
  }

  /// Sincroniza ya; si hay una en curso, espera a que termine.
  Future<void> syncNow() async {
    _timer?.cancel();
    if (_running case final running?) return running;
    final run = _run();
    _running = run;
    try {
      await run;
    } finally {
      _running = null;
    }
    if (_again) {
      _again = false;
      if (await _db.pendingCount() > 0) _schedule();
    }
  }

  Future<void> _run() async {
    status.value = SyncStatus(
      SyncPhase.syncing,
      lastSync: status.value.lastSync,
    );
    try {
      if (!_ready) {
        await engine.prepare();
        _ready = true;
      }
      await engine.sync();
      status.value = SyncStatus(SyncPhase.idle, lastSync: DateTime.now());
    } catch (error) {
      status.value = SyncStatus(
        SyncPhase.error,
        lastSync: status.value.lastSync,
        error: '$error',
      );
    }
  }
}
