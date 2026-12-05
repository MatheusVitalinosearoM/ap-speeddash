import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speeddash/models/user_profile.dart';
import 'package:speeddash/services/auth_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  UserProfile profile(String email) =>
      UserProfile(name: 'Matheus', email: email)..carBrand = 'Chevrolet'..carModel = 'Opala'..ecuModel = 'FT550';

  test('signUp creates an account and logs in', () async {
    final a = LocalAuthService();
    await a.init();
    expect(a.isSignedIn, false);
    await a.signUp(profile('Teste@AP.com'), 'segredo1');
    expect(a.isSignedIn, true);
    expect(a.currentUser!.email, 'teste@ap.com'); // normalised lowercase
    expect(a.currentUser!.name, 'Matheus');
  });

  test('signIn works after signUp, even on a fresh instance (persisted)', () async {
    var a = LocalAuthService();
    await a.init();
    await a.signUp(profile('user@ap.com'), 'segredo1');
    await a.signOut();
    expect(a.isSignedIn, false);

    a = LocalAuthService(); // simulate app restart
    await a.init();
    await a.signIn('USER@ap.com', 'segredo1');
    expect(a.isSignedIn, true);
    expect(a.currentUser!.email, 'user@ap.com');
  });

  test('wrong password is rejected', () async {
    final a = LocalAuthService();
    await a.init();
    await a.signUp(profile('user@ap.com'), 'segredo1');
    await a.signOut();
    expect(() => a.signIn('user@ap.com', 'errada'),
        throwsA(isA<AuthException>()));
  });

  test('duplicate e-mail is rejected', () async {
    final a = LocalAuthService();
    await a.init();
    await a.signUp(profile('dup@ap.com'), 'segredo1');
    expect(() => a.signUp(profile('DUP@ap.com'), 'outra9'),
        throwsA(isA<AuthException>()));
  });

  test('weak password and bad e-mail are rejected', () async {
    final a = LocalAuthService();
    await a.init();
    expect(() => a.signUp(profile('user@ap.com'), '123'), throwsA(isA<AuthException>()));
    expect(() => a.signUp(profile('naoeemail'), 'segredo1'), throwsA(isA<AuthException>()));
  });

  test('password is never stored in clear text', () async {
    final a = LocalAuthService();
    await a.init();
    await a.signUp(profile('user@ap.com'), 'segredoSuper');
    final raw = (await SharedPreferences.getInstance()).getString('auth.users')!;
    expect(raw.contains('segredoSuper'), false);
  });

  test('guest mode', () async {
    final a = LocalAuthService();
    await a.init();
    await a.continueAsGuest();
    expect(a.isGuest, true);
    expect(a.isSignedIn, false);
  });
}
