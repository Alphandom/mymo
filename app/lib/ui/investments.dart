import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../finance.dart';
import '../money.dart';
import 'movement_form.dart';
import 'theme.dart';
import 'widgets.dart';

const investmentTypeNames = {
  InvestmentType.cdt: 'CDT',
  InvestmentType.highYield: 'Cuenta de alto rendimiento',
  InvestmentType.fund: 'Fondo de inversión',
  InvestmentType.other: 'Otro',
  InvestmentType.loan: 'Préstamo',
};

const _shortTypeNames = {
  InvestmentType.cdt: 'CDT',
  InvestmentType.highYield: 'Alto rendimiento',
  InvestmentType.fund: 'Fondo',
  InvestmentType.other: 'Inversión',
  InvestmentType.loan: 'Préstamo',
};

const _typeHelp = {
  InvestmentType.cdt:
      'Tasa fija hasta una fecha. No se retira antes del vencimiento.',
  InvestmentType.highYield:
      'Cuenta o bolsillo con tasa variable. Retiras cuando quieras.',
  InvestmentType.fund:
      'FIC, fiducia o pensión voluntaria. Su valor sube o baja: '
      'lo actualizas de vez en cuando.',
  InvestmentType.other:
      'Cualquier otra inversión. Tasa y vencimiento son '
      'opcionales.',
};

final _longDate = DateFormat("d 'de' MMM 'de' yyyy");

/// "CDT · Bancolombia"
String _kicker(Investment i) => [
  _shortTypeNames[i.type]!,
  if (i.counterparty.isNotEmpty) i.counterparty,
].join(' · ');

/// Tasa como se acostumbra: préstamos al mes, lo demás efectivo anual.
String? rateLabel(Investment i) {
  final rate = i.rateBp;
  if (rate == null) return null;
  return i.type.isLoan
      ? '${formatRate(monthlyBpFromEa(rate))} mes'
      : '${formatRate(rate)} EA';
}

String _maturityText(DateTime maturity) {
  final days = daysBetween(today(), maturity);
  final when = _longDate.format(maturity);
  if (days > 1) return 'Vence el $when, en $days días';
  if (days == 1) return 'Vence mañana';
  if (days == 0) return 'Vence hoy';
  return 'Venció el $when';
}

/// "23 jun 2027 · en 176 días"
String _maturityFact(DateTime maturity) {
  final days = daysBetween(today(), maturity);
  final date = DateFormat('d MMM yyyy').format(maturity);
  if (days > 1) return '$date · en $days días';
  if (days == 1) return '$date · mañana';
  if (days == 0) return '$date · hoy';
  return '$date · ya venció';
}

String _termText(Investment i) {
  if (i.maturityOn case final maturity?) return _maturityText(maturity);
  return switch (i.type) {
    InvestmentType.highYield => 'Sin vencimiento fijo · Liquidez diaria',
    InvestmentType.fund => 'Valor variable',
    _ => 'Sin vencimiento',
  };
}

// --- Cálculos ---

/// Rendimientos registrados en el plazo actual: después de [Investment.startOn]
/// (al renovar, los intereses del plazo anterior quedan como capital).
int termReturns(Investment i, String accountId, List<MovementView> views) =>
    views
        .where(
          (v) =>
              v.movement.accountId == accountId &&
              v.movement.type != MovementType.transfer &&
              v.movement.occurredOn.isAfter(i.startOn),
        )
        .fold(
          0,
          (sum, v) =>
              sum +
              (v.movement.type == MovementType.income
                  ? v.movement.copCents
                  : -v.movement.copCents),
        );

/// Redondea a pesos: una estimación no necesita centavos.
int _pesos(num cents) => (cents / 100).round() * 100;

/// Estimaciones del plazo actual, en pesos enteros. Son aproximadas: cada
/// banco tiene su convención y retiene impuestos.
class InvestmentEstimate {
  InvestmentEstimate(this.investment, this.balanceCents, this.termReturnsCents);

  final Investment investment;
  final int balanceCents;
  final int termReturnsCents;

  /// Capital con el que empezó el plazo actual.
  int get baseCents => balanceCents - termReturnsCents;

  int? get _rate => investment.rateBp;

  /// Intereses de todo el plazo.
  int? get termInterest {
    final rate = _rate;
    final maturity = investment.maturityOn;
    if (rate == null || maturity == null) return null;
    final days = daysBetween(investment.startOn, maturity);
    if (investment.payout == Payout.monthly) {
      final months = (days / (365 / 12)).round();
      return _pesos(baseCents * monthlyRate(rate)) * months;
    }
    return _pesos(interestCents(baseCents, rate, days));
  }

  /// Intereses causados desde el inicio hasta [day] (o el vencimiento).
  int? accruedTo(DateTime day) {
    final rate = _rate;
    if (rate == null) return null;
    final maturity = investment.maturityOn;
    final end = maturity != null && day.isAfter(maturity) ? maturity : day;
    return _pesos(
      interestCents(baseCents, rate, daysBetween(investment.startOn, end)),
    );
  }

  /// Intereses de un mes con el saldo actual.
  int? get monthly {
    final rate = _rate;
    return rate == null ? null : _pesos(balanceCents * monthlyRate(rate));
  }

  /// Lo que se propone al registrar un rendimiento el día [day].
  int? suggestedReturn(DateTime day) {
    if (_rate == null || investment.type == InvestmentType.fund) return null;
    if (investment.type == InvestmentType.highYield) return monthly;
    if (investment.payout == Payout.monthly) {
      return _pesos(baseCents * monthlyRate(_rate!));
    }
    return pending(day);
  }

  /// Causado y aún no registrado.
  int pending(DateTime day) {
    final accrued = accruedTo(day);
    if (accrued == null) return 0;
    return accrued > termReturnsCents ? accrued - termReturnsCents : 0;
  }
}

// --- Lista ---

class InvestmentsPage extends StatefulWidget {
  const InvestmentsPage({super.key, required this.db});

  final AppDatabase db;

  @override
  State<InvestmentsPage> createState() => _InvestmentsPageState();
}

class _InvestmentsPageState extends State<InvestmentsPage> {
  late final _balances = widget.db.accountBalances().watch();

  Future<void> _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Inversiones y préstamos')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Nueva'),
        onPressed: () => _open(InvestmentForm(db: widget.db)),
      ),
      body: StreamBuilder(
        stream: _balances,
        builder: (context, snapshot) {
          final all = (snapshot.data ?? const <AccountBalance>[])
              .where((b) => b.isInvestment)
              .toList();
          // Primero lo que vence antes; lo que no tiene plazo, al final.
          int order(AccountBalance b) =>
              b.investment!.maturityOn?.millisecondsSinceEpoch ??
              DateTime(9999).millisecondsSinceEpoch;
          final open = all.where((b) => b.isOpen).toList()
            ..sort((a, b) => order(a).compareTo(order(b)));
          final closed = all.where((b) => !b.isOpen).toList();
          if (snapshot.hasData && all.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  'Registra aquí tus CDT, cuentas de alto rendimiento, '
                  'fondos y el dinero que le prestas a otras personas.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.onSurfaceVariant),
                ),
              ),
            );
          }
          int sum(int Function(AccountBalance) f) =>
              open.fold(0, (total, b) => total + f(b));
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total invertido',
                      style: styles.bodySmall?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        formatMoney(sum((b) => b.balanceCents)),
                        style: amountStyle,
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Divider(),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Figure(
                            label: 'Capital aportado',
                            value: formatMoney(sum((b) => b.principalCents)),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Figure(
                            label: 'Rendimientos',
                            value: formatSigned(sum((b) => b.returnsCents)),
                            color: MymoColors.of(context).income,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (open.isNotEmpty)
                SectionHeader(
                  'Ordenadas por vencimiento',
                  trailing: open.length == 1
                      ? '1 activa'
                      : '${open.length} activas',
                ),
              for (final b in open)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _card(b),
                ),
              if (closed.isNotEmpty) ...[
                const SectionHeader('Cerradas'),
                for (final b in closed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _card(b),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _card(AccountBalance b) {
    final i = b.investment!;
    final c = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    final rate = rateLabel(i);
    final muted = styles.bodySmall?.copyWith(color: c.onSurfaceVariant);
    return SectionCard(
      padding: const EdgeInsets.all(16),
      onTap: () =>
          _open(InvestmentDetail(db: widget.db, accountId: b.account.id)),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _kicker(i),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: styles.bodySmall?.copyWith(
                        color: b.isOpen ? c.primary : c.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(b.account.name, style: styles.titleMedium),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(formatMoney(b.balanceCents), style: figureStyle),
                  if (b.returnsCents != 0)
                    Text(
                      formatSigned(b.returnsCents),
                      style: styles.bodySmall?.copyWith(
                        color: b.returnsCents > 0
                            ? MymoColors.of(context).income
                            : c.error,
                      ),
                    ),
                ],
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  b.isOpen
                      ? _termText(i)
                      : 'Cerrada el ${_longDate.format(i.closedOn!)}',
                  style: muted,
                ),
              ),
              if (rate != null && b.isOpen)
                Text(rate, style: monoStyle.copyWith(color: c.onSurface)),
            ],
          ),
        ],
      ),
    );
  }
}

// --- Ficha ---

class InvestmentDetail extends StatefulWidget {
  const InvestmentDetail({
    super.key,
    required this.db,
    required this.accountId,
  });

  final AppDatabase db;
  final String accountId;

  @override
  State<InvestmentDetail> createState() => _InvestmentDetailState();
}

class _InvestmentDetailState extends State<InvestmentDetail> {
  AppDatabase get db => widget.db;

  late final _balance = db.accountBalances().watch().map(
    (all) => all.where((b) => b.account.id == widget.accountId).firstOrNull,
  );
  late final _movements = db.movementViews(accountId: widget.accountId).watch();

  Future<void> _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _recordReturn(AccountBalance b, InvestmentEstimate e) async {
    final isFund = b.investment!.type == InvestmentType.fund;
    final suggested = isFund ? b.balanceCents : e.suggestedReturn(today());
    final cents = await showDialog<int>(
      context: context,
      builder: (_) => _AmountDialog(
        title: isFund ? 'Actualizar valor' : 'Registrar rendimiento',
        label: isFund ? 'Valor actual en COP' : 'Rendimiento recibido en COP',
        helper: isFund
            ? 'La diferencia con el saldo se registra como rendimiento'
            : suggested == null
            ? 'Lo que de verdad llegó, después de retenciones'
            : 'Valor estimado: corrígelo con lo que de verdad llegó',
        initialCents: suggested,
      ),
    );
    if (cents == null) return;
    await db.recordReturn(
      b.account.id,
      isFund ? cents - b.balanceCents : cents,
      today(),
    );
  }

  Future<void> _renew(AccountBalance b, InvestmentEstimate e) async {
    final i = b.investment!;
    final maturity = i.maturityOn!;
    final on = maturity.isAfter(today()) ? today() : maturity;
    final result = await showDialog<_Renewal>(
      context: context,
      builder: (_) => _RenewDialog(
        on: on,
        interestCents: i.payout == Payout.monthly ? 0 : e.pending(on),
        rateBp: i.rateBp,
        // Mismo plazo que el anterior.
        maturity: on.add(
          Duration(days: daysBetween(i.startOn, maturity).clamp(1, 36500)),
        ),
      ),
    );
    if (result == null) return;
    await db.renewInvestment(
      b.account.id,
      on: on,
      interestCents: result.interestCents,
      maturityOn: result.maturity,
      rateBp: result.rateBp,
    );
  }

  Future<void> _liquidate(
    AccountBalance b,
    InvestmentEstimate e,
    String? associatedId,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final accounts = [
      for (final other in await db.accountBalances().get())
        if (!other.isInvestment) other.account,
    ];
    if (!mounted) return;
    final i = b.investment!;
    final atMaturity =
        i.type != InvestmentType.fund &&
        i.type != InvestmentType.highYield &&
        i.payout != Payout.monthly;
    final result = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _LiquidateDialog(
        accounts: accounts,
        accountId: accounts.any((a) => a.id == associatedId)
            ? associatedId
            : accounts.firstOrNull?.id,
        receivedCents: b.balanceCents + (atMaturity ? e.pending(today()) : 0),
        balanceCents: b.balanceCents,
        isLoan: i.type.isLoan,
      ),
    );
    if (result == null) return;
    await db.liquidateInvestment(
      b.account.id,
      toAccountId: result.$2,
      receivedCents: result.$1,
      on: today(),
    );
    messenger.showSnackBar(
      const SnackBar(content: Text('Liquidada. Queda en el historial.')),
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _balance,
    builder: (context, balance) => StreamBuilder(
      stream: _movements,
      builder: (context, movements) {
        final b = balance.data;
        return Scaffold(
          appBar: AppBar(
            title: Text(b?.account.name ?? ''),
            actions: [
              if (b != null)
                IconButton(
                  tooltip: 'Editar',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _open(InvestmentForm(db: db, existing: b)),
                ),
            ],
          ),
          body: b == null || !movements.hasData
              ? const Center(child: CircularProgressIndicator())
              : _body(b, movements.data!),
        );
      },
    ),
  );

  Widget _body(AccountBalance b, List<MovementView> views) {
    final i = b.investment!;
    final c = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    final income = MymoColors.of(context).income;
    final e = InvestmentEstimate(
      i,
      b.balanceCents,
      termReturns(i, b.account.id, views),
    );
    final rate = rateLabel(i);
    final isLoan = i.type.isLoan;
    // La cuenta de donde salió la apertura: la entrada más antigua.
    final associated = views
        .where((v) => v.movement.toAccountId == b.account.id)
        .lastOrNull
        ?.account;
    final maturity = i.maturityOn;

    final calc = <(String, String)>[
      if (i.rateBp case final bp?)
        (
          'Tasa',
          '${formatRate(bp)} EA · ${formatRate(monthlyBpFromEa(bp))} mensual',
        ),
      if (i.payout != null)
        (
          'Pago de intereses',
          i.payout == Payout.monthly ? 'Mensual' : 'Al vencimiento',
        ),
      ('Inicio del plazo', _longDate.format(i.startOn)),
      if (e.termInterest case final cents?)
        ('Intereses del plazo', formatMoney(cents)),
      // Solo tiene sentido si los intereses se pagan al final.
      if (b.isOpen &&
          maturity != null &&
          maturity.isAfter(today()) &&
          i.payout != Payout.monthly)
        if (e.accruedTo(today()) case final cents?)
          ('Causado a hoy', formatMoney(cents)),
      if (i.type == InvestmentType.highYield)
        if (e.monthly case final cents?)
          ('Al mes con este saldo', formatMoney(cents)),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _kicker(i),
                          style: styles.bodySmall?.copyWith(color: c.primary),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            formatMoney(b.balanceCents),
                            style: amountStyle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (rate != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: ShapeDecoration(
                        color: c.secondaryContainer,
                        shape: const StadiumBorder(),
                      ),
                      child: Text(
                        rate,
                        style: monoStyle.copyWith(
                          color: c.onSecondaryContainer,
                        ),
                      ),
                    ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(),
              ),
              Row(
                children: [
                  Expanded(
                    child: Figure(
                      label: isLoan ? 'Prestado' : 'Capital aportado',
                      value: formatMoney(b.principalCents),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Figure(
                      label: isLoan ? 'Intereses' : 'Rendimientos',
                      value: formatSigned(b.returnsCents),
                      color: b.returnsCents < 0 ? c.error : income,
                    ),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(),
              ),
              if (!b.isOpen)
                FactRow('Cerrada', _longDate.format(i.closedOn!))
              else if (maturity != null)
                FactRow('Vencimiento', _maturityFact(maturity)),
              if (i.counterparty.isNotEmpty)
                FactRow(isLoan ? 'Persona' : 'Entidad', i.counterparty),
              if (associated != null)
                FactRow('Cuenta asociada', associated.name),
              if (i.note.isNotEmpty) FactRow('Nota', i.note),
            ],
          ),
        ),
        if (b.isOpen) ...[
          const SizedBox(height: 16),
          _actions(b, e, associated?.id),
        ],
        if (calc.isNotEmpty) ...[
          const SectionHeader('Cálculos aproximados'),
          SectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              children: [
                for (final (label, value) in calc) FactRow(label, value),
              ],
            ),
          ),
        ],
        SectionHeader(
          'Historial de movimientos',
          trailing: views.length == 1
              ? '1 registro'
              : '${views.length} registros',
        ),
        if (views.isNotEmpty)
          ListCard(
            children: [for (final v in views) _historyTile(v, b, isLoan)],
          ),
      ],
    );
  }

  Widget _actions(AccountBalance b, InvestmentEstimate e, String? associated) {
    final i = b.investment!;
    final isLoan = i.type.isLoan;
    final canRenew = i.type.hasMaturity && i.maturityOn != null && !isLoan;

    void addMoney() => _open(
      MovementForm(
        db: db,
        initialType: MovementType.transfer,
        initialAccountId: associated,
        initialToAccountId: b.account.id,
      ),
    );
    void withdraw() => _open(
      MovementForm(
        db: db,
        initialType: MovementType.transfer,
        initialAccountId: b.account.id,
        initialToAccountId: associated,
      ),
    );

    final tiles = [
      ActionTile(
        icon: Icons.trending_up,
        label: i.type == InvestmentType.fund
            ? 'Actualizar'
            : isLoan
            ? 'Intereses'
            : 'Rendimiento',
        highlighted: true,
        onTap: () => _recordReturn(b, e),
      ),
      ActionTile(
        icon: Icons.add_circle_outline,
        label: isLoan ? 'Prestar más' : 'Abonar',
        onTap: addMoney,
      ),
      if (canRenew)
        ActionTile(
          icon: Icons.autorenew,
          label: 'Renovar',
          onTap: () => _renew(b, e),
        )
      else
        ActionTile(
          icon: Icons.call_received,
          label: isLoan ? 'Cobrar' : 'Retirar',
          onTap: withdraw,
        ),
      ActionTile(
        icon: Icons.task_alt,
        label: 'Liquidar',
        destructive: true,
        onTap: () => _liquidate(b, e, associated),
      ),
    ];
    return Row(
      children: [
        for (final (index, tile) in tiles.indexed) ...[
          if (index > 0) const SizedBox(width: 8),
          Expanded(child: tile),
        ],
      ],
    );
  }

  Widget _historyTile(MovementView v, AccountBalance b, bool isLoan) {
    final m = v.movement;
    final c = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    final incoming = m.type == MovementType.transfer
        ? m.toAccountId == b.account.id
        : m.type == MovementType.income;
    final (icon, fallback) = switch (m.type) {
      MovementType.income => (Icons.trending_up, 'Rendimiento'),
      MovementType.expense => (Icons.trending_down, 'Ajuste'),
      MovementType.transfer when incoming => (
        Icons.account_balance_outlined,
        isLoan ? 'Préstamo' : 'Abono',
      ),
      MovementType.transfer => (
        Icons.call_made,
        isLoan ? 'Pago recibido' : 'Retiro',
      ),
    };
    final title = switch (m.note) {
      '' => fallback,
      'Apertura' => 'Apertura de ${_shortTypeNames[b.investment!.type]}',
      final note => note,
    };
    final other = m.type != MovementType.transfer
        ? null
        : incoming
        ? v.account.name
        : v.toAccount?.name;
    final cents = incoming ? m.copCents : -m.copCents;
    return ListTile(
      leading: Icon(icon, color: c.primary),
      title: Text(title, style: styles.titleMedium),
      subtitle: Text(
        [DateFormat('d MMM yyyy').format(m.occurredOn), ?other].join(' · '),
        style: styles.bodySmall?.copyWith(color: c.onSurfaceVariant),
      ),
      trailing: Text(
        m.type == MovementType.transfer
            ? formatMoney(cents)
            : formatSigned(cents),
        style: figureStyle.copyWith(
          color: m.type == MovementType.income
              ? MymoColors.of(context).income
              : m.type == MovementType.expense
              ? c.error
              : null,
        ),
      ),
      onTap: () => _open(MovementForm(db: db, movement: m)),
    );
  }
}

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({
    required this.title,
    required this.label,
    required this.helper,
    this.initialCents,
  });

  final String title;
  final String label;
  final String helper;
  final int? initialCents;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final _text = TextEditingController(
    text: widget.initialCents == null || widget.initialCents! <= 0
        ? ''
        : formatNumber(widget.initialCents!),
  );
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final cents = parseCents(_text.text);
    if (cents == null) {
      setState(() => _error = 'Valor no válido');
      return;
    }
    Navigator.of(context).pop(cents);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      key: const Key('dialogAmount'),
      controller: _text,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.helper,
        helperMaxLines: 2,
        errorText: _error,
      ),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      TextButton(onPressed: _save, child: const Text('Guardar')),
    ],
  );
}

class _Renewal {
  const _Renewal(this.interestCents, this.rateBp, this.maturity);

  final int interestCents;
  final int? rateBp;
  final DateTime maturity;
}

class _RenewDialog extends StatefulWidget {
  const _RenewDialog({
    required this.on,
    required this.interestCents,
    required this.rateBp,
    required this.maturity,
  });

  final DateTime on;
  final int interestCents;
  final int? rateBp;
  final DateTime maturity;

  @override
  State<_RenewDialog> createState() => _RenewDialogState();
}

class _RenewDialogState extends State<_RenewDialog> {
  late final _interest = TextEditingController(
    text: formatNumber(widget.interestCents),
  );
  late final _rate = TextEditingController(
    text: widget.rateBp == null ? '' : formatNumber(widget.rateBp!),
  );
  late var _maturity = widget.maturity;
  String? _error;

  @override
  void dispose() {
    _interest.dispose();
    _rate.dispose();
    super.dispose();
  }

  void _save() {
    final interest = parseCents(_interest.text);
    final rate = _rate.text.trim().isEmpty ? null : parseCents(_rate.text);
    if (interest == null || (_rate.text.trim().isNotEmpty && rate == null)) {
      setState(() => _error = 'Revisa los valores');
      return;
    }
    if (!_maturity.isAfter(widget.on)) {
      setState(() => _error = 'El vencimiento debe ser después de hoy');
      return;
    }
    Navigator.of(context).pop(_Renewal(interest, rate, _maturity));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Renovar'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Los intereses del plazo que termina quedan invertidos y empieza '
            'un plazo nuevo el ${_longDate.format(widget.on)}.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('renewInterest'),
            controller: _interest,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Intereses del plazo en COP',
              helperText: widget.interestCents == 0
                  ? 'En 0 si ya los registraste, por ejemplo cada mes'
                  : 'Estimado: corrígelo con lo que pagó el banco',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('renewRate'),
            controller: _rate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Nueva tasa % EA'),
          ),
          const SizedBox(height: 12),
          LabeledField(
            label: 'Nuevo vencimiento',
            child: TapField(
              text: _longDate.format(_maturity),
              icon: Icons.calendar_today_outlined,
              errorText: _error,
              onTap: () async {
                final day = await pickDay(context, _maturity);
                if (day != null) setState(() => _maturity = day);
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      TextButton(onPressed: _save, child: const Text('Renovar')),
    ],
  );
}

class _LiquidateDialog extends StatefulWidget {
  const _LiquidateDialog({
    required this.accounts,
    required this.accountId,
    required this.receivedCents,
    required this.balanceCents,
    required this.isLoan,
  });

  final List<Account> accounts;
  final String? accountId;
  final int receivedCents;
  final int balanceCents;
  final bool isLoan;

  @override
  State<_LiquidateDialog> createState() => _LiquidateDialogState();
}

class _LiquidateDialogState extends State<_LiquidateDialog> {
  late final _received = TextEditingController(
    text: formatNumber(widget.receivedCents.clamp(0, maxCents)),
  );
  late var _accountId = widget.accountId;
  String? _error;

  @override
  void dispose() {
    _received.dispose();
    super.dispose();
  }

  void _save() {
    final cents = parseCents(_received.text);
    if (cents == null) {
      setState(() => _error = 'Valor no válido');
      return;
    }
    if (_accountId == null) {
      setState(() => _error = 'Primero crea una cuenta');
      return;
    }
    Navigator.of(context).pop((cents, _accountId!));
  }

  @override
  Widget build(BuildContext context) {
    final cents = parseCents(_received.text);
    final diff = cents == null ? 0 : cents - widget.balanceCents;
    return AlertDialog(
      title: const Text('Liquidar'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('received'),
              controller: _received,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: widget.isLoan
                    ? 'Te pagaron en total'
                    : 'Recibiste en total',
                helperText: diff == 0
                    ? 'Igual al saldo actual'
                    : '${formatSigned(diff)} frente al saldo: se registra '
                          '${diff > 0 ? 'como rendimiento' : 'como pérdida'}',
                helperMaxLines: 3,
                errorText: _error,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            LabeledField(
              label: 'Pasa a la cuenta',
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _accountId,
                icon: const Icon(Icons.expand_more),
                style: Theme.of(context).textTheme.bodyLarge,
                items: [
                  for (final a in widget.accounts)
                    DropdownMenuItem(
                      value: a.id,
                      child: Text(a.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) => setState(() => _accountId = id),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Queda cerrada y se conserva en el historial.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        TextButton(onPressed: _save, child: const Text('Liquidar')),
      ],
    );
  }
}

// --- Formulario ---

class InvestmentForm extends StatefulWidget {
  const InvestmentForm({super.key, required this.db, this.existing});

  final AppDatabase db;

  /// La inversión a editar; null para crear una nueva.
  final AccountBalance? existing;

  @override
  State<InvestmentForm> createState() => _InvestmentFormState();
}

class _InvestmentFormState extends State<InvestmentForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _counterparty = TextEditingController();
  final _amount = TextEditingController();
  final _rate = TextEditingController();
  final _note = TextEditingController();

  var _type = InvestmentType.cdt;

  /// Última modalidad de inversión elegida, para volver a ella desde préstamo.
  var _investmentType = InvestmentType.cdt;
  var _rateIsMonthly = false;
  var _payout = Payout.atMaturity;
  var _start = today();
  DateTime? _maturity;
  String? _maturityError;
  String? _fromAccountId;
  List<Account> _accounts = const [];
  var _saving = false;

  bool get _isNew => widget.existing == null;
  bool get _isLoan => _type.isLoan;

  @override
  void initState() {
    super.initState();
    if (widget.existing case final b?) {
      final i = b.investment!;
      _type = i.type;
      if (!i.type.isLoan) _investmentType = i.type;
      _name.text = b.account.name;
      _counterparty.text = i.counterparty;
      _rateIsMonthly = i.type.isLoan;
      if (i.rateBp case final bp?) {
        _rate.text = formatNumber(_rateIsMonthly ? monthlyBpFromEa(bp) : bp);
      }
      _payout = i.payout ?? Payout.atMaturity;
      _start = i.startOn;
      _maturity = i.maturityOn;
      _note.text = i.note;
    }
    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    final balances = await widget.db.accountBalances().get();
    if (!mounted) return;
    setState(() {
      _accounts = [
        for (final b in balances)
          if (!b.isInvestment) b.account,
      ];
      _fromAccountId = _accounts.firstOrNull?.id;
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _counterparty, _amount, _rate, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _setKind(bool loan) => setState(() {
    if (loan == _isLoan) return;
    _type = loan ? InvestmentType.loan : _investmentType;
    // Los préstamos entre personas se pactan al mes.
    _rateIsMonthly = loan;
  });

  /// Tasa escrita, convertida a EA.
  int? get _rateBp {
    if (_rate.text.trim().isEmpty) return null;
    final bp = parseCents(_rate.text);
    if (bp == null) return null;
    return _rateIsMonthly ? eaBpFromMonthly(bp) : bp;
  }

  Future<void> _pickStart() async {
    final day = await pickDay(context, _start);
    if (day != null) setState(() => _start = day);
  }

  Future<void> _pickMaturity() async {
    final day = await pickDay(
      context,
      _maturity ?? _start.add(const Duration(days: 180)),
    );
    if (day != null) setState(() => _maturity = day);
  }

  bool _validateMaturity() {
    String? error;
    final maturity = _maturity;
    if (_type.hasMaturity) {
      if (maturity == null && _type == InvestmentType.cdt) {
        error = 'Un CDT necesita vencimiento';
      } else if (maturity != null && !maturity.isAfter(_start)) {
        error = 'Debe ser después del inicio';
      }
    }
    setState(() => _maturityError = error);
    return error == null;
  }

  Future<void> _save() async {
    final valid = _formKey.currentState!.validate();
    if (_saving || !_validateMaturity() || !valid) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await widget.db.saveInvestment(
        accountId: widget.existing?.account.id,
        name: _name.text,
        type: _type,
        counterparty: _counterparty.text,
        rateBp: _type.hasRate ? _rateBp : null,
        startOn: _start,
        maturityOn: _maturity,
        payout: _payout,
        note: _note.text,
        amountCents: _isNew ? parseCents(_amount.text)! : 0,
        fromAccountId: _fromAccountId,
      );
      navigator.pop();
    } catch (error) {
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'No se pudo guardar: '
            '${error is ArgumentError ? error.message : error}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 16);
    final rate = _rateBp;
    final isCdt = _type == InvestmentType.cdt;
    final styles = Theme.of(context).textTheme;
    final muted = styles.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final what = _isLoan ? 'préstamo' : 'inversión';

    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'Nueva inversión o préstamo' : 'Editar $what'),
      ),
      body: Form(
        key: _formKey,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_isNew) ...[
                    PillTabs<bool>(
                      values: const [false, true],
                      label: (loan) => loan ? 'Préstamo' : 'Inversión',
                      selected: _isLoan,
                      onChanged: _setKind,
                    ),
                    gap,
                    AmountCard(
                      label: _isLoan ? 'Monto prestado' : 'Capital inicial',
                      fieldKey: const Key('amount'),
                      controller: _amount,
                      currency: Currency.cop,
                      validator: (t) {
                        final cents = parseCents(t ?? '');
                        return cents == null || cents == 0
                            ? 'Valor no válido'
                            : null;
                      },
                    ),
                    gap,
                  ],
                  if (!_isLoan) ...[
                    LabeledField(
                      label: 'Modalidad',
                      child: DropdownButtonFormField<InvestmentType>(
                        key: const Key('modality'),
                        isExpanded: true,
                        initialValue: _type,
                        icon: const Icon(Icons.expand_more),
                        style: Theme.of(context).textTheme.bodyLarge,
                        items: [
                          for (final type in InvestmentType.values)
                            if (!type.isLoan)
                              DropdownMenuItem(
                                value: type,
                                child: Text(investmentTypeNames[type]!),
                              ),
                        ],
                        onChanged: (type) => setState(() {
                          _type = type!;
                          _investmentType = type;
                        }),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(_typeHelp[_type]!, style: muted),
                    gap,
                  ],
                  LabeledField(
                    label: 'Nombre',
                    child: TextFormField(
                      key: const Key('name'),
                      controller: _name,
                      maxLength: 60,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: _isLoan ? 'Préstamo a Juan' : 'CDT 180 días',
                        counterText: '',
                      ),
                      validator: (t) =>
                          t!.trim().isEmpty ? 'Escribe un nombre' : null,
                    ),
                  ),
                  gap,
                  LabeledField(
                    label: _isLoan ? 'Persona' : 'Entidad (opcional)',
                    child: TextFormField(
                      key: const Key('counterparty'),
                      controller: _counterparty,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        hintText: _isLoan
                            ? 'A quién le prestaste'
                            : 'Bancolombia',
                      ),
                      validator: (t) => _isLoan && t!.trim().isEmpty
                          ? 'Escribe a quién le prestaste'
                          : null,
                    ),
                  ),
                  if (_isNew) ...[
                    gap,
                    LabeledField(
                      label: 'Cuenta de origen',
                      child: DropdownButtonFormField<String?>(
                        isExpanded: true,
                        key: ValueKey(_accounts.length),
                        initialValue: _fromAccountId,
                        icon: const Icon(Icons.expand_more),
                        style: Theme.of(context).textTheme.bodyLarge,
                        items: [
                          for (final a in _accounts)
                            DropdownMenuItem(
                              value: a.id,
                              child: Text(
                                a.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          DropdownMenuItem(
                            child: Text(
                              _isLoan
                                  ? 'Ya estaba prestado (no mover)'
                                  : 'Ya estaba invertido (no mover)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        onChanged: (id) => setState(() => _fromAccountId = id),
                      ),
                    ),
                  ],
                  if (_type.hasRate) ...[
                    gap,
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: LabeledField(
                            label: isCdt ? 'Tasa esperada' : 'Tasa (opcional)',
                            child: TextFormField(
                              key: const Key('rate'),
                              controller: _rate,
                              style: monoStyle.copyWith(fontSize: 15),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                hintText: '10,8',
                                helperText: rate == null
                                    ? ' '
                                    : _rateIsMonthly
                                    ? '= ${formatRate(rate)} EA'
                                    : '= ${formatRate(monthlyBpFromEa(rate))} mensual',
                              ),
                              validator: (t) {
                                if (t!.trim().isEmpty) {
                                  return isCdt ? 'Un CDT necesita tasa' : null;
                                }
                                return _rateBp == null
                                    ? 'Valor no válido'
                                    : null;
                              },
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 136,
                          child: LabeledField(
                            label: 'Periodicidad',
                            child: DropdownButtonFormField<bool>(
                              key: ValueKey('periodicity-$_rateIsMonthly'),
                              isExpanded: true,
                              initialValue: _rateIsMonthly,
                              icon: const Icon(Icons.expand_more),
                              style: Theme.of(context).textTheme.bodyLarge,
                              items: const [
                                DropdownMenuItem(
                                  value: false,
                                  child: Text('% EA'),
                                ),
                                DropdownMenuItem(
                                  value: true,
                                  child: Text('% mensual'),
                                ),
                              ],
                              onChanged: (monthly) =>
                                  setState(() => _rateIsMonthly = monthly!),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  gap,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: LabeledField(
                          label: 'Inicio',
                          child: TapField(
                            key: const Key('start'),
                            text: shortDate(_start, withYear: true),
                            icon: Icons.calendar_today_outlined,
                            onTap: _pickStart,
                          ),
                        ),
                      ),
                      if (_type.hasMaturity) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: LabeledField(
                            label: isCdt ? 'Vencimiento' : 'Vence (opcional)',
                            child: TapField(
                              key: const Key('maturity'),
                              text: _maturity == null
                                  ? 'Elegir'
                                  : shortDate(_maturity!, withYear: true),
                              muted: _maturity == null,
                              icon: Icons.calendar_today_outlined,
                              errorText: _maturityError,
                              onTap: _pickMaturity,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (isCdt) ...[
                    const SizedBox(height: 8),
                    // Los CDT se pactan en días.
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final days in const [90, 180, 360])
                          ActionChip(
                            label: Text('$days días'),
                            onPressed: () => setState(() {
                              _maturity = _start.add(Duration(days: days));
                              _maturityError = null;
                            }),
                          ),
                      ],
                    ),
                    gap,
                    LabeledField(
                      label: 'Pago de intereses',
                      child: PillTabs<Payout>(
                        values: Payout.values,
                        label: (p) =>
                            p == Payout.monthly ? 'Mensual' : 'Al vencimiento',
                        selected: _payout,
                        onChanged: (p) => setState(() => _payout = p),
                      ),
                    ),
                  ],
                  gap,
                  LabeledField(
                    label: 'Nota',
                    child: TextFormField(
                      key: const Key('note'),
                      controller: _note,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Ej. Renovación automática al vencimiento',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_isNew ? 'Guardar $what' : 'Guardar'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
