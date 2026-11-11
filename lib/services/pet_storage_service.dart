import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/pet.dart';
import 'package:uuid/uuid.dart';
import 'supabase_config.dart';

class PetStorageService {
  static final _client = SupabaseConfig.client;
  static const String _localFileName = 'pawid_pets_local.json';

  // Nombre del bucket creado en Supabase Storage (debe ser público)
  static const String _storageBucket = 'mascotas-fotos';

  /// Genera el id (UUID) para una mascota nueva.
  static String newPetId() => const Uuid().v4();

  // ─── CONVERSIONES (app <-> base de datos) ────────────────────────────────

  /// App: dd/MM/yyyy  ->  Base de datos (igual que la web): yyyy-MM-dd
  static String _fechaParaNube(String fecha) {
    final t = fecha.trim();
    final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(t);
    if (m != null) return '${m[3]}-${m[2]}-${m[1]}';
    return t; // ya viene como yyyy-MM-dd, o vacío
  }

  /// Base de datos: yyyy-MM-dd  ->  App: dd/MM/yyyy.
  /// Los datos antiguos que ya estén en dd/MM/yyyy se dejan igual.
  static String _fechaParaApp(dynamic valor) {
    final t = (valor ?? '').toString().trim();
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(t);
    if (m != null) return '${m[3]}/${m[2]}/${m[1]}';
    return t;
  }

  static double? _aDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString().replaceAll(',', '.'));
  }

  static String? _textoONull(dynamic v) {
    final t = (v ?? '').toString().trim();
    return t.isEmpty ? null : t;
  }

  static List<String> _fotosDesdeNube(dynamic v) {
    if (v is List) {
      return v
          .map((e) => e.toString())
          .where((u) => u.startsWith('http'))
          .toList();
    }
    return const <String>[];
  }

  static bool _esUrl(String? s) => s != null && s.startsWith('http');

  // ─── STORAGE (fotos) ──────────────────────────────────────────────────────

  /// Sube una foto local al bucket de Supabase Storage y devuelve su URL pública.
  /// Si [localPath] ya es una URL (http/https), la devuelve sin volver a subir.
  /// Con [userId] usa la misma ruta que la web: usuario_id/marcaDeTiempo_idMascota.ext
  static Future<String?> uploadPetPhoto(
      String localPath,
      String petId, {
        String userId = '',
      }) async {
    try {
      if (localPath.startsWith('http://') || localPath.startsWith('https://')) {
        return localPath;
      }

      final file = File(localPath);
      if (!await file.exists()) return null;

      final bytes = await file.readAsBytes();
      final ext = localPath.split('.').last.toLowerCase();
      final carpeta = userId.isNotEmpty ? '$userId/' : '';
      // La marca de tiempo evita que se vea la foto vieja por caché al cambiarla.
      final storagePath =
          '$carpeta${DateTime.now().millisecondsSinceEpoch}_$petId.$ext';

      await _client.storage.from(_storageBucket).uploadBinary(
        storagePath,
        bytes,
        fileOptions: const FileOptions(upsert: true),
      );

      return _client.storage.from(_storageBucket).getPublicUrl(storagePath);
    } catch (e) {
      debugPrint('❌ Error al subir foto a Supabase Storage: $e');
      return null;
    }
  }

  // ─── SUPABASE ─────────────────────────────────────────────────────────────

  /// Carga mascotas del usuario desde Supabase
  static Future<List<Pet>> loadPetsFromCloud(String userId) async {
    try {
      final data = await _client
          .from('mascotas')
          .select()
          .eq('usuario_id', userId)
          .order('created_at', ascending: false);

      return (data as List).map((m) {
        final fotos = _fotosDesdeNube(m['fotos']);
        final fotoPath = _textoONull(m['foto_path']);
        return Pet(
          id: m['id'],
          name: m['nombre'],
          species: m['especie'],
          breed: m['raza'],
          birthDate: _fechaParaApp(m['fecha_nacimiento']),
          ownerName: m['dueno_nombre'],
          ownerPhone: m['dueno_telefono'],
          ownerEmail: '',
          // Si por algún motivo foto_path está vacío, usa la primera de `fotos`.
          photoPath: fotoPath ?? (fotos.isNotEmpty ? fotos.first : null),
          weightKg: _aDouble(m['peso_kg']),
          vaccines: _textoONull(m['vacunas']),
          description: _textoONull(m['descripcion']),
          fotos: fotos,
        );
      }).toList();
    } catch (e) {
      debugPrint('⚠️ No se pudieron cargar las mascotas de la nube: $e');
      return loadPetsLocal();
    }
  }

  /// Datos comunes de la mascota para enviar a Supabase.
  static Map<String, dynamic> _datosNube(Pet pet) => {
    'nombre': pet.name,
    'especie': pet.species,
    'raza': pet.breed,
    'fecha_nacimiento': _fechaParaNube(pet.birthDate),
    'dueno_nombre': pet.ownerName,
    'dueno_telefono': pet.ownerPhone,
    // Nunca se guarda una ruta local del teléfono en la nube.
    'foto_path': _esUrl(pet.photoPath) ? pet.photoPath! : '',
    'peso_kg': pet.weightKg,
    'vacunas': pet.vaccines,
    'descripcion': pet.description,
  };

  /// Agrega mascota en Supabase.
  static Future<void> addPetToCloud(Pet pet, String userId) async {
    await _client.from('mascotas').insert({
      'id': pet.id,
      'usuario_id': userId,
      ..._datosNube(pet),
      'fotos': pet.fotos,
    });
  }

  /// Actualiza mascota en Supabase
  static Future<void> updatePetInCloud(Pet pet) async {
    await _client.from('mascotas').update({
      ..._datosNube(pet),
      // Si no hay fotos cargadas no se toca la columna, para no borrar las
      // que se hayan subido desde la web.
      if (pet.fotos.isNotEmpty) 'fotos': pet.fotos,
    }).eq('id', pet.id);
  }

  /// Elimina mascota en Supabase
  static Future<void> deletePetFromCloud(String id) async {
    await _client.from('mascotas').delete().eq('id', id);
  }

  // ─── LOCAL (fallback sin internet) ───────────────────────────────────────

  static Future<File> _getLocalFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_localFileName');
  }

  static Future<List<Pet>> loadPetsLocal() async {
    try {
      final file = await _getLocalFile();
      if (!await file.exists()) return [];
      final content = await file.readAsString();
      if (content.isEmpty) return [];
      final List<dynamic> jsonList = jsonDecode(content);
      return jsonList.map((j) => Pet.fromJson(j)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> savePetsLocal(List<Pet> pets) async {
    final file = await _getLocalFile();
    await file.writeAsString(jsonEncode(pets.map((p) => p.toJson()).toList()));
  }

  // ─── MÉTODOS UNIFICADOS (usa Supabase + guarda local como backup) ─────────

  static Future<List<Pet>> loadPets({String userId = ''}) async {
    if (userId.isNotEmpty) {
      final pets = await loadPetsFromCloud(userId);
      await savePetsLocal(pets);
      return pets;
    }
    return loadPetsLocal();
  }

  static Future<void> addPet(Pet pet, {String userId = ''}) async {
    if (userId.isNotEmpty) {
      await addPetToCloud(pet, userId);
    }
    final pets = await loadPetsLocal();
    pets.add(pet);
    await savePetsLocal(pets);
  }

  static Future<void> updatePet(Pet pet, {String userId = ''}) async {
    if (userId.isNotEmpty) {
      await updatePetInCloud(pet);
    }
    final pets = await loadPetsLocal();
    final index = pets.indexWhere((p) => p.id == pet.id);
    if (index != -1) {
      pets[index] = pet;
      await savePetsLocal(pets);
    }
  }

  static Future<void> deletePet(String id, {String userId = ''}) async {
    if (userId.isNotEmpty) {
      await deletePetFromCloud(id);
    }
    final pets = await loadPetsLocal();
    pets.removeWhere((p) => p.id == id);
    await savePetsLocal(pets);
  }

  static Future<Pet?> getPetById(String id, {String userId = ''}) async {
    final pets = await loadPets(userId: userId);
    try {
      return pets.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }
}