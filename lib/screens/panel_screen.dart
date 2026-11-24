import 'package:flutter/material.dart';

import '../models/custom_hud.dart';
import '../services/dash_link.dart';
import '../services/hud_library.dart';
import '../theme.dart';
import '../widgets/color_picker.dart';
import '../widgets/common.dart';
import '../widgets/hud_previews.dart';
import 'hud_editor_screen.dart';

/// Controls for the RCA dashboard on the car screen: HUD model and color, demo mode,
/// shift light, scale, temperature alert and video standard.
class PanelScreen extends StatefulWidget {
  const PanelScreen({super.key});
  @override
  State<PanelScreen> createState() => _PanelScreenState();
}

class _PanelScreenState extends State<PanelScreen> {
  final link = DashLink.instance;

  // Local edits of settings before "Aplicar"
  double? _lim, _talert;

  Future<void> _openEditor(BuildContext context, SavedHud h) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => HudEditorScreen(hud: h)));

  Future<void> _useHud(BuildContext context, SavedHud h) async {
    if (!link.isConnected) {
      showSnack(context, 'Conecte a Dash para usar no DVD');
      return;
    }
    await link.send('/hudc set ${h.spec}');
    await HudLibrary.instance.markActive(h);
    if (context.mounted) showSnack(context, '"${h.name}" no DVD');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        final cfg = link.config;
        final enabled = link.isConnected;
        final lim = _lim ?? cfg.rpmLimit.toDouble();
        final talert = _talert ?? cfg.tempAlert.toDouble();

        return Column(children: [
          DashHeader(link: link),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 24), children: [
              const _Title(icon: Icons.dashboard_customize, text: 'HUD do carro'),
              const SizedBox(height: 6),
              const Text('Toque para usar no DVD. Use o lápis para editar qualquer modelo.',
                  style: TextStyle(color: SD.textFaint)),
              const SizedBox(height: 16),
              if (!enabled)
                const SectionCard(
                  child: Text('Conecte a Dash na aba Dashboard para aplicar no DVD. Editar funciona offline.',
                      style: TextStyle(color: SD.textDim)),
                ),
              if (!enabled) const SizedBox(height: 14),

              // ---------------- personal HUDs
              ListenableBuilder(
                listenable: HudLibrary.instance,
                builder: (context, _) => _MyHuds(
                  accent: hudAccentColor(cfg.accent),
                  activeOnDvd: cfg.hud == 6,
                  onUse: (h) => _useHud(context, h),
                  onEdit: (h) => _openEditor(context, h),
                  onNew: () => _openEditor(
                    context,
                    HudLibrary.instance.draft(name: 'Meu HUD ${HudLibrary.instance.huds.length + 1}'),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // ---------------- ready-made models (each one can be edited)
              SectionCard(
                title: 'MODELOS PRONTOS',
                padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
                child: GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.82, // room for preview + title + subtitle on small phones
                  children: [
                    for (final m in hudModels.where((m) => m.id != 6))
                      HudCard(
                        model: m,
                        accent: hudAccentColor(cfg.accent),
                        selected: enabled && cfg.hud == m.id,
                        onTap: () => enabled
                            ? link.send('/hud ${m.key}')
                            : showSnack(context, 'Conecte a Dash para aplicar o HUD'),
                        onEdit: () => _openEditor(
                          context,
                          HudLibrary.instance.draft(name: 'Meu ${m.title}', spec: hudTemplates[m.id]!),
                        ),
                      ),
                    // models built on the custom grid (light: just a layout string)
                    for (final g in gridModels)
                      GridModelCard(
                        model: g,
                        accent: hudAccentColor(cfg.accent),
                        selected: enabled && cfg.hud == 6 && cfg.hudSpec == g.spec,
                        onTap: () async {
                          if (!enabled) {
                            showSnack(context, 'Conecte a Dash para aplicar o HUD');
                            return;
                          }
                          await link.send('/hudc set ${g.spec}');
                          if (context.mounted) showSnack(context, '"${g.title}" no DVD');
                        },
                        onEdit: () => _openEditor(
                          context,
                          HudLibrary.instance.draft(name: 'Meu ${g.title}', spec: g.spec),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ---------------- HUD accent color (presets + any RGB color)
              SectionCard(
                title: 'COR DE DESTAQUE DO HUD',
                child: Wrap(spacing: 12, runSpacing: 12, children: [
                  for (final e in hudAccents.entries)
                    _Swatch(
                      color: e.value,
                      label: e.key,
                      selected: enabled && cfg.accent == e.key,
                      onTap: () => enabled
                          ? link.send('/cor ${e.key}')
                          : showSnack(context, 'Conecte a Dash para trocar a cor'),
                    ),
                  _Swatch(
                    color: cfg.accent.startsWith('#') ? hudAccentColor(cfg.accent) : null,
                    label: 'outra',
                    selected: enabled && cfg.accent.startsWith('#'),
                    onTap: () async {
                      if (!enabled) {
                        showSnack(context, 'Conecte a Dash para trocar a cor');
                        return;
                      }
                      final hex = await pickColorHex(context, initial: hudAccentColor(cfg.accent));
                      if (hex != null) await link.send('/cor $hex');
                    },
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              if (enabled) ...[
                // ---------------- data mode
                SectionCard(
                  title: 'FONTE DE DADOS',
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Modo demonstração', style: TextStyle(color: SD.text)),
                    subtitle: Text(
                      cfg.demo
                          ? 'Ligado: motor simulado. Desligue para voltar à FuelTech.'
                          : 'Desligado: dados da FuelTech (zerado sem sinal da FT).',
                      style: const TextStyle(color: SD.textFaint),
                    ),
                    value: cfg.demo,
                    onChanged: link.setDemo,
                  ),
                ),
                const SizedBox(height: 14),

                // ---------------- shift light + scale
                SectionCard(
                  title: 'SHIFT LIGHT E ESCALA',
                  child: Column(children: [
                    _SliderRow(
                      label: 'Shift',
                      value: lim.clamp(1000, 12000),
                      min: 1000,
                      max: 12000,
                      divisions: 110,
                      display: '${lim.round()} rpm',
                      onChanged: (v) => setState(() => _lim = v),
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                      const Text('Escala', style: TextStyle(color: SD.textDim)),
                      const Spacer(),
                      DropdownButton<int>(
                        value: const [6000, 7000, 8000, 9000, 10000, 12000].contains(cfg.rpmMax) ? cfg.rpmMax : null,
                        hint: Text('${cfg.rpmMax}'),
                        dropdownColor: SD.surfaceHigh,
                        underline: const SizedBox(),
                        items: const [6000, 7000, 8000, 9000, 10000, 12000]
                            .map((v) => DropdownMenuItem(value: v, child: Text('até $v rpm')))
                            .toList(),
                        onChanged: (v) async {
                          if (v == null) return;
                          await link.send('/max $v');
                          await link.send('/status');
                        },
                      ),
                    ]),
                    const SizedBox(height: 8),
                    _ApplyButton(
                      enabled: _lim != null && _lim!.round() != cfg.rpmLimit,
                      onPressed: () async {
                        await link.send('/lim ${lim.round()}');
                        await link.send('/status');
                        setState(() => _lim = null);
                      },
                    ),
                  ]),
                ),
                const SizedBox(height: 14),

                // ---------------- temperature alert
                SectionCard(
                  title: 'ALERTA DE TEMPERATURA',
                  child: Column(children: [
                    _SliderRow(
                      label: 'Alerta',
                      value: talert.clamp(60, 150),
                      min: 60,
                      max: 150,
                      divisions: 90,
                      display: '${talert.round()} °C',
                      onChanged: (v) => setState(() => _talert = v),
                    ),
                    _ApplyButton(
                      enabled: _talert != null && _talert!.round() != cfg.tempAlert,
                      onPressed: () async {
                        await link.send('/talerta ${talert.round()}');
                        await link.send('/status');
                        setState(() => _talert = null);
                      },
                    ),
                  ]),
                ),
                const SizedBox(height: 14),

                // ---------------- video standard
                SectionCard(
                  title: 'PADRÃO DE VÍDEO (RCA)',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: 'NTSC', label: Text('NTSC')),
                          ButtonSegment(value: 'PAL-M', label: Text('PAL-M')),
                          ButtonSegment(value: 'PAL', label: Text('PAL')),
                        ],
                        selected: {cfg.video},
                        onSelectionChanged: (s) => _changeVideo(context, s.first),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Imagem preto e branco ou rolando? Troque o padrão. A Dash reinicia e o app reconecta.',
                      style: TextStyle(color: SD.textFaint, fontSize: 12.5, height: 1.35),
                    ),
                  ]),
                ),
              ],
            ]),
          ),
        ]);
      },
    );
  }

  Future<void> _changeVideo(BuildContext context, String video) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: SD.surface,
        title: Text('Mudar para $video?'),
        content: const Text('A Dash vai reiniciar para aplicar o novo padrão de vídeo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Aplicar')),
        ],
      ),
    );
    if (ok != true) return;
    final arg = switch (video) { 'PAL-M' => 'palm', 'PAL' => 'pal', _ => 'ntsc' };
    final address = link.deviceAddress;
    final name = link.deviceName;
    await link.send('/video $arg');
    // The ESP32 restarts: wait for it to come back, then reconnect.
    if (address != null) {
      await Future<void>.delayed(const Duration(seconds: 4));
      await link.connect(address, name ?? 'ESP32');
    }
  }
}

/// "Meus HUDs": personal layouts saved on the phone.
class _MyHuds extends StatelessWidget {
  final Color accent;
  final bool activeOnDvd;
  final ValueChanged<SavedHud> onUse, onEdit;
  final VoidCallback onNew;
  const _MyHuds({
    required this.accent,
    required this.activeOnDvd,
    required this.onUse,
    required this.onEdit,
    required this.onNew,
  });

  @override
  Widget build(BuildContext context) {
    final lib = HudLibrary.instance;
    return SectionCard(
      title: 'MEUS HUDS',
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (lib.huds.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'Nenhum HUD seu ainda. Crie um do zero ou toque no lápis de um modelo pronto para usá-lo como base.',
              style: TextStyle(color: SD.textDim, height: 1.35),
            ),
          ),
        for (final h in lib.huds.reversed) ...[
          _MyHudTile(
            hud: h,
            accent: accent,
            active: activeOnDvd && lib.activeId == h.id,
            onUse: () => onUse(h),
            onEdit: () => onEdit(h),
            onDelete: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: SD.surface,
                  title: Text('Excluir "${h.name}"?'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
                  ],
                ),
              );
              if (ok == true) await lib.remove(h);
            },
          ),
          const SizedBox(height: 10),
        ],
        OutlinedButton.icon(
          onPressed: onNew,
          icon: const Icon(Icons.add),
          label: const Text('Novo HUD'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        ),
      ]),
    );
  }
}

class _MyHudTile extends StatelessWidget {
  final SavedHud hud;
  final Color accent;
  final bool active;
  final VoidCallback onUse, onEdit, onDelete;
  const _MyHudTile({
    required this.hud,
    required this.accent,
    required this.active,
    required this.onUse,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SD.surfaceHigh,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onUse,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: active ? SD.accent : Colors.transparent, width: 2),
          ),
          child: Row(children: [
            SizedBox(
              width: 96,
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: CustomPaint(painter: CustomHudPainter(widgets: parseHudSpec(hud.spec), accent: accent)),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(hud.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: SD.text, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(active ? 'No DVD agora' : 'Toque para usar',
                    style: TextStyle(color: active ? SD.accent : SD.textFaint, fontSize: 12)),
              ]),
            ),
            IconButton(
              tooltip: 'Editar',
              visualDensity: VisualDensity.compact,
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, color: SD.textDim),
            ),
            IconButton(
              tooltip: 'Excluir',
              visualDensity: VisualDensity.compact,
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline, color: SD.textDim),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  final Color? color; // null = "pick another color"
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _Swatch({required this.color, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color ?? SD.surfaceHigh,
            gradient: color == null
                ? const SweepGradient(colors: [Colors.red, Colors.yellow, Colors.green, Colors.cyan, Colors.blue, Colors.purple, Colors.red])
                : null,
            shape: BoxShape.circle,
            border: Border.all(color: selected ? Colors.white : Colors.transparent, width: 3),
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(color: SD.textFaint, fontSize: 11)),
      ]),
    );
  }
}

class _Title extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Title({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Icon(icon, color: SD.textDim, size: 30),
      const SizedBox(width: 12),
      Flexible(
        child: Text(text,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: SD.textDim, fontSize: 28, fontWeight: FontWeight.w700)),
      ),
    ]);
  }
}

class _SliderRow extends StatelessWidget {
  final String label;
  final double value, min, max;
  final int divisions;
  final String display;
  final ValueChanged<double> onChanged;
  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.display,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      SizedBox(width: 64, child: Text(label, style: const TextStyle(color: SD.textDim))),
      Expanded(
        child: Slider(value: value, min: min, max: max, divisions: divisions, onChanged: onChanged),
      ),
      SizedBox(
        width: 86,
        child: Text(display,
            textAlign: TextAlign.right,
            style: const TextStyle(color: SD.text, fontWeight: FontWeight.w700)),
      ),
    ]);
  }
}

class _ApplyButton extends StatelessWidget {
  final bool enabled;
  final VoidCallback onPressed;
  const _ApplyButton({required this.enabled, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: FilledButton.tonal(onPressed: enabled ? onPressed : null, child: const Text('Aplicar')),
    );
  }
}
