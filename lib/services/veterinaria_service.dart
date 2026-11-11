import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/veterinaria.dart';

class VeterinariaService {
  static SupabaseClient get _supabase => Supabase.instance.client;

  // OpenStreetMap exige identificar la app en cada consulta. Sin esto, Overpass
  // responde "406 Not Acceptable". Cambia el correo por uno real tuyo.
  static const String _userAgent =
      'PawID/1.0 (proyecto academico; contacto: TU-CORREO@ejemplo.com)';

  // Servidores públicos y gratuitos de Overpass. Si uno falla o está saturado,
  // se prueba el siguiente.
  static const List<String> _overpassEndpoints = [
    'https://overpass-api.de/api/interpreter',
    'https://lz4.overpass-api.de/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
    'https://overpass.openstreetmap.fr/api/interpreter',
  ];

  // Memoria de 10 minutos para no repetir la misma consulta y no saturar los
  // servidores gratuitos.
  static final Map<String, _CacheEntry> _cache = {};
  static const Duration _cacheDuracion = Duration(minutes: 10);

  // ─── 1. SUPABASE (veterinarias verificadas / exóticos / agregadas a mano) ──

  static Future<List<Veterinaria>> getVeterinariasSupabase() async {
    try {
      final data = await _supabase
          .from('veterinarias')
          .select()
          .timeout(const Duration(seconds: 8));
      return (data as List)
          .map((row) => Veterinaria.fromSupabase(row as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  // ─── 2. OPENSTREETMAP (100% GRATIS, SIN CLAVE) ────────────────────────────

  static Future<List<Veterinaria>> getVeterinariasGratis({
    required double lat,
    required double lng,
    int radioMetros = 5000,
  }) async {
    final clave =
        '${lat.toStringAsFixed(3)},${lng.toStringAsFixed(3)},$radioMetros';
    final guardado = _cache[clave];
    if (guardado != null &&
        DateTime.now().difference(guardado.hora) < _cacheDuracion) {
      return guardado.datos;
    }

    // Fuente principal: Overpass (categoría "veterinary" de OpenStreetMap)
    var lista = await _consultarOverpass(lat, lng, radioMetros);

    // Respaldo: Nominatim, solo si Overpass falló en todos los servidores
    lista ??= await _consultarNominatim(lat, lng);

    final resultado = lista ?? <Veterinaria>[];
    if (lista != null) {
      _cache[clave] = _CacheEntry(DateTime.now(), resultado);
    }
    return resultado;
  }

  /// Devuelve null si ningún servidor respondió bien.
  static Future<List<Veterinaria>?> _consultarOverpass(
      double lat,
      double lng,
      int radio,
      ) async {
    final consulta = '''
[out:json][timeout:25];
(
  nwr["amenity"="veterinary"](around:$radio,${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)});
  nwr["healthcare"="veterinary"](around:$radio,${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)});
);
out center tags 150;
''';

    for (final endpoint in _overpassEndpoints) {
      try {
        final response = await http
            .post(
          Uri.parse(endpoint),
          headers: const {
            'User-Agent': _userAgent,
            'Accept': '*/*',
          },
          body: {'data': consulta},
        )
            .timeout(const Duration(seconds: 25));

        if (response.statusCode != 200) {
          debugPrint('Overpass $endpoint -> HTTP ${response.statusCode}');
          continue;
        }

        final json =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final elementos = (json['elements'] as List?) ?? const [];

        final vistos = <String>{};
        final lista = <Veterinaria>[];
        for (final e in elementos) {
          final v = Veterinaria.tryFromOverpass(e as Map<String, dynamic>);
          if (v != null && vistos.add(v.id)) lista.add(v);
        }
        return lista;
      } catch (e) {
        debugPrint('Overpass $endpoint -> $e');
      }
    }
    return null;
  }

  /// Respaldo con Nominatim. Devuelve null si falla.
  static Future<List<Veterinaria>?> _consultarNominatim(
      double lat,
      double lng,
      ) async {
    final url = Uri.parse(
      'https://nominatim.openstreetmap.org/search'
          '?q=veterinaria'
          '&format=json'
          '&addressdetails=1'
          '&limit=40'
          '&viewbox=${lng - 0.08},${lat + 0.08},${lng + 0.08},${lat - 0.08}'
          '&bounded=1',
    );

    try {
      final response = await http.get(
        url,
        headers: const {
          'User-Agent': _userAgent,
          'Accept-Language': 'es',
        },
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        return data
            .map((item) =>
            Veterinaria.fromNominatim(item as Map<String, dynamic>))
            .where((v) => v.lat != 0 && v.lng != 0 && v.nombre.isNotEmpty)
            .toList();
      }
      debugPrint('Nominatim -> HTTP ${response.statusCode}');
    } catch (e) {
      debugPrint('Nominatim -> $e');
    }
    return null;
  }

  // ─── 3. COMBINAR Y MEZCLAR FUENTES ────────────────────────────────────────

  static List<Veterinaria> fusionar(
      List<Veterinaria> listaSupabase,
      List<Veterinaria> listaGratis,
      ) {
    final filtradas = listaGratis.where((g) {
      return !listaSupabase.any(
            (sb) => _distanciaMetros(sb.lat, sb.lng, g.lat, g.lng) < 50,
      );
    });
    return [...listaSupabase, ...filtradas];
  }

  static Future<List<Veterinaria>> getVeterinariasCombinadas({
    required double lat,
    required double lng,
    int radioMetros = 5000,
  }) async {
    final r = await Future.wait([
      getVeterinariasSupabase(),
      getVeterinariasGratis(lat: lat, lng: lng, radioMetros: radioMetros),
    ]);
    return fusionar(r[0], r[1]);
  }

  // ─── HAVERSINE ─────────────────────────────────────────────────────────────

  static double _distanciaMetros(
      double lat1, double lng1, double lat2, double lng2) {
    const radioTierra = 6371000.0;
    final dLat = _gradosARadianes(lat2 - lat1);
    final dLng = _gradosARadianes(lng2 - lng1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_gradosARadianes(lat1)) *
            cos(_gradosARadianes(lat2)) *
            sin(dLng / 2) *
            sin(dLng / 2);

    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return radioTierra * c;
  }

  static double _gradosARadianes(double grados) => grados * (pi / 180);
}

class _CacheEntry {
  final DateTime hora;
  final List<Veterinaria> datos;
  _CacheEntry(this.hora, this.datos);
}