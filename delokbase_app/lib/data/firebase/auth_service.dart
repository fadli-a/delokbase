import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../firebase_options.dart';

/// A sign-in failure with a message that can be shown as is.
class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Email/password and Google sign-in on Firebase Authentication.
///
/// Google uses the Firebase popup on the web and the native Google sign-in
/// sheet (google_sign_in) on Android, iOS and macOS. Windows and Linux have
/// no Google sign-in SDK, so they offer email and password only.
class AuthService {
  AuthService({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;

  Stream<User?> get changes => _auth.authStateChanges();
  User? get user => _auth.currentUser;

  static bool get supportsGoogle =>
      kIsWeb ||
      const {TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS}.contains(defaultTargetPlatform);

  Future<UserCredential> signIn({required String email, required String password}) =>
      _guard(() => _auth.signInWithEmailAndPassword(email: email.trim(), password: password));

  Future<UserCredential> signUp({required String name, required String email, required String password}) =>
      _guard(() async {
        final cred = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
        if (name.trim().isNotEmpty) await cred.user?.updateDisplayName(name.trim());
        await cred.user?.sendEmailVerification();
        return cred;
      });

  Future<void> sendPasswordReset(String email) => _guard(() => _auth.sendPasswordResetEmail(email: email.trim()));

  bool _googleReady = false;

  /// Returns null when the user closes the Google sheet.
  Future<UserCredential?> signInWithGoogle() => _guard(() async {
    if (kIsWeb) return _auth.signInWithPopup(GoogleAuthProvider()..setCustomParameters({'prompt': 'select_account'}));
    final google = GoogleSignIn.instance;
    if (!_googleReady) {
      await google.initialize(
        clientId: switch (defaultTargetPlatform) {
          TargetPlatform.iOS => DefaultFirebaseOptions.ios.iosClientId,
          TargetPlatform.macOS => DefaultFirebaseOptions.macos.iosClientId,
          _ => null,
        },
      );
      _googleReady = true;
    }
    final GoogleSignInAccount account;
    try {
      account = await google.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw AuthFailure(e.description ?? 'Google sign-in failed.');
    }
    final idToken = account.authentication.idToken;
    if (idToken == null) throw const AuthFailure('Google did not return an ID token.');
    return _auth.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
  });

  Future<void> signOut() async {
    if (!kIsWeb && supportsGoogle && _googleReady) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Firebase sign-out below is what matters.
      }
    }
    await _auth.signOut();
  }

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(messageFor(e.code));
    }
  }

  static String messageFor(String code) => switch (code) {
    'invalid-email' => 'That email address is not valid.',
    'user-disabled' => 'This account has been disabled.',
    'user-not-found' || 'wrong-password' || 'invalid-credential' => 'Email or password is incorrect.',
    'email-already-in-use' => 'An account already exists for that email. Sign in instead.',
    'weak-password' => 'Use a password of at least 6 characters.',
    'too-many-requests' => 'Too many attempts. Wait a moment and try again.',
    'network-request-failed' => 'No connection. Check your network and try again.',
    'popup-closed-by-user' || 'cancelled-popup-request' => 'Google sign-in was closed.',
    'popup-blocked' => 'The browser blocked the Google window. Allow pop-ups and try again.',
    'account-exists-with-different-credential' =>
      'This email already signs in another way. Use email and password, then try Google again.',
    'operation-not-allowed' => 'This sign-in method is not enabled for DelokBase yet.',
    _ => 'Sign-in failed ($code). Please try again.',
  };
}
