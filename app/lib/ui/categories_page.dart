import 'package:material_ui/material_ui.dart';

import '../data/category_tree.dart';
import '../data/database.dart';

enum _Action { addChild, rename, delete }

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key, required this.db});

  final AppDatabase db;

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  late final _categories = widget.db.allCategories().watch();

  Future<void> _edit({
    required CategoryKind kind,
    Category? category,
    Category? parent,
  }) => showDialog<void>(
    context: context,
    builder: (_) => _CategoryDialog(
      db: widget.db,
      kind: kind,
      category: category,
      parent: parent,
    ),
  );

  Future<void> _delete(Category category, CategoryTree tree) async {
    final messenger = ScaffoldMessenger.of(context);
    final count = _descendants(category.id, tree);
    final movements = await widget.db.countMovementsInBranch(category.id);
    if (!mounted) return;
    if (count > 0 || movements > 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('¿Borrar "${category.name}"?'),
          content: Text(
            [
              if (count > 0) 'También se borrarán sus $count subcategorías.',
              if (movements > 0)
                'Sus $movements movimientos pasarán a "Por asignar" para '
                    'que los asignes a otra categoría.',
            ].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Borrar'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    final moved = await widget.db.deleteCategory(category.id);
    if (moved > 0) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            moved == 1
                ? '1 movimiento quedó por asignar. Lo verás en el inicio.'
                : '$moved movimientos quedaron por asignar. '
                      'Los verás en el inicio.',
          ),
        ),
      );
    }
  }

  int _descendants(String id, CategoryTree tree) =>
      tree.children(id).fold(0, (sum, c) => sum + 1 + _descendants(c.id, tree));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Categorías')),
    body: StreamBuilder(
      stream: _categories,
      builder: (context, snapshot) {
        final tree = CategoryTree(snapshot.data ?? const <Category>[]);
        return ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            for (final (kind, title) in const [
              (CategoryKind.expense, 'Gastos'),
              (CategoryKind.income, 'Ingresos'),
            ]) ...[
              ListTile(
                title: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                trailing: IconButton(
                  tooltip: 'Nueva categoría',
                  icon: const Icon(Icons.add),
                  onPressed: () => _edit(kind: kind),
                ),
              ),
              for (final (category, depth) in tree.flatten(kind))
                ListTile(
                  contentPadding: EdgeInsetsDirectional.only(
                    start: 16.0 + 24 * depth,
                    end: 4,
                  ),
                  leading: depth == 0
                      ? null
                      : const Icon(Icons.subdirectory_arrow_right, size: 18),
                  title: Text(category.name),
                  onTap: () => _edit(kind: kind, category: category),
                  trailing: PopupMenuButton<_Action>(
                    tooltip: 'Opciones de ${category.name}',
                    onSelected: (action) => switch (action) {
                      _Action.addChild => _edit(kind: kind, parent: category),
                      _Action.rename => _edit(kind: kind, category: category),
                      _Action.delete => _delete(category, tree),
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: _Action.addChild,
                        child: Text('Agregar subcategoría'),
                      ),
                      PopupMenuItem(
                        value: _Action.rename,
                        child: Text('Renombrar'),
                      ),
                      PopupMenuItem(
                        value: _Action.delete,
                        child: Text('Borrar'),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        );
      },
    ),
  );
}

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({
    required this.db,
    required this.kind,
    this.category,
    this.parent,
  });

  final AppDatabase db;
  final CategoryKind kind;
  final Category? category;
  final Category? parent;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  late final _name = TextEditingController(text: widget.category?.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return;
    final navigator = Navigator.of(context);
    await widget.db.saveCategory(
      id: widget.category?.id,
      name: _name.text,
      kind: widget.kind,
      parentId: widget.parent?.id,
    );
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.category != null
          ? 'Renombrar categoría'
          : widget.parent != null
          ? 'Nueva subcategoría de ${widget.parent!.name}'
          : 'Nueva categoría',
    ),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 60,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Nombre'),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _save, child: const Text('Guardar')),
    ],
  );
}
