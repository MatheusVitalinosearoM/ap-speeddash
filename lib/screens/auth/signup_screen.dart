import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../../models/user_profile.dart';
import '../../services/auth_service.dart';
import '../../theme.dart';
import '../../widgets/ap_logo.dart';
import '../../widgets/onboarding.dart';
import 'profile_forms.dart';

/// Sign-up in 4 short steps: account, car, ECU, done.
class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});
  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _page = PageController();
  final _profile = UserProfile(name: '', email: '');
  final _password = TextEditingController();
  final _password2 = TextEditingController();
  int _step = 0;
  bool _busy = false, _hide = true;
  String? _error;

  static const _titles = ['Seus dados', 'Seu carro', 'Sua injeção', 'Tudo pronto'];

  @override
  void dispose() {
    _page.dispose();
    _password.dispose();
    _password2.dispose();
    super.dispose();
  }

  String? _validate(int step) {
    final p = _profile;
    switch (step) {
      case 0:
        if (p.name.trim().length < 2) return 'Informe seu nome.';
        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(p.email.trim())) return 'E-mail inválido.';
        if (_password.text.length < 6) return 'A senha precisa ter pelo menos 6 caracteres.';
        if (_password.text != _password2.text) return 'As senhas não conferem.';
      case 1:
        if (p.carBrand.isEmpty) return 'Escolha a marca do carro.';
        if (p.carModel.isEmpty) return 'Informe o modelo do carro.';
        if (p.carYear != null && (p.carYear! < 1950 || p.carYear! > DateTime.now().year + 1)) return 'Ano inválido.';
      case 2:
        if (p.ecuModel.isEmpty) return 'Informe o modelo da injeção.';
    }
    return null;
  }

  Future<void> _next() async {
    final err = _validate(_step);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() => _error = null);
    if (_step == 2) {
      setState(() => _busy = true);
      try {
        await auth.signUp(_profile, _password.text);
        await OnboardingHost.replay(); // new account -> show the guided tour again
      } on AuthException catch (e) {
        setState(() {
          _busy = false;
          _error = e.message;
          _step = 0;
        });
        _page.jumpToPage(0);
        return;
      }
      setState(() => _busy = false);
    }
    setState(() => _step++);
    _page.animateToPage(_step, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  void _back() {
    if (_step == 0 || _step == 3) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _step--;
      _error = null;
    });
    _page.animateToPage(_step, duration: const Duration(milliseconds: 250), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step == 0 || _step == 3,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          leading: _step == 3 ? const SizedBox() : IconButton(onPressed: _back, icon: const Icon(Icons.arrow_back)),
          title: const ApLogo(height: 28),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Column(children: [
            // progress
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
              child: Row(children: [
                for (var i = 0; i < 4; i++)
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      height: 4,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i <= _step ? SD.accent : SD.outline,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
              child: Row(children: [
                Text(_titles[_step], style: const TextStyle(color: SD.text, fontSize: 24, fontWeight: FontWeight.w800)),
                const Spacer(),
                if (_step < 3) Text('${_step + 1}/3', style: const TextStyle(color: SD.textFaint)),
              ]),
            ),
            Expanded(
              child: PageView(
                controller: _page,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _scroll(_accountStep()),
                  _scroll(CarForm(profile: _profile, onChanged: () => setState(() {}))),
                  _scroll(EcuForm(profile: _profile, onChanged: () => setState(() {}))),
                  _doneStep(),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(_error!, style: const TextStyle(color: SD.red)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
              child: FilledButton(
                onPressed: _busy ? null : (_step == 3 ? () => Navigator.pop(context) : _next),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                child: _busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Text(_step == 2 ? 'Criar conta' : (_step == 3 ? 'Começar' : 'Continuar'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _scroll(Widget child) =>
      SingleChildScrollView(padding: const EdgeInsets.fromLTRB(24, 12, 24, 12), child: child);

  Widget _accountStep() {
    final p = _profile;
    return AutofillGroup(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Question(
          title: 'Como podemos te chamar?',
          child: TextFormField(
            initialValue: p.name,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            decoration: const InputDecoration(
                labelText: 'Nome completo', prefixIcon: Icon(Icons.person_outline), border: OutlineInputBorder()),
            onChanged: (v) => p.name = v,
          ),
        ),
        Question(
          title: 'Contato',
          child: Column(children: [
            TextFormField(
              initialValue: p.email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(
                  labelText: 'E-mail', prefixIcon: Icon(Icons.mail_outline), border: OutlineInputBorder()),
              onChanged: (v) => p.email = v.trim(),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: p.phone,
              keyboardType: TextInputType.phone,
              autofillHints: const [AutofillHints.telephoneNumber],
              decoration: const InputDecoration(
                  labelText: 'WhatsApp (opcional)', prefixIcon: Icon(Icons.phone_outlined), border: OutlineInputBorder()),
              onChanged: (v) => p.phone = v.trim(),
            ),
          ]),
        ),
        Question(
          title: 'Crie uma senha',
          hint: 'Mínimo 6 caracteres',
          child: Column(children: [
            TextField(
              controller: _password,
              obscureText: _hide,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(
                labelText: 'Senha',
                prefixIcon: const Icon(Icons.lock_outline),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _hide = !_hide),
                  icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password2,
              obscureText: _hide,
              decoration: const InputDecoration(
                  labelText: 'Repita a senha', prefixIcon: Icon(Icons.lock_outline), border: OutlineInputBorder()),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _doneStep() {
    final p = _profile;
    Widget line(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(width: 110, child: Text(k, style: const TextStyle(color: SD.textFaint))),
            Expanded(child: Text(v, style: const TextStyle(color: SD.text, fontWeight: FontWeight.w600))),
          ]),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(children: [
        SizedBox(width: 130, height: 130, child: Lottie.asset('assets/lottie/success.json', repeat: false)),
        const SizedBox(height: 8),
        Text('Bem-vindo, ${p.firstName}!',
            style: const TextStyle(color: SD.text, fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(SD.radius)),
          child: Column(children: [
            line('Carro', p.carLabel),
            line('Motor', [p.engine, p.aspiration, p.fuel].where((s) => s.isNotEmpty).join(' · ')),
            line('Injeção', '${p.ecuBrand} ${p.ecuModel}'.trim()),
            line('Rotação', '${p.rpmSensor} · roda ${p.triggerWheel}'),
            line('Uso', p.usage),
          ]),
        ),
      ]),
    );
  }
}
