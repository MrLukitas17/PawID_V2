import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/veterinaria.dart';
import '../services/veterinaria_service.dart';
import '../theme/app_theme.dart';

class _UbicacionException implements Exception {
  final String mensaje;
  _UbicacionException(this.mensaje);
}

class VeterinariasMapScreen extends StatefulWidget {
  const VeterinariasMapScreen({super.key});

  @override
  State<VeterinariasMapScreen> createState() => _VeterinariasMapScreenState();
}

class _VeterinariasMapScreenState extends State<VeterinariasMapScreen> {
  static const String _miUbicacion = 'Mi Ubicación';
  static const ll.LatLng _centroDefecto = ll.LatLng(-33.4489, -70.6693);
  static const int _radioMetros = 8000;
  static const double _zoom = 14;

  final MapController _mapController = MapController();
  bool _mapaListo = false;
  ll.LatLng? _movimientoPendiente;

  ll.LatLng? _posicionActual;
  List<Veterinaria> _veterinarias = [];
  bool _cargando = true;
  bool _soloExoticos = false;
  String? _aviso;

  int _solicitud = 0;

  String _comunaSeleccionada = _miUbicacion;

  final Map<String, ll.LatLng?> _comunasSantiago = {
    _miUbicacion: null,
    'Maipú': const ll.LatLng(-33.5113, -70.7580),
    'Santiago Centro': const ll.LatLng(-33.4489, -70.6693),
    'Providencia': const ll.LatLng(-33.4312, -70.6093),
    'Las Condes': const ll.LatLng(-33.4103, -70.5691),
    'Ñuñoa': const ll.LatLng(-33.4569, -70.5982),
    'La Florida': const ll.LatLng(-33.5227, -70.5985),
    'Pudahuel': const ll.LatLng(-33.4411, -70.7645),
    'San Bernardo': const ll.LatLng(-33.5925, -70.7042),
    'Puente Alto': const ll.LatLng(-33.6117, -70.5758),
  };

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  // ─── Cámara ────────────────────────────────────────────────────────────────

  void _alMapaListo() {
    _mapaListo = true;
    final pendiente = _movimientoPendiente;
    if (pendiente != null) {
      _movimientoPendiente = null;
      _mapController.move(pendiente, _zoom);
    }
  }

  void _moverCamara(ll.LatLng punto) {
    if (_mapaListo) {
      _mapController.move(punto, _zoom);
    } else {
      _movimientoPendiente = punto;
    }
  }

  // ─── Carga de datos ────────────────────────────────────────────────────────

  Future<void> _cargar({bool refrescarGps = false}) async {
    final id = ++_solicitud;
    setState(() {
      _cargando = true;
      _aviso = null;
    });

    try {
      ll.LatLng centro;

      if (_comunaSeleccionada == _miUbicacion) {
        try {
          final pos = (!refrescarGps ? _posicionActual : null) ??
              await _obtenerUbicacion(refrescar: refrescarGps);
          _posicionActual = pos;
          centro = pos;
        } on _UbicacionException catch (e) {
          centro = _centroDefecto;
          _aviso = '${e.mensaje} Mostrando Santiago Centro.';
        } catch (_) {
          centro = _centroDefecto;
          _aviso =
          'No se pudo obtener tu ubicación. Mostrando Santiago Centro.';
        }
      } else {
        centro = _comunasSantiago[_comunaSeleccionada] ?? _centroDefecto;
      }

      if (!mounted || id != _solicitud) return;
      setState(() {});
      _moverCamara(centro);

      // 1) Cargar primero datos de Supabase (las que subas tú directamente)
      final supabase = await VeterinariaService.getVeterinariasSupabase();
      if (!mounted || id != _solicitud) return;
      setState(() => _veterinarias = supabase);

      // 2) Cargar de la API pública gratuita (OpenStreetMap)
      final gratisVets = await VeterinariaService.getVeterinariasGratis(
        lat: centro.latitude,
        lng: centro.longitude,
        radioMetros: _radioMetros,
      );

      if (!mounted || id != _solicitud) return;

      final fusionadas = VeterinariaService.fusionar(supabase, gratisVets);
      setState(() {
        _veterinarias = fusionadas;
        _cargando = false;
        if (fusionadas.isEmpty) {
          _aviso = 'No encontramos veterinarias registradas en esta zona. '
              'Usa el botón de búsqueda para verlas en Google Maps o Waze.';
        }
      });
    } catch (_) {
      if (!mounted || id != _solicitud) return;
      setState(() {
        _aviso = 'Ocurrió un problema al cargar las veterinarias.';
        _cargando = false;
      });
    }
  }

  Future<ll.LatLng> _obtenerUbicacion({bool refrescar = false}) async {
    final servicioHabilitado = await Geolocator.isLocationServiceEnabled();
    if (!servicioHabilitado) {
      throw _UbicacionException('Activa el GPS para ver tu ubicación.');
    }

    var permiso = await Geolocator.checkPermission();
    if (permiso == LocationPermission.denied) {
      permiso = await Geolocator.requestPermission();
    }
    if (permiso == LocationPermission.denied ||
        permiso == LocationPermission.deniedForever) {
      throw _UbicacionException('Permiso de ubicación denegado.');
    }

    if (!refrescar) {
      final ultima = await Geolocator.getLastKnownPosition();
      if (ultima != null) {
        return ll.LatLng(ultima.latitude, ultima.longitude);
      }
    }

    try {
      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
        timeLimit: const Duration(seconds: 8),
      );
      return ll.LatLng(pos.latitude, pos.longitude);
    } catch (_) {
      throw _UbicacionException('No se pudo obtener tu ubicación a tiempo.');
    }
  }

  List<Veterinaria> get _veterinariasFiltradas {
    if (!_soloExoticos) return _veterinarias;
    return _veterinarias.where((v) => v.atiendeExoticos).toList();
  }

  void _cambiarComuna(String? nuevaComuna) {
    if (nuevaComuna == null || nuevaComuna == _comunaSeleccionada) return;
    setState(() => _comunaSeleccionada = nuevaComuna);
    _cargar();
  }

  void _centrarEnMiUbicacion() {
    final pos = _posicionActual;
    if (pos != null) {
      _moverCamara(pos);
    } else {
      setState(() => _comunaSeleccionada = _miUbicacion);
      _cargar(refrescarGps: true);
    }
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        title: const Text(
          'Veterinarias cercanas',
          style: TextStyle(
            color: AppColors.textDark,
            fontWeight: FontWeight.w700,
          ),
        ),
        iconTheme: const IconThemeData(color: AppColors.primary),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.primary),
            tooltip: 'Actualizar',
            onPressed: _cargando ? null : () => _cargar(refrescarGps: true),
          ),
        ],
      ),
      body: Stack(
        children: [
          _buildMapa(),

          Positioned(
            top: 10,
            left: 12,
            right: 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildPanelFiltros(),
                if (_cargando)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: const LinearProgressIndicator(
                        minHeight: 3,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                if (_aviso != null) _buildAviso(),
              ],
            ),
          ),

          Positioned(
            right: 16,
            bottom: 16 + bottomInset,
            child: FloatingActionButton.small(
              heroTag: 'centrar_ubicacion',
              backgroundColor: Colors.white,
              foregroundColor: AppColors.primary,
              onPressed: _centrarEnMiUbicacion,
              child: const Icon(Icons.my_location),
            ),
          ),

          // Abre Google Maps o Waze con la búsqueda "veterinaria" en esta zona
          Positioned(
            right: 16,
            bottom: 72 + bottomInset,
            child: FloatingActionButton.small(
              heroTag: 'buscar_externo',
              backgroundColor: Colors.white,
              foregroundColor: AppColors.primary,
              tooltip: 'Ver más en Google Maps o Waze',
              onPressed: _mostrarBusquedaExterna,
              child: const Icon(Icons.travel_explore),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAviso() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Card(
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              const Icon(Icons.location_off,
                  size: 20, color: AppColors.textLight),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _aviso!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMedium,
                  ),
                ),
              ),
              TextButton(
                onPressed: _cargando ? null : () => _cargar(refrescarGps: true),
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMapa() {
    final vets = _veterinariasFiltradas;

    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: _centroDefecto,
        initialZoom: _zoom,
        minZoom: 8,
        maxZoom: 19,
        onMapReady: _alMapaListo,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.pawid.app',
          maxNativeZoom: 19,
        ),
        MarkerLayer(
          markers: [
            if (_posicionActual != null)
              Marker(
                point: _posicionActual!,
                width: 22,
                height: 22,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF4285F4),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: const [
                      BoxShadow(color: Colors.black26, blurRadius: 4),
                    ],
                  ),
                ),
              ),
            ...vets.map(_marcadorVeterinaria),
          ],
        ),
        const RichAttributionWidget(
          alignment: AttributionAlignment.bottomLeft,
          attributions: [
            TextSourceAttribution('© OpenStreetMap contributors'),
          ],
        ),
      ],
    );
  }

  Marker _marcadorVeterinaria(Veterinaria v) {
    final color = v.atiendeExoticos ? AppColors.accent : AppColors.primary;
    return Marker(
      point: ll.LatLng(v.lat, v.lng),
      width: 36,
      height: 36,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _mostrarDetalle(v),
        child: Container(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [
              BoxShadow(color: Colors.black26, blurRadius: 4),
            ],
          ),
          child: const Icon(Icons.local_hospital, color: Colors.white, size: 18),
        ),
      ),
    );
  }

  Widget _buildPanelFiltros() {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: Colors.white.withValues(alpha: 0.95),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.filter_alt_outlined,
                    color: AppColors.primary, size: 20),
                const SizedBox(width: 8),
                const Text(
                  'Comuna:',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textDark,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _comunaSeleccionada,
                      isExpanded: true,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                      icon: const Icon(Icons.arrow_drop_down,
                          color: AppColors.primary),
                      items: _comunasSantiago.keys
                          .map((c) => DropdownMenuItem<String>(
                        value: c,
                        child: Text(c),
                      ))
                          .toList(),
                      onChanged: _cambiarComuna,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 1, color: Colors.black12),
            Row(
              children: [
                Switch(
                  value: _soloExoticos,
                  activeTrackColor: AppColors.primary,
                  onChanged: (v) => setState(() => _soloExoticos = v),
                ),
                const Expanded(
                  child: Text(
                    'Atención animales exóticos',
                    style: TextStyle(fontSize: 12, color: AppColors.textMedium),
                  ),
                ),
                Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${_veterinariasFiltradas.length}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ─── Hojas inferiores ──────────────────────────────────────────────────────

  void _mostrarDetalle(Veterinaria v) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                v.nombre,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark,
                ),
              ),
              const SizedBox(height: 8),
              if (v.direccion.isNotEmpty)
                Row(
                  children: [
                    const Icon(Icons.location_on_outlined,
                        size: 18, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        v.direccion,
                        style: const TextStyle(color: AppColors.textMedium),
                      ),
                    ),
                  ],
                ),
              if (v.telefono.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.phone_outlined,
                        size: 18, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Text(
                      v.telefono,
                      style: const TextStyle(color: AppColors.textMedium),
                    ),
                  ],
                ),
              ],
              if (v.atiendeExoticos) ...[
                const SizedBox(height: 8),
                const Row(
                  children: [
                    Icon(Icons.pets, size: 18, color: AppColors.accent),
                    SizedBox(width: 8),
                    Text(
                      'Atiende animales exóticos',
                      style: TextStyle(
                        color: AppColors.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _mostrarOpcionesMapas(v);
                  },
                  icon: const Icon(Icons.directions),
                  label: const Text('Cómo llegar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _mostrarOpcionesMapas(Veterinaria v) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                v.nombre,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Selecciona la app con la que deseas ver la ruta:',
                style: TextStyle(color: AppColors.textLight, fontSize: 13),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.map, color: Color(0xFF4285F4)),
                title: const Text('Google Maps'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () async {
                  Navigator.pop(ctx);
                  final uri = Uri.parse(
                    'https://www.google.com/maps/dir/?api=1&destination=${v.lat},${v.lng}',
                  );
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                },
              ),
              ListTile(
                leading: const Icon(Icons.navigation, color: Color(0xFF33CCFF)),
                title: const Text('Waze'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () async {
                  Navigator.pop(ctx);
                  final uri = Uri.parse(
                    'https://waze.com/ul?ll=${v.lat},${v.lng}&navigate=yes',
                  );
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                },
              ),
              if (Platform.isIOS)
                ListTile(
                  leading: const Icon(Icons.explore, color: Colors.black87),
                  title: const Text('Apple Maps'),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final nombre = Uri.encodeComponent(v.nombre);
                    final uri = Uri.parse(
                      'https://maps.apple.com/?q=$nombre&ll=${v.lat},${v.lng}',
                    );
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Abre Google Maps o Waze con la búsqueda "veterinaria" centrada en la zona
  /// que se está viendo en el mapa. Muestra todo lo que esas apps tienen.
  void _mostrarBusquedaExterna() {
    ll.LatLng centro;
    try {
      centro = _mapController.camera.center;
    } catch (_) {
      centro = _posicionActual ?? _centroDefecto;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ver todas las veterinarias de esta zona',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Se abre la app elegida con la búsqueda ya hecha.',
                style: TextStyle(color: AppColors.textLight, fontSize: 13),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.map, color: Color(0xFF4285F4)),
                title: const Text('Buscar en Google Maps'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () async {
                  Navigator.pop(ctx);
                  final uri = Uri.parse(
                    'https://www.google.com/maps/search/veterinaria/'
                        '@${centro.latitude},${centro.longitude},14z',
                  );
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                },
              ),
              ListTile(
                leading: const Icon(Icons.navigation, color: Color(0xFF33CCFF)),
                title: const Text('Buscar en Waze'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () async {
                  Navigator.pop(ctx);
                  final uri = Uri.parse(
                    'https://waze.com/ul?q=veterinaria'
                        '&ll=${centro.latitude},${centro.longitude}',
                  );
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}