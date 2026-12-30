/// Piezas visuales comunes del sistema de diseño.
library;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../money.dart';
import 'theme.dart';

const pagePadding = EdgeInsets.symmetric(horizontal: 16);

String capitalize(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

DateTime today() => DateUtils.dateOnly(DateTime.now());

/// "Diciembre 2026"
String monthTitle(DateTime month) =>
    capitalize(DateFormat('MMMM yyyy').format(month));

/// "28 dic", con el año solo si no es el actual: "28 dic 2025".
String shortDate(DateTime day, {bool withYear = false}) => DateFormat(
  withYear || day.year != DateTime.now().year ? 'd MMM yyyy' : 'd MMM',
).format(day);

/// Encabezado de un día en la lista: "Hoy · 28 dic", "Ayer · 27 dic".
String dayHeader(DateTime day) {
  final diff = DateUtils.dateOnly(day).difference(today()).inDays;
  final date = shortDate(day);
  if (diff == 0) return 'Hoy · $date';
  if (diff == -1) return 'Ayer · $date';
  return date;
}

/// Color del monto según el tipo de movimiento.
Color movementColor(BuildContext context, MovementType type) => switch (type) {
  MovementType.expense => Theme.of(context).colorScheme.error,
  MovementType.income => MymoColors.of(context).income,
  MovementType.transfer => Theme.of(context).colorScheme.onSurface,
};

/// Tarjeta con borde fino y sin sombra.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
    this.onTap,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Card(
    color: color,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// Título de sección con un dato a la derecha: "Mis cuentas · 4 activas".
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing, this.big = false});

  final String title;
  final String? trailing;

  /// Título más grande, como "Gastos puntuales".
  final bool big;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              title,
              style: big
                  ? styles.titleMedium
                  : styles.labelMedium?.copyWith(color: muted),
            ),
          ),
          if (trailing != null)
            Text(trailing!, style: styles.bodySmall?.copyWith(color: muted)),
        ],
      ),
    );
  }
}

/// Etiqueta pequeña con un valor debajo, como "Ingresos / $ 6.200.000".
class Figure extends StatelessWidget {
  const Figure({
    super.key,
    required this.label,
    required this.value,
    this.color,
    this.onTap,
  });

  final String label;
  final String value;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: styles.bodySmall?.copyWith(color: muted),
              ),
            ),
            if (onTap != null)
              Icon(Icons.chevron_right, size: 18, color: muted),
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(value, style: figureStyle.copyWith(color: color)),
        ),
      ],
    );
    if (onTap == null) return content;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(4), child: content),
    );
  }
}

/// Fila "etiqueta ... valor" de una ficha.
class FactRow extends StatelessWidget {
  const FactRow(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: styles.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: styles.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Campo con su etiqueta encima, como en los formularios del diseño.
class LabeledField extends StatelessWidget {
  const LabeledField({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: 6),
      child,
    ],
  );
}

/// Campo que abre otra pantalla o un selector al tocarlo.
class TapField extends StatelessWidget {
  const TapField({
    super.key,
    required this.text,
    required this.onTap,
    this.icon = Icons.chevron_right,
    this.muted = false,
    this.errorText,
  });

  final String text;
  final VoidCallback? onTap;
  final IconData icon;

  /// Texto atenuado, como un "Elegir fecha" sin valor.
  final bool muted;
  final String? errorText;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: InputDecorator(
      decoration: InputDecoration(
        suffixIcon: Icon(icon, size: 20),
        errorText: errorText,
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: muted
            ? TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)
            : null,
      ),
    ),
  );
}

/// Selector de opciones en forma de píldora: "Gasto | Ingreso | Transferencia".
class PillTabs<T> extends StatelessWidget {
  const PillTabs({
    super.key,
    required this.values,
    required this.label,
    required this.selected,
    required this.onChanged,
  });

  final List<T> values;
  final String Function(T) label;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(
        color: c.surfaceContainerHigh,
        shape: StadiumBorder(
          side: BorderSide(color: c.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: Row(
        children: [
          for (final value in values)
            Expanded(
              child: Semantics(
                selected: value == selected,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(value),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 100),
                    curve: Curves.easeOut,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: value == selected
                          ? c.surfaceContainerLowest
                          : Colors.transparent,
                      shape: const StadiumBorder(),
                      shadows: value == selected
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 3,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          label(value),
                          style: styles.labelLarge?.copyWith(
                            fontSize: 15,
                            color: value == selected
                                ? c.primary
                                : c.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Tarjeta del monto grande con la moneda en un chip.
class AmountCard extends StatelessWidget {
  const AmountCard({
    super.key,
    required this.label,
    required this.controller,
    required this.currency,
    this.onCurrencyChanged,
    this.fieldKey,
    this.autofocus = false,
    this.validator,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final Currency currency;

  /// Null si la moneda es fija (solo COP).
  final ValueChanged<Currency>? onCurrencyChanged;
  final Key? fieldKey;
  final bool autofocus;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: ShapeDecoration(
        color: c.surfaceContainerHigh,
        shape: StadiumBorder(side: BorderSide(color: c.outlineVariant)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(currency.code, style: monoStyle.copyWith(color: c.onSurface)),
          if (onCurrencyChanged != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.expand_more, size: 16, color: c.onSurfaceVariant),
          ],
        ],
      ),
    );
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: styles.bodySmall?.copyWith(color: c.onSurfaceVariant),
                ),
              ),
              if (onCurrencyChanged == null)
                chip
              else
                PopupMenuButton<Currency>(
                  key: const Key('currency'),
                  tooltip: 'Moneda',
                  initialValue: currency,
                  onSelected: onCurrencyChanged,
                  itemBuilder: (_) => [
                    for (final option in Currency.values)
                      PopupMenuItem(value: option, child: Text(option.code)),
                  ],
                  child: chip,
                ),
            ],
          ),
          TextFormField(
            key: fieldKey,
            controller: controller,
            autofocus: autofocus,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: amountStyle.copyWith(fontSize: 34, color: c.onSurface),
            decoration: InputDecoration(
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              hintText: '0',
              prefixIcon: Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: Text(
                  currency == Currency.cop ? r'$' : currency.code,
                  style: amountStyle.copyWith(
                    fontSize: 22,
                    color: c.onSurfaceVariant,
                  ),
                ),
              ),
              prefixIconConstraints: const BoxConstraints(),
            ),
            validator: validator,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Botón cuadrado de acción, como "Abonar · Renovar · Liquidar".
class ActionTile extends StatelessWidget {
  const ActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlighted;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final color = destructive
        ? c.error
        : highlighted
        ? c.onSecondaryContainer
        : c.onSurface;
    return SectionCard(
      color: highlighted ? c.secondaryContainer : null,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
      onTap: onTap,
      child: Column(
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta que agrupa filas separadas por divisores.
class ListCard extends StatelessWidget {
  const ListCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) const Divider(indent: 16, endIndent: 16),
          child,
        ],
      ],
    ),
  );
}

/// Escoge una fecha; devuelve null si se cancela.
Future<DateTime?> pickDay(BuildContext context, DateTime? initial) =>
    showDatePicker(
      context: context,
      initialDate: initial ?? today(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
