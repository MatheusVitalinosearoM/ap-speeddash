import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../nav.dart';
import '../theme.dart';

/// First-run guided tour. Dims the screen (a "watermark") and, step by step,
/// switches to the tab being explained and spotlights its bottom-nav button
/// with a short explanation. Shown once; the flag lives in SharedPreferences.
///
/// Wrap the home like: `OnboardingHost(child: HomeShell())`.
class OnboardingHost extends StatefulWidget {
  final Widget child;
  const OnboardingHost({super.key, required this.child});

  @override
  State<OnboardingHost> createState() => _OnboardingHostState();

  /// Lets Settings offer "ver o tutorial de novo" — clears the flag and shows it now.
  static Future<void> replay() async {
    await (await SharedPreferences.getInstance()).remove(_kSeen);
    onboardingReplay.value++;
  }
}

const _kSeen = 'onboarding.seen.v1';

/// Bumped by [OnboardingHost.replay] to re-open the tour without restarting.
final ValueNotifier<int> onboardingReplay = ValueNotifier<int>(0);

class _OnboardingStep {
  final int? tab; // bottom-nav index to spotlight; null = centered card
  final String title, body;
  const _OnboardingStep({this.tab, required this.title, required this.body});
}

const _steps = <_OnboardingStep>[
  _OnboardingStep(
    title: 'Bem-vindo à AP SpeedDash',
    body: 'Um tour rápido pra você aprender a mostrar e usar o app. '
        'Toque em Próximo. Pode pular quando quiser.',
  ),
  _OnboardingStep(
    tab: 0,
    title: 'Dashboard',
    body: 'Painel ao vivo: RPM, velocidade, temperatura e as medidas da FuelTech. '
        'No topo, toque em "Adicionar dispositivo" pra achar e conectar a Dash '
        '(Bluetooth "ESP32-FT"). O botão REC grava a sessão.',
  ),
  _OnboardingStep(
    tab: 1,
    title: 'HUD',
    body: 'Aqui você monta e escolhe seus HUDs — o layout que aparece na tela do '
        'DVD/HUD do carro. Dá pra criar, editar e trocar o padrão de vídeo (PAL-M).',
  ),
  _OnboardingStep(
    tab: 2,
    title: 'Registros',
    body: 'Seus logs gravados. Abra um e veja o gráfico único: escolha os canais, '
        'arraste pra andar no tempo, dê pinça pra zoom e segure pra usar a régua '
        'medindo ponto a ponto.',
  ),
  _OnboardingStep(
    tab: 3,
    title: 'Configurações',
    body: 'O mais importante aqui: Manual de instalação, Entradas analógicas '
        '(AUX1/2/3), Nome do Bluetooth da Dash e "Gerenciar dispositivos" pra '
        'buscar/parear. Também tem conta, taxa de atualização e terminal.',
  ),
  _OnboardingStep(
    title: 'Pronto!',
    body: 'Agora é só explorar. Pra rever este tour depois, vá em Configurações > '
        'Ver tutorial novamente. Bom uso!',
  ),
];

class _OnboardingHostState extends State<OnboardingHost> {
  bool _loading = true;
  bool _show = false;
  int _i = 0;

  @override
  void initState() {
    super.initState();
    _check();
    onboardingReplay.addListener(_onReplay);
  }

  @override
  void dispose() {
    onboardingReplay.removeListener(_onReplay);
    super.dispose();
  }

  void _onReplay() {
    if (!mounted) return;
    setState(() {
      _i = 0;
      _show = true;
    });
    _applyTab();
  }

  Future<void> _check() async {
    final seen = (await SharedPreferences.getInstance()).getBool(_kSeen) ?? false;
    if (!mounted) return;
    setState(() {
      _loading = false;
      _show = !seen;
    });
    if (_show) _applyTab();
  }

  void _applyTab() {
    final t = _steps[_i].tab;
    if (t != null) currentTab.value = t;
  }

  Future<void> _finish() async {
    await (await SharedPreferences.getInstance()).setBool(_kSeen, true);
    if (mounted) setState(() => _show = false);
  }

  void _next() {
    if (_i >= _steps.length - 1) {
      _finish();
      return;
    }
    setState(() => _i++);
    _applyTab();
  }

  void _prev() {
    if (_i == 0) return;
    setState(() => _i--);
    _applyTab();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      widget.child,
      if (!_loading && _show)
        _TourOverlay(
          step: _steps[_i],
          index: _i,
          total: _steps.length,
          onNext: _next,
          onPrev: _prev,
          onSkip: _finish,
        ),
    ]);
  }
}

class _TourOverlay extends StatelessWidget {
  final _OnboardingStep step;
  final int index, total;
  final VoidCallback onNext, onPrev, onSkip;
  const _TourOverlay({
    required this.step,
    required this.index,
    required this.total,
    required this.onNext,
    required this.onPrev,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = mq.size.width, h = mq.size.height;
    const navH = 80.0;
    final navTop = h - mq.viewPadding.bottom - navH;

    // Spotlight rect over the target bottom-nav item.
    Rect? hole;
    if (step.tab != null) {
      final cx = w * (step.tab! + 0.5) / 4;
      final cy = navTop + navH / 2;
      hole = Rect.fromCenter(center: Offset(cx, cy), width: w / 4 - 6, height: navH - 10);
    }

    final last = index == total - 1;

    // Card goes above the nav bar for tab steps, centered otherwise.
    final card = _Card(
      step: step,
      index: index,
      total: total,
      last: last,
      onNext: onNext,
      onPrev: onPrev,
      onSkip: onSkip,
    );

    return Positioned.fill(
      child: Stack(children: [
        // Dim + spotlight hole. Absorbs taps so the app behind is not touched.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onNext,
            child: CustomPaint(painter: _DimPainter(hole)),
          ),
        ),
        if (hole != null)
          Positioned(
            left: 20,
            right: 20,
            bottom: h - hole.top + 12,
            child: card,
          )
        else
          Center(
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: card),
          ),
      ]),
    );
  }
}

class _Card extends StatelessWidget {
  final _OnboardingStep step;
  final int index, total;
  final bool last;
  final VoidCallback onNext, onPrev, onSkip;
  const _Card({
    required this.step,
    required this.index,
    required this.total,
    required this.last,
    required this.onNext,
    required this.onPrev,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        decoration: BoxDecoration(
          color: SD.surfaceHigh,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: SD.accent.withValues(alpha: 0.5)),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, 8))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(step.title, style: const TextStyle(color: SD.text, fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(step.body, style: const TextStyle(color: SD.textDim, fontSize: 14.5, height: 1.45)),
          const SizedBox(height: 14),
          Row(children: [
            // progress dots
            for (var k = 0; k < total; k++)
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(
                  color: k == index ? SD.accent : SD.outline,
                  shape: BoxShape.circle,
                ),
              ),
            const Spacer(),
            if (!last)
              TextButton(onPressed: onSkip, child: const Text('Pular')),
            if (index > 0)
              TextButton(onPressed: onPrev, child: const Text('Voltar')),
            FilledButton(
              onPressed: onNext,
              child: Text(last ? 'Começar' : 'Próximo'),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _DimPainter extends CustomPainter {
  final Rect? hole;
  _DimPainter(this.hole);

  @override
  void paint(Canvas canvas, Size size) {
    final dim = Paint()..color = Colors.black.withValues(alpha: 0.78);
    final full = Path()..addRect(Offset.zero & size);
    if (hole == null) {
      canvas.drawPath(full, dim);
      return;
    }
    final cut = Path()..addRRect(RRect.fromRectAndRadius(hole!, const Radius.circular(16)));
    canvas.drawPath(Path.combine(PathOperation.difference, full, cut), dim);
    // ring around the spotlight
    canvas.drawRRect(
      RRect.fromRectAndRadius(hole!, const Radius.circular(16)),
      Paint()
        ..color = SD.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(_DimPainter old) => old.hole != hole;
}
