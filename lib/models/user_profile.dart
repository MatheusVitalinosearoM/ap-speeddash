/// Customer profile collected at sign-up: who they are, their car and their ECU.
/// Plain JSON so it maps 1:1 to a Firestore document later (users/{uid}).
class UserProfile {
  // --- account
  String name;
  String email;
  String phone;

  // --- car
  String carBrand;
  String carModel;
  int? carYear;
  String engine; // e.g. "2.0 16V"
  String fuel; // Gasolina | Etanol | Flex | Metanol | GNV
  String aspiration; // Aspirado | Turbo | Compressor
  String usage; // Rua | Pista | Arrancada | Drift

  // --- ECU
  String ecuBrand; // FuelTech | Outra
  String ecuModel; // FT300 | FT450 | FT550 | FT600 | ...
  String rpmSensor; // Indutivo | Hall
  String triggerWheel; // 60-2 | 36-1 | ...
  bool wideband;
  bool hasModule; // already has the AP SpeedDash ESP32 module

  DateTime createdAt;

  UserProfile({
    required this.name,
    required this.email,
    this.phone = '',
    this.carBrand = '',
    this.carModel = '',
    this.carYear,
    this.engine = '',
    this.fuel = 'Flex',
    this.aspiration = 'Aspirado',
    this.usage = 'Rua',
    this.ecuBrand = 'FuelTech',
    this.ecuModel = 'FT300',
    this.rpmSensor = 'Indutivo',
    this.triggerWheel = '60-2',
    this.wideband = false,
    this.hasModule = true,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  String get carLabel =>
      [carBrand, carModel, if (carYear != null) '$carYear'].where((s) => s.isNotEmpty).join(' ');

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  /// The app talks to the ECU over CAN only for these models.
  bool get ecuSupportsCan => ecuBrand == 'FuelTech' && ['FT300', 'FT450', 'FT550', 'FT600', 'FT700'].contains(ecuModel);

  Map<String, dynamic> toJson() => {
        'name': name,
        'email': email,
        'phone': phone,
        'carBrand': carBrand,
        'carModel': carModel,
        'carYear': carYear,
        'engine': engine,
        'fuel': fuel,
        'aspiration': aspiration,
        'usage': usage,
        'ecuBrand': ecuBrand,
        'ecuModel': ecuModel,
        'rpmSensor': rpmSensor,
        'triggerWheel': triggerWheel,
        'wideband': wideband,
        'hasModule': hasModule,
        'createdAt': createdAt.toIso8601String(),
      };

  factory UserProfile.fromJson(Map<String, dynamic> j) => UserProfile(
        name: j['name'] ?? '',
        email: j['email'] ?? '',
        phone: j['phone'] ?? '',
        carBrand: j['carBrand'] ?? '',
        carModel: j['carModel'] ?? '',
        carYear: j['carYear'],
        engine: j['engine'] ?? '',
        fuel: j['fuel'] ?? 'Flex',
        aspiration: j['aspiration'] ?? 'Aspirado',
        usage: j['usage'] ?? 'Rua',
        ecuBrand: j['ecuBrand'] ?? 'FuelTech',
        ecuModel: j['ecuModel'] ?? 'FT300',
        rpmSensor: j['rpmSensor'] ?? 'Indutivo',
        triggerWheel: j['triggerWheel'] ?? '60-2',
        wideband: j['wideband'] ?? false,
        hasModule: j['hasModule'] ?? true,
        createdAt: DateTime.tryParse(j['createdAt'] ?? ''),
      );
}

/// Choices offered in the sign-up questions.
class ProfileOptions {
  static const carBrands = [
    'Volkswagen', 'Chevrolet', 'Fiat', 'Ford', 'Honda', 'Toyota', 'Hyundai', 'Renault',
    'Peugeot', 'Citroën', 'Nissan', 'Mitsubishi', 'Subaru', 'BMW', 'Audi', 'Mercedes-Benz', 'Outra',
  ];
  static const fuels = ['Gasolina', 'Etanol', 'Flex', 'Metanol', 'GNV'];
  static const aspirations = ['Aspirado', 'Turbo', 'Compressor'];
  static const usages = ['Rua', 'Pista', 'Arrancada', 'Drift'];
  static const ecuBrands = ['FuelTech', 'Outra'];
  static const fuelTechModels = ['FT300', 'FT450', 'FT550', 'FT600', 'FT700', 'Outro modelo'];
  static const rpmSensors = ['Indutivo', 'Hall'];
  static const triggerWheels = ['60-2', '36-1', '36-2', '48-2', '30-1', '24-1', '12-1', 'Distribuidor'];
}
