import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/veterinaria.dart';

/// Comuna / lugar buscable en el mapa.
class Lugar {
  final String nombre;
  final double lat;
  final double lng;
  const Lugar(this.nombre, this.lat, this.lng);
}

class VeterinariaService {
  VeterinariaService._();

  // ── Overpass: el 406 se producía por no enviar User-Agent / Accept ──────────
  static const _headers = {
    'User-Agent': 'PawID/1.0 (Flutter app; contacto: pawid.app@gmail.com)',
    'Accept': 'application/json',
    'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8',
  };

  static const _mirrors = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.openstreetmap.fr/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
    'https://overpass.private.coffee/api/interpreter',
  ];

  static const _cacheTtl = Duration(hours: 24);

  /// Comunas de Santiago más usadas (extensible).
  static const comunas = <Lugar>[
    Lugar('Maipú', -33.5100, -70.7580),
    Lugar('Santiago Centro', -33.4489, -70.6693),
    Lugar('Providencia', -33.4314, -70.6093),
    Lugar('Las Condes', -33.4083, -70.5670),
    Lugar('Ñuñoa', -33.4569, -70.5975),
    Lugar('La Florida', -33.5227, -70.5987),
    Lugar('Puente Alto', -33.6117, -70.5758),
    Lugar('Pudahuel', -33.4400, -70.7640),
    Lugar('Cerrillos', -33.4950, -70.7170),
    Lugar('Estación Central', -33.4570, -70.6830),
    Lugar('Quilicura', -33.3650, -70.7350),
    Lugar('San Bernardo', -33.5920, -70.6990),
    Lugar('Peñalolén', -33.4850, -70.5400),
    Lugar('La Reina', -33.4450, -70.5400),
    Lugar('Vitacura', -33.3900, -70.5700),
    Lugar('Lo Barnechea', -33.3500, -70.5200),
    Lugar('Macul', -33.4890, -70.5990),
    Lugar('San Miguel', -33.4970, -70.6520),
    Lugar('Recoleta', -33.4050, -70.6400),
    Lugar('Independencia', -33.4200, -70.6600),
  ];

  // ── API pública ─────────────────────────────────────────────────────────────

  /// Veterinarias dentro de [radioKm] del punto. Fusiona Supabase (verificadas)
  /// con OpenStreetMap y las ordena por distancia.
  /// Resumen de la última búsqueda (para mostrar en pantalla si sale vacía).
  static String diagnostico = '';
  static String? _errSb;
  static String? _errOsm;

  static Future<List<Veterinaria>> buscar({
    required double lat,
    required double lng,
    double radioKm = 5,
    bool incluirOsm = false,
    void Function(List<Veterinaria>)? onParcial,
  }) async {
    _errSb = null;
    _errOsm = null;
    final sbF = _desdeSupabase();
    final osmF = incluirOsm
        ? _desdeOverpass(lat, lng, radioKm)
        : Future.value(<Veterinaria>[]);

    // Las verificadas (Supabase) se muestran apenas llegan.
    final sb = await sbF;
    onParcial?.call(_filtrar(sb, lat, lng, radioKm));

    final osm = await osmF;
    final filtradas = _filtrar(_fusionar(sb, osm), lat, lng, radioKm);
    diagnostico =
    'Supabase: ${sb.length} filas${_errSb != null ? ' (error: $_errSb)' : ''}'
        ' · OpenStreetMap: ${incluirOsm ? osm.length.toString() : 'desactivado'}${_errOsm != null ? ' (sin conexión a OSM)' : ''}'
        ' · dentro de ${radioKm.toInt()} km: ${filtradas.length}';
    debugPrint('🐾 $diagnostico');
    return filtradas;
  }

  static List<Veterinaria> _filtrar(
      List<Veterinaria> lista, double lat, double lng, double radioKm) {
    final filtradas = <Veterinaria>[];
    for (final v in lista) {
      final d = distanciaKm(lat, lng, v.lat, v.lng);
      if (d <= radioKm) {
        v.distanciaKm = d;
        filtradas.add(v);
      }
    }
    filtradas.sort((a, b) {
      if (a.verificada != b.verificada) return a.verificada ? -1 : 1;
      return a.distanciaKm!.compareTo(b.distanciaKm!);
    });
    return filtradas;
  }

  // ── Supabase ────────────────────────────────────────────────────────────────

  static Future<List<Veterinaria>> _desdeSupabase() async {
    try {
      final datos =
      await Supabase.instance.client.from('veterinarias').select();
      final todas = (datos as List)
          .map((r) => Veterinaria.fromSupabase(Map<String, dynamic>.from(r)))
          .toList();
      // Filas con 0,0 (aún sin coordenadas) se ignoran.
      return todas.where((v) => v.lat != 0 && v.lng != 0).toList();
    } catch (e) {
      debugPrint('⚠️ Supabase veterinarias: $e');
      _errSb = e.toString();
      return [];
    }
  }

  // ── Overpass ────────────────────────────────────────────────────────────────

  static Future<List<Veterinaria>> _desdeOverpass(
      double lat, double lng, double radioKm) async {
    final key =
        'vets_${lat.toStringAsFixed(2)}_${lng.toStringAsFixed(2)}_${radioKm.round()}';
    final prefs = await SharedPreferences.getInstance();

    // Caché 24 h
    try {
      final raw = prefs.getString(key);
      final ts = prefs.getInt('${key}_ts');
      if (raw != null &&
          ts != null &&
          DateTime.now().millisecondsSinceEpoch - ts <
              _cacheTtl.inMilliseconds) {
        return _parsear(raw);
      }
    } catch (_) {}

    final r = (radioKm * 1000).round();
    final query = '''
[out:json][timeout:25];
(
  nwr["amenity"="veterinary"](around:$r,$lat,$lng);
  nwr["healthcare"="veterinary"](around:$r,$lat,$lng);
  nwr["shop"="pet"]["vet"="yes"](around:$r,$lat,$lng);
);
out center tags;
''';

    try {
      String body;
      try {
        body = await _hedged(query);
      } catch (_) {
        await Future.delayed(const Duration(seconds: 2));
        body = await _hedged(query); // un reintento
      }
      try {
        await prefs.setString(key, body);
        await prefs.setInt('${key}_ts', DateTime.now().millisecondsSinceEpoch);
      } catch (_) {}
      return _parsear(body);
    } catch (e) {
      debugPrint('❌ Overpass: $e');
      _errOsm = e.toString();
      // Si hay caché vencida, mejor eso que nada.
      final viejo = prefs.getString(key);
      if (viejo != null) return _parsear(viejo);
      return [];
    }
  }

  /// Lanza los espejos escalonados y devuelve el primero que responda 200.
  static Future<String> _hedged(String query) {
    final completer = Completer<String>();
    var fallos = 0;
    for (var i = 0; i < _mirrors.length; i++) {
      Future.delayed(Duration(milliseconds: i * 1500), () async {
        if (completer.isCompleted) return;
        try {
          final resp = await http
              .post(Uri.parse(_mirrors[i]),
              headers: _headers, body: {'data': query})
              .timeout(const Duration(seconds: 25));
          if (resp.statusCode == 200) {
            if (!completer.isCompleted) {
              completer.complete(utf8.decode(resp.bodyBytes));
            }
            return;
          }
          throw Exception('HTTP ${resp.statusCode}');
        } catch (e) {
          debugPrint('Mirror ${_mirrors[i]} falló: $e');
          fallos++;
          if (fallos == _mirrors.length && !completer.isCompleted) {
            completer.completeError(
                Exception('No se pudo consultar OpenStreetMap ($e)'));
          }
        }
      });
    }
    return completer.future;
  }

  static List<Veterinaria> _parsear(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final elementos = (json['elements'] as List?) ?? [];
    return elementos
        .map((e) => Veterinaria.fromOverpass(Map<String, dynamic>.from(e)))
        .whereType<Veterinaria>()
        .toList();
  }

  // ── Utilidades ──────────────────────────────────────────────────────────────

  /// Si una veterinaria de OSM está a <80 m de una de Supabase, se descarta la de OSM.
  static List<Veterinaria> _fusionar(
      List<Veterinaria> verificadas, List<Veterinaria> osm) {
    final salida = [...verificadas];
    for (final o in osm) {
      final repetida = verificadas.any(
              (v) => distanciaKm(v.lat, v.lng, o.lat, o.lng) < 0.08);
      if (!repetida) salida.add(o);
    }
    return salida;
  }

  /// Distancia Haversine en km.
  static double distanciaKm(
      double lat1, double lon1, double lat2, double lon2) {
    const r = 6371.0;
    double rad(double g) => g * math.pi / 180;
    final dLat = rad(lat2 - lat1);
    final dLon = rad(lon2 - lon1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rad(lat1)) *
            math.cos(rad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return 2 * r * math.asin(math.sqrt(a));
  }
}