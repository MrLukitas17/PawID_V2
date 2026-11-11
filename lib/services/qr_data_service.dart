import '../models/pet.dart';

class QrDataService {
  static const String _baseUrl =
      'https://mrlukitas17.github.io/PawID_Escanear/';

  // La descripción se recorta para que el QR no quede demasiado denso y se
  // pueda escanear sin problemas.
  static const int _maxDescripcion = 160;

  /// Genera la URL con los datos como parámetros.
  /// El QR apunta a GitHub Pages donde se muestra la ficha y se genera el PDF.
  ///
  /// Parámetros nuevos (la página debe leerlos para mostrarlos):
  ///   p  = peso en kg (ej: 8.5)
  ///   v  = vacunas al día ("Sí" / "No"; si no se informó, no se envía)
  ///   ds = descripción / observaciones (máx. 160 caracteres)
  static String generateQrContent(Pet pet) {
    final params = <String, String>{
      'n': pet.name,
      'e': pet.species,
      'r': pet.breed,
      'f': pet.birthDate,
      'ed': pet.age,
      'd': pet.ownerName,
      't': pet.ownerPhone,
      'em': pet.ownerEmail,
      'id': pet.id,
      'p': pet.weightInput,
      'v': pet.vaccines ?? '',
      'ds': _recortar(pet.description, _maxDescripcion),
      // URL pública de la foto en Supabase Storage (si existe).
      if (pet.photoPath != null && pet.photoPath!.startsWith('http'))
        'img': pet.photoPath!,
    };

    final query = params.entries
        .where((e) => e.value.isNotEmpty)
        .map((e) =>
    '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}')
        .join('&');

    return '$_baseUrl?$query';
  }

  static String _recortar(String? texto, int max) {
    final t = (texto ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    if (t.length <= max) return t;
    return '${t.substring(0, max - 1).trimRight()}…';
  }
}