class Pet {
  /// Opciones de especie, iguales a las de la web.
  static const List<String> speciesOptions = [
    'Perro',
    'Gato',
    'Conejo',
    'Hámster',
    'Cobayo',
    'Hurón',
    'Erizo africano',
    'Ave',
    'Reptil',
    'Pez',
    'Otro',
  ];

  /// "No informado" se guarda como null en la base de datos (igual que la web).
  static const String vaccinesUnknown = 'No informado';
  static const List<String> vaccineOptions = [vaccinesUnknown, 'Sí', 'No'];

  final String id;
  String name;
  String species;
  String breed; // Raza
  String birthDate; // dd/MM/yyyy (en la base de datos se guarda yyyy-MM-dd)
  String ownerName;
  String ownerPhone;
  String ownerEmail;
  String? photoPath; // URL de la foto de identificación (o ruta local antigua)
  double? weightKg; // opcional
  String? vaccines; // 'Sí' | 'No' | null (= No informado)
  String? description; // opcional
  List<String> fotos; // fotos extra cargadas desde la web (se conservan)

  Pet({
    required this.id,
    required this.name,
    required this.species,
    required this.breed,
    required this.birthDate,
    required this.ownerName,
    required this.ownerPhone,
    required this.ownerEmail,
    this.photoPath,
    this.weightKg,
    this.vaccines,
    this.description,
    this.fotos = const <String>[],
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'species': species,
    'breed': breed,
    'birthDate': birthDate,
    'ownerName': ownerName,
    'ownerPhone': ownerPhone,
    'ownerEmail': ownerEmail,
    'photoPath': photoPath,
    'weightKg': weightKg,
    'vaccines': vaccines,
    'description': description,
    'fotos': fotos,
  };

  factory Pet.fromJson(Map<String, dynamic> json) => Pet(
    id: json['id'],
    name: json['name'],
    species: json['species'],
    breed: json['breed'],
    birthDate: json['birthDate'],
    ownerName: json['ownerName'],
    ownerPhone: json['ownerPhone'],
    ownerEmail: json['ownerEmail'],
    photoPath: json['photoPath'],
    // Los campos nuevos pueden no existir en datos guardados antes.
    weightKg: (json['weightKg'] as num?)?.toDouble(),
    vaccines: json['vaccines'],
    description: json['description'],
    fotos: (json['fotos'] as List?)?.map((e) => e.toString()).toList() ??
        const <String>[],
  );

  /// Peso como texto sin unidad ("1.2", "10"), para rellenar el formulario.
  String get weightInput {
    final w = weightKg;
    if (w == null) return '';
    return w
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// Peso con unidad ("1.2 kg") o null si no se informó.
  String? get weightLabel => weightKg == null ? null : '$weightInput kg';

  // Calcula la edad a partir de la fecha de nacimiento
  String get age {
    try {
      DateTime birth;
      if (birthDate.contains('/')) {
        final parts = birthDate.split('/');
        if (parts.length != 3) return 'N/A';
        birth = DateTime(
          int.parse(parts[2]),
          int.parse(parts[1]),
          int.parse(parts[0]),
        );
      } else {
        // Formato yyyy-MM-dd (el que usa la web)
        birth = DateTime.parse(birthDate);
      }
      final now = DateTime.now();
      int years = now.year - birth.year;
      if (now.month < birth.month ||
          (now.month == birth.month && now.day < birth.day)) {
        years--;
      }
      return '$years año${years == 1 ? '' : 's'}';
    } catch (_) {
      return 'N/A';
    }
  }
}