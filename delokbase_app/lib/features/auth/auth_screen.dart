import 'package:material_ui/material_ui.dart';

import '../../core/design/design.dart';
import '../../core/telemetry.dart';
import '../../data/firebase/auth_service.dart';

enum _Mode { signIn, signUp }

/// Sign in or create an account: email and password, or Google.
/// "Forgot password?" sends a reset link.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.auth, this.signUp = false});
  final AuthService auth;

  /// Opens on "Create account" instead of "Sign in".
  final bool signUp;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  late _Mode _mode = widget.signUp ? _Mode.signUp : _Mode.signIn;
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _showPassword = false;
  bool _busy = false;
  bool _googleBusy = false;
  String? _error;
  String? _emailError;
  String? _passwordError;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  bool _validate() {
    final email = _email.text.trim();
    setState(() {
      _error = null;
      _emailError = _emailPattern.hasMatch(email) ? null : 'Enter a valid email address.';
      _passwordError = _password.text.length >= 6 ? null : 'Use at least 6 characters.';
    });
    return _emailError == null && _passwordError == null;
  }

  Future<void> _submit() async {
    if (_busy || !_validate()) return;
    setState(() => _busy = true);
    try {
      if (_mode == _Mode.signIn) {
        await widget.auth.signIn(email: _email.text, password: _password.text);
        Telemetry.login('password');
      } else {
        await widget.auth.signUp(name: _name.text, email: _email.text, password: _password.text);
        Telemetry.signUp('password');
      }
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _google() async {
    if (_googleBusy) return;
    setState(() {
      _googleBusy = true;
      _error = null;
    });
    try {
      final cred = await widget.auth.signInWithGoogle();
      if (cred != null) {
        cred.additionalUserInfo?.isNewUser == true ? Telemetry.signUp('google') : Telemetry.login('google');
      }
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _googleBusy = false);
    }
  }

  Future<void> _forgot() async {
    final sent = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ResetSheet(auth: widget.auth, email: _email.text.trim()),
    );
    if (sent != null && mounted) DsToast.show(context, 'Reset link sent to $sent');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    final signUp = _mode == _Mode.signUp;
    final back = Navigator.canPop(context);
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(DsSpace.s6),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(child: DsLogo(size: 32)),
                        const SizedBox(height: DsSpace.s8),
                        Text(
                          signUp ? 'Create your account' : 'Welcome back',
                          style: DsText.h2.copyWith(color: c.textStrong),
                        ),
                        const SizedBox(height: DsSpace.s1),
                        Text(
                          signUp
                              ? 'Your inspections and reports stay private to your account.'
                              : 'Sign in to continue your inspections.',
                          style: DsText.body.copyWith(color: c.textSubtle),
                        ),
                        const SizedBox(height: DsSpace.s6),
                        DsSegmented<_Mode>(
                          options: const {_Mode.signIn: 'Sign in', _Mode.signUp: 'Create account'},
                          value: _mode,
                          onChanged: (m) => setState(() {
                            _mode = m;
                            _error = null;
                            _emailError = null;
                            _passwordError = null;
                          }),
                        ),
                        const SizedBox(height: DsSpace.s5),
                        if (signUp) ...[
                          DsTextField(
                            label: 'Full name',
                            controller: _name,
                            icon: DsIcons.user,
                            placeholder: 'Your name on reports',
                            autofillHints: const [AutofillHints.name],
                            textInputAction: TextInputAction.next,
                          ),
                          const SizedBox(height: DsSpace.s4),
                        ],
                        DsTextField(
                          label: 'Email',
                          controller: _email,
                          icon: DsIcons.mail,
                          placeholder: 'you@company.com',
                          error: _emailError,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          textInputAction: TextInputAction.next,
                        ),
                        const SizedBox(height: DsSpace.s4),
                        DsTextField(
                          label: 'Password',
                          controller: _password,
                          icon: DsIcons.lock,
                          placeholder: signUp ? 'At least 6 characters' : 'Your password',
                          error: _passwordError,
                          obscure: !_showPassword,
                          autofillHints: [signUp ? AutofillHints.newPassword : AutofillHints.password],
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _submit(),
                          trailing: DsIconButton(
                            icon: _showPassword ? DsIcons.eyeOff : DsIcons.eye,
                            tooltip: _showPassword ? 'Hide password' : 'Show password',
                            size: DsButtonSize.sm,
                            variant: DsButtonVariant.ghost,
                            onPressed: () => setState(() => _showPassword = !_showPassword),
                          ),
                        ),
                        if (!signUp)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _forgot,
                              child: Text(
                                'Forgot password?',
                                style: DsText.small.copyWith(color: c.textStrong, fontWeight: FontWeight.w600),
                              ),
                            ),
                          )
                        else
                          const SizedBox(height: DsSpace.s4),
                        if (_error != null) ...[
                          _ErrorNote(message: _error!),
                          const SizedBox(height: DsSpace.s4),
                        ],
                        DsButton(
                          label: signUp ? 'Create account' : 'Sign in',
                          icon: DsIcons.login,
                          size: DsButtonSize.lg,
                          block: true,
                          loading: _busy,
                          onPressed: _busy ? null : _submit,
                        ),
                        if (AuthService.supportsGoogle) ...[
                          const SizedBox(height: DsSpace.s4),
                          Row(
                            children: [
                              Expanded(child: Divider(color: c.line)),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: DsSpace.s3),
                                child: Text('or', style: DsText.small.copyWith(color: c.textSubtle)),
                              ),
                              Expanded(child: Divider(color: c.line)),
                            ],
                          ),
                          const SizedBox(height: DsSpace.s4),
                          DsButton(
                            label: 'Continue with Google',
                            icon: DsIcons.google,
                            variant: DsButtonVariant.secondary,
                            size: DsButtonSize.lg,
                            block: true,
                            loading: _googleBusy,
                            onPressed: _googleBusy ? null : _google,
                          ),
                        ],
                        if (signUp) ...[
                          const SizedBox(height: DsSpace.s4),
                          Text(
                            'We send a verification email after you sign up.',
                            textAlign: TextAlign.center,
                            style: DsText.small.copyWith(color: c.textSubtle, fontWeight: FontWeight.w400),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (back)
              Positioned(
                left: DsSpace.s2,
                top: DsSpace.s2,
                child: DsIconButton(
                  icon: DsIcons.arrowLeft,
                  tooltip: 'Back',
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ErrorNote extends StatelessWidget {
  const _ErrorNote({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Container(
      padding: const EdgeInsets.all(DsSpace.s3),
      decoration: BoxDecoration(
        color: c.danger.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(DsRadius.md),
      ),
      child: Row(
        children: [
          DsIcon(DsIcons.alert, color: c.danger, size: 18),
          const SizedBox(width: DsSpace.s2),
          Expanded(child: Text(message, style: DsText.small.copyWith(color: c.danger))),
        ],
      ),
    );
  }
}

/// Bottom sheet that sends a password reset link. Pops with the email.
class _ResetSheet extends StatefulWidget {
  const _ResetSheet({required this.auth, required this.email});
  final AuthService auth;
  final String email;

  @override
  State<_ResetSheet> createState() => _ResetSheetState();
}

class _ResetSheetState extends State<_ResetSheet> {
  late final _email = TextEditingController(text: widget.email);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!_AuthScreenState._emailPattern.hasMatch(email)) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.sendPasswordReset(email);
      Telemetry.event('password_reset_requested');
      if (mounted) Navigator.of(context).pop(email);
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        DsSpace.s6,
        DsSpace.s6,
        DsSpace.s6,
        DsSpace.s6 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Reset your password', style: DsText.h3.copyWith(color: c.textStrong)),
          const SizedBox(height: DsSpace.s1),
          Text(
            'We will email you a link to choose a new password.',
            style: DsText.body.copyWith(color: c.textSubtle),
          ),
          const SizedBox(height: DsSpace.s5),
          DsTextField(
            label: 'Email',
            controller: _email,
            icon: DsIcons.mail,
            error: _error,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _send(),
          ),
          const SizedBox(height: DsSpace.s5),
          DsButton(
            label: 'Send reset link',
            icon: DsIcons.send,
            size: DsButtonSize.lg,
            block: true,
            loading: _busy,
            onPressed: _busy ? null : _send,
          ),
        ],
      ),
    );
  }
}
