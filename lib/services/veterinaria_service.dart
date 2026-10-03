import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/veterinaria.dart';

class VeterinariaService {
  static final _supabase = Supabase.instance.client;

  /// Veterinarias cargadas manualmente en Supabase (incluyen el dato de exóticos).
  static Future<List<Veterinaria>> getVeterinariasSupabase() async {
    final data = await _supabase.from('veterinarias').select();
    return (data as List)
        .map((row) => Veterinaria.fromSupabase(row as Map<String, dynamic>))
        .toList();
  }

  /// Veterinarias cercanas obtenidas desde OpenStreetMap vía Overpass API.
  /// [radioMetros] define el radio de búsqueda alrededor de (lat, lng).
  static Future<List<Veterinaria>> getVeterinariasOsm({
    required double lat,
    required double lng,
    int radioMetros = 5000,
  }) async {
    final query = '''
      [out:json][timeout:25];
      (
        node["amenity"="veterinary"](around:$radioMetros,$lat,$lng);
        way["amenity"="veterinary"](around:$radioMetros,$lat,$lng);
      );
      out center tags;
    ''';

    final uri = Uri.parse('https://overpass-api.de/api/interpreter');
    final response = await http.post(uri, body: {'data': query});

    if (response.statusCode != 200) {
      throw Exception('Error al consultar Overpass API: ${response.statusCode}');
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final elements = json['elements'] as List;

    return elements
        .map((e) => Veterinaria.fromOverpass(e as Map<String, dynamic>))
        .where((v) => v.lat != 0 && v.lng != 0)
        .toList();
  }

  /// Combina ambas fuentes. Si una veterinaria de OSM está muy cerca (<50m) de
  /// una ya cargada en Supabase, se asume que es la misma y se descarta la de OSM
  /// (para no mostrar el mismo lugar duplicado con y sin el dato de exóticos).
  static Future<List<Veterinaria>> getVeterinariasCombinadas({
    required double lat,
    required double lng,
    int radioMetros = 5000,
  }) async {
    final resultados = await Future.wait([
      getVeterinariasSupabase(),
      getVeterinariasOsm(lat: lat, lng: lng, radioMetros: radioMetros),
    ]);

    final listaSupabase = resultados[0];
    final listaOsm = resultados[1];

    final osmFiltrada = listaOsm.where((osm) {
      return !listaSupabase.any(
            (sb) => _distanciaMetros(sb.lat, sb.lng, osm.lat, osm.lng) < 50,
      );
    }).toList();

    return [...listaSupabase, ...osmFiltrada];
  }

  // ─── Utilidad: distancia entre dos coordenadas (fórmula de Haversine) ──────
  static double _distanciaMetros(
      double lat1, double lng1, double lat2, double lng2) {
    const radioTierra = 6371000.0; // metros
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
