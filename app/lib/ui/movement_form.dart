import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/category_tree.dart';
import '../data/csv.dart';
import '../data/database.dart';
import '../money.dart';
import 'category_picker.dart';
import 'widgets.dart';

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
    final day = await pickDay(context, _day);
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
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                PillTabs<MovementType>(
                  values: MovementType.values,
                  label: (type) => movementTypeNames[type]!,
                  selected: _type,
                  onChanged: (type) => setState(() {
                    if (type != _type) _categoryId = null;
                    _type = type;
                  }),
                ),
                gap,
                AmountCard(
                  label: 'Monto',
                  fieldKey: const Key('amount'),
                  controller: _amount,
                  currency: _currency,
                  onCurrencyChanged: _setCurrency,
                  autofocus: widget.movement == null,
                  validator: _validateMoney,
                  onChanged: (_) => setState(() {}),
                ),
                if (_currency != Currency.cop) ...[
                  gap,
                  LabeledField(
                    label: 'Pesos por 1 ${_currency.code}',
                    child: TextFormField(
                      key: const Key('rate'),
                      controller: _rate,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        // Muestra cómo se interpretó lo escrito.
                        helperText: cop == null
                            ? 'Se sugiere la última tasa que usaste'
                            : '= ${formatMoney(cop)} COP',
                      ),
                      validator: _validateMoney,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
                gap,
                LabeledField(
                  label: isTransfer ? 'Desde' : 'Cuenta',
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _accountId,
                    icon: const Icon(Icons.expand_more),
                    style: Theme.of(context).textTheme.bodyLarge,
                    items: accountItems,
                    validator: (id) => id == null ? 'Elige una cuenta' : null,
                    onChanged: (id) => setState(() => _accountId = id),
                  ),
                ),
                gap,
                if (isTransfer)
                  LabeledField(
                    label: 'Hacia',
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      key: const Key('toAccount'),
                      initialValue: _toAccountId,
                      icon: const Icon(Icons.expand_more),
                      style: Theme.of(context).textTheme.bodyLarge,
                      hint: const Text('Elige la cuenta'),
                      items: accountItems,
                      validator: (id) => id == null
                          ? 'Elige la cuenta destino'
                          : id == _accountId
                          ? 'Debe ser otra cuenta'
                          : null,
                      onChanged: (id) => setState(() => _toAccountId = id),
                    ),
                  )
                else
                  LabeledField(
                    label: 'Categoría',
                    child: TapField(
                      key: const Key('category'),
                      text: _categoryId == null
                          ? 'Sin categoría'
                          : _categories.path(_categoryId!),
                      muted: _categoryId == null,
                      onTap: _pickCategory,
                    ),
                  ),
                gap,
                LabeledField(
                  label: 'Fecha',
                  child: TapField(
                    key: const Key('day'),
                    text: DateFormat("d 'de' MMMM 'de' yyyy").format(_day),
                    icon: Icons.calendar_today_outlined,
                    onTap: _pickDay,
                  ),
                ),
                gap,
                LabeledField(
                  label: 'Nota',
                  child: TextFormField(
                    key: const Key('note'),
                    controller: _note,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Ej. Tanqueada Terpel Calle 80',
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
                child: const Text('Guardar'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
