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

  /// Construye desde la tabla `veterinarias` en Supabase.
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

  /// Construye desde un elemento de la API Overpass (OpenStreetMap).
  /// Devuelve null si el elemento no trae coordenadas.
  static Veterinaria? tryFromOverpass(Map<String, dynamic> el) {
    final tags = <String, dynamic>{};
    final rawTags = el['tags'];
    if (rawTags is Map) {
      rawTags.forEach((k, v) => tags[k.toString()] = v);
    }

    // Los puntos traen lat/lon; las áreas (edificios) traen "center".
    double? lat;
    double? lng;
    if (el['lat'] is num && el['lon'] is num) {
      lat = (el['lat'] as num).toDouble();
      lng = (el['lon'] as num).toDouble();
    } else if (el['center'] is Map) {
      final c = el['center'] as Map;
      lat = (c['lat'] as num?)?.toDouble();
      lng = (c['lon'] as num?)?.toDouble();
    }
    if (lat == null || lng == null) return null;

    final nombre =
    (tags['name'] ?? tags['brand'] ?? tags['operator'] ?? '').toString().trim();

    final calle = (tags['addr:street'] ?? '').toString().trim();
    final numero = (tags['addr:housenumber'] ?? '').toString().trim();
    final comuna =
    (tags['addr:city'] ?? tags['addr:suburb'] ?? '').toString().trim();
    final partes = <String>[
      if (calle.isNotEmpty) '$calle $numero'.trim(),
      if (comuna.isNotEmpty) comuna,
    ];

    final telefono = (tags['phone'] ??
        tags['contact:phone'] ??
        tags['contact:mobile'] ??
        '')
        .toString()
        .trim();

    final exoticos = tags.entries
        .any((t) => '${t.key} ${t.value}'.toLowerCase().contains('exotic'));

    return Veterinaria(
      id: 'osm_${el['type']}_${el['id']}',
      nombre: nombre.isNotEmpty ? nombre : 'Veterinaria',
      lat: lat,
      lng: lng,
      direccion: partes.join(', '),
      telefono: telefono,
      atiendeExoticos: exoticos,
      fuente: FuenteVeterinaria.osm,
    );
  }

  /// Construye desde la API gratuita de Nominatim (OpenStreetMap).
  factory Veterinaria.fromNominatim(Map<String, dynamic> json) {
    final address = json['address'] as Map<String, dynamic>? ?? {};
    final calle = address['road'] ?? address['pedestrian'] ?? '';
    final numero = address['house_number'] ?? '';
    final direccion = calle.isNotEmpty
        ? '$calle$numero'.trim()
        : (json['display_name'] ?? 'Dirección no disponible');

    final String rawName = json['name'] ??
        (json['display_name'] != null
            ? json['display_name'].toString().split(',').first
            : 'Clínica Veterinaria');

    return Veterinaria(
      id: 'nom_${json['place_id']}',
      nombre: rawName,
      lat: double.tryParse(json['lat']?.toString() ?? '0') ?? 0.0,
      lng: double.tryParse(json['lon']?.toString() ?? '0') ?? 0.0,
      direccion: direccion,
      telefono: '',
      atiendeExoticos: false,
      fuente: FuenteVeterinaria.osm,
    );
  }
}