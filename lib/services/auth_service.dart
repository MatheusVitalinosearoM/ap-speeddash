import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_profile.dart';

/// Authentication contract used by the screens. Today it is backed by
/// [LocalAuthService] (accounts stored on the phone); the Firebase version will
/// implement the same interface (FirebaseAuth + Firestore users/{uid}), so the
/// screens do not change when we switch.
abstract class AuthService extends ChangeNotifier {
  UserProfile? get currentUser;
  bool get isSignedIn => currentUser != null;

  /// True when the user chose "continuar sem conta".
  bool get isGuest;

  Future<void> init();
  Future<void> signIn(String email, String password);
  Future<void> signUp(UserProfile profile, String password);
  Future<void> updateProfile(UserProfile profile);
  Future<void> signOut();
  Future<void> continueAsGuest();
  Future<void> sendPasswordReset(String email);

  // --- session expiry: after [sessionDays] without using the app, ask to log in again
  /// Options offered in Settings; 0 = never expires.
  static const sessionOptions = [1, 7, 30, 0];

  /// Days of inactivity before the session expires (0 = never).
  int get sessionDays;
  Future<void> setSessionDays(int days);

  /// Marks "the user is using the app now" (called on start, resume and pause).
  Future<void> touch();

  /// Signs out if the app was idle longer than [sessionDays]. Returns true when it expired.
  Future<bool> checkExpiry();

  /// Set when the last sign-out happened because the session expired.
  bool get sessionExpired;

  /// E-mail of the last signed-in user, to prefill the login form.
  String? get lastEmail;
}

class AuthException implements Exception {
  final String message;
  AuthException(this.message);
  @override
  String toString() => message;
}

/// The app-wide auth instance. Swap the implementation here when Firebase is added.
final AuthService auth = LocalAuthService();

/// Local accounts (until Firebase): stored in SharedPreferences with a salted
/// SHA-256 password hash. Not a security boundary - it keeps the flow and data
/// shape identical to the future cloud version.
class LocalAuthService extends AuthService {
  static const _kUsers = 'auth.users'; // email -> {salt, hash, profile}
  static const _kSession = 'auth.session'; // email of the signed-in user
  static const _kGuest = 'auth.guest';
  static const _kLastActive = 'auth.lastActive'; // ms since epoch
  static const _kSessionDays = 'auth.sessionDays';
  static const _kLastEmail = 'auth.lastEmail';

  UserProfile? _user;
  bool _guest = false;
  bool _expired = false;
  int _sessionDays = 7;
  String? _lastEmail;

  /// Clock, replaceable in tests.
  DateTime Function() now = DateTime.now;

  @override
  UserProfile? get currentUser => _user;
  @override
  bool get isGuest => _guest;
  @override
  int get sessionDays => _sessionDays;
  @override
  bool get sessionExpired => _expired;
  @override
  String? get lastEmail => _lastEmail;

  @override
  Future<void> setSessionDays(int days) async {
    _sessionDays = days;
    await (await SharedPreferences.getInstance()).setInt(_kSessionDays, days);
    notifyListeners();
  }

  @override
  Future<void> touch() async {
    if (_user == null) return;
    await (await SharedPreferences.getInstance()).setInt(_kLastActive, now().millisecondsSinceEpoch);
  }

  @override
  Future<bool> checkExpiry() async {
    if (_user == null || _sessionDays == 0) return false;
    final last = (await SharedPreferences.getInstance()).getInt(_kLastActive);
    if (last == null) {
      await touch();
      return false;
    }
    final idle = now().difference(DateTime.fromMillisecondsSinceEpoch(last));
    if (idle < Duration(days: _sessionDays)) {
      await touch();
      return false;
    }
    await signOut();
    _expired = true;
    notifyListeners();
    return true;
  }

  Future<void> _rememberSession(String key) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kSession, key);
    await p.setString(_kLastEmail, key);
    await p.setBool(_kGuest, false);
    await p.setInt(_kLastActive, now().millisecondsSinceEpoch);
    _lastEmail = key;
    _expired = false;
  }

  Future<Map<String, dynamic>> _users() async {
    final raw = (await SharedPreferences.getInstance()).getString(_kUsers);
    if (raw == null) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(raw));
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveUsers(Map<String, dynamic> users) async =>
      (await SharedPreferences.getInstance()).setString(_kUsers, jsonEncode(users));

  static String _norm(String email) => email.trim().toLowerCase();

  static String _hash(String password, String salt) =>
      sha256.convert(utf8.encode('$salt:$password')).toString();

  static String _newSalt() {
    final r = Random.secure();
    return base64Url.encode(List<int>.generate(16, (_) => r.nextInt(256)));
  }

  static void validateEmail(String email) {
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim())) {
      throw AuthException('E-mail inválido.');
    }
  }

  static void validatePassword(String password) {
    if (password.length < 6) throw AuthException('A senha precisa ter pelo menos 6 caracteres.');
  }

  @override
  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    _guest = p.getBool(_kGuest) ?? false;
    _sessionDays = p.getInt(_kSessionDays) ?? 7;
    _lastEmail = p.getString(_kLastEmail);
    final email = p.getString(_kSession);
    if (email != null) {
      final u = (await _users())[email];
      if (u != null) _user = UserProfile.fromJson(Map<String, dynamic>.from(u['profile']));
    }
    await checkExpiry(); // long time without opening the app -> log in again
    notifyListeners();
  }

  @override
  Future<void> signIn(String email, String password) async {
    validateEmail(email);
    final key = _norm(email);
    final u = (await _users())[key];
    if (u == null || _hash(password, u['salt']) != u['hash']) {
      throw AuthException('E-mail ou senha incorretos.');
    }
    _user = UserProfile.fromJson(Map<String, dynamic>.from(u['profile']));
    _guest = false;
    await _rememberSession(key);
    notifyListeners();
  }

  @override
  Future<void> signUp(UserProfile profile, String password) async {
    validateEmail(profile.email);
    validatePassword(password);
    if (profile.name.trim().length < 2) throw AuthException('Informe seu nome.');
    final key = _norm(profile.email);
    final users = await _users();
    if (users.containsKey(key)) throw AuthException('Já existe uma conta com este e-mail.');
    profile.email = key;
    final salt = _newSalt();
    users[key] = {'salt': salt, 'hash': _hash(password, salt), 'profile': profile.toJson()};
    await _saveUsers(users);
    _user = profile;
    _guest = false;
    await _rememberSession(key);
    notifyListeners();
  }

  @override
  Future<void> updateProfile(UserProfile profile) async {
    final key = _norm(profile.email);
    final users = await _users();
    final u = users[key];
    if (u == null) throw AuthException('Conta não encontrada.');
    u['profile'] = profile.toJson();
    await _saveUsers(users);
    _user = profile;
    notifyListeners();
  }

  @override
  Future<void> signOut() async {
    _user = null;
    _guest = false;
    _expired = false;
    final p = await SharedPreferences.getInstance();
    await p.remove(_kSession);
    await p.remove(_kLastActive);
    await p.setBool(_kGuest, false);
    notifyListeners();
  }

  @override
  Future<void> continueAsGuest() async {
    _guest = true;
    (await SharedPreferences.getInstance()).setBool(_kGuest, true);
    notifyListeners();
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    // Local accounts have no e-mail backend; Firebase will send the reset link.
    throw AuthException('Recuperação de senha chega com a conta na nuvem (Firebase).');
  }
}
