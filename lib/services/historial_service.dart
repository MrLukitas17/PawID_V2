import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../models/registro_medico.dart';

class ServicioHistorial {
  static final _cliente = Supabase.instance.client;
  static const String _archivoLocal = 'pawid_historial.json';

  // ─── HELPERS UUID ─────────────────────────────────────────────────────────

  static final RegExp _uuidRegExp = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  static bool _esUuid(String? valor) =>
      valor != null && _uuidRegExp.hasMatch(valor);

  /// Red de seguridad: si el registro no trae un UUID válido, se le asigna uno.
  static RegistroMedico _conIdValido(RegistroMedico r) {
    if (_esUuid(r.id)) return r;
    final json = Map<String, dynamic>.from(r.toJson())
      ..['id'] = const Uuid().v4();
    return RegistroMedico.fromJson(json);
  }

  /// Datos listos para enviar a Supabase. `mascota_id` es uuid: si viene vacío
  /// o inválido se envía null (un texto vacío haría fallar el insert).
  static Map<String, dynamic> _paraNube(RegistroMedico r) {
    final json = Map<String, dynamic>.from(r.toJson());
    final mascotaId = json['mascota_id'];
    if (mascotaId is! String || !_esUuid(mascotaId)) {
      json['mascota_id'] = null;
    }
    return json;
  }

  // ─── SUPABASE ─────────────────────────────────────────────────────────────

  static Future<List<RegistroMedico>> cargarHistorialNube(
      String usuarioId) async {
    try {
      final datos = await _cliente
          .from('historial_medico')
          .select()
          .eq('usuario_id', usuarioId)
          .order('created_at', ascending: false);

      final registros =
      (datos as List).map((r) => RegistroMedico.fromJson(r)).toList();
      await _guardarLocal(registros);
      return registros;
    } catch (e) {
      debugPrint('⚠️ No se pudo cargar el historial de la nube: $e');
      return _cargarLocal();
    }
  }

  /// Devuelve true si quedó guardado en la nube, false si solo quedó en el
  /// teléfono (sin internet o error). Los llamadores pueden mostrar un aviso.
  static Future<bool> agregarRegistro(RegistroMedico registro) async {
    final r = _conIdValido(registro);
    var sincronizado = true;
    try {
      await _cliente.from('historial_medico').insert(_paraNube(r));
    } catch (e) {
      sincronizado = false;
      debugPrint('❌ Historial: no se pudo guardar en la nube: $e');
    }
    final lista = await _cargarLocal();
    lista.insert(0, r);
    await _guardarLocal(lista);
    return sincronizado;
  }

  // Método para actualizar un registro existente
  static Future<bool> actualizarRegistro(RegistroMedico registro) async {
    var sincronizado = true;
    try {
      if (!_esUuid(registro.id)) {
        throw Exception('id inválido: ${registro.id}');
      }
      await _cliente
          .from('historial_medico')
          .update(_paraNube(registro))
          .eq('id', registro.id);
    } catch (e) {
      sincronizado = false;
      debugPrint('❌ Historial: no se pudo actualizar en la nube: $e');
    }
    final lista = await _cargarLocal();
    final i = lista.indexWhere((r) => r.id == registro.id);
    if (i != -1) {
      lista[i] = registro;
      await _guardarLocal(lista);
    }
    return sincronizado;
  }

  static Future<bool> eliminarRegistro(String id) async {
    var sincronizado = true;
    try {
      if (!_esUuid(id)) throw Exception('id inválido: $id');
      await _cliente.from('historial_medico').delete().eq('id', id);
    } catch (e) {
      sincronizado = false;
      debugPrint('❌ Historial: no se pudo eliminar en la nube: $e');
    }
    final lista = await _cargarLocal();
    lista.removeWhere((r) => r.id == id);
    await _guardarLocal(lista);
    return sincronizado;
  }

  // ─── LOCAL ────────────────────────────────────────────────────────────────

  static Future<File> _getArchivo() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_archivoLocal');
  }

  /// Descarta registros con id antiguo (no UUID).
  static Future<List<RegistroMedico>> _cargarLocal() async {
    try {
      final archivo = await _getArchivo();
      if (!await archivo.exists()) return [];
      final contenido = await archivo.readAsString();
      if (contenido.isEmpty) return [];
      final List<dynamic> lista = jsonDecode(contenido);
      return lista
          .map((r) => RegistroMedico.fromJson(r))
          .where((r) => _esUuid(r.id))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _guardarLocal(List<RegistroMedico> registros) async {
    final archivo = await _getArchivo();
    await archivo.writeAsString(
        jsonEncode(registros.map((r) => r.toJson()).toList()));
  }
}