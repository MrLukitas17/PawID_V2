import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/veterinaria.dart';
import '../services/veterinaria_service.dart';
import '../theme/app_theme.dart';

class VeterinariasMapScreen extends StatefulWidget {
  const VeterinariasMapScreen({super.key});

  @override
  State<VeterinariasMapScreen> createState() => _VeterinariasMapScreenState();
}

class _VeterinariasMapScreenState extends State<VeterinariasMapScreen> {
  final MapController _mapController = MapController();

  ll.LatLng? _posicionActual;
  List<Veterinaria> _veterinarias = [];
  bool _cargando = true;
  bool _soloExoticos = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _inicializar();
  }

  Future<void> _inicializar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final posicion = await _obtenerUbicacion();
      final vets = await VeterinariaService.getVeterinariasCombinadas(
        lat: posicion.latitude,
        lng: posicion.longitude,
      );
      if (!mounted) return;
      setState(() {
        _posicionActual = posicion;
        _veterinarias = vets;
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo cargar el mapa: $e';
        _cargando = false;
      });
    }
  }

  Future<ll.LatLng> _obtenerUbicacion() async {
    final servicioHabilitado = await Geolocator.isLocationServiceEnabled();
    if (!servicioHabilitado) {
      throw Exception('Activa el GPS para ver veterinarias cercanas');
    }

    var permiso = await Geolocator.checkPermission();
    if (permiso == LocationPermission.denied) {
      permiso = await Geolocator.requestPermission();
    }
    if (permiso == LocationPermission.denied ||
        permiso == LocationPermission.deniedForever) {
      throw Exception('Permiso de ubicación denegado');
    }

    final posicion = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.medium,
    );
    return ll.LatLng(posicion.latitude, posicion.longitude);
  }

  List<Veterinaria> get _veterinariasFiltradas {
    if (!_soloExoticos) return _veterinarias;
    return _veterinarias.where((v) => v.atiendeExoticos).toList();
  }

  Future<void> _abrirDirecciones(Veterinaria v) async {
    final uri = Uri.parse(
        'https://www.openstreetmap.org/directions?from=&to=${v.lat},${v.lng}');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        title: const Text(
          'Veterinarias cercanas',
          style: TextStyle(color: AppColors.textDark, fontWeight: FontWeight.w700),
        ),
        iconTheme: const IconThemeData(color: AppColors.primary),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.primary),
            tooltip: 'Actualizar',
            onPressed: _cargando ? null : _inicializar,
          ),
        ],
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : _error != null
          ? _buildError()
          : _buildMapa(),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.location_off, size: 48, color: AppColors.textLight),
            const SizedBox(height: 12),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textMedium),
            ),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: _inicializar, child: const Text('Reintentar')),
          ],
        ),
      ),
    );
  }

  Widget _buildMapa() {
    // Fallback: centro de Santiago si por algún motivo no hay posición.
    final centro = _posicionActual ?? const ll.LatLng(-33.4489, -70.6693);

    return Column(
      children: [
        _buildFiltro(),
        Expanded(
          child: FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: centro,
              initialZoom: 14,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.pawid.app',
              ),
              MarkerLayer(
                markers: [
                  if (_posicionActual != null)
                    Marker(
                      point: _posicionActual!,
                      width: 40,
                      height: 40,
                      child: const Icon(Icons.my_location, color: Colors.blue, size: 28),
                    ),
                  ..._veterinariasFiltradas.map(
                        (v) => Marker(
                      point: ll.LatLng(v.lat, v.lng),
                      width: 44,
                      height: 44,
                      child: GestureDetector(
                        onTap: () => _mostrarDetalle(v),
                        child: Icon(
                          Icons.local_hospital,
                          color: v.atiendeExoticos ? AppColors.accent : AppColors.primary,
                          size: 32,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFiltro() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: AppColors.white,
      child: Row(
        children: [
          Switch(
            value: _soloExoticos,
            activeColor: AppColors.primary,
            onChanged: (v) => setState(() => _soloExoticos = v),
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Solo veterinarias que atienden animales exóticos',
              style: TextStyle(fontSize: 13, color: AppColors.textMedium),
            ),
          ),
          Text(
            '${_veterinariasFiltradas.length}',
            style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary),
          ),
        ],
      ),
    );
  }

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
                    fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textDark),
              ),
              const SizedBox(height: 8),
              if (v.direccion.isNotEmpty)
                Row(
                  children: [
                    const Icon(Icons.location_on_outlined, size: 18, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(v.direccion, style: const TextStyle(color: AppColors.textMedium)),
                    ),
                  ],
                ),
              if (v.telefono.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.phone_outlined, size: 18, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Text(v.telefono, style: const TextStyle(color: AppColors.textMedium)),
                  ],
                ),
              ],
              if (v.atiendeExoticos) ...[
                const SizedBox(height: 8),
                Row(
                  children: const [
                    Icon(Icons.pets, size: 18, color: AppColors.accent),
                    SizedBox(width: 8),
                    Text(
                      'Atiende animales exóticos',
                      style: TextStyle(color: AppColors.accent, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _abrirDirecciones(v),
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
}
