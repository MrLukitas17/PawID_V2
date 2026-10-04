import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import 'home_screen.dart';

enum GooglePasswordMode { crear, verificar }

/// Orquesta todo el acceso con Google. Se usa desde el login y el registro:
///
///   final error = await GoogleAuthFlow.run(context);
///
/// Devuelve un mensaje de error para mostrar, o null si todo salió bien o el
/// usuario canceló.
class GoogleAuthFlow {
  static Future<String?> run(BuildContext context) async {
    final result = await AuthService.loginWithGoogle();
    if (result.error != null) return result.error;

    final user = result.user;
    if (user == null) return null; // el usuario cerró el selector de cuentas
    if (!context.mounted) return null;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GooglePasswordScreen(
          user: user,
          mode: result.needsPassword
              ? GooglePasswordMode.crear
              : GooglePasswordMode.verificar,
        ),
      ),
    );
    return null;
  }
}

class GooglePasswordScreen extends StatefulWidget {
  final Map<String, dynamic> user;
  final GooglePasswordMode mode;

  const GooglePasswordScreen({
    super.key,
    required this.user,
    required this.mode,
  });

  @override
  State<GooglePasswordScreen> createState() => _GooglePasswordScreenState();
}

class _GooglePasswordScreenState extends State<GooglePasswordScreen> {
  static const int _maxIntentos = 5;

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nombreController;
  final _passController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _showPass = false;
  bool _loading = false;
  String? _error;
  int _intentos = 0;

  bool get _esCrear => widget.mode == GooglePasswordMode.crear;

  @override
  void initState() {
    super.initState();
    _nombreController =
        TextEditingController(text: widget.user['nombre']?.toString() ?? '');
  }

  @override
  void dispose() {
    _nombreController.dispose();
    _passController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _goHome(Map<String, dynamic> u) {
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) => HomeScreen(
          userName: u['nombre'] ?? 'Usuario',
          userEmail: u['email'] ?? '',
          userId: u['id'] ?? '',
          userPhone: u['telefono'] ?? '',
          userPhotoPath: u['foto_path'] ?? '',
        ),
      ),
          (route) => false,
    );
  }

  /// Cancela: cierra la sesión de Google para que vuelva a aparecer el
  /// selector de cuentas la próxima vez, y regresa a la pantalla anterior.
  Future<void> _cancel() async {
    await AuthService.signOutGoogle();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });

    final userId = widget.user['id'].toString();

    if (_esCrear) {
      final err = await AuthService.setGooglePassword(
        userId: userId,
        password: _passController.text,
        nombre: _nombreController.text,
      );
      if (!mounted) return;
      if (err != null) {
        setState(() {
          _loading = false;
          _error = err;
        });
        return;
      }
      final profile = await AuthService.loadProfile(userId) ?? widget.user;
      if (!mounted) return;
      _goHome(profile);
    } else {
      final ok = await AuthService.verifyPassword(
        userId: userId,
        password: _passController.text,
      );
      if (!mounted) return;
      if (ok) {
        _goHome(widget.user);
        return;
      }

      _intentos++;
      if (_intentos >= _maxIntentos) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Demasiados intentos. Vuelve a intentarlo.'),
            backgroundColor: Colors.redAccent,
          ),
        );
        await _cancel();
        return;
      }
      setState(() {
        _loading = false;
        _error =
        'Contraseña incorrecta. Intentos restantes: ${_maxIntentos - _intentos}';
      });
    }
  }

  InputDecoration _decoration(String label, IconData icon,
      {Widget? suffix, String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, color: const Color(0xFF007777), size: 20),
      suffixIcon: suffix,
      labelStyle: const TextStyle(color: Color(0xFF007777), fontSize: 13),
      enabledBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: Color(0xFF00A3A3), width: 1.5)),
      focusedBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: Color(0xFF007777), width: 2)),
      errorBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: Color(0xFFFF8C69), width: 1.5)),
      focusedErrorBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: Color(0xFFFF8C69), width: 2)),
    );
  }

  Widget _eyeButton() {
    return IconButton(
      icon: Icon(
        _showPass ? Icons.visibility_off : Icons.visibility,
        color: const Color(0xFF007777),
        size: 20,
      ),
      onPressed: () => setState(() => _showPass = !_showPass),
    );
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.user['email']?.toString() ?? '';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        body: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                'assets/images/login_2.png',
                fit: BoxFit.cover,
                alignment: Alignment.center,
                errorBuilder: (_, __, ___) =>
                    Container(color: const Color(0xFFE0F7FA)),
              ),
            ),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.94),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _esCrear
                                ? 'Crea tu contraseña'
                                : 'Ingresa tu contraseña',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF007777),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _esCrear
                                ? 'Tu cuenta de Google ($email) fue verificada. '
                                'Crea una contraseña para PawID: la usarás '
                                'cada vez que entres con Google y también '
                                'para entrar con tu correo (por ejemplo, '
                                'desde la web).'
                                : 'Cuenta: $email\n'
                                'Escribe la contraseña que creaste en PawID.',
                            style: const TextStyle(
                                color: Color(0xFF555555),
                                fontSize: 12.5,
                                height: 1.4),
                          ),
                          const SizedBox(height: 18),

                          if (_esCrear) ...[
                            TextFormField(
                              controller: _nombreController,
                              style: const TextStyle(
                                  color: Color(0xFF333333), fontSize: 14),
                              decoration: _decoration(
                                  'Nombre completo', Icons.person_outline),
                              validator: (v) =>
                              v == null || v.trim().isEmpty
                                  ? 'Ingresa tu nombre'
                                  : null,
                            ),
                            const SizedBox(height: 14),
                          ],

                          TextFormField(
                            controller: _passController,
                            obscureText: !_showPass,
                            style: const TextStyle(
                                color: Color(0xFF333333), fontSize: 14),
                            decoration: _decoration(
                              _esCrear ? 'Contraseña' : 'Contraseña de PawID',
                              Icons.lock_outline,
                              suffix: _eyeButton(),
                            ),
                            validator: (v) {
                              if (v == null || v.isEmpty) {
                                return 'Ingresa tu contraseña';
                              }
                              if (_esCrear && v.length < 8) {
                                return 'Mínimo 8 caracteres';
                              }
                              return null;
                            },
                          ),

                          if (_esCrear) ...[
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _confirmController,
                              obscureText: !_showPass,
                              style: const TextStyle(
                                  color: Color(0xFF333333), fontSize: 14),
                              decoration: _decoration(
                                  'Confirmar contraseña', Icons.lock_outline),
                              validator: (v) {
                                if (v == null || v.isEmpty) {
                                  return 'Confirma tu contraseña';
                                }
                                if (v != _passController.text) {
                                  return 'Las contraseñas no coinciden';
                                }
                                return null;
                              },
                            ),
                          ],

                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: Colors.redAccent.withOpacity(0.3)),
                              ),
                              child: Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Colors.redAccent, fontSize: 12),
                              ),
                            ),
                          ],

                          const SizedBox(height: 22),

                          _loading
                              ? const Center(
                              child: CircularProgressIndicator(
                                  color: Color(0xFF007777)))
                              : Column(
                            children: [
                              SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: ElevatedButton(
                                  onPressed: _submit,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor:
                                    const Color(0xFF007777),
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                        BorderRadius.circular(25)),
                                  ),
                                  child: Text(
                                    _esCrear
                                        ? 'GUARDAR Y ENTRAR'
                                        : 'ENTRAR',
                                    style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.5),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: _cancel,
                                child: const Text(
                                  'Cancelar y usar otra cuenta',
                                  style: TextStyle(
                                      color: Color(0xFFFF8C69),
                                      fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}