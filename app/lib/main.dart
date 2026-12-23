import 'package:drift_flutter/drift_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'data/database.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es_CO');
  Intl.defaultLocale = 'es_CO';
  runApp(MymoApp(db: AppDatabase(driftDatabase(name: 'mymo'))));
}

class MymoApp extends StatelessWidget {
  const MymoApp({super.key, required this.db});

  final AppDatabase db;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF00695C),
        brightness: brightness,
      ),
    );
    return MaterialApp(
      title: 'mymo',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      locale: const Locale('es', 'CO'),
      supportedLocales: const [Locale('es', 'CO')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: HomePage(db: db),
    );
  }
}
