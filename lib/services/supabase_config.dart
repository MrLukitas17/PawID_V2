import 'package:supabase_flutter/supabase_flutter.dart';
import 'sitio_publico.dart';

/// Configuración del backend.
///
/// Los valores NO están escritos en el código: se entregan al compilar con
///   flutter run --dart-define-from-file=env.json
/// El archivo env.json está en .gitignore; en el repositorio solo está
/// env.example.json con los nombres de las variables.
class SupabaseConfig {
  /// URL del proyecto Supabase (Project Settings → API).
  static const String url = String.fromEnvironment('SUPABASE_URL');

  /// Clave pública `anon` de Supabase. El acceso a los datos lo controlan
  /// las políticas RLS y las funciones del backend.
  static const String anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Client ID del cliente OAuth de tipo "Aplicación web" de Google Cloud.
  static const String googleWebClientId =
      String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  static String get confirmUrl => SitioPublico.confirmUrl;
  static String get resetUrl => SitioPublico.resetUrl;

  /// Detiene la app con un mensaje claro si se compiló sin env.json.
  static void verificar() {
    if (url.isEmpty || anonKey.isEmpty) {
      throw StateError(
        'Faltan SUPABASE_URL o SUPABASE_ANON_KEY. Compila con '
        '--dart-define-from-file=env.json (ver README).',
      );
    }
  }

  static SupabaseClient get client => Supabase.instance.client;
}
