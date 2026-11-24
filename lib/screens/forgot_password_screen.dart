import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../services/auth_service.dart';
import '../widgets/paw_text_field.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _emailFormKey = GlobalKey<FormState>();
  final _codeFormKey = GlobalKey<FormState>();
  final _passwordFormKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _codeController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  // Pasos del BPMN "Cambiar Contraseña" (Eva 2):
  // 0 = ingresar correo, 1 = ingresar código, 2 = nueva contraseña.
  int _paso = 0;
  bool _loading = false;
  bool _showNewPassword = false;
  bool _showConfirmPassword = false;

  // Lógica de requisitos
  bool get _hasMinLength => _newPasswordController.text.length >= 10;
  bool get _hasUppercase => _newPasswordController.text.contains(RegExp(r'[A-Z]'));
  bool get _hasLowercase => _newPasswordController.text.contains(RegExp(r'[a-z]'));
  bool get _hasNumber => _newPasswordController.text.contains(RegExp(r'[0-9]'));
  bool get _hasSpecial => _newPasswordController.text.contains(RegExp(r'[!@#%&*.,;:_=+?\-/\\()\[\]{}^~|<>]'));
  bool get _allMet => _hasMinLength && _hasUppercase && _hasLowercase && _hasNumber && _hasSpecial;

  @override
  void initState() {
    super.initState();
    _newPasswordController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _error(String msg) => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.redAccent));

  /// Paso 1: verifica que el correo esté registrado y envía el código.
  Future<void> _verifyEmail() async {
    if (!_emailFormKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      final email = _emailController.text.trim().toLowerCase();
      if (!await AuthService.emailRegistrado(email)) {
        if (mounted) _error('Correo no encontrado');
        return;
      }
      final error = await AuthService.enviarCodigoRecuperacion(email);
      if (!mounted) return;
      if (error != null) {
        _error(error);
      } else {
        setState(() => _paso = 1);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Paso 2: Supabase valida el código de recuperación. Si es inválido se
  /// muestra el error y el proceso finaliza (vuelve al paso del correo),
  /// como indica el BPMN "Cambiar Contraseña".
  Future<void> _verifyCode() async {
    if (!_codeFormKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      final error = await AuthService.validarCodigoRecuperacion(
        email: _emailController.text,
        codigo: _codeController.text,
      );
      if (!mounted) return;
      if (error != null) {
        _error(error);
        _codeController.clear();
        setState(() => _paso = 0);
      } else {
        setState(() => _paso = 2);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Paso 3: guarda la nueva contraseña.
  Future<void> _changePassword() async {
    if (!_passwordFormKey.currentState!.validate()) return;
    if (!_allMet) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('La contraseña no cumple todos los requisitos'), backgroundColor: Colors.orange));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      final error = await AuthService.changePassword(_newPasswordController.text);
      if (!mounted) return;
      if (error != null) {
        _error(error);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ Contraseña actualizada correctamente'), backgroundColor: AppColors.primary));
      await Future.delayed(const Duration(seconds: 2));
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        title: const Text('Recuperar contraseña', style: TextStyle(color: AppColors.textDark, fontWeight: FontWeight.w700)),
        iconTheme: const IconThemeData(color: AppColors.primary),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          children: [
            Center(
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: AppColors.primary.withOpacity(0.1), shape: BoxShape.circle),
                child: const Icon(Icons.lock_reset, size: 48, color: AppColors.primary),
              ),
            ),
            const SizedBox(height: 24),

            if (_paso == 0) ...[
              const Text('Ingresa tu email registrado', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textDark)),
              const SizedBox(height: 8),
              const Text('Te enviaremos un código de recuperación a ese email.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.textMedium)),
              const SizedBox(height: 32),
              Form(
                key: _emailFormKey,
                child: Column(
                  children: [
                    PawTextField(label: 'Email', hint: 'ejemplo@email.com', controller: _emailController, keyboardType: TextInputType.emailAddress),
                    const SizedBox(height: 32),
                    _loading ? const CircularProgressIndicator(color: AppColors.primary) : ElevatedButton(onPressed: _verifyEmail, child: const Text('Enviar código')),
                  ],
                ),
              ),
            ] else if (_paso == 1) ...[
              const Text('Ingresa el código', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textDark)),
              const SizedBox(height: 8),
              Text('Enviamos un código de recuperación a ${_emailController.text.trim()}. Revisa también la carpeta de spam.', textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppColors.textMedium)),
              const SizedBox(height: 32),
              Form(
                key: _codeFormKey,
                child: Column(
                  children: [
                    TextFormField(
                      controller: _codeController,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      maxLength: 10,
                      style: const TextStyle(fontSize: 22, letterSpacing: 6, fontWeight: FontWeight.w700),
                      decoration: const InputDecoration(labelText: 'Código de recuperación', counterText: ''),
                      validator: (v) => (v == null || !RegExp(r'^\d{6,10}$').hasMatch(v.trim())) ? 'Ingresa el código que recibiste' : null,
                    ),
                    const SizedBox(height: 32),
                    _loading ? const CircularProgressIndicator(color: AppColors.primary) : ElevatedButton(onPressed: _verifyCode, child: const Text('Validar código')),
                  ],
                ),
              ),
            ] else ...[
              Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.green, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Código validado: ${_emailController.text}', style: const TextStyle(fontSize: 13, color: Colors.green, fontWeight: FontWeight.w600))),
                ],
              ),
              const SizedBox(height: 24),
              const Text('Crea tu nueva contraseña', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textDark)),
              const SizedBox(height: 24),
              Form(
                key: _passwordFormKey,
                child: Column(
                  children: [
                    TextFormField(
                      controller: _newPasswordController,
                      obscureText: !_showNewPassword,
                      decoration: InputDecoration(
                        labelText: 'Nueva contraseña',
                        suffixIcon: IconButton(icon: Icon(_showNewPassword ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => _showNewPassword = !_showNewPassword)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _passwordRequirements(),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _confirmPasswordController,
                      obscureText: !_showConfirmPassword,
                      decoration: InputDecoration(
                        labelText: 'Confirmar contraseña',
                        suffixIcon: IconButton(icon: Icon(_showConfirmPassword ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => _showConfirmPassword = !_showConfirmPassword)),
                      ),
                      validator: (v) => v != _newPasswordController.text ? 'Las contraseñas no coinciden' : null,
                    ),
                    const SizedBox(height: 32),
                    _loading ? const CircularProgressIndicator(color: AppColors.primary) : ElevatedButton(onPressed: _changePassword, child: const Text('Cambiar contraseña')),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _passwordRequirements() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: _allMet ? Colors.green.withOpacity(0.05) : AppColors.primary.withOpacity(0.05),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: _allMet ? Colors.green.withOpacity(0.3) : AppColors.primary.withOpacity(0.15)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_allMet ? '¡Contraseña segura!' : 'Requisitos:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _allMet ? Colors.green : AppColors.primary)),
        const SizedBox(height: 8),
        _requirementRow('Mínimo 10 caracteres', _hasMinLength),
        _requirementRow('Al menos una mayúscula (A-Z)', _hasUppercase),
        _requirementRow('Al menos una minúscula (a-z)', _hasLowercase),
        _requirementRow('Al menos un número (0-9)', _hasNumber),
        _requirementRow('Al menos un carácter especial', _hasSpecial),
      ],
    ),
  );

  Widget _requirementRow(String text, bool met) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      children: [
        Icon(met ? Icons.check_circle : Icons.radio_button_unchecked, size: 16, color: met ? Colors.green : AppColors.textLight),
        const SizedBox(width: 8),
        Text(text, style: TextStyle(fontSize: 12, color: met ? Colors.green : AppColors.textLight)),
      ],
    ),
  );
}