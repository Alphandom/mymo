import 'database.dart';

/// Árbol de categorías armado en memoria a partir de la tabla, donde cada
/// categoría apunta a su padre con `parentId`.
class CategoryTree {
  CategoryTree(Iterable<Category> all) {
    for (final c in all) {
      byId[c.id] = c;
    }
    for (final c in byId.values) {
      // Un padre inexistente se trata como raíz.
      final parent = byId.containsKey(c.parentId) ? c.parentId : null;
      _children.putIfAbsent(parent, () => []).add(c);
    }
    for (final list in _children.values) {
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
  }

  final Map<String, Category> byId = {};
  final Map<String?, List<Category>> _children = {};

  /// Hijos activos de [parentId] (raíces si es null), en orden alfabético.
  List<Category> children(String? parentId) => [
    for (final c in _children[parentId] ?? const <Category>[])
      if (c.deletedAt == null) c,
  ];

  bool hasChildren(String id) => children(id).isNotEmpty;

  /// De la raíz hasta [id], inclusive.
  List<Category> lineage(String id) {
    final result = <Category>[];
    final seen = <String>{};
    String? current = id;
    while (current != null && seen.add(current)) {
      final c = byId[current];
      if (c == null) break;
      result.insert(0, c);
      current = c.parentId;
    }
    return result;
  }

  /// "Transporte › Moto › Gasolina"
  String path(String id) => lineage(id).map((c) => c.name).join(' › ');

  /// Categorías activas de [kind] en orden de árbol, con su profundidad.
  List<(Category, int)> flatten(CategoryKind kind) {
    final result = <(Category, int)>[];
    void visit(String? parentId, int depth) {
      for (final c in children(parentId)) {
        // "Por asignar" solo la usa la app al borrar categorías.
        if (c.kind != kind || unassignedIds.contains(c.id)) continue;
        result.add((c, depth));
        visit(c.id, depth + 1);
      }
    }

    visit(null, 0);
    return result;
  }

  /// Suma cada total en su categoría y en todas sus ancestras.
  Map<String, int> rollUp(Map<String, int> direct) {
    final totals = <String, int>{};
    direct.forEach((id, cents) {
      for (final c in lineage(id)) {
        totals[c.id] = (totals[c.id] ?? 0) + cents;
      }
    });
    return totals;
  }
}
