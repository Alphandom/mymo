import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/csv.dart';
import '../data/database.dart';
import '../money.dart';
import 'category_picker.dart';

/// Movimientos cuya categoría se borró: se asignan uno a uno a otra.
class UnassignedPage extends StatefulWidget {
  const UnassignedPage({super.key, required this.db});

  final AppDatabase db;

  @override
  State<UnassignedPage> createState() => _UnassignedPageState();
}

class _UnassignedPageState extends State<UnassignedPage> {
  late final _views = widget.db
      .movementViews(categoryIds: unassignedIds)
      .watch();

  Future<void> _assign(Movement movement) async {
    final picked = await pickCategory(
      context,
      db: widget.db,
      kind: movement.categoryId == unassignedIncomeId
          ? CategoryKind.income
          : CategoryKind.expense,
    );
    if (picked != null) {
      await widget.db.assignCategory(movement.id, picked.id);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Por asignar')),
    body: StreamBuilder(
      stream: _views,
      builder: (context, snapshot) {
        final views = snapshot.data;
        if (views == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (views.isEmpty) {
          return const Center(child: Text('No queda nada por asignar'));
        }
        return ListView(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Estos movimientos estaban en una categoría que borraste. '
                'Toca cada uno para elegir su nueva categoría.',
              ),
            ),
            for (final MovementView(:movement, :account) in views)
              ListTile(
                title: Text(
                  '${movementTypeNames[movement.type]} · '
                  '${formatMoney(movement.copCents)}',
                ),
                subtitle: Text(
                  [
                    DateFormat("d 'de' MMM 'de' yyyy")
                        .format(movement.occurredOn),
                    account.name,
                    if (movement.note.isNotEmpty) movement.note,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _assign(movement),
              ),
          ],
        );
      },
    ),
  );
}
