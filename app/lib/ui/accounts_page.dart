import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../money.dart';
import 'theme.dart';
import 'widgets.dart';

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

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Cuentas')),
      floatingActionButton: FloatingActionButton.extended(
        tooltip: 'Nueva cuenta',
        onPressed: _edit,
        icon: const Icon(Icons.add),
        label: const Text('Nueva'),
      ),
      body: StreamBuilder(
        stream: _balances,
        builder: (context, snapshot) {
          final all = snapshot.data ?? const <AccountBalance>[];
          final accounts = all.where((b) => !b.isInvestment).toList();
          int sum(Iterable<AccountBalance> list) =>
              list.fold(0, (total, b) => total + b.balanceCents);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Saldo en cuentas',
                      style: styles.bodySmall?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        formatMoney(sum(accounts)),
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
                          child: Text(
                            'Saldo total con inversiones',
                            style: styles.bodySmall?.copyWith(
                              color: c.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Text(
                          formatMoney(sum(all)),
                          style: figureStyle.copyWith(color: c.primary),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SectionHeader(
                'Mis cuentas',
                trailing: accounts.length == 1
                    ? '1 activa'
                    : '${accounts.length} activas',
              ),
              if (accounts.isNotEmpty)
                ListCard(
                  children: [
                    for (final AccountBalance(:account, :balanceCents)
                        in accounts)
                      ListTile(
                        leading: Icon(
                          Icons.account_balance_wallet_outlined,
                          color: c.primary,
                        ),
                        title: Text(account.name, style: styles.titleMedium),
                        trailing: Text(
                          formatMoney(balanceCents),
                          style: figureStyle.copyWith(
                            color: balanceCents < 0 ? c.error : null,
                          ),
                        ),
                        onTap: () => _edit(account),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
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

  Future<void> _delete() async {
    final account = widget.account!;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final deleted = await widget.db.deleteAccount(account.id);
    navigator.pop();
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
      if (widget.account != null)
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: _delete,
          child: const Text('Borrar'),
        ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _save, child: const Text('Guardar')),
    ],
  );
}
