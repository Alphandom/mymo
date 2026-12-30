import 'package:material_ui/material_ui.dart';

import '../sync/cloud.dart';
import 'theme.dart';
import 'widgets.dart';

/// Entrar o crear una cuenta con correo y contraseña.
class AuthPage extends StatefulWidget {
  const AuthPage({super.key, required this.cloud});

  final Cloud cloud;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  var _creating = false;
  var _hidden = true;
  var _busy = false;
  String? _error;

  /// Aviso tras crear la cuenta, cuando falta confirmar el correo.
  String? _notice;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _error = null;
      _notice = null;
    });
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    final email = _email.text.trim();
    try {
      if (_creating) {
        final mustConfirm = await widget.cloud.signUp(email, _password.text);
        if (mustConfirm && mounted) {
          setState(() {
            _creating = false;
            _password.clear();
            _confirm.clear();
            _notice =
                'Te enviamos un correo a $email. Abre el enlace desde '
                'este celular y mymo se abrirá con tu sesión iniciada. Si lo '
                'abres en otro equipo, vuelve aquí e inicia sesión.';
          });
        }
      } else {
        await widget.cloud.signIn(email, _password.text);
      }
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    const gap = SizedBox(height: 16);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Form(
              key: _formKey,
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(24),
                children: [
                  Text(
                    'mymo',
                    style: styles.displayMedium?.copyWith(color: c.primary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tus finanzas, guardadas en tu cuenta y disponibles '
                    'sin internet.',
                    style: styles.bodyMedium?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 32),
                  PillTabs<bool>(
                    values: const [false, true],
                    label: (creating) =>
                        creating ? 'Crear cuenta' : 'Iniciar sesión',
                    selected: _creating,
                    onChanged: (creating) => setState(() {
                      _creating = creating;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: 24),
                  if (_notice case final notice?) ...[
                    _Banner(text: notice, warning: false),
                    gap,
                  ],
                  LabeledField(
                    label: 'Correo',
                    child: TextFormField(
                      key: const Key('email'),
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      autofillHints: const [AutofillHints.email],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        hintText: 'tu@correo.com',
                      ),
                      validator: (t) =>
                          RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                              .hasMatch(t!.trim())
                          ? null
                          : 'Escribe un correo válido',
                    ),
                  ),
                  gap,
                  LabeledField(
                    label: 'Contraseña',
                    child: TextFormField(
                      key: const Key('password'),
                      controller: _password,
                      obscureText: _hidden,
                      autocorrect: false,
                      enableSuggestions: false,
                      autofillHints: [
                        _creating
                            ? AutofillHints.newPassword
                            : AutofillHints.password,
                      ],
                      textInputAction: _creating
                          ? TextInputAction.next
                          : TextInputAction.done,
                      decoration: InputDecoration(
                        hintText: _creating ? 'Mínimo 8 caracteres' : null,
                        suffixIcon: IconButton(
                          tooltip: _hidden
                              ? 'Mostrar contraseña'
                              : 'Ocultar contraseña',
                          icon: Icon(
                            _hidden
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(() => _hidden = !_hidden),
                        ),
                      ),
                      validator: (t) {
                        if (t!.isEmpty) return 'Escribe la contraseña';
                        if (_creating && t.length < 8) {
                          return 'Usa al menos 8 caracteres';
                        }
                        return null;
                      },
                      onFieldSubmitted: (_) => _creating ? null : _submit(),
                    ),
                  ),
                  if (_creating) ...[
                    gap,
                    LabeledField(
                      label: 'Repite la contraseña',
                      child: TextFormField(
                        key: const Key('confirm'),
                        controller: _confirm,
                        obscureText: _hidden,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.done,
                        validator: (t) => t != _password.text
                            ? 'Las contraseñas no coinciden'
                            : null,
                        onFieldSubmitted: (_) => _submit(),
                      ),
                    ),
                  ],
                  if (_error case final error?) ...[
                    gap,
                    _Banner(text: error, warning: true),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_creating ? 'Crear cuenta' : 'Entrar'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.warning});

  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final m = MymoColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: warning ? c.errorContainer : m.incomeContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: warning ? c.onErrorContainer : m.onIncomeContainer,
        ),
      ),
    );
  }
}
