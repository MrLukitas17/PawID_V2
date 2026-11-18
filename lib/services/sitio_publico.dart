/// Dirección del sitio público de PawID (Vista Pública de Emergencia).
///
/// Se configura en env.json con PUBLIC_SITE_URL, por ejemplo
/// "https://pawid-qr.vercel.app". Debe terminar sin "/".
class SitioPublico {
  static const String _env = String.fromEnvironment('PUBLIC_SITE_URL');
  static const String _porDefecto =
      'https://pawid-qr.vercel.app';

  static String get url {
    final u = _env.trim().isEmpty ? _porDefecto : _env.trim();
    return u.endsWith('/') ? u.substring(0, u.length - 1) : u;
  }

  /// Página que abre el código QR.
  static String get fichaUrl => '$url/';

}
