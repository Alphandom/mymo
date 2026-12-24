import 'dart:io';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/category_tree.dart';
import '../data/csv.dart';
import '../data/database.dart';
import '../money.dart';
import 'accounts_page.dart';
import 'categories_page.dart';
import 'category_breakdown.dart';
import 'investments.dart';
import 'unassigned_page.dart';
import 'movement_form.dart';

String _capitalize(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

enum _MenuAction {
  categories('Categorías'),
  csv('Exportar a CSV'),
  backup('Compartir respaldo');

  const _MenuAction(this.label);

  final String label;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.db});

  final AppDatabase db;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  AppDatabase get db => widget.db;

  late DateTime _month;
  late Stream<List<MovementView>> _movements;
  late final _balances = db.accountBalances().watch();
  late final _categories = db.allCategories().watch();
  late final _unassigned = db.movementViews(categoryIds: unassignedIds).watch();

  @override
  void initState() {
    super.initState();
    _setMonth(DateTime.now());
  }

  void _setMonth(DateTime date) {
    _month = DateTime(date.year, date.month);
    _movements = db.movementViews(month: _month).watch();
  }

  void _moveMonth(int delta) =>
      setState(() => _setMonth(DateTime(_month.year, _month.month + delta)));

  Future<void> _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _delete(Movement movement) async {
    final messenger = ScaffoldMessenger.of(context);
    await db.setMovementDeleted(movement.id, deleted: true);
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: const Text('Movimiento borrado'),
          persist: false,
          action: SnackBarAction(
            label: 'Deshacer',
            onPressed: () => db.setMovementDeleted(movement.id, deleted: false),
          ),
        ),
      );
  }

  Future<void> _export(_MenuAction action) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final root = await getTemporaryDirectory();
      final dir = await Directory('${root.path}/export').create();
      // Restos de exportaciones anteriores.
      await for (final old in dir.list()) {
        await old.delete();
      }
      final stamp = DateFormat('yyyyMMdd-HHmmss').format(DateTime.now());
      final File file;
      if (action == _MenuAction.csv) {
        file = File('${dir.path}/mymo-$stamp.csv');
        await file.writeAsString(
          movementsToCsv(
            await db.movementViews().get(),
            CategoryTree(await db.allCategories().get()),
          ),
        );
      } else {
        file = File('${dir.path}/mymo-$stamp.sqlite');
        await db.backupTo(file.path);
      }
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('No se pudo exportar: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('mymo'),
        actions: [
          IconButton(
            tooltip: 'Inversiones y préstamos',
            icon: const Icon(Icons.savings_outlined),
            onPressed: () => _open(InvestmentsPage(db: db)),
          ),
          IconButton(
            tooltip: 'Cuentas',
            icon: const Icon(Icons.account_balance_wallet_outlined),
            onPressed: () => _open(AccountsPage(db: db)),
          ),
          PopupMenuButton<_MenuAction>(
            onSelected: (action) => action == _MenuAction.categories
                ? _open(CategoriesPage(db: db))
                : _export(action),
            itemBuilder: (_) => [
              for (final action in _MenuAction.values)
                PopupMenuItem(value: action, child: Text(action.label)),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Movimiento'),
        onPressed: () => _open(MovementForm(db: db)),
      ),
      body: StreamBuilder(
        stream: _movements,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }
          final views = snapshot.data;
          return Column(
            children: [
              _monthBar(),
              _summary(views ?? const []),
              _unassignedBanner(),
              Expanded(
                child: views == null
                    ? const Center(child: CircularProgressIndicator())
                    : views.isEmpty
                    ? const Center(child: Text('Sin movimientos este mes'))
                    : StreamBuilder(
                        stream: _categories,
                        builder: (_, categories) => _list(
                          views,
                          CategoryTree(categories.data ?? const []),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Aviso de movimientos que quedaron sin categoría al borrar una.
  Widget _unassignedBanner() => StreamBuilder(
    stream: _unassigned,
    builder: (context, snapshot) {
      final count = snapshot.data?.length ?? 0;
      if (count == 0) return const SizedBox.shrink();
      final colors = Theme.of(context).colorScheme;
      return Card(
        color: colors.tertiaryContainer,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: ListTile(
          leading: Icon(
            Icons.label_off_outlined,
            color: colors.onTertiaryContainer,
          ),
          title: Text(
            count == 1
                ? '1 movimiento por asignar'
                : '$count movimientos por asignar',
          ),
          subtitle: const Text('Su categoría se borró. Toca para asignarlos.'),
          onTap: () => _open(UnassignedPage(db: db)),
        ),
      );
    },
  );

  Widget _monthBar() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      IconButton(
        tooltip: 'Mes anterior',
        icon: const Icon(Icons.chevron_left),
        onPressed: () => _moveMonth(-1),
      ),
      SizedBox(
        width: 180,
        child: Text(
          _capitalize(DateFormat('MMMM yyyy').format(_month)),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      IconButton(
        tooltip: 'Mes siguiente',
        icon: const Icon(Icons.chevron_right),
        onPressed: () => _moveMonth(1),
      ),
    ],
  );

  Widget _summary(List<MovementView> views) {
    int total(MovementType type) => views
        .where((v) => v.movement.type == type)
        .fold(0, (sum, v) => sum + v.movement.copCents);
    final styles = Theme.of(context).textTheme;

    // Tocar ingresos o gastos abre el detalle por categoría.
    Widget figure(String label, MovementType type) => Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () =>
            _open(CategoryBreakdownPage(db: db, month: _month, type: type)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Text(label, style: styles.labelMedium),
              FittedBox(
                child: Text(
                  formatMoney(total(type)),
                  style: styles.titleMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text('Saldo total', style: styles.labelMedium),
            StreamBuilder(
              stream: _balances,
              builder: (_, snapshot) {
                final balances = snapshot.data ?? const <AccountBalance>[];
                int sum(Iterable<AccountBalance> list) =>
                    list.fold(0, (total, b) => total + b.balanceCents);
                final invested = sum(balances.where((b) => b.isInvestment));
                return Column(
                  children: [
                    FittedBox(
                      child: Text(
                        formatMoney(sum(balances)),
                        style: styles.headlineMedium,
                      ),
                    ),
                    if (invested != 0)
                      Text(
                        'Incluye ${formatMoney(invested)} '
                        'en inversiones y préstamos',
                        style: styles.bodySmall,
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                figure('Ingresos del mes', MovementType.income),
                const SizedBox(width: 16),
                figure('Gastos del mes', MovementType.expense),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(List<MovementView> views, CategoryTree tree) => ListView.builder(
    // Espacio para que el botón flotante no tape el último movimiento.
    padding: const EdgeInsets.only(bottom: 96),
    itemCount: views.length,
    itemBuilder: (context, i) {
      final day = views[i].movement.occurredOn;
      final startsDay = i == 0 || views[i - 1].movement.occurredOn != day;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (startsDay)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                _capitalize(DateFormat("EEEE d 'de' MMMM").format(day)),
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          _tile(views[i], tree),
        ],
      );
    },
  );

  Widget _tile(MovementView view, CategoryTree tree) {
    final MovementView(:movement, :account, :toAccount, :category) = view;
    final colors = Theme.of(context).colorScheme;
    final (icon, sign, color) = switch (movement.type) {
      MovementType.expense => (Icons.arrow_upward, '-', colors.error),
      MovementType.income => (Icons.arrow_downward, '+', colors.primary),
      MovementType.transfer => (Icons.swap_horiz, '', colors.onSurface),
    };
    final accounts = toAccount == null
        ? account.name
        : '${account.name} → ${toAccount.name}';
    return Dismissible(
      key: ValueKey(movement.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: colors.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: Icon(Icons.delete, color: colors.onErrorContainer),
      ),
      onDismissed: (_) => _delete(movement),
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(
          category == null
              ? movementTypeNames[movement.type]!
              : tree.path(category.id),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          movement.note.isEmpty ? accounts : '$accounts · ${movement.note}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '$sign${formatMoney(movement.copCents)}',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(color: color),
            ),
            if (movement.currency != Currency.cop)
              Text(formatMoney(movement.amountCents, movement.currency)),
          ],
        ),
        onTap: () => _open(MovementForm(db: db, movement: movement)),
      ),
    );
  }
}
