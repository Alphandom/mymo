import 'package:material_ui/material_ui.dart';

import '../data/category_tree.dart';
import '../data/database.dart';
import 'widgets.dart';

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

const _levelNames = ['segundo', 'tercer', 'cuarto', 'quinto', 'sexto'];

/// "Categoría", "Subcategoría", "Subcategoría de segundo nivel"...
String _levelLabel(int level) => switch (level) {
  0 => 'Categoría',
  1 => 'Subcategoría',
  _ when level - 2 < _levelNames.length =>
    'Subcategoría de ${_levelNames[level - 2]} nivel',
  _ => 'Subcategoría de nivel $level',
};

class _CategoryPickerState extends State<_CategoryPicker> {
  final _search = TextEditingController();
  CategoryTree? _tree;
  List<String> _recent = const [];

  /// Lo elegido en cada nivel, de la raíz hacia abajo.
  var _path = <String>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool _offered(Category c) =>
      c.kind == widget.kind &&
      c.deletedAt == null &&
      !unassignedIds.contains(c.id);

  Future<void> _load() async {
    final tree = CategoryTree(await widget.db.allCategories().get());
    final recent = await widget.db.recentCategoryIds();
    if (!mounted) return;
    setState(() {
      _tree = tree;
      _recent = [
        for (final id in recent)
          if (tree.byId[id] case final c? when _offered(c)) id,
      ].take(4).toList();
      if (widget.selectedId case final id?) {
        final lineage = tree.lineage(id);
        if (lineage.isNotEmpty && lineage.every(_offered)) {
          _path = [for (final c in lineage) c.id];
        }
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _pick(String? id) => Navigator.of(context).pop(PickedCategory(id));

  List<Category> _options(String? parentId) =>
      _tree!.children(parentId).where(_offered).toList();

  @override
  Widget build(BuildContext context) {
    final tree = _tree;
    final query = _fold(_search.text.trim());
    final c = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Seleccionar categoría')),
      body: tree == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  key: const Key('categorySearch'),
                  controller: _search,
                  decoration: InputDecoration(
                    hintText: 'Buscar categoría',
                    prefixIcon: const Icon(Icons.search),
                    fillColor: c.surfaceContainerHigh,
                    border: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(28)),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(28)),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: const BorderRadius.all(Radius.circular(28)),
                      borderSide: BorderSide(color: c.primary),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                if (query.isNotEmpty)
                  ..._matches(tree, query)
                else
                  ..._byLevel(tree, c, styles),
              ],
            ),
    );
  }

  List<Widget> _matches(CategoryTree tree, String query) {
    final found = [
      for (final (cat, _) in tree.flatten(widget.kind))
        if (_fold(tree.path(cat.id)).contains(query)) cat.id,
    ];
    return [
      const SectionHeader('Coincidencias'),
      if (found.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Sin coincidencias'),
        )
      else
        ListCard(
          children: [
            for (final id in found)
              ListTile(
                title: Text(tree.path(id)),
                selected: id == widget.selectedId,
                trailing: id == widget.selectedId
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => _pick(id),
              ),
          ],
        ),
    ];
  }

  List<Widget> _byLevel(CategoryTree tree, ColorScheme c, TextTheme styles) {
    final muted = styles.labelMedium?.copyWith(color: c.onSurfaceVariant);
    // Un desplegable por nivel: el siguiente aparece si lo elegido tiene
    // subcategorías, así que no hay límite de niveles.
    final levels = <Widget>[];
    for (var level = 0; level <= _path.length; level++) {
      final parentId = level == 0 ? null : _path[level - 1];
      final options = _options(parentId);
      if (options.isEmpty) break;
      final value = level < _path.length ? _path[level] : null;
      final parentName = parentId == null ? null : tree.byId[parentId]!.name;
      levels.add(
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: LabeledField(
            label: _levelLabel(level),
            child: DropdownButtonFormField<String?>(
              key: ValueKey('level-$level-$parentId'),
              isExpanded: true,
              initialValue: value,
              icon: const Icon(Icons.expand_more),
              style: Theme.of(context).textTheme.bodyLarge,
              hint: Text(
                parentName == null ? 'Elige una categoría' : 'Solo $parentName',
              ),
              items: [
                if (parentName != null)
                  DropdownMenuItem(
                    child: Text(
                      'Solo $parentName (sin subcategoría)',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                for (final option in options)
                  DropdownMenuItem(
                    value: option.id,
                    child: Text(option.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (id) =>
                  setState(() => _path = [..._path.take(level), ?id]),
            ),
          ),
        ),
      );
    }

    return [
      if (_recent.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text('Recientes', style: muted),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final id in _recent)
              ActionChip(
                label: Text(tree.path(id)),
                backgroundColor: id == widget.selectedId
                    ? c.secondaryContainer
                    : null,
                onPressed: () => _pick(id),
              ),
          ],
        ),
      ],
      const SizedBox(height: 24),
      Row(
        children: [
          Text('Elegir por nivel', style: muted),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              _path.isEmpty ? '' : tree.path(_path.last),
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: styles.bodySmall?.copyWith(color: c.primary),
            ),
          ),
        ],
      ),
      ...levels,
      const SizedBox(height: 24),
      FilledButton(
        onPressed: _path.isEmpty ? null : () => _pick(_path.last),
        child: const Text('Usar esta categoría'),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: () => _pick(null),
        child: const Text('Dejar sin categoría'),
      ),
    ];
  }
}
