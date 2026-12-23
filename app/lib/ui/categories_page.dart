import 'package:material_ui/material_ui.dart';

import '../data/database.dart';

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key, required this.db});

  final AppDatabase db;

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  late final _categories = widget.db.activeCategories().watch();

  Future<void> _edit(CategoryKind kind, [Category? category]) =>
      showDialog<void>(
        context: context,
        builder: (_) =>
            _CategoryDialog(db: widget.db, kind: kind, category: category),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Categorías')),
    body: StreamBuilder(
      stream: _categories,
      builder: (context, snapshot) => ListView(
        children: [
          for (final (kind, title) in const [
            (CategoryKind.expense, 'Gastos'),
            (CategoryKind.income, 'Ingresos'),
          ]) ...[
            ListTile(
              title: Text(title, style: Theme.of(context).textTheme.titleLarge),
              trailing: IconButton(
                tooltip: 'Nueva categoría',
                icon: const Icon(Icons.add),
                onPressed: () => _edit(kind),
              ),
            ),
            for (final category in snapshot.data ?? const <Category>[])
              if (category.kind == kind)
                ListTile(
                  title: Text(category.name),
                  onTap: () => _edit(kind, category),
                  trailing: IconButton(
                    tooltip: 'Borrar',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => widget.db.deleteCategory(category.id),
                  ),
                ),
          ],
        ],
      ),
    ),
  );
}

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({required this.db, required this.kind, this.category});

  final AppDatabase db;
  final CategoryKind kind;
  final Category? category;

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
    );
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.category == null ? 'Nueva categoría' : 'Editar categoría',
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
