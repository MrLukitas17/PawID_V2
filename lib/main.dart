import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'theme/app_theme.dart';
import 'screens/login_screen.dart';
import 'services/notification_service.dart';
import 'services/supabase_config.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inicializar locale español para el calendario
  await initializeDateFormatting('es_ES', null);

  // Las claves se entregan al compilar con --dart-define-from-file=env.json
  // (ver README). No se guardan en el código fuente.
  SupabaseConfig.verificar();
  await Supabase.initialize(
    url: SupabaseConfig.url,
    anonKey: SupabaseConfig.anonKey,
  );

  // Notificaciones locales (recordatorios del calendario)
  await NotificationService.instance.init();

  runApp(const PawIDApp());
}

class PawIDApp extends StatelessWidget {
  const PawIDApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PawID',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      // Soporte de localización para español
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('es', 'ES'),
        Locale('en', 'US'),
      ],
      locale: const Locale('es', 'ES'),
      home: const LoginScreen(),
    );
  }
}