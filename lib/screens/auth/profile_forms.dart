import 'package:flutter/material.dart';

import '../../models/user_profile.dart';
import '../../theme.dart';

/// Question with a title, an optional hint and the answer widget.
class Question extends StatelessWidget {
  final String title;
  final String? hint;
  final Widget child;
  const Question({super.key, required this.title, this.hint, required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: SD.text, fontWeight: FontWeight.w700, fontSize: 15)),
        if (hint != null) ...[
          const SizedBox(height: 2),
          Text(hint!, style: const TextStyle(color: SD.textFaint, fontSize: 12.5)),
        ],
        const SizedBox(height: 10),
        child,
      ]),
    );
  }
}

/// Single choice shown as chips (fast to answer with the thumb).
class ChoiceChips extends StatelessWidget {
  final List<String> options;
  final String value;
  final ValueChanged<String> onChanged;
  const ChoiceChips({super.key, required this.options, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final o in options)
        ChoiceChip(
          label: Text(o),
          selected: o == value,
          onSelected: (_) => onChanged(o),
          selectedColor: SD.accent,
          labelStyle: TextStyle(color: o == value ? Colors.black : SD.text, fontWeight: FontWeight.w600),
          showCheckmark: false,
        ),
    ]);
  }
}

InputDecoration _field(String label, {String? hint, IconData? icon}) => InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: icon == null ? null : Icon(icon),
      border: const OutlineInputBorder(),
    );

/// "Seu carro" questions. Edits [profile] in place and calls [onChanged].
class CarForm extends StatelessWidget {
  final UserProfile profile;
  final VoidCallback onChanged;
  const CarForm({super.key, required this.profile, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final p = profile;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Question(
        title: 'Qual a marca do carro?',
        child: DropdownButtonFormField<String>(
          initialValue: ProfileOptions.carBrands.contains(p.carBrand) ? p.carBrand : null,
          isExpanded: true,
          dropdownColor: SD.surfaceHigh,
          decoration: _field('Marca', icon: Icons.directions_car_outlined),
          items: [for (final b in ProfileOptions.carBrands) DropdownMenuItem(value: b, child: Text(b))],
          onChanged: (v) {
            p.carBrand = v ?? '';
            onChanged();
          },
        ),
      ),
      Question(
        title: 'Modelo e ano',
        child: Row(children: [
          Expanded(
            flex: 3,
            child: TextFormField(
              initialValue: p.carModel,
              textCapitalization: TextCapitalization.words,
              decoration: _field('Modelo', hint: 'Ex.: Gol, Civic, Opala'),
              onChanged: (v) {
                p.carModel = v.trim();
                onChanged();
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: TextFormField(
              initialValue: p.carYear?.toString() ?? '',
              keyboardType: TextInputType.number,
              maxLength: 4,
              decoration: _field('Ano').copyWith(counterText: ''),
              onChanged: (v) {
                p.carYear = int.tryParse(v);
                onChanged();
              },
            ),
          ),
        ]),
      ),
      Question(
        title: 'Motor',
        hint: 'Cilindrada e válvulas, ex.: 2.0 16V, AP 1.8, 1.6 8V',
        child: TextFormField(
          initialValue: p.engine,
          decoration: _field('Motor', icon: Icons.settings_outlined),
          onChanged: (v) {
            p.engine = v.trim();
            onChanged();
          },
        ),
      ),
      Question(
        title: 'Combustível',
        child: ChoiceChips(options: ProfileOptions.fuels, value: p.fuel, onChanged: (v) {
          p.fuel = v;
          onChanged();
        }),
      ),
      Question(
        title: 'Aspiração',
        child: ChoiceChips(options: ProfileOptions.aspirations, value: p.aspiration, onChanged: (v) {
          p.aspiration = v;
          onChanged();
        }),
      ),
      Question(
        title: 'Uso principal',
        child: ChoiceChips(options: ProfileOptions.usages, value: p.usage, onChanged: (v) {
          p.usage = v;
          onChanged();
        }),
      ),
    ]);
  }
}

/// "Sua injeção" questions.
class EcuForm extends StatelessWidget {
  final UserProfile profile;
  final VoidCallback onChanged;
  const EcuForm({super.key, required this.profile, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final p = profile;
    final isFt = p.ecuBrand == 'FuelTech';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Question(
        title: 'Marca da injeção',
        child: ChoiceChips(options: ProfileOptions.ecuBrands, value: p.ecuBrand, onChanged: (v) {
          p.ecuBrand = v;
          if (v != 'FuelTech') p.ecuModel = '';
          if (v == 'FuelTech' && p.ecuModel.isEmpty) p.ecuModel = 'FT300';
          onChanged();
        }),
      ),
      if (isFt)
        Question(
          title: 'Modelo da FuelTech',
          child: ChoiceChips(options: ProfileOptions.fuelTechModels, value: p.ecuModel, onChanged: (v) {
            p.ecuModel = v;
            onChanged();
          }),
        )
      else
        Question(
          title: 'Qual injeção?',
          child: TextFormField(
            initialValue: p.ecuModel,
            decoration: _field('Marca e modelo'),
            onChanged: (v) {
              p.ecuModel = v.trim();
              onChanged();
            },
          ),
        ),
      Question(
        title: 'Sensor de rotação',
        hint: 'Indutivo (2 fios + malha) ou Hall (3 fios, alimentado)',
        child: ChoiceChips(options: ProfileOptions.rpmSensors, value: p.rpmSensor, onChanged: (v) {
          p.rpmSensor = v;
          onChanged();
        }),
      ),
      Question(
        title: 'Roda fônica',
        child: ChoiceChips(options: ProfileOptions.triggerWheels, value: p.triggerWheel, onChanged: (v) {
          p.triggerWheel = v;
          onChanged();
        }),
      ),
      Question(
        title: 'Tem sonda lambda wideband?',
        child: ChoiceChips(options: const ['Sim', 'Não'], value: p.wideband ? 'Sim' : 'Não', onChanged: (v) {
          p.wideband = v == 'Sim';
          onChanged();
        }),
      ),
      Question(
        title: 'Já tem o módulo AP SpeedDash (ESP32)?',
        child: ChoiceChips(options: const ['Sim', 'Ainda não'], value: p.hasModule ? 'Sim' : 'Ainda não', onChanged: (v) {
          p.hasModule = v == 'Sim';
          onChanged();
        }),
      ),
      if (isFt && !p.ecuSupportsCan)
        const Text('Este modelo ainda não tem leitura pela CAN no app.',
            style: TextStyle(color: SD.yellow, fontSize: 12.5)),
    ]);
  }
}
