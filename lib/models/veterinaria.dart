class Veterinaria {
  final String id;
  final String nombre;
  final double lat;
  final double lng;
  final String direccion;
  final String telefono;
  final bool atiendeExoticos;
  final bool verificada;
  final String horario;
  final String sitioWeb;

  /// true si las coordenadas se obtuvieron buscando la dirección (no manuales).
  final bool ubicacionAprox;

  /// Distancia en km al punto de referencia (se calcula en el servicio).
  double? distanciaKm;

  Veterinaria({
    required this.id,
    required this.nombre,
    required this.lat,
    required this.lng,
    this.direccion = '',
    this.telefono = '',
    this.atiendeExoticos = false,
    this.verificada = false,
    this.horario = '',
    this.sitioWeb = '',
    this.ubicacionAprox = false,
    this.distanciaKm,
  });

  /// Fila de la tabla `veterinarias` de Supabase (todas se consideran verificadas).
  factory Veterinaria.fromSupabase(Map<String, dynamic> m) {
    double? num_(dynamic v) =>
        v == null ? null : double.tryParse(v.toString());
    return Veterinaria(
      id: 'sb_${m['id']}',
      nombre: (m['nombre'] ?? 'Veterinaria').toString(),
      lat: num_(m['latitud'] ?? m['lat']) ?? 0,
      lng: num_(m['longitud'] ?? m['lng']) ?? 0,
      direccion: (m['direccion'] ?? '').toString(),
      telefono: (m['telefono'] ?? '').toString(),
      atiendeExoticos: m['atiende_exoticos'] == true,
      verificada: true,
      horario: (m['horario'] ?? '').toString(),
      sitioWeb: (m['sitio_web'] ?? '').toString(),
    );
  }

  /// Elemento devuelto por Overpass (node / way / relation con `center`).
  static Veterinaria? fromOverpass(Map<String, dynamic> e) {
    final tags = (e['tags'] as Map?)?.cast<String, dynamic>() ?? {};
    final lat = (e['lat'] ?? e['center']?['lat']) as num?;
    final lon = (e['lon'] ?? e['center']?['lon']) as num?;
    if (lat == null || lon == null) return null;

    final calle = tags['addr:street'] ?? '';
    final numeroCalle = tags['addr:housenumber'] ?? '';
    final dir = ('$calle $numeroCalle').trim();
    final texto = tags.values.join(' ').toLowerCase();

    return Veterinaria(
      id: 'osm_${e['type']}_${e['id']}',
      nombre: (tags['name'] ?? 'Veterinaria').toString(),
      lat: lat.toDouble(),
      lng: lon.toDouble(),
      direccion: dir,
      telefono: (tags['phone'] ?? tags['contact:phone'] ?? '').toString(),
      atiendeExoticos: RegExp(r'ex[oó]tic').hasMatch(texto),
      verificada: false,
      horario: (tags['opening_hours'] ?? '').toString(),
      sitioWeb: (tags['website'] ?? tags['contact:website'] ?? '').toString(),
    );
  }
}