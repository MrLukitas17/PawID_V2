import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import '../models/evento.dart';
import 'calendario_service.dart';

/// Cuándo avisar respecto al evento.
enum ReminderKind { dayBefore, hourBefore, atTime }

extension ReminderKindX on ReminderKind {
  String get label {
    switch (this) {
      case ReminderKind.dayBefore:
        return '1 día antes';
      case ReminderKind.hourBefore:
        return '1 hora antes';
      case ReminderKind.atTime:
        return 'Al momento';
    }
  }
}

/// Preferencias de recordatorios del usuario (se guardan en el teléfono).
class ReminderPrefs {
  final bool enabled;
  final Set<ReminderKind> kinds;

  /// Hora del día (0-23) para el aviso "1 día antes" y para los eventos que
  /// no tienen hora.
  final int hour;

  const ReminderPrefs({
    this.enabled = true,
    this.kinds = const {ReminderKind.dayBefore, ReminderKind.atTime},
    this.hour = 9,
  });

  ReminderPrefs copyWith({
    bool? enabled,
    Set<ReminderKind>? kinds,
    int? hour,
  }) =>
      ReminderPrefs(
        enabled: enabled ?? this.enabled,
        kinds: kinds ?? this.kinds,
        hour: hour ?? this.hour,
      );
}

class _Aviso {
  final Evento evento;
  final ReminderKind kind;
  final tz.TZDateTime when;
  const _Aviso(this.evento, this.kind, this.when);
}

/// Recordatorios del calendario con notificaciones LOCALES.
///
/// Se programan en el sistema del teléfono, así que se muestran con la app
/// abierta, en segundo plano, cerrada o con la pantalla bloqueada, y sin
/// internet. No avisan si el teléfono está apagado.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const String _channelId = 'recordatorios_pawid';
  static const String _channelName = 'Recordatorios';

  // iOS conserva como máximo 64 notificaciones programadas; se dejan algunas
  // de margen.
  static const int _maxPendientes = 60;

  // La app es para Chile: los eventos se interpretan en hora de Santiago.
  static const String _tzName = 'America/Santiago';

  static const int _testId = 1900000000;

  static const String _kEnabled = 'notif_enabled';
  static const String _kKinds = 'notif_kinds';
  static const String _kHour = 'notif_hour';
  static const String _kAsked = 'notif_permission_asked';

  final FlutterLocalNotificationsPlugin _plugin =
  FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  late tz.Location _chile;

  Future<void> _lock = Future.value();

  /// Payload (id del evento) de la última notificación que el usuario tocó.
  /// La pantalla principal lo observa para abrir el calendario.
  final ValueNotifier<String?> tappedPayload = ValueNotifier<String?>(null);

  // ─── Inicio ──────────────────────────────────────────────────────────────

  Future<void> init() async {
    if (_initialized) return;
    try {
      tzdata.initializeTimeZones();
      _chile = tz.getLocation(_tzName);

      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      // Los permisos se piden más tarde, en un momento con sentido.
      const darwin = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );

      await _plugin.initialize(
        settings: const InitializationSettings(android: android, iOS: darwin),
        onDidReceiveNotificationResponse: (response) {
          tappedPayload.value = response.payload;
        },
      );

      // App abierta desde una notificación con la app cerrada
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        tappedPayload.value = launch!.notificationResponse?.payload;
      }

      _initialized = true;
    } catch (e) {
      debugPrint('⚠️ No se pudieron iniciar las notificaciones: $e');
    }
  }

  // ─── Permisos ────────────────────────────────────────────────────────────

  /// Pide el permiso de notificaciones al sistema. Devuelve true si se concede.
  Future<bool> requestPermission() async {
    await init();
    if (!_initialized) return false;
    try {
      if (Platform.isAndroid) {
        final impl = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        return await impl?.requestNotificationsPermission() ?? false;
      }
      if (Platform.isIOS) {
        final impl = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        return await impl?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        ) ??
            false;
      }
    } catch (e) {
      debugPrint('⚠️ Error al pedir permiso de notificaciones: $e');
    }
    return false;
  }

  /// ¿Las notificaciones están permitidas en el teléfono? (sin pedirlas)
  Future<bool> permisoConcedido() async {
    await init();
    if (!_initialized) return false;
    try {
      if (Platform.isAndroid) {
        final impl = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        return await impl?.areNotificationsEnabled() ?? false;
      }
      if (Platform.isIOS) {
        final impl = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        final p = await impl?.checkPermissions();
        return p?.isEnabled ?? false;
      }
    } catch (e) {
      debugPrint('⚠️ No se pudo revisar el permiso de notificaciones: $e');
    }
    return false;
  }

  /// ¿Android permite avisos a la hora exacta? (en iOS siempre es exacto)
  Future<bool> alarmasExactasPermitidas() async {
    await init();
    if (!_initialized || !Platform.isAndroid) return true;
    try {
      final impl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      return await impl?.canScheduleExactNotifications() ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Pide el permiso solo la primera vez (por ejemplo, al guardar el primer
  /// evento), para no molestar al usuario cada vez.
  Future<void> ensurePermissionAsked() async {
    final sp = await SharedPreferences.getInstance();
    if (sp.getBool(_kAsked) ?? false) return;
    await sp.setBool(_kAsked, true);
    await requestPermission();
  }

  // ─── Preferencias ────────────────────────────────────────────────────────

  Future<ReminderPrefs> loadPrefs() async {
    final sp = await SharedPreferences.getInstance();
    const def = ReminderPrefs();

    final names = sp.getStringList(_kKinds);
    final kinds = names == null
        ? def.kinds
        : ReminderKind.values.where((k) => names.contains(k.name)).toSet();

    return ReminderPrefs(
      enabled: sp.getBool(_kEnabled) ?? def.enabled,
      kinds: kinds.isEmpty ? def.kinds : kinds,
      hour: sp.getInt(_kHour) ?? def.hour,
    );
  }

  Future<void> savePrefs(ReminderPrefs p) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(_kEnabled, p.enabled);
    await sp.setStringList(_kKinds, p.kinds.map((k) => k.name).toList());
    await sp.setInt(_kHour, p.hour);
  }

  // ─── Programación ────────────────────────────────────────────────────────

  /// Carga los eventos del usuario y reprograma los recordatorios.
  Future<void> syncFromCloud(String userId) async {
    if (userId.isEmpty) return;
    try {
      final eventos = await CalendarioService.loadEventosCloud(userId);
      await sync(eventos);
    } catch (e) {
      debugPrint('⚠️ No se pudieron sincronizar los recordatorios: $e');
    }
  }

  /// Cancela todo y vuelve a programar los próximos recordatorios.
  /// Las llamadas se encolan para que no se pisen entre sí.
  Future<void> sync(List<Evento> eventos, {ReminderPrefs? prefs}) {
    final run = _lock.then((_) => _doSync(eventos, prefs));
    _lock = run.catchError((_) {});
    return run;
  }

  Future<void> _doSync(List<Evento> eventos, ReminderPrefs? prefs) async {
    try {
      await init();
      if (!_initialized) return;

      final p = prefs ?? await loadPrefs();
      await _plugin.cancelAll();
      if (!p.enabled) return;

      final limite = tz.TZDateTime.now(_chile).add(const Duration(seconds: 30));
      final candidatos = <_Aviso>[];

      for (final e in eventos) {
        if (e.completado) continue;

        final base = _fechaHoraEvento(e, p.hour);
        if (base == null) continue;
        final tieneHora = e.hora.trim().isNotEmpty;

        for (final kind in p.kinds) {
          // "1 hora antes" no tiene sentido si el evento no tiene hora.
          if (kind == ReminderKind.hourBefore && !tieneHora) continue;

          final cuando = _cuando(kind, base, p.hour);
          if (!cuando.isAfter(limite)) continue; // ya pasó
          candidatos.add(_Aviso(e, kind, cuando));
        }
      }

      candidatos.sort((a, b) => a.when.compareTo(b.when));

      for (final a in candidatos.take(_maxPendientes)) {
        try {
          await _programar(a);
        } catch (e) {
          debugPrint('⚠️ No se pudo programar un recordatorio: $e');
        }
      }
    } catch (e) {
      debugPrint('⚠️ Error al sincronizar recordatorios: $e');
    }
  }

  /// Fecha y hora del evento en hora de Santiago. Si no tiene hora se usa la
  /// hora de aviso configurada.
  tz.TZDateTime? _fechaHoraEvento(Evento e, int horaPorDefecto) {
    final d = DateTime.tryParse(e.fecha); // yyyy-MM-dd
    if (d == null) return null;

    var h = horaPorDefecto;
    var m = 0;
    final partes = e.hora.trim().split(':');
    if (partes.length >= 2) {
      h = int.tryParse(partes[0]) ?? h;
      m = int.tryParse(partes[1]) ?? 0;
    }
    return tz.TZDateTime(_chile, d.year, d.month, d.day, h, m);
  }

  tz.TZDateTime _cuando(ReminderKind kind, tz.TZDateTime base, int hora) {
    switch (kind) {
      case ReminderKind.atTime:
        return base;
      case ReminderKind.hourBefore:
        return base.subtract(const Duration(hours: 1));
      case ReminderKind.dayBefore:
      // El día anterior a la hora de aviso (se calcula con el calendario
      // para no desfasarse con los cambios de horario).
        return tz.TZDateTime(_chile, base.year, base.month, base.day - 1, hora);
    }
  }

  /// Programa una notificación a la hora exacta (permiso USE_EXACT_ALARM,
  /// propio de apps de calendario/recordatorios). Si el sistema no permite
  /// alarmas exactas, se programa como no exacta para no perder el aviso.
  Future<void> _zonedExacto({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime when,
    String? payload,
  }) async {
    Future<void> programar(AndroidScheduleMode modo) => _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: when,
          notificationDetails: _detalles(),
          androidScheduleMode: modo,
          payload: payload,
        );
    try {
      await programar(AndroidScheduleMode.exactAllowWhileIdle);
    } on PlatformException catch (e) {
      debugPrint('⚠️ Alarmas exactas no permitidas (${e.code}); se usa modo no exacto.');
      await programar(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  Future<void> _programar(_Aviso a) => _zonedExacto(
        id: _notifId(a.evento.id, a.kind),
        title: _titulo(a.kind, a.evento),
        body: _cuerpo(a.kind, a.evento),
        when: a.when,
        payload: a.evento.id,
      );

  /// Id numérico estable para cada (evento, tipo de aviso).
  int _notifId(String eventoId, ReminderKind kind) {
    final hex = eventoId.replaceAll('-', '');
    var base = eventoId.hashCode & 0x0FFFFFFF;
    if (hex.length >= 7) {
      base = int.tryParse(hex.substring(0, 7), radix: 16) ?? base;
    }
    return base * 4 + kind.index; // cabe en 31 bits
  }

  String _titulo(ReminderKind kind, Evento e) {
    switch (kind) {
      case ReminderKind.dayBefore:
        return 'Mañana: ${e.titulo}';
      case ReminderKind.hourBefore:
        return 'En 1 hora: ${e.titulo}';
      case ReminderKind.atTime:
        return e.hora.trim().isNotEmpty
            ? 'Ahora: ${e.titulo}'
            : 'Hoy: ${e.titulo}';
    }
  }

  String _cuerpo(ReminderKind kind, Evento e) {
    final partes = <String>[];
    if (e.mascotaNombre.trim().isNotEmpty) partes.add(e.mascotaNombre.trim());
    partes.add(e.tipoLabel);
    var texto = partes.join(' · ');
    if (e.hora.trim().isNotEmpty && kind != ReminderKind.atTime) {
      texto += ' a las ${e.hora.trim()}';
    }
    return texto;
  }

  NotificationDetails _detalles() => const NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription:
      'Recordatorios de vacunas, controles y medicamentos',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    ),
  );

  // ─── Utilidades ──────────────────────────────────────────────────────────

  /// Cancela todos los recordatorios (por ejemplo, al cerrar sesión).
  Future<void> cancelAll() async {
    try {
      await init();
      if (_initialized) await _plugin.cancelAll();
    } catch (e) {
      debugPrint('⚠️ No se pudieron cancelar los recordatorios: $e');
    }
  }

  /// Muestra una notificación inmediata (prueba de que se ven).
  Future<void> showTestNow() async {
    await init();
    if (!_initialized) return;
    await _plugin.show(
      id: _testId,
      title: 'PawID 🐾',
      body: 'Así se verán tus recordatorios.',
      notificationDetails: _detalles(),
    );
  }

  /// Programa una notificación para dentro de 1 minuto. Sirve para comprobar
  /// que llega con la app cerrada.
  Future<void> scheduleTestInOneMinute() async {
    await init();
    if (!_initialized) return;
    await _zonedExacto(
      id: _testId + 1,
      title: 'PawID 🐾',
      body: 'Prueba programada: llegó con la app cerrada.',
      when: tz.TZDateTime.now(_chile).add(const Duration(minutes: 1)),
    );
  }
}