import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../models/evento.dart';
import 'supabase_config.dart';

class CalendarioService {
  static final _client = SupabaseConfig.client;
  static const String _localFile = 'pawid_calendario.json';

  // ─── HELPERS UUID ─────────────────────────────────────────────────────────

  static final RegExp _uuidRegExp = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  static bool _esUuid(String? valor) =>
      valor != null && _uuidRegExp.hasMatch(valor);

  /// Red de seguridad: si el evento no trae un UUID válido, se le asigna uno.
  static Evento _conIdValido(Evento e) {
    if (_esUuid(e.id)) return e;
    final json = Map<String, dynamic>.from(e.toJson())
      ..['id'] = const Uuid().v4();
    return Evento.fromJson(json);
  }

  /// Datos listos para enviar a Supabase. `mascota_id` es uuid: si viene vacío
  /// o inválido (evento sin mascota) se envía null; un texto vacío haría
  /// fallar el insert.
  static Map<String, dynamic> _paraNube(Evento e) {
    final json = Map<String, dynamic>.from(e.toJson());
    final mascotaId = json['mascota_id'];
    if (mascotaId is! String || !_esUuid(mascotaId)) {
      json['mascota_id'] = null;
    }
    return json;
  }

  // ─── SUPABASE ─────────────────────────────────────────────────────────────

  static Future<List<Evento>> loadEventosCloud(String userId) async {
    try {
      final data = await _client
          .from('calendario')
          .select()
          .eq('usuario_id', userId)
          .order('fecha', ascending: true);

      final eventos = (data as List).map((e) => Evento.fromJson(e)).toList();
      await _saveLocal(eventos);
      return eventos;
    } catch (e) {
      debugPrint('⚠️ No se pudo cargar el calendario de la nube: $e');
      return _loadLocal();
    }
  }

  /// Devuelve true si quedó guardado en la nube, false si solo quedó en el
  /// teléfono (sin internet o error). Los llamadores pueden mostrar un aviso.
  static Future<bool> addEvento(Evento evento) async {
    final ev = _conIdValido(evento);
    var sincronizado = true;
    try {
      await _client.from('calendario').insert(_paraNube(ev));
    } catch (e) {
      sincronizado = false;
      debugPrint('❌ Calendario: no se pudo guardar en la nube: $e');
    }
    final eventos = await _loadLocal();
    eventos.add(ev);
    await _saveLocal(eventos);
    return sincronizado;
  }

  static Future<bool> updateEvento(Evento evento) async {
    var sincronizado = true;
    try {
      if (!_esUuid(evento.id)) {
        throw Exception('id inválido: ${evento.id}');
      }
      await _client
          .from('calendario')
          .update(_paraNube(evento))
          .eq('id', evento.id);
    } catch (e) {
      sincronizado = false;
      debugPrint('❌ Calendario: no se pudo actualizar en la nube: $e');
    }
    final eventos = await _loadLocal();
    final i = eventos.indexWhere((e) => e.id == evento.id);
    if (i != -1) {
      eventos[i] = evento;
      await _saveLocal(eventos);
    }
    return sincronizado;
  }

  static Future<bool> deleteEvento(String id) async {
    var sincronizado = true;
    try {
      if (!_esUuid(id)) throw Exception('id inválido: $id');
      await _client.from('calendario').delete().eq('id', id);
    } catch (e) {
      sincronizado = false;
      debugPrint('❌ Calendario: no se pudo eliminar en la nube: $e');
    }
    final eventos = await _loadLocal();
    eventos.removeWhere((e) => e.id == id);
    await _saveLocal(eventos);
    return sincronizado;
  }

  static Future<bool> toggleCompletado(Evento evento) async {
    evento.completado = !evento.completado;
    return updateEvento(evento);
  }

  // ─── LOCAL ────────────────────────────────────────────────────────────────

  static Future<File> _getFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_localFile');
  }

  /// Descarta eventos con id antiguo (no UUID).
  static Future<List<Evento>> _loadLocal() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) return [];
      final content = await file.readAsString();
      if (content.isEmpty) return [];
      final List<dynamic> list = jsonDecode(content);
      return list
          .map((e) => Evento.fromJson(e))
          .where((e) => _esUuid(e.id))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveLocal(List<Evento> eventos) async {
    final file = await _getFile();
    await file.writeAsString(
        jsonEncode(eventos.map((e) => e.toJson()).toList()));
  }
}