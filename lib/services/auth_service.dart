import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_config.dart';

/// Resultado de un inicio de sesión: el perfil del usuario o un error.
typedef GoogleAuthResult = ({
Map<String, dynamic>? user,
String? error,
});

class AuthService {
  static final _client = SupabaseConfig.client;

  // ─── CORREO Y CONTRASEÑA (SUPABASE AUTH) ────────────────────────────────
  //
  // Las contraseñas las guarda Supabase Auth (bcrypt). La app nunca ve ni
  // guarda la contraseña ni su hash. La tabla `usuarios` solo guarda el
  // perfil y queda ligada a la cuenta mediante la columna `auth_id`.

  /// Registra un usuario nuevo (BPMN "Crear Cuenta", Eva 2): Supabase
  /// verifica que el correo no esté en uso, crea la cuenta y el perfil.
  /// Después el usuario inicia sesión desde la pantalla de login.
  static Future<String?> register({
    required String nombre,
    required String email,
    required String password,
  }) async {
    try {
      final res = await _client.auth.signUp(
        email: email.toLowerCase().trim(),
        password: password,
        data: {'nombre': nombre.trim()},
      );
      if (res.session != null) {
        // Crea el perfil en `usuarios` y vuelve a la pantalla de login.
        await _vincularPerfil(nombre: nombre.trim());
        await _client.auth.signOut();
      }
      return null;
    } on AuthException catch (e) {
      return _mensajeAuth(e);
    } catch (e) {
      return 'Error al registrar: $e';
    }
  }

  /// Inicia sesión con correo y contraseña.
  static Future<GoogleAuthResult> login({
    required String email,
    required String password,
  }) async {
    try {
      await _client.auth.signInWithPassword(
        email: email.toLowerCase().trim(),
        password: password,
      );
      return _vincularPerfil();
    } on AuthException catch (e) {
      return (user: null, error: _mensajeAuth(e));
    } catch (e) {
      return (user: null, error: 'No se pudo iniciar sesión: $e');
    }
  }

  /// ¿Existe una cuenta con este correo? (validación del registro y paso 1
  /// del BPMN "Cambiar Contraseña").
  static Future<bool> emailRegistrado(String email) async {
    try {
      final r = await _client.rpc('correo_registrado',
          params: {'p_email': email.toLowerCase().trim()});
      return r == true;
    } catch (_) {
      return false;
    }
  }

  // ─── RECUPERACIÓN DE CONTRASEÑA (BPMN "Cambiar Contraseña", Eva 2) ──────
  // 1. Se verifica que el correo esté registrado.
  // 2. Supabase genera un código de recuperación y lo envía al correo.
  // 3. El usuario ingresa el código en la app y Supabase lo valida.
  // 4. El usuario ingresa la nueva contraseña y Supabase la actualiza.

  static Future<String?> enviarCodigoRecuperacion(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(email.toLowerCase().trim());
      return null;
    } on AuthException catch (e) {
      return _mensajeAuth(e);
    } catch (e) {
      return 'No se pudo enviar el código: $e';
    }
  }

  static Future<String?> validarCodigoRecuperacion({
    required String email,
    required String codigo,
  }) async {
    try {
      await _client.auth.verifyOTP(
        email: email.toLowerCase().trim(),
        token: codigo.trim(),
        type: OtpType.recovery,
      );
      return null;
    } on AuthException catch (e) {
      return _mensajeAuth(e);
    } catch (e) {
      return 'No se pudo validar el código: $e';
    }
  }

  /// Cambia la contraseña del usuario con sesión iniciada (después de
  /// validar el código) y cierra esa sesión temporal.
  static Future<String?> changePassword(String newPassword,
      {bool cerrarSesion = true}) async {
    try {
      await _client.auth.updateUser(UserAttributes(password: newPassword));
      if (cerrarSesion) await _client.auth.signOut();
      return null;
    } on AuthException catch (e) {
      return _mensajeAuth(e);
    } catch (e) {
      return 'Error al cambiar contraseña: $e';
    }
  }

  static String _mensajeAuth(AuthException e) {
    final m = e.message.toLowerCase();
    if (m.contains('invalid login')) return 'Email o contraseña incorrectos.';
    if (m.contains('already registered') || e.code == 'user_already_exists') {
      return 'Correo ya en uso.';
    }
    if (m.contains('expired') || (m.contains('invalid') && m.contains('token'))) {
      return 'El código no es válido o ya venció.';
    }
    if (m.contains('same') && m.contains('password')) {
      return 'La nueva contraseña debe ser distinta de la anterior.';
    }
    if (m.contains('password')) {
      return 'La contraseña no cumple los requisitos de seguridad.';
    }
    if (m.contains('rate limit') || e.statusCode == '429') {
      return 'Demasiados intentos. Espera unos minutos e intenta de nuevo.';
    }
    return e.message;
  }

  /// Busca (o crea) el perfil en `usuarios` del usuario con sesión iniciada.
  /// La función `vincular_usuario` corre en Supabase y toma el correo desde
  /// la sesión verificada, no desde la app.
  static Future<GoogleAuthResult> _vincularPerfil({
    String nombre = '',
    String foto = '',
  }) async {
    final perfil = await _client.rpc('vincular_usuario', params: {
      'p_nombre': nombre,
      'p_foto': foto,
    });
    if (perfil == null) {
      return (user: null, error: 'No se pudo cargar el perfil.');
    }
    return (user: Map<String, dynamic>.from(perfil as Map), error: null);
  }

  // ─── GOOGLE (AUTENTICACIÓN NATIVA RÁPIDA Y DIRECTA) ─────────────────────

  static bool _googleInitialized = false;
  static const String _webPendingKey = 'pawid_google_web_pending';

  /// Inicia sesión o registra al usuario desplegando las cuentas nativas
  /// de Google del dispositivo y verificándolas mediante los servidores de Google y Supabase.
  /// [registro]: viene de la pantalla "Crear cuenta". Según el BPMN
  /// "Crear Cuenta" (Eva 2), si ya existe una cuenta con ese correo se
  /// informa y no se entra.
  static Future<GoogleAuthResult> loginWithGoogle({bool registro = false}) async {
    if (kIsWeb) {
      try {
        await _startGoogleWeb();
        return (user: null, error: null);
      } catch (e) {
        await _setWebPending(false);
        return (user: null, error: 'Error con Google: $e');
      }
    }

    try {
      if (!_googleInitialized) {
        await GoogleSignIn.instance.initialize(
          serverClientId: SupabaseConfig.googleWebClientId,
        );
        _googleInitialized = true;
      }

      // Forzamos el cierre de la sesión en la instancia local para que
      // siempre despliegue el selector nativo de cuentas del teléfono.
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}

      // Muestra la hoja del sistema Android/iOS con la seguridad nativa de Google
      final googleUser = await GoogleSignIn.instance.authenticate();
      final idToken = googleUser.authentication.idToken;

      if (idToken == null) {
        return (user: null, error: 'Google no entregó el token de identidad.');
      }

      const scopes = ['email', 'profile'];
      final authorization =
          await googleUser.authorizationClient.authorizationForScopes(scopes) ??
              await googleUser.authorizationClient.authorizeScopes(scopes);

      // Valida la identidad del usuario en Supabase con el ID Token
      final res = await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: authorization.accessToken,
      );

      if (res.session == null) {
        return (user: null, error: 'Supabase no inició la sesión.');
      }

      if (registro) {
        final existe = await _client.rpc('tiene_perfil');
        if (existe == true) {
          await signOutGoogle();
          return (
            user: null,
            error: 'Ya existe una cuenta con este correo. Inicia sesión.',
          );
        }
      }

      // Crea el perfil automáticamente (si es nuevo) o lo carga
      return _vincularPerfil(
        nombre: googleUser.displayName ?? '',
        foto: googleUser.photoUrl ?? '',
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return (user: null, error: null);
      }
      return (user: null, error: 'Error con Google: ${e.description ?? e.code}');
    } catch (e) {
      return (user: null, error: 'Error con Google: $e');
    }
  }

  // ─── COMPATIBILIDAD WEB ──────────────────────────────────────────────────

  static Future<GoogleAuthResult> completeGoogleWebSignIn() async {
    await _setWebPending(false);

    try {
      final session = await _waitForSession();
      if (session == null) {
        return (
        user: null,
        error: 'No se pudo completar el inicio de sesión con Google.'
        );
      }

      final meta = session.user.userMetadata ?? <String, dynamic>{};
      final nombre = (meta['full_name'] ?? meta['name'] ?? '').toString();
      final foto = (meta['avatar_url'] ?? meta['picture'] ?? '').toString();

      return _vincularPerfil(nombre: nombre, foto: foto);
    } catch (e) {
      return (user: null, error: 'Error con Google: $e');
    }
  }

  static Future<bool> hasPendingGoogleWebSignIn() async {
    if (!kIsWeb) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_webPendingKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _setWebPending(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (value) {
        await prefs.setBool(_webPendingKey, true);
      } else {
        await prefs.remove(_webPendingKey);
      }
    } catch (_) {}
  }

  static Future<void> _startGoogleWeb() async {
    await _setWebPending(true);

    final u = Uri.base;
    final redirect = Uri(
      scheme: u.scheme,
      host: u.host,
      port: u.hasPort ? u.port : null,
      path: u.path,
    ).toString();

    await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: redirect,
      queryParams: const {'prompt': 'select_account'},
    );
  }

  static Future<Session?> _waitForSession({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final current = _client.auth.currentSession;
    if (current != null) return current;
    try {
      final event = await _client.auth.onAuthStateChange
          .firstWhere((e) => e.session != null)
          .timeout(timeout);
      return event.session;
    } catch (_) {
      return _client.auth.currentSession;
    }
  }

  static Future<void> signOutGoogle() async {
    if (!kIsWeb) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    try {
      await _client.auth.signOut();
    } catch (_) {}
  }

  // ─── PERFIL Y UTILIDADES ────────────────────────────────────────────────

  static Future<Map<String, dynamic>?> loadProfile(String userId) async {
    try {
      final result = await _client
          .from('usuarios')
          .select('id, nombre, email, telefono, foto_path')
          .eq('id', userId)
          .maybeSingle();
      return result;
    } catch (_) {
      return null;
    }
  }

  static Future<void> updateProfile({
    required String userId,
    required String nombre,
    required String telefono,
    required String fotoPath,
  }) async {
    await _client.from('usuarios').update({
      'nombre': nombre,
      'telefono': telefono,
      'foto_path': fotoPath,
    }).eq('id', userId);
  }
}