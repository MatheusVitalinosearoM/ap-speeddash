import 'package:flutter/material.dart';

import '../services/dash_link.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Raw command console: send any command to the ESP32 and see the replies.
///
/// Performance: the log list only rebuilds when [DashLink.logVersion] changes (new
/// line), not on every telemetry update; telemetry (DATA) lines are kept out of the
/// history unless the "DATA" filter is on.
class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key});
  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final link = DashLink.instance;
  final _input = TextEditingController();
  final _scroll = ScrollController();

  static const _quick = [
    '/can', '/can dump', '/can test', '/status', '/help', '/ping', '/calc ', '/soma ', '/demo on', '/demo off',
  ];

  @override
  void initState() {
    super.initState();
    link.logVersion.addListener(_scrollToEnd);
  }

  @override
  void dispose() {
    link.logVersion.removeListener(_scrollToEnd);
    // Stop collecting telemetry lines when the console is not on screen.
    link.logDataLines = false;
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _submit() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    link.send(text);
    _input.clear();
  }

  void _quickTap(String cmd) {
    if (cmd.endsWith(' ')) {
      // Needs an argument: put it in the field for the user to complete.
      _input.text = cmd;
      _input.selection = TextSelection.collapsed(offset: cmd.length);
    } else {
      link.send(cmd);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      ListenableBuilder(listenable: link, builder: (_, _) => DashHeader(link: link)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(children: [
          const Icon(Icons.terminal, color: SD.textDim, size: 28),
          const SizedBox(width: 10),
          const Text('Terminal', style: TextStyle(color: SD.textDim, fontSize: 26, fontWeight: FontWeight.w700)),
          const Spacer(),
          StatefulBuilder(
            builder: (context, setLocal) => FilterChip(
              label: const Text('DATA'),
              selected: link.logDataLines,
              onSelected: (v) => setLocal(() => link.logDataLines = v),
            ),
          ),
          IconButton(onPressed: link.clearLog, icon: const Icon(Icons.delete_outline, color: SD.textDim)),
        ]),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 20),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(SD.radius)),
          child: ValueListenableBuilder<int>(
            valueListenable: link.logVersion,
            builder: (_, _, _) {
              final lines = link.log.toList(growable: false);
              if (lines.isEmpty) {
                return const Center(child: Text('Sem mensagens ainda.', style: TextStyle(color: SD.textFaint)));
              }
              return ListView.builder(
                controller: _scroll,
                itemCount: lines.length,
                itemBuilder: (_, i) => _LogRow(line: lines[i]),
              );
            },
          ),
        ),
      ),
      ListenableBuilder(
        listenable: link,
        builder: (context, _) => Column(children: [
          SizedBox(
            height: 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              itemCount: _quick.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => ActionChip(
                label: Text(_quick[i].trim()),
                onPressed: link.isConnected ? () => _quickTap(_quick[i]) : null,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  enabled: link.isConnected,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submit(),
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: InputDecoration(
                    hintText: link.isConnected ? 'Comando… ex: /can dump' : 'Conecte a Dash primeiro',
                    filled: true,
                    fillColor: SD.surface,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filled(
                onPressed: link.isConnected ? _submit : () => showSnack(context, 'Sem conexão com a Dash'),
                icon: const Icon(Icons.send),
              ),
            ]),
          ),
        ]),
      ),
    ]);
  }
}

class _LogRow extends StatelessWidget {
  final LogLine line;
  const _LogRow({required this.line});

  @override
  Widget build(BuildContext context) {
    final (prefix, color) = switch (line.dir) {
      LogDir.tx => ('>', SD.accent),
      LogDir.rx => ('<', line.text.startsWith('ERR') ? SD.red : SD.text),
      LogDir.info => ('•', SD.textFaint),
    };
    final t = line.time;
    final ts = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:'
        '${t.second.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: '$ts ', style: const TextStyle(color: SD.textFaint)),
          TextSpan(text: '$prefix ', style: TextStyle(color: color, fontWeight: FontWeight.w700)),
          TextSpan(text: line.text, style: TextStyle(color: color)),
        ]),
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.3),
      ),
    );
  }
}
