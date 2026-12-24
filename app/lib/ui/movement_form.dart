import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/category_tree.dart';
import '../data/csv.dart';
import '../data/database.dart';
import '../money.dart';
import 'category_picker.dart';

/// Crea un movimiento, o edita [movement] si se pasa.
class MovementForm extends StatefulWidget {
  const MovementForm({
    super.key,
    required this.db,
    this.movement,
    this.initialType,
    this.initialAccountId,
    this.initialToAccountId,
  });

  final AppDatabase db;
  final Movement? movement;

  /// Valores de partida para un movimiento nuevo, como retirar de una
  /// inversión.
  final MovementType? initialType;
  final String? initialAccountId;
  final String? initialToAccountId;

  @override
  State<MovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends State<MovementForm> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _rate = TextEditingController();
  final _note = TextEditingController();

  var _type = MovementType.expense;
  var _currency = Currency.cop;
  var _day = DateUtils.dateOnly(DateTime.now());
  String? _accountId;
  String? _toAccountId;
  String? _categoryId;

  List<Account>? _accounts;
  var _categories = CategoryTree(const []);
  var _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.movement case final movement?) {
      _type = movement.type;
      _currency = movement.currency;
      _day = movement.occurredOn;
      _accountId = movement.accountId;
      _toAccountId = movement.toAccountId;
      _categoryId = movement.categoryId;
      _amount.text = formatNumber(movement.amountCents);
      _rate.text = formatNumber(movement.rateCents);
      _note.text = movement.note;
    } else {
      _type = widget.initialType ?? _type;
      _accountId = widget.initialAccountId;
      _toAccountId = widget.initialToAccountId;
    }
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _rate.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = widget.db;
    final balances = await db.accountBalances().get();
    // Incluye las borradas: un movimiento viejo puede seguir usando una.
    final categories = CategoryTree(await db.allCategories().get());
    if (!mounted) return;
    // Las inversiones cerradas no se ofrecen, salvo la que ya está elegida.
    setState(() {
      _accounts = [
        for (final b in balances)
          if (b.isOpen ||
              b.account.id == _accountId ||
              b.account.id == _toAccountId)
            b.account,
      ];
      _categories = categories;
      _accountId ??= _accounts!
          .where((a) => a.id != _toAccountId)
          .firstOrNull
          ?.id;
    });
  }

  Future<void> _setCurrency(Currency currency) async {
    setState(() {
      _currency = currency;
      _rate.clear();
    });
    if (currency == Currency.cop) return;
    final rate = await widget.db.lastRate(currency);
    if (mounted &&
        rate != null &&
        _currency == currency &&
        _rate.text.isEmpty) {
      setState(() => _rate.text = formatNumber(rate));
    }
  }

  int? get _rateCents =>
      _currency == Currency.cop ? 100 : parseCents(_rate.text);

  int? get _copCents {
    final amount = parseCents(_amount.text);
    final rate = _rateCents;
    return amount == null || rate == null ? null : toCopCents(amount, rate);
  }

  String? _validateMoney(String? text) {
    final cents = parseCents(text ?? '');
    if (cents == null) return 'Valor no válido';
    return cents == 0 ? 'Debe ser mayor que cero' : null;
  }

  Future<void> _pickCategory() async {
    final picked = await pickCategory(
      context,
      db: widget.db,
      kind: _type == MovementType.income
          ? CategoryKind.income
          : CategoryKind.expense,
      selectedId: _categoryId,
    );
    if (picked == null) return;
    // Recarga el árbol por si se creó una categoría nueva entretanto.
    final tree = CategoryTree(await widget.db.allCategories().get());
    if (mounted) {
      setState(() {
        _categories = tree;
        _categoryId = picked.id;
      });
    }
  }

  Future<void> _pickDay() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (day != null) setState(() => _day = day);
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await widget.db.saveMovement(
        id: widget.movement?.id,
        type: _type,
        amountCents: parseCents(_amount.text)!,
        currency: _currency,
        rateCents: _rateCents!,
        accountId: _accountId!,
        toAccountId: _toAccountId,
        categoryId: _categoryId,
        note: _note.text,
        occurredOn: _day,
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
    final accounts = _accounts;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.movement == null ? 'Nuevo movimiento' : 'Editar movimiento',
        ),
      ),
      body: accounts == null
          ? const Center(child: CircularProgressIndicator())
          : accounts.isEmpty
          ? const Center(child: Text('Primero crea una cuenta'))
          : _form(accounts),
    );
  }

  Widget _form(List<Account> accounts) {
    final isTransfer = _type == MovementType.transfer;
    final cop = _copCents;
    const gap = SizedBox(height: 16);
    final accountItems = [
      for (final a in accounts)
        DropdownMenuItem(
          value: a.id,
          child: Text(a.name, overflow: TextOverflow.ellipsis),
        ),
    ];

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<MovementType>(
            showSelectedIcon: false,
            segments: [
              for (final type in MovementType.values)
                ButtonSegment(
                  value: type,
                  label: FittedBox(child: Text(movementTypeNames[type]!)),
                ),
            ],
            selected: {_type},
            onSelectionChanged: (selection) => setState(() {
              _type = selection.single;
              _categoryId = null;
            }),
          ),
          gap,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  key: const Key('amount'),
                  controller: _amount,
                  autofocus: widget.movement == null,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Monto',
                    border: const OutlineInputBorder(),
                    // Muestra cómo se interpretó lo escrito.
                    helperText: cop == null ? ' ' : '= ${formatMoney(cop)} COP',
                  ),
                  validator: _validateMoney,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 112,
                child: DropdownButtonFormField<Currency>(
                  key: const Key('currency'),
                  initialValue: _currency,
                  decoration: const InputDecoration(
                    labelText: 'Moneda',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final c in Currency.values)
                      DropdownMenuItem(value: c, child: Text(c.code)),
                  ],
                  onChanged: (c) => _setCurrency(c!),
                ),
              ),
            ],
          ),
          if (_currency != Currency.cop) ...[
            const SizedBox(height: 8),
            TextFormField(
              key: const Key('rate'),
              controller: _rate,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Pesos por 1 ${_currency.code}',
                border: const OutlineInputBorder(),
                helperText: 'Se sugiere la última tasa que usaste',
              ),
              validator: _validateMoney,
              onChanged: (_) => setState(() {}),
            ),
          ],
          gap,
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _accountId,
            decoration: InputDecoration(
              labelText: isTransfer ? 'Desde' : 'Cuenta',
              border: const OutlineInputBorder(),
            ),
            items: accountItems,
            validator: (id) => id == null ? 'Elige una cuenta' : null,
            onChanged: (id) => setState(() => _accountId = id),
          ),
          gap,
          if (isTransfer)
            DropdownButtonFormField<String>(
              isExpanded: true,
              key: const Key('toAccount'),
              initialValue: _toAccountId,
              decoration: const InputDecoration(
                labelText: 'Hacia',
                border: OutlineInputBorder(),
              ),
              items: accountItems,
              validator: (id) => id == null
                  ? 'Elige la cuenta destino'
                  : id == _accountId
                  ? 'Debe ser otra cuenta'
                  : null,
              onChanged: (id) => setState(() => _toAccountId = id),
            )
          else
            InkWell(
              key: const Key('category'),
              borderRadius: BorderRadius.circular(4),
              onTap: _pickCategory,
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Categoría',
                  border: OutlineInputBorder(),
                  suffixIcon: Icon(Icons.chevron_right),
                ),
                child: Text(
                  _categoryId == null
                      ? 'Sin categoría'
                      : _categories.path(_categoryId!),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          gap,
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_today),
            label: Text(DateFormat("d 'de' MMMM 'de' yyyy").format(_day)),
            onPressed: _pickDay,
          ),
          gap,
          TextFormField(
            key: const Key('note'),
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Nota (opcional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }
}
