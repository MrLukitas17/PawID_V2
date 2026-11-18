/// Dirección del sitio público de PawID (Vista Pública de Emergencia,
/// confirmación de cuenta y cambio de contraseña).
///
/// Se configura en env.json con PUBLIC_SITE_URL, por ejemplo
/// "https://pawid-escanear.vercel.app". Debe terminar sin "/".
class SitioPublico {
  static const String _env = String.fromEnvironment('PUBLIC_SITE_URL');
  static const String _porDefecto =
      'https://mrlukitas17.github.io/PawID_Escanear';

  static String get url {
    final u = _env.trim().isEmpty ? _porDefecto : _env.trim();
    return u.endsWith('/') ? u.substring(0, u.length - 1) : u;
  }

  /// Página que abre el código QR.
  static String get fichaUrl => '$url/';

  /// Página a la que llega el enlace de confirmación de cuenta.
  static String get confirmUrl => '$url/confirmado.html';

  /// Página a la que llega el enlace para crear una contraseña nueva.
  static String get resetUrl => '$url/restablecer.html';
}
