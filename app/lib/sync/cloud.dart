/// Cuenta de usuario y servidor. La app funciona sin esto (por ejemplo en las
/// pruebas o sin app/.env): entonces no pide login ni sincroniza.
library;

import 'dart:async';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'sync_engine.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

/// Página a la que lleva el enlace del correo de confirmación; desde ahí se
/// abre la app (mymo://auth-callback). Está en docs/confirmado.
const confirmationUrl = String.fromEnvironment(
  'CONFIRMATION_URL',
  defaultValue: 'https://alphandom.github.io/mymo/confirmado/',
);

/// Si la app se compiló con los datos de Supabase (app/.env).
bool get cloudConfigured =>
    supabaseUrl.startsWith('https://') &&
    !supabaseUrl.contains('TU-PROYECTO') &&
    supabaseKey.isNotEmpty &&
    !supabaseKey.contains('pega-aqui');

/// Error de cuenta con un mensaje listo para mostrar.
class AuthFailure implements Exception {
  const AuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class Cloud {
  /// Usuario con sesión, o null.
  String? get userId;
  String? get userEmail;

  /// Cambios de sesión: el id del usuario, o null al salir.
  Stream<String?> get userChanges;

  Future<void> signIn(String email, String password);

  /// Devuelve true si hay que confirmar el correo antes de entrar.
  Future<bool> signUp(String email, String password);

  Future<void> signOut();

  SyncRemote get remote;
  Future<KeyValueStore> store();
}

class SupabaseCloud implements Cloud {
  SupabaseCloud(this.client);

  final SupabaseClient client;

  static Future<SupabaseCloud> start() async {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
    return SupabaseCloud(Supabase.instance.client);
  }

  @override
  String? get userId => client.auth.currentUser?.id;

  @override
  String? get userEmail => client.auth.currentUser?.email;

  @override
  Stream<String?> get userChanges => client.auth.onAuthStateChange
      .map((s) => s.session?.user.id)
      // Un enlace de confirmación viejo o abierto en otro celular falla
      // al canjearse: se ignora y se entra con la contraseña.
      .handleError((Object _) {})
      .distinct();

  @override
  Future<void> signIn(String email, String password) => _guard(
    () => client.auth.signInWithPassword(email: email, password: password),
  );

  @override
  Future<bool> signUp(String email, String password) async {
    final response = await _guard(
      () => client.auth.signUp(
        email: email,
        password: password,
        emailRedirectTo: confirmationUrl,
      ),
    );
    return response.session == null;
  }

  @override
  Future<void> signOut() => client.auth.signOut(scope: SignOutScope.local);

  @override
  late final SyncRemote remote = SupabaseRemote(client);

  @override
  Future<KeyValueStore> store() async =>
      PrefsKeyValueStore(await SharedPreferences.getInstance());

  static Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on AuthException catch (e) {
      throw AuthFailure(authMessage(e.code, e.message));
    } on SocketException {
      throw const AuthFailure('Sin conexión. Revisa tu internet.');
    }
  }
}

/// Mensaje en español para los errores de Supabase Auth.
String authMessage(String? code, String message) => switch (code) {
  'invalid_credentials' => 'Correo o contraseña incorrectos.',
  'email_not_confirmed' =>
    'Confirma tu correo con el enlace que te enviamos y vuelve a entrar.',
  'user_already_exists' ||
  'email_exists' => 'Ese correo ya tiene una cuenta. Inicia sesión.',
  'weak_password' => 'La contraseña es muy débil. Usa al menos 8 caracteres.',
  'over_email_send_rate_limit' || 'over_request_rate_limit' =>
    'Demasiados intentos. Espera unos minutos y vuelve a intentar.',
  'validation_failed' || 'email_address_invalid' => 'Revisa el correo.',
  _
      when message.contains('SocketException') ||
          message.contains('Failed host') =>
    'Sin conexión. Revisa tu internet.',
  _ => 'No se pudo: $message',
};

class SupabaseRemote implements SyncRemote {
  SupabaseRemote(this.client);

  final SupabaseClient client;

  @override
  Future<void> upsert(String table, List<Map<String, Object?>> rows) =>
      client.from(table).upsert(rows, onConflict: 'owner_id,id');

  @override
  Future<List<Map<String, Object?>>> changedSince(
    String table,
    String? since, {
    required int offset,
    required int limit,
  }) async {
    var query = client.from(table).select();
    if (since != null) query = query.gte('synced_at', since);
    final rows = await query
        .order('synced_at', ascending: true)
        .order('id', ascending: true)
        .range(offset, offset + limit - 1);
    return [for (final r in rows) Map<String, Object?>.from(r)];
  }

  @override
  Future<bool> hasAny(String table) async =>
      (await client.from(table).select('id').limit(1)).isNotEmpty;
}

class PrefsKeyValueStore implements KeyValueStore {
  PrefsKeyValueStore(this.prefs);

  final SharedPreferences prefs;

  @override
  Future<String?> get(String key) async => prefs.getString(key);

  @override
  Future<void> set(String key, String value) => prefs.setString(key, value);

  @override
  Future<void> remove(String key) => prefs.remove(key);
}
