import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/auth_service.dart';
import '../services/dash_link.dart';
import '../theme.dart';
import 'common.dart';

/// Asks for a Bluetooth name and renames the Dash (the ESP32 saves it and reboots,
/// the app reconnects). [firstTime] = shown automatically on a Dash that still has
/// the factory name; it offers "Agora não" and suggests a name from the car.
Future<void> showRenameDashDialog(BuildContext context, {bool firstTime = false}) async {
  final link = DashLink.instance;
  final suggestion = firstTime
      ? DashLink.suggestName(auth.currentUser?.carModel)
      : (link.boardName ?? link.deviceName ?? '');
  final ctrl = TextEditingController(text: suggestion);
  String? error;
  final name = await showDialog<String>(
    context: context,
    barrierDismissible: !firstTime,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text(firstTime ? 'Dê um nome para sua Dash' : 'Nome do Bluetooth'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (firstTime)
            const Padding(
              padding: EdgeInsets.only(bottom: 14),
              child: Text(
                'Sua Dash ainda está com o nome de fábrica (ESP32-FT). '
                'Escolha como ela vai aparecer no Bluetooth do celular.',
                style: TextStyle(color: SD.textDim),
              ),
            ),
          TextField(
            controller: ctrl,
            autofocus: !firstTime,
            maxLength: 24,
            decoration: InputDecoration(
              labelText: 'Nome no Bluetooth',
              hintText: 'Ex.: AP-Opala',
              errorText: error,
              border: const OutlineInputBorder(),
            ),
          ),
          const Text('A Dash reinicia e o app reconecta sozinho. Sem acentos.',
              style: TextStyle(color: SD.textFaint, fontSize: 12.5)),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(firstTime ? 'Agora não' : 'Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final e = DashLink.validateDeviceName(ctrl.text);
              if (e != null) {
                setD(() => error = e);
              } else {
                Navigator.pop(ctx, ctrl.text.trim());
              }
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    ),
  );
  ctrl.dispose();
  if (name == null) {
    // "Agora não": do not ask again for this Dash (still possible in Settings).
    if (firstTime && link.deviceAddress != null) {
      await (await SharedPreferences.getInstance()).setBool('naming.skip.${link.deviceAddress}', true);
    }
    return;
  }
  if (name == link.boardName) return;
  try {
    await link.renameDevice(name);
    if (context.mounted) showSnack(context, 'Bluetooth agora se chama "$name"');
  } catch (e) {
    if (context.mounted) showSnack(context, e.toString().replaceFirst('Exception: ', ''));
  }
}

/// Wraps the app: when a Dash with the factory name connects, offers a name once.
class FirstNamingPrompt extends StatefulWidget {
  final Widget child;
  const FirstNamingPrompt({super.key, required this.child});
  @override
  State<FirstNamingPrompt> createState() => _FirstNamingPromptState();
}

class _FirstNamingPromptState extends State<FirstNamingPrompt> {
  final _link = DashLink.instance;
  String? _askedAddress; // asked once per Dash per app run
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    _link.addListener(_check);
  }

  @override
  void dispose() {
    _link.removeListener(_check);
    super.dispose();
  }

  Future<void> _check() async {
    final address = _link.deviceAddress;
    if (!_link.needsNaming || _showing || address == null || _askedAddress == address) return;
    _askedAddress = address;
    if ((await SharedPreferences.getInstance()).getBool('naming.skip.$address') ?? false) return;
    if (!mounted || !_link.needsNaming) return;
    _showing = true;
    await showRenameDashDialog(context, firstTime: true);
    _showing = false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
