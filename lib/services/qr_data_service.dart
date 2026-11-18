import '../models/pet.dart';
import 'sitio_publico.dart';

/// Contenido del código QR de cada mascota.
///
/// El QR lleva solo el identificador aleatorio (UUID v4) de la mascota. No
/// incluye datos personales del dueño: la Vista Pública de Emergencia los
/// consulta en Supabase con la función `ficha_publica`, que entrega
/// únicamente los campos públicos (Ley 19.628 / Ley 21.719, principio de
/// minimización de datos).
class QrDataService {
  static String get _baseUrl => SitioPublico.fichaUrl;

  static final RegExp _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  /// URL que se codifica en el QR, por ejemplo:
  /// https://pawid-escanear.vercel.app/?id=3f2b…
  static String generateQrContent(Pet pet) =>
      '$_baseUrl?id=${Uri.encodeComponent(pet.id)}';

  /// Obtiene el UUID de la mascota desde el texto leído por el escáner.
  /// Devuelve null si el QR no es de PawID.
  static String? extraerId(String contenido) {
    final uri = Uri.tryParse(contenido.trim());
    final id = uri?.queryParameters['id'];
    if (id == null || !_uuid.hasMatch(id)) return null;
    return id.toLowerCase();
  }
}
