import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymo/sync/cloud.dart';
import 'package:mymo/sync/sync_engine.dart';
import 'package:mymo/ui/auth_page.dart';
import 'package:mymo/ui/theme.dart';

class FakeCloud implements Cloud {
  final calls = <String>[];
  AuthFailure? fail;
  var mustConfirm = true;

  @override
  String? userId;
  @override
  String? userEmail;
  @override
  Stream<String?> get userChanges => const Stream.empty();

  @override
  Future<void> signIn(String email, String password) async {
    calls.add('signIn $email');
    if (fail case final f?) throw f;
  }

  @override
  Future<bool> signUp(String email, String password) async {
    calls.add('signUp $email');
    if (fail case final f?) throw f;
    return mustConfirm;
  }

  @override
  Future<void> signOut() async {}
  @override
  SyncRemote get remote => throw UnimplementedError();
  @override
  Future<KeyValueStore> store() async => MemoryKeyValueStore();
}

void main() {
  late FakeCloud cloud;

  Future<void> pump(WidgetTester tester) async {
    cloud = FakeCloud();
    await tester.pumpWidget(
      MaterialApp(
        theme: mymoTheme(Brightness.light),
        home: AuthPage(cloud: cloud),
      ),
    );
  }

  testWidgets('valida antes de llamar al servidor', (tester) async {
    await pump(tester);
    await tester.enterText(find.byKey(const Key('email')), 'no-es-correo');
    await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
    await tester.pump();
    expect(find.text('Escribe un correo válido'), findsOneWidget);
    expect(find.text('Escribe la contraseña'), findsOneWidget);
    expect(cloud.calls, isEmpty);
  });

  testWidgets('muestra el error en español', (tester) async {
    await pump(tester);
    cloud.fail = AuthFailure(authMessage('invalid_credentials', 'x'));
    await tester.enterText(find.byKey(const Key('email')), ' ana@correo.co ');
    await tester.enterText(find.byKey(const Key('password')), 'secreta123');
    await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
    await tester.pumpAndSettle();
    expect(cloud.calls, ['signIn ana@correo.co']);
    expect(find.text('Correo o contraseña incorrectos.'), findsOneWidget);
  });

  testWidgets('crea la cuenta y pide confirmar el correo', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Crear cuenta').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('email')), 'ana@correo.co');
    await tester.enterText(find.byKey(const Key('password')), 'corta');
    await tester.enterText(find.byKey(const Key('confirm')), 'otra');
    await tester.tap(find.widgetWithText(FilledButton, 'Crear cuenta'));
    await tester.pump();
    expect(find.text('Usa al menos 8 caracteres'), findsOneWidget);
    expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
    expect(cloud.calls, isEmpty);

    await tester.enterText(find.byKey(const Key('password')), 'secreta123');
    await tester.enterText(find.byKey(const Key('confirm')), 'secreta123');
    await tester.tap(find.widgetWithText(FilledButton, 'Crear cuenta'));
    await tester.pumpAndSettle();
    expect(cloud.calls, ['signUp ana@correo.co']);
    expect(find.textContaining('Te enviamos un correo'), findsOneWidget);
    // Vuelve a "Iniciar sesión" para entrar después de confirmar.
    expect(find.byKey(const Key('confirm')), findsNothing);
  });

  test('traduce los errores conocidos', () {
    expect(
      authMessage('email_not_confirmed', ''),
      startsWith('Confirma tu correo'),
    );
    expect(authMessage('user_already_exists', ''), contains('ya tiene'));
    expect(authMessage(null, 'raro'), 'No se pudo: raro');
  });
}
