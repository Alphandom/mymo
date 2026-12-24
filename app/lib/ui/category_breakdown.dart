import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/category_tree.dart';
import '../data/database.dart';
import '../money.dart';

/// Gastos o ingresos de un mes por categoría. Cada categoría muestra la suma
/// de sus subcategorías; solo aparecen las que tuvieron movimientos.
class CategoryBreakdownPage extends StatefulWidget {
  const CategoryBreakdownPage({
    super.key,
    required this.db,
    required this.month,
    required this.type,
  });

  final AppDatabase db;
  final DateTime month;
  final MovementType type;

  @override
  State<CategoryBreakdownPage> createState() => _CategoryBreakdownPageState();
}

class _CategoryBreakdownPageState extends State<CategoryBreakdownPage> {
  late final _totals = widget.db
      .categoryTotals(widget.month, widget.type)
      .watch();
  late final _categories = widget.db.allCategories().watch();

  @override
  Widget build(BuildContext context) {
    final isExpense = widget.type == MovementType.expense;
    final monthName = DateFormat('MMMM yyyy').format(widget.month);
    return Scaffold(
      appBar: AppBar(
        title: Text('${isExpense ? 'Gastos' : 'Ingresos'} de $monthName'),
      ),
      body: StreamBuilder(
        stream: _categories,
        builder: (context, categories) => StreamBuilder(
          stream: _totals,
          builder: (context, totals) {
            if (!categories.hasData || !totals.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return _body(CategoryTree(categories.data!), totals.data!);
          },
        ),
      ),
    );
  }

  Widget _body(CategoryTree tree, List<(String?, int)> rows) {
    final grand = rows.fold(0, (sum, r) => sum + r.$2);
    if (grand == 0) {
      return const Center(child: Text('Sin movimientos este mes'));
    }
    final direct = {for (final (id, cents) in rows) ?id: cents};
    final uncategorized = rows
        .where((r) => r.$1 == null)
        .fold(0, (sum, r) => sum + r.$2);
    final totals = tree.rollUp(direct);

    // Recorre el árbol (incluidas categorías borradas con movimientos),
    // de mayor a menor dentro de cada nivel.
    final lines = <(String, String, int, int)>[];
    void visit(String? parentId, int depth) {
      final kids =
          tree.byId.values
              .where(
                (c) =>
                    (tree.byId.containsKey(c.parentId) ? c.parentId : null) ==
                        parentId &&
                    (totals[c.id] ?? 0) > 0,
              )
              .toList()
            ..sort((a, b) => totals[b.id]!.compareTo(totals[a.id]!));
      for (final c in kids) {
        lines.add((c.id, c.name, depth, totals[c.id]!));
        visit(c.id, depth + 1);
      }
    }

    visit(null, 0);
    if (uncategorized > 0) {
      lines.add(('', 'Sin categoría', 0, uncategorized));
    }

    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Total ${formatMoney(grand)}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        for (final (id, name, depth, cents) in lines)
          Padding(
            key: ValueKey('breakdown-$id'),
            padding: EdgeInsetsDirectional.fromSTEB(
              16.0 + 20 * depth,
              6,
              16,
              6,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        overflow: TextOverflow.ellipsis,
                        style: depth == 0
                            ? Theme.of(context).textTheme.titleSmall
                            : null,
                      ),
                    ),
                    Text(formatMoney(cents)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: cents / grand,
                    minHeight: 6,
                    backgroundColor: colors.surfaceContainerHighest,
                    color: depth == 0 ? colors.primary : colors.tertiary,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
