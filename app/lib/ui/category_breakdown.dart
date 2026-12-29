import 'package:material_ui/material_ui.dart';

import '../data/category_tree.dart';
import '../data/database.dart';
import '../money.dart';
import 'theme.dart';
import 'widgets.dart';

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

  /// Pestaña con la que abre: gastos o ingresos.
  final MovementType type;

  @override
  State<CategoryBreakdownPage> createState() => _CategoryBreakdownPageState();
}

/// Una categoría con su total acumulado y sus hijas con movimientos.
class _Node {
  _Node(this.id, this.name, this.cents, this.children);

  final String id;
  final String name;
  final int cents;
  final List<_Node> children;
}

class _CategoryBreakdownPageState extends State<CategoryBreakdownPage> {
  late var _type = widget.type;
  late var _totals = _watch();
  late final _categories = widget.db.allCategories().watch();

  Stream<List<(String?, int)>> _watch() =>
      widget.db.categoryTotals(widget.month, _type).watch();

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Detalle por categoría'),
            Text(
              monthTitle(widget.month),
              style: styles.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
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
    final isExpense = _type == MovementType.expense;
    final grand = rows.fold(0, (sum, r) => sum + r.$2);
    final direct = {for (final (id, cents) in rows) ?id: cents};
    final uncategorized = rows
        .where((r) => r.$1 == null)
        .fold(0, (sum, r) => sum + r.$2);
    final totals = tree.rollUp(direct);

    // Recorre el árbol (incluidas categorías borradas con movimientos),
    // de mayor a menor dentro de cada nivel.
    List<_Node> nodes(String? parentId) {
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
      return [
        for (final c in kids) _Node(c.id, c.name, totals[c.id]!, nodes(c.id)),
      ];
    }

    final roots = [
      ...nodes(null),
      if (uncategorized > 0) _Node('', 'Sin categoría', uncategorized, []),
    ]..sort((a, b) => b.cents.compareTo(a.cents));

    final c = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    final word = isExpense ? 'gastos' : 'ingresos';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        PillTabs<MovementType>(
          values: const [MovementType.expense, MovementType.income],
          label: (t) => t == MovementType.expense ? 'Gastos' : 'Ingresos',
          selected: _type,
          onChanged: (t) => setState(() {
            _type = t;
            _totals = _watch();
          }),
        ),
        const SizedBox(height: 16),
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Total $word del mes',
                style: styles.bodySmall?.copyWith(color: c.onSurfaceVariant),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  formatMoney(grand),
                  style: amountStyle.copyWith(
                    color: movementColor(context, _type),
                  ),
                ),
              ),
              Text(
                'Los subtotales se acumulan en su categoría madre',
                style: styles.bodySmall?.copyWith(color: c.onSurfaceVariant),
              ),
            ],
          ),
        ),
        if (grand == 0)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              'Sin $word este mes',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.onSurfaceVariant),
            ),
          ),
        for (final root in roots)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: SectionCard(
              key: ValueKey('breakdown-${root.id}'),
              padding: const EdgeInsets.all(16),
              child: _rootCard(root, grand),
            ),
          ),
      ],
    );
  }

  Widget _bar(double value, Color color, {double height = 6}) => ClipRRect(
    borderRadius: BorderRadius.circular(height),
    child: LinearProgressIndicator(
      value: value,
      minHeight: height,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      color: color,
    ),
  );

  Widget _rootCard(_Node root, int grand) {
    final c = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                root.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: styles.titleMedium,
              ),
            ),
            Text(
              '${(100 * root.cents / grand).round()}%',
              style: styles.bodySmall?.copyWith(color: c.onSurfaceVariant),
            ),
            const SizedBox(width: 8),
            Text(formatMoney(root.cents), style: figureStyle),
          ],
        ),
        const SizedBox(height: 6),
        _bar(root.cents / grand, c.primaryContainer),
        if (root.children.isNotEmpty) ...[
          const SizedBox(height: 12),
          _branch([
            for (final child in root.children)
              Padding(
                key: ValueKey('breakdown-${child.id}'),
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _line(child, styles.bodyMedium),
                    const SizedBox(height: 4),
                    _bar(child.cents / root.cents, c.secondary, height: 4),
                    if (child.children.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: _deeper(child.children),
                      ),
                  ],
                ),
              ),
          ]),
        ],
      ],
    );
  }

  /// Niveles más profundos: solo nombre y monto, en letra pequeña.
  Widget _deeper(List<_Node> nodes) {
    final styles = Theme.of(context).textTheme;
    final small = styles.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return _branch([
      for (final node in nodes) ...[
        Padding(
          key: ValueKey('breakdown-${node.id}'),
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: _line(node, small),
        ),
        if (node.children.isNotEmpty) _deeper(node.children),
      ],
    ]);
  }

  Widget _line(_Node node, TextStyle? style) => Row(
    children: [
      Expanded(
        child: Text(
          node.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
      const SizedBox(width: 8),
      Text(
        formatMoney(node.cents),
        style: style?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );

  /// Sangría con una línea a la izquierda, como en el diseño.
  Widget _branch(List<Widget> children) => Container(
    padding: const EdgeInsetsDirectional.only(start: 12),
    decoration: BoxDecoration(
      border: BorderDirectional(
        start: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}
