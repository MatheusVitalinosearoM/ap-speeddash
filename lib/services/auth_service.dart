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

  UserProfile? _user;
  bool _guest = false;

  @override
  UserProfile? get currentUser => _user;
  @override
  bool get isGuest => _guest;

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
    final email = p.getString(_kSession);
    if (email != null) {
      final u = (await _users())[email];
      if (u != null) _user = UserProfile.fromJson(Map<String, dynamic>.from(u['profile']));
    }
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
    final p = await SharedPreferences.getInstance();
    await p.setString(_kSession, key);
    await p.setBool(_kGuest, false);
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
    final p = await SharedPreferences.getInstance();
    await p.setString(_kSession, key);
    await p.setBool(_kGuest, false);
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
    final p = await SharedPreferences.getInstance();
    await p.remove(_kSession);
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
