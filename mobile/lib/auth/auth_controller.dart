import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../config.dart';

/// Who is signed in. Supabase keeps the session on the phone; the API decides the role.
class AuthController extends ChangeNotifier {
  AuthController() {
    _subscription = _auth.onAuthStateChange.listen((state) {
      if (state.session == null && _profile != null) {
        _profile = null;
        notifyListeners();
      }
      // Coming back from Google: the session arrives here, not from a call we made
      if (state.event == AuthChangeEvent.signedIn && _profile == null && !_signingIn) refresh();
    });
    _restore();
  }

  GoTrueClient get _auth => Supabase.instance.client.auth;
  late final StreamSubscription<AuthState> _subscription;

  UserProfile? _profile;
  bool _signingIn = false;
  bool _loading = true;
  String? _error;
  String? _notice;
  // The account type chosen before leaving for Google, for the trip there and back
  String? _googleRole;

  UserProfile? get profile => _profile;
  bool get loading => _loading;
  bool get signedIn => _auth.currentSession != null;

  /// Set when the profile could not be loaded for a signed-in user.
  String? get error => _error;

  Future<void> _restore() async {
    if (signedIn) await refresh();
    _loading = false;
    notifyListeners();
  }

  Future<void> refresh() async {
    try {
      var me = await Api.instance.me();
      // Google cannot carry a role, so a doctor who signed up with it is switched once here.
      // The profile is set only afterwards, so a doctor never sees the patient app first
      final wanted = _googleRole;
      _googleRole = null;
      if (wanted == 'doctor' && me.role == 'patient') {
        try {
          await Api.instance.becomeDoctor();
          me = await Api.instance.me();
        } on ApiError catch (error) {
          _notice = error.message;
        }
      }
      // This Gmail may have been invited as a chamber assistant, or to run a pharmacy
      if (me.role == 'patient' || me.role == 'assistant') {
        try {
          final role = await Api.instance.claimInvites();
          if (role != me.role) me = await Api.instance.me();
        } on ApiError catch (error) {
          // Only a refusal is worth saying, such as a Gmail with a patient history
          if (error.status == 409) _notice = error.message;
        }
      }
      _profile = me;
      _error = null;
    } on ApiError catch (error) {
      _error = error.message;
    }
    notifyListeners();
  }

  /// Something about the last sign in the person should know. Reading it clears it.
  String? takeNotice() {
    final notice = _notice;
    _notice = null;
    return notice;
  }

  Future<void> signIn(String email, String password) async {
    _signingIn = true;
    try {
      await _auth.signInWithPassword(email: email.trim(), password: password);
    } on AuthException catch (error) {
      throw ApiError(401, error.message);
    } finally {
      _signingIn = false;
    }
    await refresh();
    if (_error != null) throw ApiError(0, _error!);
  }

  /// Opens Google in the browser. Google sends the phone back to the app, already signed in.
  /// A new Google account is a patient, unless [asDoctor]: then a brand-new account becomes a
  /// doctor account waiting for review.
  Future<void> signInWithGoogle({bool asDoctor = false}) async {
    _googleRole = asDoctor ? 'doctor' : null;
    try {
      final opened = await _auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: kIsWeb ? null : Config.authRedirect,
        authScreenLaunchMode: kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
        queryParams: {'prompt': 'select_account'},
      );
      if (!opened) throw ApiError(0, "Couldn't open Google. Try again.");
    } on AuthException catch (error) {
      throw ApiError(0, error.message);
    }
  }

  Future<void> register({
    required bool asDoctor,
    required String email,
    required String password,
    required String fullName,
    String? phone,
  }) async {
    await Api.instance.register(
      asDoctor: asDoctor,
      email: email.trim(),
      password: password,
      fullName: fullName.trim(),
      phone: phone?.trim(),
    );
    await signIn(email, password);
  }

  Future<void> signOut() async {
    await _auth.signOut();
    _profile = null;
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
