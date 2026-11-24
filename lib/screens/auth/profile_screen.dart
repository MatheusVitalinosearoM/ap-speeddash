import 'package:flutter/material.dart';

import '../../models/user_profile.dart';
import '../../services/auth_service.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'profile_forms.dart';

/// "Minha conta": customer data, car and ECU (editable), sign out.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final UserProfile _edit = UserProfile.fromJson(auth.currentUser!.toJson()); // working copy
  bool _dirty = false, _saving = false;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await auth.updateProfile(_edit);
      if (mounted) showSnack(context, 'Dados salvos');
      setState(() => _dirty = false);
    } on AuthException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = auth.currentUser!;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Minha conta'),
          bottom: const TabBar(tabs: [Tab(text: 'Carro'), Tab(text: 'Injeção')]),
        ),
        body: Column(children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(SD.radius)),
            child: Row(children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: SD.accent,
                child: Text(u.firstName.isEmpty ? '?' : u.firstName[0].toUpperCase(),
                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 22)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(u.name, style: const TextStyle(color: SD.text, fontWeight: FontWeight.w800, fontSize: 17)),
                  Text(u.email, style: const TextStyle(color: SD.textDim)),
                  if (u.phone.isNotEmpty) Text(u.phone, style: const TextStyle(color: SD.textFaint, fontSize: 12.5)),
                ]),
              ),
            ]),
          ),
          // session expiry setting
          ListenableBuilder(
            listenable: auth,
            builder: (context, _) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Row(children: [
                const Icon(Icons.lock_clock_outlined, color: SD.textDim, size: 20),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('Pedir login após', style: TextStyle(color: SD.textDim)),
                ),
                DropdownButton<int>(
                  value: auth.sessionDays,
                  dropdownColor: SD.surfaceHigh,
                  underline: const SizedBox(),
                  items: [
                    for (final d in AuthService.sessionOptions)
                      DropdownMenuItem(
                        value: d,
                        child: Text(d == 0 ? 'Nunca' : (d == 1 ? '1 dia sem uso' : '$d dias sem uso')),
                      ),
                  ],
                  onChanged: (d) => auth.setSessionDays(d ?? 7),
                ),
              ]),
            ),
          ),
          Expanded(
            child: TabBarView(children: [
              ListView(padding: const EdgeInsets.all(16), children: [
                CarForm(profile: _edit, onChanged: () => setState(() => _dirty = true)),
              ]),
              ListView(padding: const EdgeInsets.all(16), children: [
                EcuForm(profile: _edit, onChanged: () => setState(() => _dirty = true)),
              ]),
            ]),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await auth.signOut();
                      if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                    },
                    icon: const Icon(Icons.logout),
                    label: const Text('Sair'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _dirty && !_saving ? _save : null,
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    child: const Text('Salvar'),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
