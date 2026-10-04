import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_config.dart';

class AuthService {
  static final _client = SupabaseConfig.client;

  // Cuentas separadas: el mismo correo puede existir dos veces, una con
  // proveedor 'email' (registro manual) y otra con proveedor 'google'. Cada
  // una es una cuenta independiente, con sus propias mascotas y datos.

  // Marca que se guarda en la columna password mientras una cuenta creada con
  // Google todavía no ha elegido su contraseña. Nunca coincide con un hash.
  static const String _googlePending = 'GOOGLE';

  // Hash de contraseña simple
  static String _hashPassword(String password) {
    final bytes = utf8.encode(password);
    return sha256.convert(bytes).toString();
  }

  /// Registra un nuevo usuario
  static Future<String?> register({
    required String nombre,
    required String email,
    required String password,
  }) async {
    try {
      final existing = await _client
          .from('usuarios')
          .select('id')
          .eq('email', email.toLowerCase().trim())
          .eq('proveedor', 'email')
          .maybeSingle();

      if (existing != null) {
        return 'Este email ya está registrado. Inicia sesión.';
      }

      await _client.from('usuarios').insert({
        'nombre': nombre.trim(),
        'email': email.toLowerCase().trim(),
        'password': _hashPassword(password),
        'telefono': '',
        'foto_path': '',
        'proveedor': 'email',
      });

      return null;
    } catch (e) {
      return 'Error al registrar: $e';
    }
  }

  /// Inicia sesión — ahora retorna también telefono y foto_path
  static Future<Map<String, dynamic>?> login({
    required String email,
    required String password,
  }) async {
    try {
      final result = await _client
          .from('usuarios')
          .select('id, nombre, email, telefono, foto_path')
          .eq('email', email.toLowerCase().trim())
          .eq('password', _hashPassword(password))
          .eq('proveedor', 'email')
          .maybeSingle();

      return result;
    } catch (e) {
      return null;
    }
  }

  // ─── GOOGLE ───────────────────────────────────────────────────────────────

  static bool _googleInitialized = false;

  /// Paso 1 del acceso con Google: el usuario elige su cuenta y Supabase
  /// valida el token. Busca o crea la fila en la tabla usuarios.
  ///
  /// - needsPassword = true  → cuenta nueva (o sin contraseña todavía):
  ///   hay que pedirle que cree su contraseña.
  /// - needsPassword = false → la cuenta ya tiene contraseña: hay que
  ///   pedírsela para verificar.
  /// - Si el usuario cancela, user y error vienen null.
  static Future<
      ({
      Map<String, dynamic>? user,
      String? error,
      bool needsPassword,
      })> loginWithGoogle() async {
    try {
      if (!_googleInitialized) {
        await GoogleSignIn.instance.initialize(
          serverClientId: SupabaseConfig.googleWebClientId,
        );
        _googleInitialized = true;
      }

      // 1. Selector de cuentas de Google
      final googleUser = await GoogleSignIn.instance.authenticate();
      final idToken = googleUser.authentication.idToken;
      if (idToken == null) {
        return (
        user: null,
        error: 'Google no entregó el token de identidad.',
        needsPassword: false
        );
      }

      const scopes = ['email', 'profile'];
      final authorization =
          await googleUser.authorizationClient.authorizationForScopes(scopes) ??
              await googleUser.authorizationClient.authorizeScopes(scopes);

      // 2. Supabase valida el token de Google en su servidor
      final res = await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: authorization.accessToken,
      );

      final email = (res.user?.email ?? googleUser.email).toLowerCase().trim();
      if (email.isEmpty) {
        return (
        user: null,
        error: 'No se pudo obtener el correo de Google.',
        needsPassword: false
        );
      }

      // 3. Si ya existe en la tabla usuarios, usa esa cuenta
      final existing = await _client
          .from('usuarios')
          .select('id, nombre, email, telefono, foto_path')
          .eq('email', email)
          .eq('proveedor', 'google')
          .maybeSingle();

      if (existing != null) {
        // ¿Todavía no eligió contraseña? (sin traer el hash al teléfono)
        final pending = await _client
            .from('usuarios')
            .select('id')
            .eq('id', existing['id'])
            .eq('password', _googlePending)
            .maybeSingle();
        return (user: existing, error: null, needsPassword: pending != null);
      }

      // 4. Si no existe, la crea con todos los datos que entrega Google.
      final nombre = (googleUser.displayName ?? '').trim().isNotEmpty
          ? googleUser.displayName!.trim()
          : email.split('@').first;

      final created = await _client
          .from('usuarios')
          .insert({
        'nombre': nombre,
        'email': email,
        'password': _googlePending,
        'telefono': '',
        'foto_path': '',
        'proveedor': 'google',
        'foto_google': googleUser.photoUrl ?? '',
      })
          .select('id, nombre, email, telefono, foto_path')
          .single();
      return (user: created, error: null, needsPassword: true);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return (user: null, error: null, needsPassword: false);
      }
      return (
      user: null,
      error: 'Error con Google: ${e.description ?? e.code}',
      needsPassword: false
      );
    } catch (e) {
      return (user: null, error: 'Error con Google: $e', needsPassword: false);
    }
  }

  /// Guarda la contraseña (con hash) de una cuenta de Google que todavía no
  /// tiene una. Solo funciona si la cuenta sigue marcada como pendiente, así
  /// no se puede pisar la contraseña de una cuenta que ya la tiene.
  /// Devuelve null si todo salió bien, o un mensaje de error.
  static Future<String?> setGooglePassword({
    required String userId,
    required String password,
    required String nombre,
    String telefono = '',
  }) async {
    try {
      final cambios = <String, dynamic>{
        'password': _hashPassword(password),
        'nombre': nombre.trim(),
      };
      if (telefono.trim().isNotEmpty) {
        cambios['telefono'] = telefono.trim();
      }

      final filas = await _client
          .from('usuarios')
          .update(cambios)
          .eq('id', userId)
          .eq('password', _googlePending)
          .select('id');

      if ((filas as List).isEmpty) {
        return 'Esta cuenta ya tiene una contraseña. Cierra e inicia sesión de nuevo.';
      }
      return null;
    } catch (e) {
      return 'No se pudo guardar la contraseña: $e';
    }
  }

  /// Comprueba la contraseña de un usuario sin traer el hash al teléfono.
  static Future<bool> verifyPassword({
    required String userId,
    required String password,
  }) async {
    try {
      final r = await _client
          .from('usuarios')
          .select('id')
          .eq('id', userId)
          .eq('password', _hashPassword(password))
          .maybeSingle();
      return r != null;
    } catch (_) {
      return false;
    }
  }

  /// Cierra la sesión de Google (para que vuelva a aparecer el selector de
  /// cuentas) y la sesión de Supabase.
  static Future<void> signOutGoogle() async {
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    try {
      await _client.auth.signOut();
    } catch (_) {}
  }

  /// Verifica si un email ya existe como cuenta MANUAL (correo y contraseña).
  /// Una cuenta de Google con el mismo correo es independiente.
  static Future<bool> emailExists(String email) async {
    try {
      final result = await _client
          .from('usuarios')
          .select('id')
          .eq('email', email.toLowerCase().trim())
          .eq('proveedor', 'email')
          .maybeSingle();
      return result != null;
    } catch (_) {
      return false;
    }
  }

  /// Carga el perfil actualizado del usuario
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

  /// Busca una cuenta MANUAL por email (para recuperar contraseña)
  static Future<Map<String, dynamic>?> findUserByEmail(String email) async {
    try {
      final result = await _client
          .from('usuarios')
          .select('id, email')
          .eq('email', email.toLowerCase().trim())
          .eq('proveedor', 'email')
          .maybeSingle();
      return result;
    } catch (_) {
      return null;
    }
  }

  /// Cambia la contraseña del usuario
  static Future<void> changePassword({
    required String userId,
    required String newPassword,
  }) async {
    await _client.from('usuarios').update({
      'password': _hashPassword(newPassword),
    }).eq('id', userId);
  }

  /// Actualiza el perfil del usuario (nombre, teléfono, foto)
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