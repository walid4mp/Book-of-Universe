import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;
import 'package:url_launcher/url_launcher.dart';
import '../../core/app_config.dart';
import '../../core/session.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';

enum AuthMode { signIn, signUp, forgot, sent }

String? validateEmail(BuildContext c, String? v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch((v ?? '').trim()) ? null : c.t('invalid_email');
String? validatePassword(BuildContext c, String? v) => (v ?? '').length >= 8 ? null : c.t('password_short');

class PasswordField extends StatefulWidget {
  const PasswordField({super.key, required this.controller, required this.label, this.validator, this.isNew = false, this.onSubmit});
  final TextEditingController controller;
  final String label;
  final String? Function(String?)? validator;
  final bool isNew;
  final VoidCallback? onSubmit;
  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;
  @override
  Widget build(BuildContext context) => TextFormField(
      controller: widget.controller, obscureText: _hidden, validator: widget.validator, autofillHints: [widget.isNew ? AutofillHints.newPassword : AutofillHints.password], textDirection: TextDirection.ltr, onFieldSubmitted: (_) => widget.onSubmit?.call(),
      decoration: InputDecoration(labelText: widget.label, helperText: widget.isNew ? context.t('password_hint') : null, suffixIcon: IconButton(tooltip: context.t(_hidden ? 'show_password' : 'hide_password'), onPressed: () => setState(() => _hidden = !_hidden), icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined))));
}

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _email = TextEditingController(), _password = TextEditingController();
  AuthMode _mode = AuthMode.signIn;
  bool _forReset = false, _busy = false;
  String? _error;
  GoTrueClient get _auth => context.session.repo.db.auth;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _go(AuthMode m) => setState(() {
        _mode = m;
        _error = null;
      });

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final email = _email.text.trim();
    try {
      switch (_mode) {
        case AuthMode.signIn:
          await _auth.signInWithPassword(email: email, password: _password.text);
        case AuthMode.signUp:
          final r = await _auth.signUp(email: email, password: _password.text, data: {'full_name': _name.text.trim()}, emailRedirectTo: AppConfig.authRedirect);
          if (r.session == null && mounted) {
            _forReset = false;
            _go(AuthMode.sent);
          }
        case AuthMode.forgot:
          await _auth.resetPasswordForEmail(email, redirectTo: AppConfig.authRedirect);
          _forReset = true;
          if (mounted) _go(AuthMode.sent);
        case AuthMode.sent:
          _forReset ? await _auth.resetPasswordForEmail(email, redirectTo: AppConfig.authRedirect) : await _auth.resend(type: OtpType.signup, email: email, emailRedirectTo: AppConfig.authRedirect);
          if (mounted) toast(context, context.t('email_sent_again'));
      }
    } catch (e) {
      if (!mounted) return;
      if (e is AuthException && e.code == 'email_not_confirmed') {
        _forReset = false;
        _go(AuthMode.sent);
      } else {
        setState(() => _error = errorKey(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context), settings = context.watch<AppSettings>();
    final linkError = context.select<Session, bool>((s) => s.authLinkError);
    final signUp = _mode == AuthMode.signUp;
    return Scaffold(
        body: SafeArea(
            child: Center(
                child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Form(
                            key: _form,
                            child: AutofillGroup(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: PopupMenuButton<String>(
                                      tooltip: context.t('language'), initialValue: settings.lang, onSelected: (v) => settings.lang = v,
                                      itemBuilder: (_) => [for (final l in AppSettings.languages.entries) PopupMenuItem(value: l.key, child: Text(l.value))],
                                      child: Padding(padding: const EdgeInsets.all(12), child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.translate_rounded, size: 20), const SizedBox(width: 8), Text(AppSettings.languages[settings.lang]!)])))),
                              const SizedBox(height: 12),
                              const Center(child: BrandMark(size: 92)),
                              const SizedBox(height: 16),
                              Text(context.t('app_name'), textAlign: TextAlign.center, style: th.textTheme.displaySmall),
                              Text(context.t('tagline'), textAlign: TextAlign.center, style: th.textTheme.bodyMedium!.copyWith(color: th.colorScheme.onSurfaceVariant)),
                              const SizedBox(height: 32),
                              if (_mode == AuthMode.sent) ..._sent(th) else ...[
                                if (_mode == AuthMode.forgot) Padding(padding: const EdgeInsets.only(bottom: 16), child: Text(context.t('forgot_body'))),
                                if (signUp) ...[
                                  TextFormField(controller: _name, maxLength: 60, textInputAction: TextInputAction.next, autofillHints: const [AutofillHints.name], decoration: InputDecoration(labelText: context.t('name'), counterText: ''), validator: (v) => (v ?? '').trim().length >= 2 ? null : context.t('name_required')),
                                  const SizedBox(height: 14),
                                ],
                                TextFormField(controller: _email, keyboardType: TextInputType.emailAddress, textDirection: TextDirection.ltr, textInputAction: TextInputAction.next, autocorrect: false, autofillHints: const [AutofillHints.email], decoration: InputDecoration(labelText: context.t('email')), validator: (v) => validateEmail(context, v)),
                                if (_mode != AuthMode.forgot) ...[
                                  const SizedBox(height: 14),
                                  PasswordField(controller: _password, label: context.t('password'), isNew: signUp, validator: (v) => signUp ? validatePassword(context, v) : ((v ?? '').isEmpty ? context.t('password_required') : null), onSubmit: _submit),
                                ],
                                if (_mode == AuthMode.signIn) Align(alignment: AlignmentDirectional.centerStart, child: TextButton(onPressed: () => _go(AuthMode.forgot), child: Text(context.t('forgot_password')))) else const SizedBox(height: 16),
                                if (_error != null || linkError) Padding(padding: const EdgeInsets.only(bottom: 12), child: Semantics(liveRegion: true, child: Text(context.t(_error ?? 'err_auth_link'), style: TextStyle(color: th.colorScheme.error)))),
                                FilledButton(onPressed: _busy ? null : _submit, child: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(context.t(switch (_mode) { AuthMode.signUp => 'sign_up', AuthMode.forgot => 'send_link', _ => 'sign_in' }))),
                                if (AppConfig.googleSignIn && _mode != AuthMode.forgot) ...[
                                  const SizedBox(height: 10),
                                  BusyButton(outlined: true, label: context.t('google_sign_in'), icon: Icons.login_rounded, onPressed: () => guard(context, () => _auth.signInWithOAuth(OAuthProvider.google, redirectTo: AppConfig.authRedirect, authScreenLaunchMode: LaunchMode.externalApplication))),
                                ],
                                const SizedBox(height: 8),
                                TextButton(onPressed: () => _go(_mode == AuthMode.signIn ? AuthMode.signUp : AuthMode.signIn), child: Text(context.t(_mode == AuthMode.signIn ? 'no_account' : _mode == AuthMode.signUp ? 'have_account' : 'back_to_sign_in'))),
                                if (signUp) const LegalLinks(prefix: true),
                              ],
                            ]))))))));
  }

  List<Widget> _sent(ThemeData th) => [
        Icon(Icons.mark_email_read_outlined, size: 44, color: th.colorScheme.primary),
        const SizedBox(height: 12),
        Text(context.t('check_email'), textAlign: TextAlign.center, style: th.textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(context.t(_forReset ? 'reset_sent_body' : 'verify_sent_body', {'email': _email.text.trim()}), textAlign: TextAlign.center),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(context.t(_error!), textAlign: TextAlign.center, style: TextStyle(color: th.colorScheme.error))),
        const SizedBox(height: 24),
        OutlinedButton(onPressed: _busy ? null : _submit, child: Text(context.t('resend'))),
        TextButton(onPressed: () => _go(AuthMode.signIn), child: Text(context.t('back_to_sign_in'))),
      ];
}

Future<void> openLegal(BuildContext c, String page) async {
  final ok = await launchUrl(Uri.parse('${AppConfig.backendUrl}/$page?lang=${c.read<AppSettings>().lang}'), mode: LaunchMode.externalApplication);
  if (!ok && c.mounted) toast(c, c.t('err_generic'));
}

class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key, this.prefix = false});
  final bool prefix;
  @override
  Widget build(BuildContext context) => Column(children: [
        if (prefix) Text(context.t('legal_prefix'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
        Wrap(alignment: WrapAlignment.center, children: [TextButton(onPressed: () => openLegal(context, 'terms'), child: Text(context.t('terms'))), TextButton(onPressed: () => openLegal(context, 'privacy'), child: Text(context.t('privacy')))]),
      ]);
}

/// Shown after opening the reset link from the e-mail.
class NewPasswordPage extends StatefulWidget {
  const NewPasswordPage({super.key});
  @override
  State<NewPasswordPage> createState() => _NewPasswordPageState();
}

class _NewPasswordPageState extends State<NewPasswordPage> {
  final _form = GlobalKey<FormState>(), _password = TextEditingController();
  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.t('new_password'))),
      body: Centered(
          maxWidth: 420,
          child: Form(
              key: _form,
              child: ListView(padding: const EdgeInsets.all(24), children: [
                PasswordField(controller: _password, label: context.t('new_password'), isNew: true, validator: (v) => validatePassword(context, v)),
                const SizedBox(height: 20),
                BusyButton(
                    label: context.t('save'),
                    onPressed: () async {
                      if (!_form.currentState!.validate()) return;
                      final s = context.session;
                      if (await guard(context, () => s.repo.db.auth.updateUser(UserAttributes(password: _password.text)), success: context.t('password_changed'))) s.recoveryDone();
                    }),
              ]))));
}
