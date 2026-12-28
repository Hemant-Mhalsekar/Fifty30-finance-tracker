import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config.dart';
import '../../core/incoming.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../state/session.dart';
import '../../widgets/app_card.dart';

enum AuthMode { login, register }

/// Log in or create an account. The same rules as the website's form; the server checks them again.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, required this.mode});

  final AuthMode mode;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _showPassword = false;
  bool _busy = false;
  String? _error;

  bool get _register => widget.mode == AuthMode.register;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final session = ref.read(sessionProvider.notifier);
    try {
      if (_register) {
        await session.register(_name.text, _email.text, _password.text);
      } else {
        await session.login(_email.text, _password.text);
      }
      // The router takes over from here.
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _demo() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).demo();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final session = ref.watch(sessionProvider);
    final notice = session is SignedOut ? session.notice : null;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const BrandLockup(),
                const SizedBox(height: 12),
                Text('Split every pay cycle 50/30/20 into needs, wants and savings.',
                    style: TextStyle(color: p.muted)),
                const SizedBox(height: 24),
                if (notice != null && !_register) ...[
                  AppCard(color: p.warnBg, padding: const EdgeInsets.all(14), child: Text(notice)),
                  const SizedBox(height: 16),
                ],
                AppCard(
                  child: Form(
                    key: _form,
                    child: AutofillGroup(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(_register ? 'Create account' : 'Log in',
                              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 20),
                          if (_register) ...[
                            TextFormField(
                              controller: _name,
                              decoration: fieldDecoration(context, 'Your name'),
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.givenName],
                              validator: (v) {
                                final name = v?.trim() ?? '';
                                if (name.isEmpty) return 'Enter your name';
                                if (name.runes.length > 50) return 'Name must be at most 50 characters';
                                return null;
                              },
                            ),
                            const SizedBox(height: 14),
                          ],
                          TextFormField(
                            controller: _email,
                            decoration: fieldDecoration(context, 'Email'),
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            autofillHints: const [AutofillHints.email],
                            validator: (v) {
                              final email = v?.trim() ?? '';
                              if (email.isEmpty) return 'Enter your email';
                              if (!email.contains('@') || email.length > 254) return 'Enter a valid email';
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _password,
                            obscureText: !_showPassword,
                            decoration: fieldDecoration(context, 'Password').copyWith(
                              suffixIcon: IconButton(
                                tooltip: _showPassword ? 'Hide password' : 'Show password',
                                icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                                onPressed: () => setState(() => _showPassword = !_showPassword),
                              ),
                            ),
                            textInputAction: TextInputAction.done,
                            autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
                            onFieldSubmitted: (_) => _submit(),
                            validator: (v) {
                              final password = v ?? '';
                              if (password.isEmpty) return 'Enter your password';
                              if (_register && password.length < 8) return 'Password must be at least 8 characters';
                              return null;
                            },
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 14),
                            ErrorText(_error!),
                          ],
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: _busy ? null : _submit,
                            child: Text(_busy
                                ? (_register ? 'Creating…' : 'Logging in…')
                                : (_register ? 'Create account' : 'Log in')),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: TextButton(
                    onPressed: _busy ? null : () => context.go(_register ? '/login' : '/register'),
                    child: Text(_register ? 'Already have an account? Log in' : 'New here? Create an account'),
                  ),
                ),
                if (!_register) ...[
                  Center(
                    child: Text('Forgot your password? Reset it on the website.',
                        style: TextStyle(color: p.muted, fontSize: 13)),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _demo,
                      icon: const Icon(Icons.visibility_outlined),
                      label: const Text('Try the demo'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: Text('Look around a sample account. Nothing to sign up for.',
                        style: TextStyle(color: p.muted, fontSize: 13), textAlign: TextAlign.center),
                  ),
                ],
                const SizedBox(height: 16),
                if (_register)
                  Center(
                    child: Text('By creating an account you agree to the terms and privacy policy.',
                        style: TextStyle(color: p.muted, fontSize: 13), textAlign: TextAlign.center),
                  ),
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    TextButton(
                      onPressed: () => IncomingIntents.instance.openUrl('$siteBase/privacy'),
                      child: const Text('Privacy'),
                    ),
                    TextButton(
                      onPressed: () => IncomingIntents.instance.openUrl('$siteBase/terms'),
                      child: const Text('Terms'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
