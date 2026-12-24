import '../money.dart';
import 'category_tree.dart';
import 'database.dart';

String _cell(String value) => value.contains(RegExp('[",\r\n]'))
    ? '"${value.replaceAll('"', '""')}"'
    : value;

const movementTypeNames = {
  MovementType.expense: 'Gasto',
  MovementType.income: 'Ingreso',
  MovementType.transfer: 'Transferencia',
};

/// [tree] da la ruta completa de cada categoría ("Transporte › Moto").
String movementsToCsv(List<MovementView> views, [CategoryTree? tree]) {
  final rows = [
    [
      'id',
      'fecha',
      'tipo',
      'monto',
      'moneda',
      'tasa_cop',
      'valor_cop',
      'cuenta',
      'cuenta_destino',
      'categoria',
      'nota',
    ],
    for (final MovementView(:movement, :account, :toAccount, :category)
        in views)
      [
        movement.id,
        const CalendarDay().toSql(movement.occurredOn),
        movementTypeNames[movement.type]!,
        plainNumber(movement.amountCents),
        movement.currency.code,
        plainNumber(movement.rateCents),
        plainNumber(movement.copCents),
        account.name,
        toAccount?.name ?? '',
        category == null ? '' : tree?.path(category.id) ?? category.name,
        movement.note,
      ],
  ];
  // El BOM hace que Excel reconozca las tildes.
  return '\uFEFF${rows.map((r) => r.map(_cell).join(',')).join('\r\n')}\r\n';
}
