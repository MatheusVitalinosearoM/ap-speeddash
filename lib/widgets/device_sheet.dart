import 'package:flutter/material.dart';

import '../services/dash_link.dart';
import '../theme.dart';

/// Bottom sheet listing Bluetooth devices; tapping one connects to it.
/// Sources: paired devices (default), an active scan, or a manually typed MAC address.
Future<void> showDeviceSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _DeviceSheet(),
  );
}

class _DeviceSheet extends StatefulWidget {
  const _DeviceSheet();
  @override
  State<_DeviceSheet> createState() => _DeviceSheetState();
}

class _DeviceSheetState extends State<_DeviceSheet> {
  final link = DashLink.instance;
  late Future<List<DashDevice>> _devices;
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    _devices = _load(scan: false);
  }

  Future<List<DashDevice>> _load({required bool scan}) {
    link.lastError = null;
    return scan ? link.scanDevices() : link.pairedDevices();
  }

  void _reload() => setState(() {
        _scanning = false;
        _devices = _load(scan: false);
      });

  void _scan() => setState(() {
        _scanning = true;
        _devices = _load(scan: true);
      });

  void _connect(String address, String name) {
    Navigator.pop(context);
    link.connect(address, name);
  }

  Future<void> _manual() async {
    final ctrl = TextEditingController(text: link.savedAddress ?? '');
    final address = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: SD.surface,
        title: const Text('Endereço do ESP32'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Formato AA:BB:CC:DD:EE:FF. Aparece no Monitor Serial do ESP32 ao ligar.',
              style: TextStyle(color: SD.textDim, fontSize: 13)),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(hintText: '68:25:DD:EE:DB:A2'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim().toUpperCase()), child: const Text('Conectar')),
        ],
      ),
    );
    if (address == null || address.isEmpty) return;
    if (!RegExp(r'^([0-9A-F]{2}:){5}[0-9A-F]{2}$').hasMatch(address)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Endereço inválido')));
      }
      return;
    }
    _connect(address, 'ESP32-FT');
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Text('Adicionar dispositivo',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: SD.text)),
              const Spacer(),
              IconButton(tooltip: 'Atualizar pareados', onPressed: _reload, icon: const Icon(Icons.refresh, color: SD.textDim)),
            ]),
            const SizedBox(height: 4),
            Text(
              _scanning
                  ? 'Procurando aparelhos próximos (10 s)…'
                  : DashLink.useBle
                      ? 'Procurando o ESP32-FT por Bluetooth (BLE). Não precisa parear no iPhone.'
                      : 'Aparelhos pareados no Android. Não achou o ESP32-FT? Use "Procurar" ou "Endereço".',
              style: const TextStyle(color: SD.textDim, height: 1.35),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _scan,
                  icon: const Icon(Icons.radar, size: 18),
                  label: const Text('Procurar'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _manual,
                  icon: const Icon(Icons.keyboard, size: 18),
                  label: const Text('Endereço'),
                ),
              ),
            ]),
            const SizedBox(height: 14),
            Flexible(
              child: FutureBuilder<List<DashDevice>>(
                future: _devices,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final list = snap.data ?? [];
                  final error = snap.error?.toString() ?? link.lastError;
                  if (list.isEmpty) {
                    return Column(mainAxisSize: MainAxisSize.min, children: [
                      const SizedBox(height: 12),
                      Text(
                        error ??
                            (_scanning || DashLink.useBle
                                ? 'Nada encontrado por perto. O ESP32 está ligado?'
                                : 'Nenhum aparelho pareado.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: error != null ? SD.red : SD.textDim),
                      ),
                      const SizedBox(height: 12),
                      TextButton(onPressed: link.openAppSettings, child: const Text('Abrir permissões do app')),
                    ]);
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final d = list[i];
                      final isEsp = d.displayName.toUpperCase().contains('ESP32');
                      final isCurrent = d.address == link.deviceAddress && link.isConnected;
                      return Material(
                        color: SD.surfaceHigh,
                        borderRadius: BorderRadius.circular(14),
                        child: ListTile(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          leading: Icon(isEsp ? Icons.memory : Icons.bluetooth,
                              color: isEsp ? SD.accent : SD.textDim),
                          title: Text(d.displayName, style: const TextStyle(color: SD.text)),
                          subtitle: Text(d.address, style: const TextStyle(color: SD.textFaint, fontSize: 12)),
                          trailing: isCurrent
                              ? const Icon(Icons.check_circle, color: SD.green)
                              : const Icon(Icons.chevron_right, color: SD.textFaint),
                          onTap: () => _connect(d.address, d.displayName),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
