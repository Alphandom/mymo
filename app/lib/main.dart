import 'package:drift_flutter/drift_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'data/database.dart';
import 'sync/cloud.dart';
import 'ui/auth_gate.dart';
import 'ui/home_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es_CO');
  Intl.defaultLocale = 'es_CO';
  final db = AppDatabase(driftDatabase(name: 'mymo'));
  // Sin app/.env la app funciona como antes: sin cuenta y sin sincronizar.
  final cloud = cloudConfigured ? await SupabaseCloud.start() : null;
  runApp(MymoApp(db: db, cloud: cloud));
}

class MymoApp extends StatelessWidget {
  const MymoApp({super.key, required this.db, this.cloud});

  final AppDatabase db;
  final Cloud? cloud;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'mymo',
      theme: mymoTheme(Brightness.light),
      darkTheme: mymoTheme(Brightness.dark),
      locale: const Locale('es', 'CO'),
      supportedLocales: const [Locale('es', 'CO')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: switch (cloud) {
        final cloud? => AuthGate(db: db, cloud: cloud),
        null => HomePage(db: db),
      },
    );
  }
}
