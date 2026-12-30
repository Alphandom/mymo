import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../sync/cloud.dart';
import '../sync/sync_engine.dart';
import '../sync/sync_service.dart';
import 'auth_page.dart';
import 'home_page.dart';

/// Muestra el login sin sesión, y la app con sincronización con ella.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.db, required this.cloud});

  final AppDatabase db;
  final Cloud cloud;

  @override
  Widget build(BuildContext context) => StreamBuilder<String?>(
    stream: cloud.userChanges,
    initialData: cloud.userId,
    builder: (context, snapshot) => switch (snapshot.data) {
      final userId? => _SignedIn(
        key: ValueKey(userId),
        db: db,
        cloud: cloud,
        userId: userId,
      ),
      null => AuthPage(cloud: cloud),
    },
  );
}

class _SignedIn extends StatefulWidget {
  const _SignedIn({
    super.key,
    required this.db,
    required this.cloud,
    required this.userId,
  });

  final AppDatabase db;
  final Cloud cloud;
  final String userId;

  @override
  State<_SignedIn> createState() => _SignedInState();
}

class _SignedInState extends State<_SignedIn> {
  SyncService? _sync;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final store = await widget.cloud.store();
    if (!mounted) return;
    final service = SyncService(
      SyncEngine(
        db: widget.db,
        remote: widget.cloud.remote,
        store: store,
        userId: widget.userId,
      ),
    );
    setState(() => _sync = service);
    await service.start();
  }

  @override
  void dispose() {
    _sync?.dispose();
    super.dispose();
  }

  /// Sube lo pendiente y borra los datos del celular: quedan en la cuenta.
  Future<void> _signOut() async {
    final sync = _sync;
    if (sync != null) await sync.syncNow();
    final pending = await widget.db.pendingCount();
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: Text(
          pending == 0
              ? 'Tus datos quedan guardados en tu cuenta y se borran de '
                    'este celular. Vuelven al iniciar sesión.'
              : 'Hay $pending cambios que no se han podido subir. Si cierras '
                    'sesión ahora se pierden. Conéctate a internet e '
                    'inténtalo de nuevo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            style: pending == 0
                ? null
                : TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(pending == 0 ? 'Cerrar sesión' : 'Cerrar y perderlos'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    _sync?.dispose();
    _sync = null;
    final store = await widget.cloud.store();
    await widget.db.wipeLocalData();
    await store.remove(SyncEngine.ownerKey);
    for (final table in syncTables) {
      await store.remove('sync.${widget.userId}.$table');
    }
    await widget.cloud.signOut();
  }

  @override
  Widget build(BuildContext context) => HomePage(
    db: widget.db,
    account: HomeAccount(
      email: widget.cloud.userEmail ?? '',
      sync: _sync,
      onSignOut: _signOut,
    ),
  );
}
