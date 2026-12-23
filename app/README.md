# mymo

App personal de finanzas. Funciona sin internet: todo se guarda en SQLite en el
celular.

## Comandos

```sh
flutter test                    # pruebas
dart run build_runner build     # tras cambiar tablas en lib/data/database.dart
flutter build apk --release --target-platform android-arm64
```

El APK queda en `build/app/outputs/flutter-apk/app-release.apk`. Sube el número
tras el `+` de `version` en `pubspec.yaml` antes de cada versión nueva.

## Firma

`android/mymo-release.jks` y `android/key.properties` firman el APK y no van a
git. Guarda una copia: sin ellos no se puede actualizar la app instalada sin
desinstalarla, y desinstalar borra los datos.

## Reglas de los datos

- Montos en centavos enteros, nunca `double`.
- Cada movimiento guarda monto original, moneda, tasa y su valor en COP.
- Nada se borra físicamente: se marca `deleted_at`.
- `synced = false` indica lo pendiente de subir al servidor (fase 2).
- Si cambias una tabla, sube `schemaVersion` y escribe la migración.
