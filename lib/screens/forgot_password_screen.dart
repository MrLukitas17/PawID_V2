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
  final _emailController = TextEditingController();

  bool _sent = false;
  bool _loading = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  /// Supabase Auth envía un enlace al correo. Solo quien tiene acceso a ese
  /// correo puede crear la contraseña nueva (en la página restablecer.html).
  Future<void> _sendLink() async {
    if (!_emailFormKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    final error = await AuthService.sendPasswordReset(_emailController.text);
    if (!mounted) return;
    setState(() => _loading = false);
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error), backgroundColor: Colors.redAccent));
      return;
    }
    setState(() => _sent = true);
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

            if (!_sent) ...[
              const Text('Ingresa tu email registrado', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textDark)),
              const SizedBox(height: 8),
              const Text('Te enviaremos un enlace para crear una contraseña nueva.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.textMedium)),
              const SizedBox(height: 32),
              Form(
                key: _emailFormKey,
                child: Column(
                  children: [
                    PawTextField(label: 'Email', hint: 'ejemplo@email.com', controller: _emailController, keyboardType: TextInputType.emailAddress),
                    const SizedBox(height: 32),
                    _loading ? const CircularProgressIndicator(color: AppColors.primary) : ElevatedButton(onPressed: _sendLink, child: const Text('Enviar enlace')),
                  ],
                ),
              ),
            ] else ...[
              const Icon(Icons.mark_email_read_outlined, color: Colors.green, size: 40),
              const SizedBox(height: 16),
              const Text('Revisa tu correo', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textDark)),
              const SizedBox(height: 8),
              Text(
                'Si existe una cuenta con ${_emailController.text.trim()}, recibirás un enlace para crear tu nueva contraseña. Después vuelve a la app e inicia sesión.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppColors.textMedium),
              ),
              const SizedBox(height: 32),
              ElevatedButton(onPressed: () => Navigator.pop(context), child: const Text('Volver al inicio de sesión')),
            ],
          ],
        ),
      ),
    );
  }
}
