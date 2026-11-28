import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/services.dart';
import 'core/design/design.dart';
import 'core/telemetry.dart';
import 'data/firebase/auth_service.dart';
import 'data/firebase/firebase_bootstrap.dart';
import 'features/auth/auth_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _Root());
}

/// Firebase first, then the account: signed out shows [AuthScreen], signed in
/// loads that user's services and shows [DelokApp].
class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  late Future<AuthService> _ready = _boot();

  static Future<AuthService> _boot() async {
    await bootstrapFirebase();
    return AuthService();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AuthService>(
    future: _ready,
    builder: (context, boot) {
      final auth = boot.data;
      if (auth == null) {
        return _Shell(
          child: boot.hasError
              ? _Failure(onRetry: () => setState(() => _ready = _boot()))
              : const _Loading(label: 'Connecting to DelokBase'),
        );
      }
      return StreamBuilder<User?>(
        stream: auth.changes,
        initialData: auth.user,
        builder: (context, snap) {
          final user = snap.data;
          Telemetry.setUser(user?.uid);
          if (user == null) return _Shell(child: AuthScreen(auth: auth));
          return _SignedIn(key: ValueKey(user.uid), uid: user.uid, auth: auth);
        },
      );
    },
  );
}

/// Loads one user's services; a new account gets a fresh instance (keyed by uid).
class _SignedIn extends StatefulWidget {
  const _SignedIn({super.key, required this.uid, required this.auth});
  final String uid;
  final AuthService auth;

  @override
  State<_SignedIn> createState() => _SignedInState();
}

class _SignedInState extends State<_SignedIn> {
  late Future<AppServices> _services = AppServices.create(widget.uid, auth: widget.auth);

  @override
  Widget build(BuildContext context) => FutureBuilder<AppServices>(
    future: _services,
    builder: (context, snap) {
      final services = snap.data;
      if (services != null) return DelokApp(services: services, uid: widget.uid);
      return _Shell(
        child: snap.hasError
            ? _Failure(
                onRetry: () => setState(() => _services = AppServices.create(widget.uid, auth: widget.auth)),
                onSignOut: widget.auth.signOut,
              )
            : const _Loading(label: 'Loading your inspections'),
      );
    },
  );
}

/// Themed app frame for the screens shown before the signed-in app.
class _Shell extends StatelessWidget {
  const _Shell({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: themeMode,
    builder: (context, mode, _) => MaterialApp(
      title: 'DelokBase',
      debugShowCheckedModeBanner: false,
      navigatorObservers: Telemetry.observers,
      theme: DsTheme.light(),
      darkTheme: DsTheme.dark(),
      themeMode: mode,
      home: child,
    ),
  );
}

class _Loading extends StatelessWidget {
  const _Loading({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const DsLogoMark(size: 48),
          const SizedBox(height: DsSpace.s5),
          DsSpinner(size: 22, color: context.ds.textStrong),
          const SizedBox(height: DsSpace.s3),
          Text(label, style: DsText.small.copyWith(color: context.ds.textSubtle)),
        ],
      ),
    ),
  );
}

class _Failure extends StatelessWidget {
  const _Failure({required this.onRetry, this.onSignOut});
  final VoidCallback onRetry;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) {
    final c = context.ds;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(DsSpace.s6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DsIcon(DsIcons.alert, color: c.danger, size: 32),
                const SizedBox(height: DsSpace.s4),
                Text(
                  'Could not connect to DelokBase',
                  textAlign: TextAlign.center,
                  style: DsText.h3.copyWith(color: c.textStrong),
                ),
                const SizedBox(height: DsSpace.s2),
                Text(
                  'Check your connection and try again.',
                  textAlign: TextAlign.center,
                  style: DsText.body.copyWith(color: c.textSubtle),
                ),
                const SizedBox(height: DsSpace.s5),
                DsButton(label: 'Try again', icon: DsIcons.refresh, block: true, onPressed: onRetry),
                if (onSignOut != null) ...[
                  const SizedBox(height: DsSpace.s2),
                  DsButton(
                    label: 'Sign out',
                    icon: DsIcons.logout,
                    variant: DsButtonVariant.ghost,
                    block: true,
                    onPressed: onSignOut,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
