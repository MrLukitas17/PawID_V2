import 'package:flutter/material.dart';
import '../models/evento.dart';
import '../services/notification_service.dart';
import '../theme/app_theme.dart';

/// Abre la hoja de ajustes de recordatorios del calendario.
/// [eventos] se usa para reprogramar los avisos cuando cambia algún ajuste.
Future<void> showRecordatoriosSheet(
    BuildContext context, {
      required List<Evento> eventos,
    }) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _RecordatoriosSheet(eventos: eventos),
  );
}

class _RecordatoriosSheet extends StatefulWidget {
  final List<Evento> eventos;
  const _RecordatoriosSheet({required this.eventos});

  @override
  State<_RecordatoriosSheet> createState() => _RecordatoriosSheetState();
}

class _RecordatoriosSheetState extends State<_RecordatoriosSheet> {
  ReminderPrefs? _prefs;
  String? _status;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await NotificationService.instance.loadPrefs();
    if (mounted) setState(() => _prefs = p);
    await _revisarPermiso();
  }

  /// Muestra el estado real del permiso cada vez que se abre esta pantalla.
  Future<void> _revisarPermiso() async {
    final ok = await NotificationService.instance.permisoConcedido();
    final exactas = await NotificationService.instance.alarmasExactasPermitidas();
    if (!mounted) return;
    setState(() {
      if (!ok) {
        _status = 'Las notificaciones están desactivadas. Presiona '
            '"Permitir notificaciones".';
      } else if (!exactas) {
        _status = 'Notificaciones permitidas ✅\nAndroid no permite avisos a la '
            'hora exacta: pueden llegar con algunos minutos de atraso.';
      } else {
        _status = 'Notificaciones permitidas ✅';
      }
    });
  }

  Future<void> _update(ReminderPrefs p) async {
    setState(() => _prefs = p);
    await NotificationService.instance.savePrefs(p);
    await NotificationService.instance.sync(widget.eventos, prefs: p);
  }

  Future<void> _toggleKind(ReminderPrefs p, ReminderKind k) async {
    final kinds = {...p.kinds};
    if (kinds.contains(k)) {
      if (kinds.length == 1) return; // siempre debe quedar al menos uno
      kinds.remove(k);
    } else {
      kinds.add(k);
    }
    await _update(p.copyWith(kinds: kinds));
  }

  Future<void> _askPermission() async {
    final ok = await NotificationService.instance.requestPermission();
    if (!mounted) return;
    if (ok) {
      await _revisarPermiso();
      return;
    }
    setState(() {
      _status = 'No se concedió el permiso. Actívalo en los ajustes del teléfono '
          '(Aplicaciones → PawID → Notificaciones).';
    });
  }

  Future<void> _testNow() async {
    await NotificationService.instance.showTestNow();
    if (!mounted) return;
    setState(() => _status =
    'Si no viste la notificación, revisa el permiso de notificaciones.');
  }

  Future<void> _testInOneMinute() async {
    await NotificationService.instance.scheduleTestInOneMinute();
    if (!mounted) return;
    setState(() => _status =
    'Programada para dentro de 1 minuto. Cierra la app y bloquea la pantalla '
        'para comprobar que llega.');
  }

  @override
  Widget build(BuildContext context) {
    final p = _prefs;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            20, 16, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: p == null
            ? const SizedBox(
          height: 120,
          child: Center(
            child: CircularProgressIndicator(color: AppColors.primary),
          ),
        )
            : SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.notifications_active_outlined,
                      color: AppColors.primary),
                  SizedBox(width: 8),
                  Text(
                    'Recordatorios',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeTrackColor: AppColors.primary,
                title: const Text('Activar recordatorios',
                    style: TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600)),
                subtitle: const Text(
                  'Te avisamos de vacunas, controles y medicamentos, '
                      'aunque la app esté cerrada.',
                  style: TextStyle(
                      fontSize: 12, color: AppColors.textMedium),
                ),
                value: p.enabled,
                onChanged: (v) async {
                  if (v) await NotificationService.instance.requestPermission();
                  await _update(p.copyWith(enabled: v));
                },
              ),
              if (p.enabled) ...[
                const SizedBox(height: 8),
                const Text('Avisarme',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: ReminderKind.values.map((k) {
                    final selected = p.kinds.contains(k);
                    return FilterChip(
                      label: Text(k.label),
                      selected: selected,
                      showCheckmark: false,
                      selectedColor: AppColors.primary,
                      backgroundColor: AppColors.white,
                      labelStyle: TextStyle(
                        color: selected ? Colors.white : AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (_) => _toggleKind(p, k),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Hora del aviso del día anterior y de los '
                            'eventos sin hora',
                        style: TextStyle(
                            fontSize: 13, color: AppColors.textMedium),
                      ),
                    ),
                    const SizedBox(width: 12),
                    DropdownButton<int>(
                      value: p.hour,
                      underline: const SizedBox.shrink(),
                      style: const TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700),
                      items: List.generate(17, (i) => 6 + i)
                          .map((h) => DropdownMenuItem<int>(
                        value: h,
                        child: Text(
                            '${h.toString().padLeft(2, '0')}:00'),
                      ))
                          .toList(),
                      onChanged: (h) {
                        if (h != null) _update(p.copyWith(hour: h));
                      },
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              const Divider(height: 1, color: Colors.black12),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _askPermission,
                  icon: const Icon(Icons.verified_user_outlined, size: 18),
                  label: const Text('Permitir notificaciones'),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _testNow,
                      child: const Text('Probar ahora'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _testInOneMinute,
                      child: const Text('Probar en 1 min'),
                    ),
                  ),
                ],
              ),
              if (_status != null) ...[
                const SizedBox(height: 10),
                Text(_status!,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textMedium)),
              ],
              const SizedBox(height: 6),
              const Text(
                'Los recordatorios usan la hora de Chile. En iOS se '
                    'programan los próximos 60 avisos y se renuevan cada vez '
                    'que abres la app.',
                style:
                TextStyle(fontSize: 11, color: AppColors.textLight),
              ),
            ],
          ),
        ),
      ),
    );
  }
}