import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_config.dart';

/// Resultado del acceso con Google de forma 100% nativa y directa.
typedef GoogleAuthResult = ({
Map<String, dynamic>? user,
String? error,
});

class AuthService {
  static final _client = SupabaseConfig.client;

  // ─── HASH DE CONTRASEÑA ──────────────────────────────────────────────────

  static String _hashPassword(String password) {
    final bytes = utf8.encode(password);
    return sha256.convert(bytes).toString();
  }

  // ─── CORREO Y CONTRASEÑA (MANUAL) ───────────────────────────────────────

  /// Registra un nuevo usuario de forma manual (correo y contraseña)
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

  /// Inicia sesión de forma manual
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

  // ─── GOOGLE (AUTENTICACIÓN NATIVA RÁPIDA Y DIRECTA) ─────────────────────

  static bool _googleInitialized = false;
  static const String _webPendingKey = 'pawid_google_web_pending';

  /// Inicia sesión o registra al usuario desplegando las cuentas nativas
  /// de Google del dispositivo y verificándolas mediante los servidores de Google y Supabase.
  static Future<GoogleAuthResult> loginWithGoogle() async {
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

      final email = (res.user?.email ?? googleUser.email).toLowerCase().trim();

      // Crea la cuenta automáticamente (si es nueva) o inicia sesión de inmediato
      return _findOrCreateGoogleUser(
        email: email,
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

      final u = session.user;
      final meta = u.userMetadata ?? <String, dynamic>{};
      final email = (u.email ?? '').toLowerCase().trim();
      final nombre = (meta['full_name'] ?? meta['name'] ?? '').toString();
      final foto = (meta['avatar_url'] ?? meta['picture'] ?? '').toString();

      return _findOrCreateGoogleUser(email: email, nombre: nombre, foto: foto);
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

  // ─── BASE DE DATOS Y USUARIOS ───────────────────────────────────────────

  static Future<GoogleAuthResult> _findOrCreateGoogleUser({
    required String email,
    required String nombre,
    required String foto,
  }) async {
    if (email.isEmpty) {
      return (user: null, error: 'No se pudo obtener el correo de Google.');
    }

    final existing = await _client
        .from('usuarios')
        .select('id, nombre, email, telefono, foto_path')
        .eq('email', email)
        .eq('proveedor', 'google')
        .maybeSingle();

    if (existing != null) {
      return (user: existing, error: null);
    }

    final nombreFinal =
    nombre.trim().isNotEmpty ? nombre.trim() : email.split('@').first;

    final created = await _client
        .from('usuarios')
        .insert({
      'nombre': nombreFinal,
      'email': email,
      'password': '',
      'telefono': '',
      'foto_path': '',
      'proveedor': 'google',
      'foto_google': foto,
    })
        .select('id, nombre, email, telefono, foto_path')
        .single();

    return (user: created, error: null);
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

  static Future<void> changePassword({
    required String userId,
    required String newPassword,
  }) async {
    await _client.from('usuarios').update({
      'password': _hashPassword(newPassword),
    }).eq('id', userId);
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