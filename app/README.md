# mymo

App personal de finanzas. Funciona sin internet: todo se guarda en SQLite en el
celular.

## Comandos

```sh
flutter test                    # pruebas
dart run build_runner build     # tras cambiar tablas en lib/data/database.dart
flutter run --dart-define-from-file=.env
flutter build apk --release --target-platform android-arm64 --dart-define-from-file=.env
```

`.env` (copia de `.env.example`) trae la URL y la clave publishable de
Supabase. Sin él la app funciona igual pero sin cuenta ni sincronización, que
es como corren las pruebas.

El APK queda en `build/app/outputs/flutter-apk/app-release.apk`. Sube el número
tras el `+` de `version` en `pubspec.yaml` antes de cada versión nueva.

## Firma

`android/mymo-release.jks` y `android/key.properties` firman el APK y no van a
git. Guarda una copia: sin ellos no se puede actualizar la app instalada sin
desinstalarla, y desinstalar borra los datos.

## Cuenta y sincronización

- Login con correo y contraseña (Supabase Auth). Con sesión, la app sincroniza
  al abrir, al volver a ella, 3 s después de cada cambio y desde el menú.
- Cada ciclo baja lo que cambió en el servidor (por `synced_at`) y sube lo que
  tiene `synced = false`. Ante un conflicto gana el `updated_at` más reciente.
- La primera vez en un celular sin movimientos, las cuentas y categorías
  iniciales se descartan si la cuenta ya tiene datos, para no duplicarlas.
- Cerrar sesión sube lo pendiente y borra los datos del celular.
- El enlace del correo de confirmación lleva a `docs/confirmado` (GitHub
  Pages), que abre la app con `mymo://auth-callback` y entra sola. En
  Supabase, `site_url` y las redirecciones permitidas apuntan a esa página.
- El esquema del servidor está en `../supabase/migrations`.

## Reglas de los datos

- Montos en centavos enteros, nunca `double`.
- Cada movimiento guarda monto original, moneda, tasa y su valor en COP.
- Nada se borra físicamente: se marca `deleted_at`.
- `synced = false` indica lo pendiente de subir al servidor.
- Si cambias una tabla, sube `schemaVersion` y escribe la migración.
