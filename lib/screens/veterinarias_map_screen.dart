import 'dart:convert';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/veterinaria.dart';
import '../services/veterinaria_service.dart';

class VeterinariasMapScreen extends StatefulWidget {
  const VeterinariasMapScreen({super.key});

  @override
  State<VeterinariasMapScreen> createState() => _VeterinariasMapScreenState();
}

class _VeterinariasMapScreenState extends State<VeterinariasMapScreen> {
  static const _maipu = LatLng(-33.5100, -70.7580);

  final _map = MapController();
  final _buscadorCtrl = TextEditingController();
  final _buscadorFocus = FocusNode();
  final _sheetCtrl = DraggableScrollableController();

  bool _mapListo = false;
  bool _cargando = false;
  String? _error;

  LatLng _centro = _maipu;
  String _lugarNombre = 'Maipú';
  LatLng? _miUbicacion;
  bool _ubicacionDenegada = false;

  double _radioKm = 5;
  bool _soloExoticos = false;
  bool _incluirOsm = false; // por defecto solo las verificadas (Supabase)

  List<Veterinaria> _todas = [];
  Veterinaria? _seleccionada;

  List<Veterinaria> get _visibles => _todas.where((v) {
    if (_soloExoticos && !v.atiendeExoticos) return false;
    return true;
  }).toList();

  @override
  void initState() {
    super.initState();
    _buscadorFocus.addListener(() => setState(() {}));
    _cargar();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _preguntarUbicacion());
  }

  @override
  void dispose() {
    _buscadorCtrl.dispose();
    _buscadorFocus.dispose();
    _sheetCtrl.dispose();
    super.dispose();
  }

  // ── Datos ───────────────────────────────────────────────────────────────────

  int _busquedaId = 0;

  Future<void> _cargar() async {
    final id = ++_busquedaId;
    setState(() {
      _cargando = true;
      _error = null;
      _seleccionada = null;
    });
    try {
      final lista = await VeterinariaService.buscar(
        lat: _centro.latitude,
        lng: _centro.longitude,
        radioKm: _radioKm,
        incluirOsm: _incluirOsm,
        onParcial: (parcial) {
          if (mounted && id == _busquedaId) {
            setState(() => _todas = parcial);
          }
        },
      );
      if (!mounted || id != _busquedaId) return;
      setState(() => _todas = lista);
    } catch (e) {
      if (!mounted || id != _busquedaId) return;
      setState(() => _error = 'No se pudieron cargar las veterinarias.');
    } finally {
      if (mounted && id == _busquedaId) setState(() => _cargando = false);
    }
  }

  void _irA(LatLng punto, String nombre, {double zoom = 14}) {
    _centro = punto;
    _lugarNombre = nombre;
    if (_mapListo) _map.move(punto, zoom);
    _cargar();
  }

  // ── Ubicación ───────────────────────────────────────────────────────────────

  /// Pregunta al usuario (una vez al abrir) si quiere usar su ubicación.
  Future<void> _preguntarUbicacion() async {
    if (!mounted || _miUbicacion != null) return;
    final acepta = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        icon: const Icon(Icons.location_on, color: Colors.blue, size: 32),
        title: const Text('¿Activar tu ubicación?'),
        content: const Text(
            'Te marcamos en el mapa y te mostramos las veterinarias más '
                'cercanas a ti. Puedes elegir a qué distancia buscar.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Ahora no')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Activar')),
        ],
      ),
    );
    if (acepta == true) _activarUbicacion();
  }

  Future<void> _activarUbicacion() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        setState(() => _ubicacionDenegada = true);
        _aviso('Activa el GPS del teléfono para usar tu ubicación.');
        return;
      }
      var permiso = await Geolocator.checkPermission();
      if (permiso == LocationPermission.denied) {
        permiso = await Geolocator.requestPermission();
      }
      if (permiso == LocationPermission.denied ||
          permiso == LocationPermission.deniedForever) {
        setState(() => _ubicacionDenegada = true);
        if (permiso == LocationPermission.deniedForever) {
          _aviso('Permiso bloqueado: actívalo en Ajustes del teléfono.');
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
      if (!mounted) return;
      final p = LatLng(pos.latitude, pos.longitude);
      setState(() {
        _miUbicacion = p;
        _ubicacionDenegada = false;
      });
      _irA(p, 'tu ubicación', zoom: 14.5);
    } catch (e) {
      _aviso('No se pudo obtener tu ubicación.');
    }
  }

  void _aviso(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  // ── Buscador ────────────────────────────────────────────────────────────────

  List<Lugar> get _sugerencias {
    final q = _buscadorCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return VeterinariaService.comunas.take(8).toList();
    return VeterinariaService.comunas
        .where((c) => c.nombre.toLowerCase().contains(q))
        .toList();
  }

  Future<void> _buscarLugarLibre(String texto) async {
    if (texto.trim().isEmpty) return;
    _buscadorFocus.unfocus();
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': texto,
        'format': 'json',
        'limit': '1',
        'countrycodes': 'cl',
      });
      final resp = await http.get(uri, headers: {
        'User-Agent': 'PawID/1.0 (Flutter app; contacto: pawid.app@gmail.com)',
        'Accept': 'application/json',
      }).timeout(const Duration(seconds: 12));
      final datos = jsonDecode(utf8.decode(resp.bodyBytes)) as List;
      if (datos.isEmpty) {
        _aviso('No se encontró "$texto".');
        return;
      }
      final d = datos.first as Map<String, dynamic>;
      _irA(LatLng(double.parse(d['lat']), double.parse(d['lon'])), texto);
    } catch (e) {
      _aviso('No se pudo buscar ese lugar.');
    }
  }

  void _elegirComuna(Lugar c) {
    _buscadorCtrl.text = c.nombre;
    _buscadorFocus.unfocus();
    _irA(LatLng(c.lat, c.lng), c.nombre);
  }

  // ── Acciones de una veterinaria ─────────────────────────────────────────────

  void _seleccionar(Veterinaria v) {
    setState(() => _seleccionada = v);
    if (_mapListo) _map.move(LatLng(v.lat, v.lng), 16);
    _mostrarDetalle(v);
  }

  Future<void> _abrirDirecciones(Veterinaria v) async {
    final uri = Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=${v.lat},${v.lng}');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _llamar(Veterinaria v) async {
    final tel = v.telefono.replaceAll(RegExp(r'[^\d+]'), '');
    if (tel.isEmpty) return;
    await launchUrl(Uri.parse('tel:$tel'));
  }

  Future<void> _abrirWeb(Veterinaria v) async {
    var url = v.sitioWeb;
    if (!url.startsWith('http')) url = 'https://$url';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  void _mostrarDetalle(Veterinaria v) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 0, 20, 24 + MediaQuery.of(context).viewPadding.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(v.nombre,
                style: const TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (v.verificada) _etiqueta('Verificada', Colors.green),
              if (v.atiendeExoticos)
                _etiqueta('Mascotas exóticas', Colors.deepPurple),
              if (v.distanciaKm != null)
                _etiqueta('${v.distanciaKm!.toStringAsFixed(1)} km',
                    Colors.blueGrey),
            ]),
            const SizedBox(height: 12),
            if (v.direccion.isNotEmpty)
              _fila(Icons.place_outlined, v.direccion),
            if (v.horario.isNotEmpty)
              _fila(Icons.schedule_outlined, v.horario),
            if (v.telefono.isNotEmpty) _fila(Icons.phone_outlined, v.telefono),
            // Solo en modo desarrollo: sirve para comparar con Google Maps.
            if (kDebugMode)
              _fila(Icons.pin_drop_outlined,
                  '${v.lat.toStringAsFixed(6)}, ${v.lng.toStringAsFixed(6)}'),
            if (v.ubicacionAprox)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Ubicación aproximada (calculada desde la dirección). '
                      'Si el pin no coincide, avisa para corregirla.',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
              ),
            if (!v.verificada) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10)),
                child: const Text(
                  'Dato de OpenStreetMap, sin verificar. Puede estar '
                      'desactualizado: confírmalo antes de ir.',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
              TextButton.icon(
                onPressed: () => launchUrl(
                    Uri.parse(
                        'https://www.google.com/maps/search/?api=1&query=${v.lat},${v.lng}'),
                    mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.fact_check_outlined, size: 18),
                label: const Text('Verificar en Google Maps'),
              ),
            ],
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _abrirDirecciones(v),
                  icon: const Icon(Icons.directions),
                  label: const Text('Cómo llegar'),
                ),
              ),
              if (v.telefono.isNotEmpty) ...[
                const SizedBox(width: 8),
                IconButton.outlined(
                    onPressed: () => _llamar(v),
                    icon: const Icon(Icons.call)),
              ],
              if (v.sitioWeb.isNotEmpty) ...[
                const SizedBox(width: 8),
                IconButton.outlined(
                    onPressed: () => _abrirWeb(v),
                    icon: const Icon(Icons.language)),
              ],
            ]),
          ],
        ),
      ),
    );
  }

  Widget _fila(IconData i, String t) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(i, size: 18, color: Colors.grey[700]),
      const SizedBox(width: 8),
      Expanded(child: Text(t)),
    ]),
  );

  Widget _etiqueta(String t, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20)),
    child: Text(t,
        style: TextStyle(
            color: c, fontSize: 12, fontWeight: FontWeight.w600)),
  );

  // ── Marcadores ──────────────────────────────────────────────────────────────

  List<Marker> _marcadores() {
    final m = <Marker>[];
    for (final v in _visibles) {
      final sel = _seleccionada?.id == v.id;
      final color = v.atiendeExoticos
          ? Colors.deepPurple
          : (v.verificada ? Colors.green.shade700 : Colors.red.shade600);
      m.add(Marker(
        point: LatLng(v.lat, v.lng),
        width: sel ? 52 : 40,
        height: sel ? 52 : 40,
        alignment: Alignment.topCenter,
        child: GestureDetector(
          onTap: () => _seleccionar(v),
          child: Icon(Icons.location_on, color: color, size: sel ? 52 : 40),
        ),
      ));
    }
    if (_miUbicacion != null) {
      m.add(Marker(
        point: _miUbicacion!,
        width: 26,
        height: 26,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.blue,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [
              BoxShadow(color: Colors.black26, blurRadius: 6, spreadRadius: 2)
            ],
          ),
        ),
      ));
    }
    return m;
  }

  // ── UI ──────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final lista = _visibles;
    final mostrandoSugerencias = _buscadorFocus.hasFocus;

    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _centro,
              initialZoom: 14,
              onMapReady: () => _mapListo = true,
              onTap: (_, __) => _buscadorFocus.unfocus(),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.pawid.app',
              ),
              MarkerLayer(markers: _marcadores()),
              const RichAttributionWidget(
                alignment: AttributionAlignment.bottomLeft,
                attributions: [TextSourceAttribution('© OpenStreetMap')],
              ),
            ],
          ),

          // Barra superior
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Material(
                    elevation: 4,
                    borderRadius: BorderRadius.circular(28),
                    child: TextField(
                      controller: _buscadorCtrl,
                      focusNode: _buscadorFocus,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: _buscarLugarLibre,
                      decoration: InputDecoration(
                        hintText: 'Buscar comuna o lugar (ej. Maipú)',
                        prefixIcon: IconButton(
                          icon: const Icon(Icons.arrow_back),
                          onPressed: () => Navigator.maybePop(context),
                        ),
                        suffixIcon: _buscadorCtrl.text.isEmpty
                            ? const Icon(Icons.search)
                            : IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _buscadorCtrl.clear();
                            setState(() {});
                          },
                        ),
                        border: InputBorder.none,
                        contentPadding:
                        const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ),
                if (mostrandoSugerencias)
                  Container(
                    margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                    constraints: const BoxConstraints(maxHeight: 300),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 8)
                      ],
                    ),
                    child: ListView(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      children: [
                        if (_buscadorCtrl.text.trim().isNotEmpty)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.search),
                            title: Text(
                                'Buscar "${_buscadorCtrl.text.trim()}" en el mapa'),
                            onTap: () =>
                                _buscarLugarLibre(_buscadorCtrl.text),
                          ),
                        for (final c in _sugerencias)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.place_outlined),
                            title: Text(c.nombre),
                            onTap: () => _elegirComuna(c),
                          ),
                      ],
                    ),
                  )
                else ...[
                  // Chips de filtros
                  SizedBox(
                    height: 48,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      children: [
                        _chip('Cerca de mí', Icons.my_location, false,
                            _activarUbicacion),
                        _chip('Exóticos', Icons.pets, _soloExoticos,
                                () => setState(() => _soloExoticos = !_soloExoticos)),
                        for (final r in [1.0, 2.0, 5.0, 10.0, 20.0])
                          _chip('${r.toInt()} km', Icons.radar, _radioKm == r,
                                  () {
                                setState(() => _radioKm = r);
                                _cargar();
                              }),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          if (_cargando)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(child: LinearProgressIndicator(minHeight: 3)),
            ),

          // Lista inferior estilo Google Maps
          DraggableScrollableSheet(
            controller: _sheetCtrl,
            initialChildSize: 0.30,
            minChildSize: 0.12,
            maxChildSize: 0.75,
            snap: true,
            snapSizes: const [0.30, 0.55],
            builder: (context, scroll) => Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius:
                const BorderRadius.vertical(top: Radius.circular(20)),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 10)
                ],
              ),
              child: ListView.builder(
                controller: scroll,
                padding: EdgeInsets.only(
                    bottom: MediaQuery.of(context).viewPadding.bottom + 8),
                itemCount: lista.isEmpty ? 2 : lista.length + 1,
                itemBuilder: (_, i) {
                  if (i == 0) return _cabeceraLista(lista.length);
                  if (lista.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(children: [
                        Text(
                          _error ??
                              (_cargando
                                  ? 'Buscando veterinarias…'
                                  : (_incluirOsm
                                  ? 'No hay veterinarias con estos filtros.'
                                  : 'Aún no hay veterinarias verificadas en esta zona.\nPrueba con una distancia mayor u otra comuna.')),
                          textAlign: TextAlign.center,
                        ),
                        if (!_cargando &&
                            VeterinariaService.diagnostico.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            VeterinariaService.diagnostico,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey[600]),
                          ),
                        ],
                        if (_error != null)
                          TextButton(
                              onPressed: _cargar,
                              child: const Text('Reintentar')),
                      ]),
                    );
                  }
                  return _tarjeta(lista[i - 1]);
                },
              ),
            ),
          ),
        ],
      ),
      // El botón de ubicación sigue al panel y no queda tapado por él.
      floatingActionButton: ListenableBuilder(
        listenable: _sheetCtrl,
        builder: (context, _) {
          final h = MediaQuery.of(context).size.height;
          final frac = _sheetCtrl.isAttached ? _sheetCtrl.size : 0.30;
          final bottom = (h * frac - MediaQuery.of(context).viewPadding.bottom)
              .clamp(0.0, h * 0.8);
          return Padding(
            padding: EdgeInsets.only(bottom: bottom),
            child: FloatingActionButton.small(
              heroTag: 'miubic',
              onPressed: _activarUbicacion,
              child: const Icon(Icons.my_location),
            ),
          );
        },
      ),
    );
  }

  Widget _chip(String t, IconData i, bool activo, VoidCallback onTap) =>
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: FilterChip(
          avatar: Icon(i, size: 18),
          label: Text(t),
          selected: activo,
          showCheckmark: false,
          elevation: 2,
          onSelected: (_) => onTap(),
        ),
      );

  Widget _bannerUbicacion() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(14),
      color: Colors.blue.shade50,
      child: ListTile(
        dense: true,
        leading: const Icon(Icons.location_searching, color: Colors.blue),
        title: Text(_ubicacionDenegada
            ? 'Ubicación desactivada'
            : 'Activa tu ubicación'),
        subtitle: const Text('Te marcamos en el mapa y mostramos las '
            'veterinarias más cercanas.'),
        trailing: TextButton(
            onPressed: _activarUbicacion, child: const Text('Activar')),
      ),
    ),
  );

  Widget _cabeceraLista(int n) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
    child: Column(children: [
      Container(
        width: 36,
        height: 4,
        decoration: BoxDecoration(
            color: Colors.grey[400],
            borderRadius: BorderRadius.circular(2)),
      ),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: Text(
          '$n veterinaria${n == 1 ? '' : 's'} cerca de $_lugarNombre',
          style:
          const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
    ]),
  );

  Widget _tarjeta(Veterinaria v) => ListTile(
    onTap: () => _seleccionar(v),
    leading: CircleAvatar(
      backgroundColor: (v.atiendeExoticos
          ? Colors.deepPurple
          : (v.verificada ? Colors.green : Colors.red))
          .withValues(alpha: 0.12),
      child: Icon(Icons.pets,
          color: v.atiendeExoticos
              ? Colors.deepPurple
              : (v.verificada ? Colors.green.shade700 : Colors.red)),
    ),
    title: Row(children: [
      Flexible(
          child: Text(v.nombre,
              maxLines: 1, overflow: TextOverflow.ellipsis)),
      if (v.verificada)
        const Padding(
          padding: EdgeInsets.only(left: 4),
          child: Icon(Icons.verified, size: 16, color: Colors.green),
        ),
    ]),
    subtitle: Text([
      if (v.distanciaKm != null) '${v.distanciaKm!.toStringAsFixed(1)} km',
      if (v.atiendeExoticos) 'Exóticos',
      if (v.direccion.isNotEmpty) v.direccion,
    ].join(' · ')),
    trailing: IconButton(
      icon: const Icon(Icons.directions, color: Colors.blue),
      onPressed: () => _abrirDirecciones(v),
    ),
  );
}