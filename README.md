# mymo

App personal de finanzas para Android, hecha en Flutter. Funciona sin
internet: cada movimiento se guarda en SQLite en el celular y se sincroniza con
tu cuenta (Supabase) cuando hay conexión.

## Qué hace hoy

- Registra gastos, ingresos y transferencias entre cuentas.
- Montos en COP, USD o EUR; cada movimiento guarda la tasa del día y su valor
  en COP.
- Inicio con dos pestañas: Resumen (saldo, ingresos y gastos del mes, la
  distribución del gasto y las 3 categorías con más gasto frente al mes
  anterior) y Movimientos (la lista del mes por día).
- Categorías propias con subcategorías sin límite de niveles (Transporte ›
  Moto › Gasolina), que se eligen nivel por nivel, por búsqueda o desde las
  recientes. El detalle del mes suma cada subcategoría en su categoría madre.
- Al borrar una categoría con movimientos, estos pasan a "Por asignar" y el
  inicio avisa para reasignarlos.
- Exporta a CSV y comparte un respaldo completo de la base.
- Inversiones y préstamos: CDT, cuentas de alto rendimiento, fondos, otras
  inversiones y dinero prestado a personas, con tasa EA (o mensual), fecha de
  vencimiento e intereses estimados. Desde la ficha se registra el
  rendimiento, se abona, se renueva al vencer o se liquida.
- Cuenta con correo y contraseña; los datos se sincronizan entre celulares.
- Diseño propio (Material 3, verde azulado #00695C) con modo claro y oscuro y
  tipografías incluidas en la app: Alata, Instrument Sans y Red Hat Mono.

## Estructura

```
app/       App Flutter (Android). Ver app/README.md para compilar.
supabase/  Esquema del servidor (migraciones SQL con seguridad por usuario).
```

## Hoja de ruta

1. ~~Inversiones y préstamos~~ (versión 0.2.0), ~~subcategorías~~ (0.3.0) y
   ~~nuevo diseño~~ (0.4.0).
2. Tipo de cuenta (ahorros, billetera, efectivo) y cuentas en otras monedas.
3. ~~Usuarios y sincronización con Supabase~~ (0.5.0). Luego: inicio con
   Google.
4. Grupos de gastos compartidos, al estilo Tricount, y deudas entre personas.
5. Resumen anual de gastos, al estilo Wrapped.
