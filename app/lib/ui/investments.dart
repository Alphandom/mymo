import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../finance.dart';
import '../money.dart';
import 'movement_form.dart';

const investmentTypeNames = {
  InvestmentType.cdt: 'CDT',
  InvestmentType.highYield: 'Alto rendimiento',
  InvestmentType.fund: 'Fondo',
  InvestmentType.loan: 'Préstamo',
};

const _typeHelp = {
  InvestmentType.cdt:
      'Tasa fija por un plazo. No se retira antes del vencimiento.',
  InvestmentType.highYield:
      'Cuenta o bolsillo con tasa variable. Retiras cuando quieras.',
  InvestmentType.fund:
      'FIC, fiducia o pensión voluntaria. Su valor sube o baja: '
      'lo actualizas de vez en cuando.',
  InvestmentType.loan: 'Dinero que le prestaste a una persona.',
};

final _dayFormat = DateFormat("d 'de' MMM 'de' yyyy");

DateTime _today() => DateUtils.dateOnly(DateTime.now());

/// Vencimiento, si la inversión tiene plazo.
DateTime? maturityOf(Investment i) =>
    i.termMonths == null ? null : addMonths(i.startOn, i.termMonths!);

/// Intereses pactados para todo el plazo, si hay tasa y plazo.
int? expectedInterest(Investment i, int principalCents) {
  final rate = i.rateBp;
  final maturity = maturityOf(i);
  if (rate == null || maturity == null) return null;
  if (i.payout == Payout.monthly) {
    return (principalCents * monthlyRate(rate)).round() * i.termMonths!;
  }
  return interestCents(principalCents, rate, daysBetween(i.startOn, maturity));
}

String _maturityText(DateTime maturity) {
  final days = daysBetween(_today(), maturity);
  final when = _dayFormat.format(maturity);
  if (days > 1) return 'Vence el $when, en $days días';
  if (days == 1) return 'Vence mañana';
  if (days == 0) return 'Vence hoy';
  return 'Venció el $when';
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
              maturityOf(b.investment!)?.millisecondsSinceEpoch ??
              DateTime(9999).millisecondsSinceEpoch;
          final open = all.where((b) => b.isOpen).toList()
            ..sort((a, b) => order(a).compareTo(order(b)));
          final closed = all.where((b) => !b.isOpen).toList();
          if (snapshot.hasData && all.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: Text(
                  'Registra aquí tus CDT, cuentas de alto rendimiento, '
                  'fondos y el dinero que le prestas a otras personas.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final total = open.fold(0, (sum, b) => sum + b.balanceCents);
          final returns = open.fold(0, (sum, b) => sum + b.returnsCents);
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              Card(
                margin: const EdgeInsets.all(16),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Text('Invertido y prestado', style: styles.labelMedium),
                      FittedBox(
                        child: Text(
                          formatMoney(total),
                          style: styles.headlineMedium,
                        ),
                      ),
                      Text('Rendimientos registrados: ${formatMoney(returns)}'),
                    ],
                  ),
                ),
              ),
              for (final b in open) _tile(b),
              if (closed.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text('Cerradas', style: styles.labelLarge),
                ),
                for (final b in closed) _tile(b),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _tile(AccountBalance b) {
    final i = b.investment!;
    final maturity = maturityOf(i);
    final details = [
      investmentTypeNames[i.type]!,
      if (i.counterparty.isNotEmpty) i.counterparty,
      if (i.rateBp != null) '${formatRate(i.rateBp!)} EA',
    ].join(' · ');
    return ListTile(
      title: Text(b.account.name),
      subtitle: Text(
        b.isOpen && maturity != null
            ? '$details\n${_maturityText(maturity)}'
            : details,
      ),
      isThreeLine: b.isOpen && maturity != null,
      trailing: Text(
        formatMoney(b.balanceCents),
        style: Theme.of(context).textTheme.titleSmall,
      ),
      onTap: () =>
          _open(InvestmentDetail(db: widget.db, accountId: b.account.id)),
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

  Future<void> _recordReturn(AccountBalance b) async {
    final isFund = b.investment!.type == InvestmentType.fund;
    final cents = await showDialog<int>(
      context: context,
      builder: (_) => _AmountDialog(
        title: isFund ? 'Actualizar valor' : 'Registrar intereses',
        label: isFund ? 'Valor actual en COP' : 'Intereses recibidos en COP',
        helper: isFund
            ? 'La diferencia con el saldo se registra como rendimiento'
            : 'Lo que de verdad llegó, después de retenciones',
      ),
    );
    if (cents == null) return;
    await db.recordReturn(
      b.account.id,
      isFund ? cents - b.balanceCents : cents,
      _today(),
    );
  }

  Future<void> _close() async {
    final messenger = ScaffoldMessenger.of(context);
    final closed = await db.closeInvestment(widget.accountId, _today());
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          closed
              ? 'Cerrada. Queda en el historial.'
              : 'Para cerrarla, su saldo debe quedar en cero: '
                    'retira primero el dinero.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _balance,
    builder: (context, snapshot) {
      final b = snapshot.data;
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
        body: b == null
            ? const Center(child: CircularProgressIndicator())
            : _body(b),
      );
    },
  );

  Widget _body(AccountBalance b) {
    final i = b.investment!;
    final styles = Theme.of(context).textTheme;
    final maturity = maturityOf(i);
    final rate = i.rateBp;
    final expected = expectedInterest(i, b.principalCents);
    final facts = <(String, String)>[
      ('Tipo', investmentTypeNames[i.type]!),
      if (i.counterparty.isNotEmpty)
        (i.type == InvestmentType.loan ? 'Persona' : 'Entidad', i.counterparty),
      ('Aportado', formatMoney(b.principalCents)),
      ('Rendimientos registrados', formatMoney(b.returnsCents)),
      if (rate != null)
        (
          'Tasa',
          '${formatRate(rate)} EA · ${formatRate(monthlyBpFromEa(rate))} mensual',
        ),
      ('Inicio', _dayFormat.format(i.startOn)),
      if (i.termMonths != null) ('Plazo', '${i.termMonths} meses'),
      if (i.payout != null)
        (
          'Pago de intereses',
          i.payout == Payout.monthly ? 'Mensual' : 'Al vencimiento',
        ),
      if (maturity != null && b.isOpen)
        ('Vencimiento', _maturityText(maturity)),
      if (expected != null)
        ('Intereses pactados (aprox.)', formatMoney(expected)),
      if (rate != null && maturity != null && b.isOpen)
        (
          'Causado a hoy (aprox.)',
          formatMoney(
            interestCents(
              b.principalCents,
              rate,
              daysBetween(
                i.startOn,
                _today().isBefore(maturity) ? _today() : maturity,
              ),
            ),
          ),
        ),
      if (i.type == InvestmentType.highYield && rate != null)
        (
          'Al mes con este saldo (aprox.)',
          formatMoney((b.balanceCents * monthlyRate(rate)).round()),
        ),
      if (!b.isOpen) ('Cerrada', _dayFormat.format(i.closedOn!)),
    ];

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            children: [
              Text('Saldo', style: styles.labelMedium),
              FittedBox(
                child: Text(
                  formatMoney(b.balanceCents),
                  style: styles.headlineMedium,
                ),
              ),
            ],
          ),
        ),
        for (final (label, value) in facts)
          ListTile(
            dense: true,
            title: Text(label),
            trailing: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(value, textAlign: TextAlign.end),
            ),
          ),
        if (b.isOpen)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.trending_up),
                  label: Text(
                    i.type == InvestmentType.fund
                        ? 'Actualizar valor'
                        : 'Registrar intereses',
                  ),
                  onPressed: () => _recordReturn(b),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Agregar dinero'),
                  onPressed: () => _open(
                    MovementForm(
                      db: db,
                      initialType: MovementType.transfer,
                      initialToAccountId: b.account.id,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.call_received),
                  label: Text(
                    i.type == InvestmentType.loan ? 'Recibir pago' : 'Retirar',
                  ),
                  onPressed: () => _open(
                    MovementForm(
                      db: db,
                      initialType: MovementType.transfer,
                      initialAccountId: b.account.id,
                    ),
                  ),
                ),
                TextButton(onPressed: _close, child: const Text('Cerrar')),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text('Movimientos', style: styles.labelLarge),
        ),
        StreamBuilder(
          stream: _movements,
          builder: (context, snapshot) => Column(
            children: [
              for (final v in snapshot.data ?? const <MovementView>[])
                ListTile(
                  dense: true,
                  title: Text(
                    v.movement.type == MovementType.transfer
                        ? '${v.account.name} → ${v.toAccount?.name ?? ''}'
                        : v.category?.name ?? 'Ajuste',
                  ),
                  subtitle: Text(_dayFormat.format(v.movement.occurredOn)),
                  trailing: Text(
                    formatMoney(
                      v.movement.type == MovementType.income ||
                              v.movement.toAccountId == b.account.id
                          ? v.movement.copCents
                          : -v.movement.copCents,
                    ),
                  ),
                  onTap: () =>
                      _open(MovementForm(db: db, movement: v.movement)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({
    required this.title,
    required this.label,
    required this.helper,
  });

  final String title;
  final String label;
  final String helper;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  final _text = TextEditingController();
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
      FilledButton(onPressed: _save, child: const Text('Guardar')),
    ],
  );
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
  final _term = TextEditingController();

  var _type = InvestmentType.cdt;
  var _rateIsMonthly = false;
  var _payout = Payout.atMaturity;
  var _start = _today();
  String? _fromAccountId;
  List<Account> _accounts = const [];
  var _saving = false;

  bool get _isNew => widget.existing == null;
  bool get _hasRate => _type != InvestmentType.fund;
  bool get _hasTerm =>
      _type == InvestmentType.cdt || _type == InvestmentType.loan;

  @override
  void initState() {
    super.initState();
    if (widget.existing case final b?) {
      final i = b.investment!;
      _type = i.type;
      _name.text = b.account.name;
      _counterparty.text = i.counterparty;
      if (i.rateBp != null) _rate.text = formatNumber(i.rateBp!);
      if (i.termMonths != null) _term.text = '${i.termMonths}';
      _payout = i.payout ?? Payout.atMaturity;
      _start = i.startOn;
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
    for (final c in [_name, _counterparty, _amount, _rate, _term]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Tasa escrita, convertida a EA.
  int? get _rateBp {
    if (_rate.text.trim().isEmpty) return null;
    final bp = parseCents(_rate.text);
    if (bp == null) return null;
    return _rateIsMonthly ? eaBpFromMonthly(bp) : bp;
  }

  int? get _termMonths => int.tryParse(_term.text.trim());

  Future<void> _pickStart() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (day != null) setState(() => _start = day);
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await widget.db.saveInvestment(
        accountId: widget.existing?.account.id,
        name: _name.text,
        type: _type,
        counterparty: _counterparty.text,
        rateBp: _hasRate ? _rateBp : null,
        startOn: _start,
        termMonths: _hasTerm ? _termMonths : null,
        payout: _payout,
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
    final term = _termMonths;
    final isCdt = _type == InvestmentType.cdt;
    final isLoan = _type == InvestmentType.loan;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'Nueva inversión' : 'Editar inversión'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final type in InvestmentType.values)
                  ChoiceChip(
                    label: Text(investmentTypeNames[type]!),
                    selected: _type == type,
                    onSelected: (_) => setState(() => _type = type),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _typeHelp[_type]!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            gap,
            TextFormField(
              key: const Key('name'),
              controller: _name,
              maxLength: 60,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Nombre',
                hintText: isLoan ? 'Préstamo a Juan' : 'CDT 6 meses',
                border: const OutlineInputBorder(),
              ),
              validator: (t) => t!.trim().isEmpty ? 'Escribe un nombre' : null,
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: const Key('counterparty'),
              controller: _counterparty,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: isLoan ? 'Persona' : 'Banco o entidad (opcional)',
                border: const OutlineInputBorder(),
              ),
              validator: (t) => isLoan && t!.trim().isEmpty
                  ? 'Escribe a quién le prestaste'
                  : null,
            ),
            if (_isNew) ...[
              gap,
              TextFormField(
                key: const Key('amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Monto en COP',
                  border: OutlineInputBorder(),
                ),
                validator: (t) {
                  final cents = parseCents(t ?? '');
                  return cents == null || cents == 0 ? 'Valor no válido' : null;
                },
              ),
              gap,
              DropdownButtonFormField<String?>(
                isExpanded: true,
                key: ValueKey(_accounts.length),
                initialValue: _fromAccountId,
                decoration: const InputDecoration(
                  labelText: 'De dónde sale el dinero',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final a in _accounts)
                    DropdownMenuItem(
                      value: a.id,
                      child: Text(a.name, overflow: TextOverflow.ellipsis),
                    ),
                  const DropdownMenuItem(
                    child: Text(
                      'Ya estaba invertido (no mover)',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: (id) => setState(() => _fromAccountId = id),
              ),
            ],
            if (_hasRate) ...[
              gap,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('rate'),
                      controller: _rate,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: isCdt ? 'Tasa %' : 'Tasa % (opcional)',
                        border: const OutlineInputBorder(),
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
                        return _rateBp == null ? 'Valor no válido' : null;
                      },
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: false, label: Text('EA')),
                      ButtonSegment(value: true, label: Text('Mes')),
                    ],
                    selected: {_rateIsMonthly},
                    onSelectionChanged: (s) =>
                        setState(() => _rateIsMonthly = s.single),
                  ),
                ],
              ),
            ],
            gap,
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today),
              label: Text('Inicio: ${_dayFormat.format(_start)}'),
              onPressed: _pickStart,
            ),
            if (_hasTerm) ...[
              gap,
              TextFormField(
                key: const Key('term'),
                controller: _term,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: isCdt
                      ? 'Plazo en meses'
                      : 'Plazo en meses (opcional)',
                  border: const OutlineInputBorder(),
                  helperText: term == null || term < 1
                      ? ' '
                      : 'Vence el ${_dayFormat.format(addMonths(_start, term))}',
                ),
                validator: (t) {
                  if (t!.trim().isEmpty) {
                    return isCdt ? 'Un CDT necesita plazo' : null;
                  }
                  final months = _termMonths;
                  return months == null || months < 1 || months > 600
                      ? 'Entre 1 y 600 meses'
                      : null;
                },
                onChanged: (_) => setState(() {}),
              ),
              gap,
              Text(
                'Pago de intereses',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              SegmentedButton<Payout>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: Payout.atMaturity,
                    label: Text('Al vencimiento'),
                  ),
                  ButtonSegment(value: Payout.monthly, label: Text('Mensual')),
                ],
                selected: {_payout},
                onSelectionChanged: (s) => setState(() => _payout = s.single),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
  }
}
