import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/qr_data_service.dart';
import '../services/supabase_config.dart';
import '../theme/app_theme.dart';

class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  MobileScannerController controller = MobileScannerController();
  bool _processing = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  /// BPMN "Escaneo de QR" (Eva 2): la app lee el identificador del QR,
  /// Supabase busca la mascota (función `ficha_publica`, solo datos
  /// públicos) y la app muestra la ficha. Si el código no corresponde a una
  /// mascota se informa el mensaje del caso de uso Escanear QR (flujo 3.B).
  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_processing) return;

    final barcode = capture.barcodes.firstOrNull;
    if (barcode == null || barcode.rawValue == null) return;

    final contenido = barcode.rawValue!;
    final id = QrDataService.extraerId(contenido);

    // QR antiguos (antes de noviembre 2026): traían los datos en la URL.
    final esAntiguo = id == null &&
        contenido.contains('mrlukitas17.github.io/PawID_Escanear') &&
        Uri.tryParse(contenido)?.queryParameters.containsKey('n') == true;

    if (id == null && !esAntiguo) {
      _showError('El código QR no está asociado a ninguna mascota en el sistema');
      return;
    }

    setState(() => _processing = true);
    await controller.stop();
    if (!mounted) return;

    if (esAntiguo) {
      await _abrirEnNavegador(contenido);
    } else {
      Map<String, dynamic>? ficha;
      var errorConexion = false;
      try {
        final filas = await SupabaseConfig.client
            .rpc('ficha_publica', params: {'p_id': id}) as List<dynamic>;
        if (filas.isNotEmpty) {
          ficha = Map<String, dynamic>.from(filas.first as Map);
        }
      } catch (_) {
        errorConexion = true;
        _showError('No se pudo consultar la ficha. Revisa tu conexión.');
      }
      if (!mounted) return;
      if (ficha == null) {
        if (!errorConexion) _showError('El código QR no está asociado a ninguna mascota en el sistema');
      } else {
        await _mostrarFicha(ficha, contenido);
      }
    }

    if (mounted) {
      setState(() => _processing = false);
      await controller.start();
    }
  }

  Future<void> _abrirEnNavegador(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.background,
          title: const Text('Abre esta URL en tu navegador',
              style: TextStyle(color: AppColors.textDark)),
          content: SelectableText(url,
              style: const TextStyle(color: AppColors.textMedium, fontSize: 12)),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      );
    }
  }

  static String _texto(dynamic v, [String vacio = '---']) {
    final t = (v ?? '').toString().trim();
    return t.isEmpty ? vacio : t;
  }

  static String _fecha(dynamic v) {
    final t = _texto(v, '');
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(t);
    return m != null ? '${m[3]}/${m[2]}/${m[1]}' : _texto(t);
  }

  /// Muestra los datos públicos de la mascota escaneada.
  Future<void> _mostrarFicha(Map<String, dynamic> f, String url) async {
    final foto = _texto(f['foto_path'], '');
    final peso = f['peso_kg'];
    Widget fila(String etiqueta, String valor) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 110,
                child: Text(etiqueta,
                    style: const TextStyle(
                        fontSize: 13, color: AppColors.textMedium)),
              ),
              Expanded(
                child: Text(valor,
                    style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.textDark,
                        fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        );

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: AppColors.primary.withOpacity(0.1),
                    backgroundImage:
                        foto.startsWith('https://') ? NetworkImage(foto) : null,
                    child: foto.startsWith('https://')
                        ? null
                        : const Icon(Icons.pets, color: AppColors.primary),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(_texto(f['nombre']),
                        style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textDark)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text('Datos de la mascota',
                  style: TextStyle(
                      fontWeight: FontWeight.w700, color: AppColors.primary)),
              fila('Especie', _texto(f['especie'])),
              fila('Raza', _texto(f['raza'])),
              fila('Nacimiento', _fecha(f['fecha_nacimiento'])),
              if (peso != null) fila('Peso', '$peso kg'),
              fila('Vacunas', _texto(f['vacunas'], 'No informado')),
              if (_texto(f['descripcion'], '').isNotEmpty)
                fila('Descripción', _texto(f['descripcion'])),
              const SizedBox(height: 12),
              const Text('Contacto del dueño',
                  style: TextStyle(
                      fontWeight: FontWeight.w700, color: AppColors.primary)),
              fila('Nombre', _texto(f['dueno_nombre'])),
              fila('Teléfono', _texto(f['dueno_telefono'])),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.picture_as_pdf),
                  label: const Text('Ver ficha web y descargar PDF'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _abrirEnNavegador(url);
                  },
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cerrar',
                    style: TextStyle(color: AppColors.textMedium)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: Colors.redAccent,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Text('Escanear QR',
            style: TextStyle(color: AppColors.white)),
        iconTheme: const IconThemeData(color: AppColors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.flash_on, color: AppColors.white),
            onPressed: () => controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: controller,
            onDetect: _onDetect,
            // BPMN: sin permiso de cámara la función no está disponible.
            errorBuilder: (context, error, child) => Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.no_photography,
                        color: AppColors.white, size: 48),
                    const SizedBox(height: 16),
                    Text(
                      error.errorCode == MobileScannerErrorCode.permissionDenied
                          ? 'El escáner no está disponible sin acceso a la cámara. Actívalo en los ajustes del teléfono.'
                          : 'No se pudo iniciar la cámara.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.white, fontSize: 15),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Marco de escaneo
          Center(
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.accent, width: 3),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),

          // Instrucciones
          Positioned(
            bottom: 48,
            left: 0,
            right: 0,
            child: Column(
              children: [
                const Icon(Icons.qr_code_scanner,
                    color: AppColors.white, size: 32),
                const SizedBox(height: 12),
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 32),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 20, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.6),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Apunta al código QR de la mascota\npara ver su ficha',
                    style: TextStyle(
                        color: AppColors.white, fontSize: 14, height: 1.5),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),

          if (_processing)
            Container(
              color: Colors.black54,
              child: const Center(
                child: CircularProgressIndicator(color: AppColors.accent),
              ),
            ),
        ],
      ),
    );
  }
}