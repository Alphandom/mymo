import 'package:material_ui/material_ui.dart';

import '../data/category_tree.dart';
import '../data/database.dart';

/// Resultado del selector: [id] null significa "Sin categoría".
class PickedCategory {
  const PickedCategory(this.id);

  final String? id;
}

/// Abre el selector de categorías de [kind]; devuelve null si se cancela.
Future<PickedCategory?> pickCategory(
  BuildContext context, {
  required AppDatabase db,
  required CategoryKind kind,
  String? selectedId,
}) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => _CategoryPicker(db: db, kind: kind, selectedId: selectedId),
  ),
);

String _fold(String text) => text
    .toLowerCase()
    .replaceAll(RegExp('[áà]'), 'a')
    .replaceAll(RegExp('[éè]'), 'e')
    .replaceAll(RegExp('[íì]'), 'i')
    .replaceAll(RegExp('[óò]'), 'o')
    .replaceAll(RegExp('[úùü]'), 'u');

class _CategoryPicker extends StatefulWidget {
  const _CategoryPicker({
    required this.db,
    required this.kind,
    this.selectedId,
  });

  final AppDatabase db;
  final CategoryKind kind;
  final String? selectedId;

  @override
  State<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<_CategoryPicker> {
  final _search = TextEditingController();
  CategoryTree? _tree;
  List<String> _recent = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final tree = CategoryTree(await widget.db.allCategories().get());
    final recent = await widget.db.recentCategoryIds();
    if (!mounted) return;
    setState(() {
      _tree = tree;
      _recent = [
        for (final id in recent)
          if (tree.byId[id] case final c?
              when c.kind == widget.kind &&
                  c.deletedAt == null &&
                  !unassignedIds.contains(id))
            id,
      ].take(4).toList();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _pick(String? id) => Navigator.of(context).pop(PickedCategory(id));

  @override
  Widget build(BuildContext context) {
    final tree = _tree;
    final query = _fold(_search.text.trim());
    final styles = Theme.of(context).textTheme;

    Widget tile(String id, {int depth = 0, bool showPath = false}) {
      final c = tree!.byId[id]!;
      return ListTile(
        contentPadding: EdgeInsetsDirectional.only(
          start: 16.0 + 24 * depth,
          end: 16,
        ),
        title: Text(showPath ? tree.path(id) : c.name),
        selected: id == widget.selectedId,
        trailing: id == widget.selectedId ? const Icon(Icons.check) : null,
        onTap: () => _pick(id),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          key: const Key('categorySearch'),
          controller: _search,
          autofocus: false,
          decoration: const InputDecoration(
            hintText: 'Buscar categoría',
            border: InputBorder.none,
          ),
          onChanged: (_) => setState(() {}),
        ),
      ),
      body: tree == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                if (query.isNotEmpty)
                  for (final (c, _) in tree.flatten(widget.kind))
                    if (_fold(tree.path(c.id)).contains(query))
                      tile(c.id, showPath: true),
                if (query.isEmpty) ...[
                  ListTile(
                    title: const Text('Sin categoría'),
                    selected: widget.selectedId == null,
                    onTap: () => _pick(null),
                  ),
                  if (_recent.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text('Recientes', style: styles.labelLarge),
                    ),
                    for (final id in _recent) tile(id, showPath: true),
                    const Divider(),
                  ],
                  for (final (c, depth) in tree.flatten(widget.kind))
                    tile(c.id, depth: depth),
                ],
              ],
            ),
    );
  }
}
