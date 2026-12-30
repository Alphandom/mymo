import 'dart:io';
import 'dart:math';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/category_tree.dart';
import '../data/csv.dart';
import '../data/database.dart';
import '../money.dart';
import '../sync/sync_service.dart';
import 'accounts_page.dart';
import 'categories_page.dart';
import 'category_breakdown.dart';
import 'investments.dart';
import 'movement_form.dart';
import 'theme.dart';
import 'unassigned_page.dart';
import 'widgets.dart';

enum _MenuAction {
  categories('Categorías'),
  csv('Exportar a CSV'),
  backup('Compartir respaldo'),
  sync('Sincronizar ahora'),
  signOut('Cerrar sesión');

  const _MenuAction(this.label);

  final String label;
}

/// La cuenta con la que se entró, si la app usa servidor.
class HomeAccount {
  const HomeAccount({required this.email, this.sync, required this.onSignOut});

  final String email;
  final SyncService? sync;
  final Future<void> Function() onSignOut;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.db, this.account});

  final AppDatabase db;
  final HomeAccount? account;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  AppDatabase get db => widget.db;

  var _tab = 0;
  late DateTime _month;
  late Stream<List<MovementView>> _movements;
  late Stream<List<(String?, int)>> _previousExpenses;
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
    _previousExpenses = db
        .categoryTotals(_previousMonth, MovementType.expense)
        .watch();
  }

  DateTime get _previousMonth => DateTime(_month.year, _month.month - 1);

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
    final c = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        shape: const Border(),
        title: Text(
          'mymo',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(color: c.primary, fontSize: 24),
        ),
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
          if (widget.account?.sync case final sync?) _SyncIndicator(sync),
          PopupMenuButton<_MenuAction>(
            onSelected: (action) => switch (action) {
              _MenuAction.categories => _open(CategoriesPage(db: db)),
              _MenuAction.csv || _MenuAction.backup => _export(action),
              _MenuAction.sync => widget.account?.sync?.syncNow(),
              _MenuAction.signOut => widget.account?.onSignOut(),
            },
            itemBuilder: (_) => [
              for (final action in _MenuAction.values)
                if (widget.account != null ||
                    (action != _MenuAction.sync &&
                        action != _MenuAction.signOut))
                  PopupMenuItem(value: action, child: Text(action.label)),
              if (widget.account case final account?)
                PopupMenuItem(
                  enabled: false,
                  child: Text(
                    account.email,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Movimiento'),
        onPressed: () => _open(MovementForm(db: db)),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.donut_small_outlined),
            selectedIcon: Icon(Icons.donut_small),
            label: 'Resumen',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Movimientos',
          ),
        ],
      ),
      body: Column(
        children: [
          _monthBar(),
          Expanded(
            child: StreamBuilder(
              stream: _movements,
              builder: (context, movements) => StreamBuilder(
                stream: _categories,
                builder: (context, categories) {
                  if (movements.hasError) {
                    return Center(child: Text('Error: ${movements.error}'));
                  }
                  final views = movements.data;
                  if (views == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final tree = CategoryTree(categories.data ?? const []);
                  return _tab == 0
                      ? _summaryTab(views, tree)
                      : _movementsTab(views, tree);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _monthBar() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Mes anterior',
          icon: const Icon(Icons.chevron_left),
          onPressed: () => _moveMonth(-1),
        ),
        Expanded(
          child: Text(
            monthTitle(_month),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        IconButton(
          tooltip: 'Mes siguiente',
          icon: const Icon(Icons.chevron_right),
          onPressed: () => _moveMonth(1),
        ),
      ],
    ),
  );

  // --- Resumen ---

  Widget _summaryTab(List<MovementView> views, CategoryTree tree) {
    final expenses = <String?, int>{};
    for (final v in views) {
      if (v.movement.type == MovementType.expense) {
        expenses[v.movement.categoryId] =
            (expenses[v.movement.categoryId] ?? 0) + v.movement.copCents;
      }
    }
    return ListView(
      // Cada pestaña recuerda su propio desplazamiento.
      key: const PageStorageKey('summary'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        _summaryCard(views),
        _unassignedBanner(),
        const SizedBox(height: 16),
        if (expenses.isEmpty)
          SectionCard(
            child: Text(
              views.isEmpty
                  ? 'Sin movimientos este mes'
                  : 'Sin gastos este mes',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else ...[
          _distribution(expenses, tree),
          _standouts(expenses, tree),
        ],
      ],
    );
  }

  Widget _summaryCard(List<MovementView> views) {
    int total(MovementType type) => views
        .where((v) => v.movement.type == type)
        .fold(0, (sum, v) => sum + v.movement.copCents);
    final styles = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Saldo total', style: styles.bodySmall?.copyWith(color: muted)),
          StreamBuilder(
            stream: _balances,
            builder: (_, snapshot) {
              final balances = snapshot.data ?? const <AccountBalance>[];
              int sum(Iterable<AccountBalance> list) =>
                  list.fold(0, (total, b) => total + b.balanceCents);
              final invested = sum(balances.where((b) => b.isInvestment));
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(formatMoney(sum(balances)), style: amountStyle),
                  ),
                  if (invested != 0)
                    Text(
                      'Incluye ${formatMoney(invested)} '
                      'en inversiones y préstamos',
                      style: styles.bodySmall?.copyWith(color: muted),
                    ),
                ],
              );
            },
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Divider(),
          ),
          // Tocar ingresos o gastos abre el detalle por categoría.
          Row(
            children: [
              Expanded(child: _figure('Ingresos', MovementType.income, total)),
              const SizedBox(width: 16),
              Expanded(child: _figure('Gastos', MovementType.expense, total)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _figure(
    String label,
    MovementType type,
    int Function(MovementType) total,
  ) => Figure(
    label: label,
    value: formatMoney(total(type)),
    color: movementColor(context, type),
    onTap: () =>
        _open(CategoryBreakdownPage(db: db, month: _month, type: type)),
  );

  /// Aviso de movimientos que quedaron sin categoría al borrar una.
  Widget _unassignedBanner() => StreamBuilder(
    stream: _unassigned,
    builder: (context, snapshot) {
      final count = snapshot.data?.length ?? 0;
      if (count == 0) return const SizedBox.shrink();
      final colors = MymoColors.of(context);
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Material(
          color: colors.warningContainer,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _open(UnassignedPage(db: db)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Row(
                children: [
                  Icon(Icons.label_important_outline, color: colors.warning),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      count == 1
                          ? '1 movimiento por asignar'
                          : '$count movimientos por asignar',
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(color: colors.onWarningContainer),
                    ),
                  ),
                  Icon(Icons.chevron_right, color: colors.onWarningContainer),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  /// Dona con las categorías principales del gasto del mes.
  Widget _distribution(Map<String?, int> expenses, CategoryTree tree) {
    final roots = <String, int>{};
    expenses.forEach((id, cents) {
      final root = id == null ? null : tree.lineage(id).firstOrNull;
      final name = root?.name ?? 'Sin categoría';
      roots[name] = (roots[name] ?? 0) + cents;
    });
    final total = roots.values.fold(0, (a, b) => a + b);
    final sorted = roots.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final slices = sorted.length <= 4
        ? sorted
        : [
            ...sorted.take(3),
            MapEntry(
              'Otros',
              sorted.skip(3).fold(0, (sum, e) => sum + e.value),
            ),
          ];
    final c = Theme.of(context).colorScheme;
    final palette = [
      c.primaryContainer,
      c.secondary,
      c.tertiaryContainer,
      c.outlineVariant,
    ];
    final styles = Theme.of(context).textTheme;

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Distribución de gastos', style: styles.titleMedium),
          Text(
            'Porcentaje sobre el gasto del mes',
            style: styles.bodySmall?.copyWith(color: c.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              SizedBox.square(
                dimension: 112,
                child: CustomPaint(
                  painter: _DonutPainter(
                    [for (final s in slices) s.value / total],
                    palette,
                    track: c.surfaceContainerHigh,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Total', style: styles.bodySmall),
                        Text(formatCompact(total), style: figureStyle),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: Column(
                  children: [
                    for (final (i, slice) in slices.indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: palette[i],
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                slice.key,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: styles.bodySmall,
                              ),
                            ),
                            Text(
                              '${(100 * slice.value / total).round()}%',
                              style: styles.bodySmall?.copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Las 3 categorías con más gasto del mes, frente al mes anterior.
  Widget _standouts(Map<String?, int> expenses, CategoryTree tree) {
    final top = expenses.entries.where((e) => e.key != null).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (top.isEmpty) return const SizedBox.shrink();
    final styles = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;

    return StreamBuilder(
      stream: _previousExpenses,
      builder: (context, snapshot) {
        final previous = {
          for (final (id, cents) in snapshot.data ?? const <(String?, int)>[])
            id: cents,
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              'Gastos puntuales',
              big: true,
              trailing: 'vs. ${DateFormat('MMMM').format(_previousMonth)}',
            ),
            ListCard(
              children: [
                for (final MapEntry(key: id, value: cents) in top.take(3))
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tree.path(id!),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: styles.bodyMedium,
                              ),
                              Text(
                                '${formatMoney(cents)} este mes',
                                style: styles.bodySmall?.copyWith(
                                  color: c.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        _change(cents, previous[id]),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  /// "+18%" en rojo si se gastó más, "-6%" en verde si menos.
  Widget _change(int now, int? before) {
    final styles = Theme.of(context).textTheme;
    if (before == null || before == 0) {
      return Text(
        'Nuevo',
        style: styles.labelMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
    }
    final pct = ((now - before) * 100 / before).round();
    final up = pct > 0;
    final color = pct == 0
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : up
        ? Theme.of(context).colorScheme.error
        : MymoColors.of(context).income;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          pct == 0
              ? Icons.trending_flat
              : up
              ? Icons.trending_up
              : Icons.trending_down,
          size: 18,
          color: color,
        ),
        const SizedBox(width: 4),
        Text(
          '${up ? '+' : ''}$pct%',
          style: styles.titleSmall?.copyWith(color: color),
        ),
      ],
    );
  }

  // --- Movimientos ---

  Widget _movementsTab(List<MovementView> views, CategoryTree tree) {
    if (views.isEmpty) {
      return const Center(child: Text('Sin movimientos este mes'));
    }
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return ListView.builder(
      key: const PageStorageKey('movements'),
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
                padding: EdgeInsets.fromLTRB(16, i == 0 ? 8 : 24, 16, 4),
                child: Text(
                  dayHeader(day),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: muted),
                ),
              )
            else
              const Divider(indent: 16, endIndent: 16),
            _tile(views[i], tree),
          ],
        );
      },
    );
  }

  Widget _tile(MovementView view, CategoryTree tree) {
    final MovementView(:movement, :account, :toAccount, :category) = view;
    final colors = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    final color = movementColor(context, movement.type);
    final (icon, amount) = switch (movement.type) {
      MovementType.expense => (
        Icons.south_west,
        formatMoney(-movement.copCents),
      ),
      MovementType.income => (
        Icons.north_east,
        formatSigned(movement.copCents),
      ),
      MovementType.transfer => (
        Icons.swap_horiz,
        formatMoney(movement.copCents),
      ),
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
        child: Icon(Icons.delete_outline, color: colors.onErrorContainer),
      ),
      onDismissed: (_) => _delete(movement),
      child: InkWell(
        onTap: () => _open(MovementForm(db: db, movement: movement)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  icon,
                  size: 20,
                  color: movement.type == MovementType.transfer
                      ? colors.onSurfaceVariant
                      : color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category == null
                          ? movement.type == MovementType.transfer
                                ? 'Transferencia entre cuentas'
                                : movementTypeNames[movement.type]!
                          : tree.path(category.id),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: styles.titleMedium,
                    ),
                    Text(
                      movement.note.isEmpty
                          ? accounts
                          : '$accounts · ${movement.note}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: styles.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(amount, style: figureStyle.copyWith(color: color)),
                  if (movement.currency != Currency.cop)
                    Text(
                      formatMoney(movement.amountCents, movement.currency),
                      style: monoStyle.copyWith(color: colors.onSurfaceVariant),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.fractions, this.palette, {required this.track});

  final List<double> fractions;
  final List<Color> palette;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 16.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, 2 * pi, false, paint..color = track);
    // Un pequeño espacio entre porciones, salvo si hay una sola.
    final gap = fractions.length > 1 ? 0.03 : 0.0;
    var start = -pi / 2;
    for (final (i, f) in fractions.indexed) {
      final sweep = 2 * pi * f;
      if (sweep > gap) {
        canvas.drawArc(
          rect,
          start + gap / 2,
          sweep - gap,
          false,
          paint..color = palette[i % palette.length],
        );
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.fractions.toString() != fractions.toString() ||
      old.palette != palette;
}

/// Nube en la barra: sincronizado, sincronizando o con error.
class _SyncIndicator extends StatelessWidget {
  const _SyncIndicator(this.sync);

  final SyncService sync;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: sync.status,
    builder: (context, status, _) {
      final (icon, tip) = switch (status.phase) {
        SyncPhase.syncing => (Icons.cloud_sync_outlined, 'Sincronizando…'),
        SyncPhase.error => (
          Icons.cloud_off_outlined,
          'Sin sincronizar. Toca para reintentar.\n${status.error}',
        ),
        SyncPhase.idle when status.lastSync == null => (
          Icons.cloud_outlined,
          'Sin sincronizar todavía',
        ),
        SyncPhase.idle => (
          Icons.cloud_done_outlined,
          'Sincronizado a las '
              '${DateFormat.Hm().format(status.lastSync!)}',
        ),
      };
      return IconButton(
        tooltip: tip,
        icon: Icon(
          icon,
          color: status.phase == SyncPhase.error
              ? Theme.of(context).colorScheme.error
              : null,
        ),
        onPressed: status.phase == SyncPhase.syncing ? null : sync.syncNow,
      );
    },
  );
}
