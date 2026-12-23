import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../money.dart';

class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key, required this.db});

  final AppDatabase db;

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  late final _balances = widget.db.accountBalances().watch();

  Future<void> _edit([Account? account]) => showDialog<void>(
    context: context,
    builder: (_) => _AccountDialog(db: widget.db, account: account),
  );

  Future<void> _delete(Account account) async {
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await widget.db.deleteAccount(account.id);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          deleted
              ? 'Cuenta borrada'
              : 'No se puede borrar: "${account.name}" tiene movimientos',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Cuentas')),
    floatingActionButton: FloatingActionButton(
      tooltip: 'Nueva cuenta',
      onPressed: _edit,
      child: const Icon(Icons.add),
    ),
    body: StreamBuilder(
      stream: _balances,
      builder: (context, snapshot) => ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          for (final AccountBalance(:account, :balanceCents)
              in (snapshot.data ?? const <AccountBalance>[]).where(
                (b) => !b.isInvestment,
              ))
            ListTile(
              title: Text(account.name),
              subtitle: Text(formatMoney(balanceCents)),
              onTap: () => _edit(account),
              trailing: IconButton(
                tooltip: 'Borrar',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(account),
              ),
            ),
        ],
      ),
    ),
  );
}

class _AccountDialog extends StatefulWidget {
  const _AccountDialog({required this.db, this.account});

  final AppDatabase db;
  final Account? account;

  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.account?.name);
  late final _initial = TextEditingController(
    text: formatNumber(widget.account?.initialCents ?? 0),
  );

  @override
  void dispose() {
    _name.dispose();
    _initial.dispose();
    super.dispose();
  }

  /// A diferencia de un movimiento, el saldo inicial puede ser una deuda.
  int? _parseInitial(String text) {
    final trimmed = text.trim();
    final negative = trimmed.startsWith('-');
    final cents = parseCents(negative ? trimmed.substring(1) : trimmed);
    return cents == null || !negative ? cents : -cents;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final navigator = Navigator.of(context);
    await widget.db.saveAccount(
      id: widget.account?.id,
      name: _name.text,
      initialCents: _parseInitial(_initial.text)!,
    );
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.account == null ? 'Nueva cuenta' : 'Editar cuenta'),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _name,
            autofocus: true,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Nombre'),
            validator: (text) =>
                text!.trim().isEmpty ? 'Escribe un nombre' : null,
          ),
          TextFormField(
            controller: _initial,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            decoration: const InputDecoration(
              labelText: 'Saldo inicial en COP',
              helperText: 'Negativo si es una deuda',
            ),
            validator: (text) =>
                _parseInitial(text!) == null ? 'Valor no válido' : null,
          ),
        ],
      ),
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
