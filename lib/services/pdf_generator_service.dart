import 'dart:io';
import 'dart:typed_data';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/pet.dart';

/// Genera la ficha PDF de la mascota (mismo diseño que la ficha web).
/// Incluye: datos de la mascota, peso, vacunas, descripción, foto y datos
/// del dueño.
class PdfGeneratorService {
  // Colores de PawID
  static final PdfColor _teal = PdfColor.fromHex('#007777');
  static final PdfColor _tealLight = PdfColor.fromHex('#00A3A3');
  static final PdfColor _mint = PdfColor.fromHex('#E0F7FA');
  static final PdfColor _bg = PdfColor.fromHex('#F5F5F0');
  static final PdfColor _dark = PdfColor.fromHex('#1A1A3A');
  static final PdfColor _gray = PdfColor.fromHex('#666666');

  // ─── API pública ──────────────────────────────────────────────────────────

  /// Genera el PDF y lo abre con el visor del teléfono.
  static Future<void> generateAndOpen(Pet pet) async {
    final bytes = await _build(pet);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${_fileName(pet)}');
    await file.writeAsBytes(bytes, flush: true);

    final result = await OpenFilex.open(file.path);
    if (result.type != ResultType.done) {
      throw Exception(result.message.isNotEmpty
          ? result.message
          : 'No se pudo abrir el PDF. ¿Tienes un visor de PDF instalado?');
    }
  }

  /// Genera el PDF y abre el menú de compartir.
  static Future<void> sharePdf(Pet pet) async {
    final bytes = await _build(pet);
    await Printing.sharePdf(bytes: bytes, filename: _fileName(pet));
  }

  // ─── Construcción del documento ──────────────────────────────────────────

  static String _fileName(Pet pet) {
    final limpio = pet.name.trim().replaceAll(RegExp(r'[^\w\-]+'), '_');
    return 'PawID_${limpio.isEmpty ? 'mascota' : limpio}.pdf';
  }

  /// Carga la foto desde una URL (Supabase) o desde una ruta local antigua.
  /// Si falla, devuelve null y se usa la inicial de la mascota.
  static Future<pw.ImageProvider?> _loadPhoto(String? path) async {
    if (path == null || path.isEmpty) return null;
    try {
      if (path.startsWith('http://') || path.startsWith('https://')) {
        return await networkImage(path).timeout(const Duration(seconds: 10));
      }
      final file = File(path);
      if (!await file.exists()) return null;
      return pw.MemoryImage(await file.readAsBytes());
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List> _build(Pet pet) async {
    final photo = await _loadPhoto(pet.photoPath);

    final doc = pw.Document(title: 'PawID - ${pet.name}', author: 'PawID');
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => pw.Align(
          alignment: pw.Alignment.topCenter,
          child: _ficha(pet, photo),
        ),
      ),
    );
    return doc.save();
  }

  static pw.Widget _ficha(Pet pet, pw.ImageProvider? photo) {
    final name = pet.name.trim();
    final inicial = name.isEmpty
        ? '?'
        : String.fromCharCode(name.runes.first).toUpperCase();

    final descripcion = (pet.description ?? '').trim();

    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _tealLight, width: 1.5),
        borderRadius: pw.BorderRadius.circular(14),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          // ── Encabezado con foto ──
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: _teal,
              borderRadius: pw.BorderRadius.circular(10),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('PawID',
                        style: pw.TextStyle(
                            fontSize: 22,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.white)),
                    pw.SizedBox(height: 2),
                    pw.Text('Ficha de Mascota',
                        style: pw.TextStyle(fontSize: 11, color: _mint)),
                  ],
                ),
                _avatar(photo, inicial),
              ],
            ),
          ),

          // ── Datos de la mascota ──
          _titulo('Datos de la Mascota'),
          pw.Container(
            width: double.infinity,
            color: _bg,
            padding: const pw.EdgeInsets.all(12),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _fila('Nombre', pet.name),
                _fila('Especie', pet.species),
                _fila('Raza', pet.breed),
                _fila('Fecha de nacimiento',
                    pet.birthDate.isEmpty ? 'No informada' : pet.birthDate),
                _fila('Edad', pet.age),
                _fila('Peso', pet.weightLabel ?? 'No informado'),
                _fila('Vacunas al día', pet.vaccines ?? 'No informado'),
                if (descripcion.isNotEmpty)
                  pw.Container(
                    width: double.infinity,
                    margin: const pw.EdgeInsets.only(top: 4),
                    padding: const pw.EdgeInsets.only(top: 8),
                    decoration: pw.BoxDecoration(
                      border: pw.Border(
                        top: pw.BorderSide(color: _mint, width: 1),
                      ),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('Descripción',
                            style: pw.TextStyle(fontSize: 10, color: _gray)),
                        pw.SizedBox(height: 3),
                        pw.Text(descripcion,
                            style: pw.TextStyle(fontSize: 10, color: _dark)),
                      ],
                    ),
                  ),
              ],
            ),
          ),

          // ── Datos del dueño ──
          _titulo('Datos del Dueño'),
          pw.Container(
            width: double.infinity,
            color: _bg,
            padding: const pw.EdgeInsets.all(12),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _fila('Nombre', pet.ownerName),
                _fila('Teléfono', pet.ownerPhone),
                if (pet.ownerEmail.isNotEmpty) _fila('Email', pet.ownerEmail),
              ],
            ),
          ),

          // ── Pie ──
          pw.Container(
            width: double.infinity,
            margin: const pw.EdgeInsets.only(top: 12),
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: pw.BoxDecoration(
              color: _mint,
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('ID: ${pet.id}',
                    style: pw.TextStyle(fontSize: 8, color: _teal)),
                pw.Text('Generado por PawID',
                    style: pw.TextStyle(fontSize: 8, color: _teal)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── Piezas reutilizables ────────────────────────────────────────────────

  static pw.Widget _avatar(pw.ImageProvider? photo, String inicial) {
    const double size = 56;

    if (photo != null) {
      return pw.Container(
        padding: const pw.EdgeInsets.all(2),
        decoration: const pw.BoxDecoration(
          color: PdfColors.white,
          shape: pw.BoxShape.circle,
        ),
        child: pw.ClipOval(
          child: pw.Image(photo,
              width: size, height: size, fit: pw.BoxFit.cover),
        ),
      );
    }

    return pw.Container(
      width: size,
      height: size,
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        color: _mint,
        shape: pw.BoxShape.circle,
      ),
      child: pw.Text(inicial,
          style: pw.TextStyle(
              fontSize: 22, fontWeight: pw.FontWeight.bold, color: _teal)),
    );
  }

  static pw.Widget _titulo(String texto) {
    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(top: 12),
      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: pw.BoxDecoration(
        color: _tealLight,
        borderRadius: pw.BorderRadius.circular(5),
      ),
      child: pw.Text(texto,
          style: pw.TextStyle(
              fontSize: 12,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white)),
    );
  }

  static pw.Widget _fila(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 6),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 140,
            child: pw.Text(label,
                style: pw.TextStyle(fontSize: 10, color: _gray)),
          ),
          pw.Expanded(
            child: pw.Text(
              value.trim().isEmpty ? '---' : value,
              style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight: pw.FontWeight.bold,
                  color: _dark),
            ),
          ),
        ],
      ),
    );
  }
}