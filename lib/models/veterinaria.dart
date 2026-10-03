enum FuenteVeterinaria { supabase, osm }

class Veterinaria {
  final String id;
  final String nombre;
  final double lat;
  final double lng;
  final String direccion;
  final String telefono;
  final bool atiendeExoticos;
  final FuenteVeterinaria fuente;

  const Veterinaria({
    required this.id,
    required this.nombre,
    required this.lat,
    required this.lng,
    this.direccion = '',
    this.telefono = '',
    this.atiendeExoticos = false,
    this.fuente = FuenteVeterinaria.supabase,
  });

  /// Construye una Veterinaria desde una fila de la tabla `veterinarias` en Supabase.
  factory Veterinaria.fromSupabase(Map<String, dynamic> row) {
    return Veterinaria(
      id: 'sb_${row['id']}',
      nombre: row['nombre'] ?? 'Veterinaria',
      lat: (row['lat'] as num).toDouble(),
      lng: (row['lng'] as num).toDouble(),
      direccion: row['direccion'] ?? '',
      telefono: row['telefono'] ?? '',
      atiendeExoticos: row['atiende_exoticos'] ?? false,
      fuente: FuenteVeterinaria.supabase,
    );
  }

  /// Construye una Veterinaria desde un elemento JSON devuelto por Overpass API (OSM).
  /// Soporta tanto nodos (lat/lon directos) como ways (usa el "center" calculado).
  factory Veterinaria.fromOverpass(Map<String, dynamic> element) {
    final tags = (element['tags'] as Map<String, dynamic>?) ?? {};

    double? lat;
    double? lng;
    if (element['type'] == 'node') {
      lat = (element['lat'] as num?)?.toDouble();
      lng = (element['lon'] as num?)?.toDouble();
    } else {
      final center = element['center'] as Map<String, dynamic>?;
      lat = (center?['lat'] as num?)?.toDouble();
      lng = (center?['lon'] as num?)?.toDouble();
    }

    final calle = tags['addr:street'];
    final numero = tags['addr:housenumber'];
    final direccion = calle != null ? '$calle ${numero ?? ''}'.trim() : '';

    return Veterinaria(
      id: 'osm_${element['type']}_${element['id']}',
      nombre: tags['name'] ?? 'Veterinaria',
      lat: lat ?? 0,
      lng: lng ?? 0,
      direccion: direccion,
      telefono: tags['phone'] ?? tags['contact:phone'] ?? '',
      // OSM no provee este dato; queda en false salvo que la carguemos luego manualmente.
      atiendeExoticos: false,
      fuente: FuenteVeterinaria.osm,
    );
  }
}
