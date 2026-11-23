import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/dash_link.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/device_sheet.dart';
import '../widgets/color_picker.dart';
import 'terminal_screen.dart';
import '../services/auth_service.dart';
import 'auth/profile_screen.dart';

const appVersion = '1.8.1';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final link = DashLink.instance;
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          const Row(children: [
            Icon(Icons.settings, color: SD.textDim, size: 34),
            SizedBox(width: 14),
            Flexible(
              child: Text('Configurações',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: SD.textDim, fontSize: 30, fontWeight: FontWeight.w700)),
            ),
          ]),
          const SizedBox(height: 18),
          // account card: customer, car and ECU (or invitation to sign in when guest)
          ListenableBuilder(
            listenable: auth,
            builder: (context, _) {
              final u = auth.currentUser;
              return Material(
                color: SD.surface,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => u != null
                      ? Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen()))
                      : auth.signOut(), // leaves guest mode -> login screen
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: u != null ? SD.accent : SD.surfaceHigh,
                        child: u != null
                            ? Text(u.firstName.isEmpty ? '?' : u.firstName[0].toUpperCase(),
                                style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900))
                            : const Icon(Icons.person_outline, color: SD.textDim),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(u?.name ?? 'Entrar ou criar conta',
                              style: const TextStyle(color: SD.text, fontWeight: FontWeight.w700, fontSize: 16)),
                          Text(
                            u != null
                                ? [u.carLabel, '${u.ecuBrand} ${u.ecuModel}'.trim()].where((s) => s.isNotEmpty).join(' · ')
                                : 'Você está usando sem conta',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: SD.textFaint, fontSize: 12.5),
                          ),
                        ]),
                      ),
                      const Icon(Icons.chevron_right, color: SD.textFaint),
                    ]),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: SD.outline, width: 1.5),
            ),
            child: Row(children: [
              Icon(link.isConnected ? Icons.memory : Icons.memory_outlined,
                  color: link.isConnected ? SD.accent : SD.textFaint),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  link.savedName != null ? '${link.savedName}  ·  ${link.savedAddress}' : 'Nenhuma Dash salva',
                  style: const TextStyle(color: SD.textDim, fontSize: 15),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          Container(
            decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(SD.radius)),
            child: Column(children: [
              _Tile(
                icon: Icons.menu_book_outlined,
                title: 'Manual de instalação',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InstallManualPage())),
              ),
              _Tile(
                icon: Icons.palette_outlined,
                title: 'Cor do app',
                trailing: CircleAvatar(radius: 12, backgroundColor: SD.accent),
                onTap: () => _pickAppColor(context),
              ),
              _Tile(
                icon: Icons.terminal,
                title: 'Terminal (comandos da Dash)',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Terminal')),
                      body: const SafeArea(child: TerminalScreen()),
                    ),
                  ),
                ),
              ),
              _Tile(
                icon: Icons.code,
                title: 'Copiar logs',
                onTap: () async {
                  final text = link.log.map((l) => '${l.time.toIso8601String()} ${l.dir.name} ${l.text}').join('\n');
                  await Clipboard.setData(ClipboardData(text: text));
                  if (context.mounted) showSnack(context, '${link.log.length} linhas copiadas');
                },
              ),
              _Tile(
                icon: Icons.drive_file_rename_outline,
                title: 'Nome do Bluetooth da Dash',
                trailing: Text(link.isConnected ? (link.deviceName ?? '') : 'conecte primeiro',
                    style: const TextStyle(color: SD.textFaint, fontSize: 12.5)),
                onTap: () => link.isConnected
                    ? _renameDash(context)
                    : showSnack(context, 'Conecte à Dash para trocar o nome.'),
              ),
              _Tile(
                icon: Icons.bluetooth_searching,
                title: 'Gerenciar dispositivos conectados',
                onTap: () => showDeviceSheet(context),
              ),
              _Tile(
                icon: Icons.bluetooth,
                title: 'Conexão automática',
                trailing: Switch(value: link.autoConnect, onChanged: link.setAutoConnect),
                onTap: () => link.setAutoConnect(!link.autoConnect),
              ),
              _Tile(
                icon: Icons.timer_outlined,
                title: 'Taxa de atualização',
                trailing: DropdownButton<int>(
                  value: link.telemetryMs,
                  dropdownColor: SD.surfaceHigh,
                  underline: const SizedBox(),
                  items: const [100, 200, 500, 1000]
                      .map((v) => DropdownMenuItem(value: v, child: Text('$v ms')))
                      .toList(),
                  onChanged: (v) => v == null ? null : link.setTelemetryMs(v),
                ),
              ),
              _Tile(
                icon: Icons.link_off,
                title: 'Esquecer Dash salva',
                onTap: () async {
                  await link.forgetDevice();
                  if (context.mounted) showSnack(context, 'Dash esquecida');
                },
              ),
              _Tile(
                icon: Icons.restart_alt,
                title: 'Restaurar configurações de fábrica (App)',
                onTap: () => _confirm(context, 'Restaurar o app?', 'Apaga Dash salva, preferências e log.', () async {
                  await link.resetApp();
                  if (context.mounted) showSnack(context, 'App restaurado');
                }),
              ),
              _Tile(
                icon: Icons.restart_alt,
                title: 'Restaurar configurações de fábrica (Dash)',
                onTap: !link.isConnected
                    ? () => showSnack(context, 'Conecte a Dash primeiro')
                    : () => _confirm(context, 'Restaurar a Dash?',
                            'Shift 6500 rpm, escala 8000 rpm, alerta 100 °C e modo FT (demo desligado).', () async {
                          for (final c in ['/lim 6500', '/max 8000', '/talerta 100', '/demo off', '/status']) {
                            await link.send(c);
                          }
                          if (context.mounted) showSnack(context, 'Dash restaurada');
                        }),
              ),
              _Tile(
                icon: Icons.lock_open,
                title: 'Permissões do app',
                onTap: link.openAppSettings,
                last: true,
              ),
            ]),
          ),
          const SizedBox(height: 22),
          const Center(child: Text('Versão do software', style: TextStyle(color: SD.textFaint))),
          const SizedBox(height: 4),
          Center(
            child: Text(
              'App: $appVersion  |  Dash: ${link.isConnected ? (link.deviceName ?? 'ESP32') : '—'}',
              style: const TextStyle(color: SD.textFaint),
            ),
          ),
        ],
      ),
    );
  }

  /// Renames the Dash's Bluetooth (ESP32 saves it and reboots; the app reconnects).
  Future<void> _renameDash(BuildContext context) async {
    final link = DashLink.instance;
    final ctrl = TextEditingController(text: link.deviceName ?? '');
    String? error;
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Nome do Bluetooth'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              maxLength: 24,
              decoration: InputDecoration(
                labelText: 'Novo nome',
                hintText: 'Ex.: AP-Opala',
                errorText: error,
                border: const OutlineInputBorder(),
              ),
            ),
            const Text('A Dash reinicia e o app reconecta sozinho. Sem acentos.',
                style: TextStyle(color: SD.textFaint, fontSize: 12.5)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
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
    if (name == null || name == link.deviceName) return;
    try {
      await link.renameDevice(name);
      if (context.mounted) showSnack(context, 'Bluetooth agora se chama "$name"');
    } catch (e) {
      if (context.mounted) showSnack(context, e.toString().replaceFirst('Exception: ', ''));
    }
  }

  /// App accent: ready-made colors or any color from the picker.
  Future<void> _pickAppColor(BuildContext context) async {
    final choice = await showModalBottomSheet<Color>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Cor do app', style: TextStyle(color: SD.text, fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            Wrap(spacing: 12, runSpacing: 12, children: [
              for (final e in AppTheme.presets.entries)
                GestureDetector(
                  onTap: () => Navigator.pop(ctx, e.value),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: e.value,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: e.value.toARGB32() == SD.accent.toARGB32() ? Colors.white : Colors.transparent,
                          width: 3,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(e.key, style: const TextStyle(color: SD.textFaint, fontSize: 11)),
                  ]),
                ),
            ]),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () async {
                final hex = await pickColorHex(ctx, initial: SD.accent);
                final c = hex == null ? null : hexToColor(hex);
                if (c != null && ctx.mounted) Navigator.pop(ctx, c);
              },
              icon: const Icon(Icons.colorize),
              label: const Text('Outra cor…'),
            ),
          ]),
        ),
      ),
    );
    if (choice != null) await AppTheme.instance.setAccent(choice);
  }

  Future<void> _confirm(BuildContext context, String title, String body, Future<void> Function() action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: SD.surface,
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmar')),
        ],
      ),
    );
    if (ok == true) await action();
  }
}

/// In-app installation guide: wiring, pairing and first use.
class InstallManualPage extends StatelessWidget {
  const InstallManualPage({super.key});

  @override
  Widget build(BuildContext context) {
    Widget step(String n, String title, String body) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: SectionCard(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: SD.accentDim,
                child: Text(n, style: TextStyle(color: SD.accent, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(color: SD.text, fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 6),
                  Text(body, style: const TextStyle(color: SD.textDim, height: 1.4)),
                ]),
              ),
            ]),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Manual de instalação')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        step('1', 'Vídeo (RCA)',
            'ESP32 GPIO25 → pino central do RCA amarelo (VIDEO IN / AV IN).\nESP32 GND → malha externa do RCA.'),
        step('2', 'Alimentação',
            'Use uma fonte USB 5 V de carro (mínimo 1 A) no conector micro-USB do ESP32. '
                'Não ligue o ESP32 direto nos 12 V do carro.'),
        step('3', 'DVD', 'Selecione a fonte AV IN no DVD. O HUD aparece em modo DEMO logo ao ligar.'),
        step('4', 'Pareamento', 'No Android: Configurações > Bluetooth > parear "ESP32-FT".'),
        step('5', 'App', "Na aba Dashboard toque em 'Adicionar dispositivo' e escolha o ESP32-FT."),
        step('6', 'Imagem errada?',
            'Preto e branco ou rolando: aba HUD > Padrão de vídeo > PAL-M (ou PAL). A Dash reinicia sozinha.'),
        step('7', 'FuelTech FT300 (próxima etapa)',
            'Leitura de RPM pela saída de conta-giros (fio verde), TPS e temperatura exige circuito de '
                'proteção/isolamento. Não ligue fios da FT direto no ESP32.'),
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool last;
  const _Tile({required this.icon, required this.title, this.trailing, this.onTap, this.last = false});

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
        leading: Icon(icon, color: SD.textDim, size: 28),
        title: Text(title, style: const TextStyle(color: SD.textDim, fontSize: 16)),
        trailing: trailing,
        onTap: onTap,
      ),
      if (!last) const Padding(padding: EdgeInsets.only(left: 74), child: Divider()),
    ]);
  }
}
