# mymo

App personal de finanzas para Android, hecha en Flutter. Funciona sin
internet: cada movimiento se guarda en SQLite en el celular.

## Qué hace hoy

- Registra gastos, ingresos y transferencias entre cuentas.
- Montos en COP, USD o EUR; cada movimiento guarda la tasa del día y su valor
  en COP.
- Resumen mensual, saldo por cuenta y categorías propias con subcategorías
  sin límite de niveles (Transporte › Moto › Gasolina). El detalle del mes
  suma cada subcategoría en su categoría madre.
- Al borrar una categoría con movimientos, estos pasan a "Por asignar" y el
  inicio avisa para reasignarlos.
- Exporta a CSV y comparte un respaldo completo de la base.
- Inversiones y préstamos: CDT, cuentas de alto rendimiento, fondos y dinero
  prestado a personas, con tasa EA (o mensual), plazo, vencimiento e intereses
  estimados.

## Estructura

```
app/    App Flutter (Android). Ver app/README.md para compilar.
```

## Hoja de ruta

1. ~~Inversiones y préstamos~~ (versión 0.2.0).
2. Usuarios y sincronización con Supabase.
3. Grupos de gastos compartidos, al estilo Tricount, y deudas entre personas.
4. Resumen anual de gastos, al estilo Wrapped.
