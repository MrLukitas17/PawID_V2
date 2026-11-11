import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../models/pet.dart';
import '../services/pet_storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/paw_text_field.dart';

class AddPetScreen extends StatefulWidget {
  final Pet? pet;
  final String userId;
  final String defaultOwnerName;
  final String defaultOwnerPhone;

  const AddPetScreen({
    super.key,
    this.pet,
    this.userId = '',
    this.defaultOwnerName = '',
    this.defaultOwnerPhone = '',
  });

  @override
  State<AddPetScreen> createState() => _AddPetScreenState();
}

class _AddPetScreenState extends State<AddPetScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _breedController = TextEditingController();
  final _birthDateController = TextEditingController();
  final _weightController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _ownerNameController = TextEditingController();
  final _ownerPhoneController = TextEditingController();

  String _selectedSpecies = 'Perro';
  String _selectedVaccines = Pet.vaccinesUnknown;
  String? _photoPath;
  bool _isSaving = false;

  // Copia de las especies de la web; si una mascota tiene una especie antigua
  // que no está en la lista, se agrega para que el selector no falle.
  late final List<String> _species = List<String>.of(Pet.speciesOptions);

  // Especies que existían antes en la app y su equivalente actual.
  static const Map<String, String> _legacySpecies = {
    'Aves': 'Ave',
    'Reptiles': 'Reptil',
    'Peces': 'Pez',
    'Roedores': 'Otro',
  };

  bool get _isEditing => widget.pet != null;

  bool _isUrl(String path) =>
      path.startsWith('http://') || path.startsWith('https://');

  @override
  void initState() {
    super.initState();
    if (_isEditing) {
      final p = widget.pet!;
      _nameController.text = p.name;
      _breedController.text = p.breed;
      _birthDateController.text = p.birthDate;
      _weightController.text = p.weightInput;
      _descriptionController.text = p.description ?? '';
      _ownerNameController.text = p.ownerName;
      _ownerPhoneController.text = p.ownerPhone;
      _photoPath = p.photoPath;

      final species = _legacySpecies[p.species] ?? p.species;
      if (!_species.contains(species)) _species.add(species);
      _selectedSpecies = species;

      _selectedVaccines = Pet.vaccineOptions.contains(p.vaccines)
          ? p.vaccines!
          : Pet.vaccinesUnknown;
    } else {
      _ownerNameController.text = widget.defaultOwnerName;
      _ownerPhoneController.text = widget.defaultOwnerPhone;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _breedController.dispose();
    _birthDateController.dispose();
    _weightController.dispose();
    _descriptionController.dispose();
    _ownerNameController.dispose();
    _ownerPhoneController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 600,
      );
      if (picked != null && mounted) {
        setState(() => _photoPath = picked.path);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('No se pudo seleccionar imagen: $e'),
              backgroundColor: Colors.orange),
        );
      }
    }
  }

  Future<void> _pickDate() async {
    try {
      final now = DateTime.now();
      final picked = await showDatePicker(
        context: context,
        initialDate: now.subtract(const Duration(days: 365)),
        firstDate: DateTime(2000),
        lastDate: now,
        builder: (context, child) => Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.primary,
              onPrimary: AppColors.white,
              surface: AppColors.background,
            ),
          ),
          child: child!,
        ),
      );
      if (picked != null && mounted) {
        setState(() {
          _birthDateController.text =
          '${picked.day.toString().padLeft(2, '0')}/'
              '${picked.month.toString().padLeft(2, '0')}/'
              '${picked.year}';
        });
      }
    } catch (_) {}
  }

  /// Convierte el texto del peso (acepta coma o punto) en número, o null.
  double? _parseWeight() {
    final raw = _weightController.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return null;
    final value = double.tryParse(raw);
    if (value == null) return null;
    return double.parse(value.toStringAsFixed(2));
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);

    try {
      // Mascota nueva: el id (UUID) se genera aquí. Al editar se conserva.
      final petId =
      _isEditing ? widget.pet!.id : PetStorageService.newPetId();

      // ── Foto de identificación ───────────────────────────────────────
      // Si se eligió una foto nueva (ruta local), se sube a Supabase Storage
      // con la misma ruta que usa la web. Si la subida falla se cancela el
      // guardado: así nunca queda una ruta del teléfono guardada en la nube.
      String? finalPhotoUrl = _photoPath;
      List<String> fotos = widget.pet?.fotos ?? const <String>[];

      final photoChanged = _photoPath != null && !_isUrl(_photoPath!);
      if (photoChanged) {
        final uploadedUrl = await PetStorageService.uploadPetPhoto(
          _photoPath!,
          petId,
          userId: widget.userId,
        );
        if (uploadedUrl == null) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                    'No se pudo subir la foto. Revisa tu conexión e inténtalo de nuevo.'),
                backgroundColor: Colors.redAccent,
              ),
            );
          }
          return;
        }
        finalPhotoUrl = uploadedUrl;

        // La web guarda todas las fotos en `fotos` y la primera como foto de
        // perfil. Aquí se reemplaza solo la primera y se conservan las demás.
        fotos = fotos.isEmpty
            ? [uploadedUrl]
            : [uploadedUrl, ...fotos.skip(1)];
      }

      final description = _descriptionController.text.trim();

      final pet = Pet(
        id: petId,
        name: _nameController.text.trim(),
        species: _selectedSpecies,
        breed: _breedController.text.trim(),
        birthDate: _birthDateController.text.trim(),
        ownerName: _ownerNameController.text.trim(),
        ownerPhone: _ownerPhoneController.text.trim(),
        ownerEmail: '',
        photoPath: finalPhotoUrl,
        weightKg: _parseWeight(),
        vaccines: _selectedVaccines == Pet.vaccinesUnknown
            ? null
            : _selectedVaccines,
        description: description.isEmpty ? null : description,
        fotos: fotos,
      );

      if (_isEditing) {
        await PetStorageService.updatePet(pet, userId: widget.userId);
      } else {
        await PetStorageService.addPet(pet, userId: widget.userId);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(children: [
              Icon(Icons.check_circle, color: Colors.white),
              SizedBox(width: 10),
              Text('Mascota guardada exitosamente'),
            ]),
            backgroundColor: Color(0xFF00A3A3),
            duration: Duration(seconds: 1),
          ),
        );
        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted) Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error al guardar: $e'),
              backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // ─── UI ───────────────────────────────────────────────────────────────────

  InputDecoration _underlineDecoration(String label,
      {String? hint, String? suffix}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
      labelStyle: const TextStyle(color: Color(0xFF007777)),
      enabledBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: Color(0xFF00A3A3), width: 1.5)),
      focusedBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: Color(0xFF007777), width: 2)),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          _isEditing ? 'Editar Mascota' : 'Nueva Mascota',
          style: const TextStyle(
              color: Color(0xFF007777),
              fontWeight: FontWeight.w700,
              fontSize: 20),
        ),
        iconTheme: const IconThemeData(color: Color(0xFF007777)),
      ),
      body: SizedBox(
        width: double.infinity,
        height: MediaQuery.of(context).size.height,
        child: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                'assets/images/agregar_mascota.png',
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorBuilder: (_, __, ___) => Container(
                  color: const Color(0xFFE0F7FA),
                ),
              ),
            ),
            SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + bottomPadding),
                child: Column(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.96),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.08),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Center(child: _buildPhotoSelector()),
                            const SizedBox(height: 6),
                            const Center(
                              child: Text(
                                  'Foto para identificar a tu mascota (opcional)',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textLight)),
                            ),
                            const SizedBox(height: 20),

                            _sectionTitle('Datos de la Mascota'),
                            const SizedBox(height: 12),

                            // Nombre
                            TextFormField(
                              controller: _nameController,
                              style: const TextStyle(
                                  color: AppColors.textDark, fontSize: 14),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'[a-zA-ZáéíóúÁÉÍÓÚñÑ\s]')),
                                LengthLimitingTextInputFormatter(50),
                              ],
                              decoration: _underlineDecoration('Nombre *',
                                  hint: 'Ej: Luna'),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) {
                                  return 'Campo requerido';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),

                            // Especie
                            _buildSpeciesDropdown(),
                            const SizedBox(height: 16),

                            // Raza
                            TextFormField(
                              controller: _breedController,
                              style: const TextStyle(
                                  color: AppColors.textDark, fontSize: 14),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'[a-zA-ZáéíóúÁÉÍÓÚñÑ\s]')),
                                LengthLimitingTextInputFormatter(50),
                              ],
                              decoration: _underlineDecoration('Raza *',
                                  hint: 'Ej: Mestizo'),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) {
                                  return 'Campo requerido';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),

                            // Fecha de nacimiento
                            GestureDetector(
                              onTap: _pickDate,
                              child: AbsorbPointer(
                                child: PawTextField(
                                  label: 'Fecha de Nacimiento (opcional)',
                                  hint: 'Toca para seleccionar',
                                  controller: _birthDateController,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Peso (opcional)
                            TextFormField(
                              controller: _weightController,
                              style: const TextStyle(
                                  color: AppColors.textDark, fontSize: 14),
                              keyboardType: const TextInputType.numberWithOptions(
                                  decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'[0-9.,]')),
                                LengthLimitingTextInputFormatter(6),
                              ],
                              decoration: _underlineDecoration(
                                  'Peso en kg (opcional)',
                                  hint: 'Ej: 8.5',
                                  suffix: 'kg'),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) return null;
                                final n = double.tryParse(
                                    v.trim().replaceAll(',', '.'));
                                if (n == null) return 'Ingresa un número válido';
                                if (n <= 0) return 'Debe ser mayor a 0';
                                if (n > 200) return 'Máximo 200 kg';
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),

                            // Vacunas al día (opcional)
                            _buildVaccinesDropdown(),
                            const SizedBox(height: 16),

                            // Descripción (opcional)
                            TextFormField(
                              controller: _descriptionController,
                              style: const TextStyle(
                                  color: AppColors.textDark, fontSize: 14),
                              keyboardType: TextInputType.multiline,
                              textCapitalization: TextCapitalization.sentences,
                              minLines: 3,
                              maxLines: 5,
                              maxLength: 500,
                              decoration: _underlineDecoration(
                                'Descripción / observaciones (opcional)',
                                hint:
                                'Ej: Es tranquila, se lleva bien con otros animales y necesita alimento especial.',
                              ),
                            ),

                            const SizedBox(height: 24),

                            _sectionTitle('Datos del Dueño'),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Icon(Icons.lock_outline,
                                    size: 13,
                                    color: const Color(0xFF007777)
                                        .withOpacity(0.6)),
                                const SizedBox(width: 5),
                                const Text('Editables desde Configuración',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textLight)),
                              ],
                            ),
                            const SizedBox(height: 12),

                            _readOnlyField(
                              label: 'Nombre del dueño',
                              value: _ownerNameController.text,
                              icon: Icons.person_outline,
                            ),
                            const SizedBox(height: 16),

                            _readOnlyPhoneField(
                                value: _ownerPhoneController.text),

                            const SizedBox(height: 28),

                            _isSaving
                                ? const Center(
                              child: Column(children: [
                                CircularProgressIndicator(
                                    color: Color(0xFF007777)),
                                SizedBox(height: 8),
                                Text('Guardando...',
                                    style: TextStyle(
                                        color: AppColors.textMedium)),
                              ]),
                            )
                                : SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: ElevatedButton(
                                onPressed: _save,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor:
                                  const Color(0xFF007777),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                      borderRadius:
                                      BorderRadius.circular(26)),
                                  elevation: 0,
                                ),
                                child: Text(
                                  _isEditing
                                      ? 'GUARDAR CAMBIOS'
                                      : 'AGREGAR MASCOTA',
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.2),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _readOnlyField(
      {required String label,
        required String value,
        required IconData icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF007777).withOpacity(0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF007777).withOpacity(0.2)),
      ),
      child: Row(
        children: [
          Icon(icon,
              size: 18, color: const Color(0xFF007777).withOpacity(0.7)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textLight)),
                const SizedBox(height: 2),
                Text(
                  value.isNotEmpty ? value : '—',
                  style: TextStyle(
                      fontSize: 14,
                      color: value.isNotEmpty
                          ? AppColors.textDark
                          : AppColors.textLight),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _readOnlyPhoneField({required String value}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF007777).withOpacity(0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF007777).withOpacity(0.2)),
      ),
      child: Row(
        children: [
          const Text('+56',
              style: TextStyle(
                  color: Color(0xFF007777),
                  fontWeight: FontWeight.w600,
                  fontSize: 14)),
          const SizedBox(width: 8),
          Container(width: 1, height: 20, color: AppColors.inputUnderline),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Teléfono',
                    style: TextStyle(fontSize: 11, color: AppColors.textLight)),
                const SizedBox(height: 2),
                Text(
                  value.isNotEmpty ? value : '—',
                  style: TextStyle(
                      fontSize: 14,
                      color: value.isNotEmpty
                          ? AppColors.textDark
                          : AppColors.textLight),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoSelector() {
    return GestureDetector(
      onTap: _pickImage,
      child: Stack(
        children: [
          Container(
            width: 100,
            height: 100,
            decoration: BoxDecoration(
              color: const Color(0xFF007777).withOpacity(0.1),
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF007777), width: 2),
            ),
            clipBehavior: Clip.antiAlias,
            child: _buildPhotoPreview(),
          ),
          Positioned(
            bottom: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(
                  color: Color(0xFF007777), shape: BoxShape.circle),
              child:
              const Icon(Icons.camera_alt, size: 16, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  // Muestra la foto seleccionada tanto si es una ruta local (foto recién
  // elegida, aún no subida) como si ya es una URL de Supabase (mascota
  // existente que se está editando).
  Widget _buildPhotoPreview() {
    if (_photoPath == null) {
      return const Icon(Icons.pets, size: 44, color: Color(0xFF007777));
    }
    if (_isUrl(_photoPath!)) {
      return Image.network(
        _photoPath!,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) =>
        const Icon(Icons.pets, size: 44, color: Color(0xFF007777)),
      );
    }
    return Image.file(
      File(_photoPath!),
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) =>
      const Icon(Icons.pets, size: 44, color: Color(0xFF007777)),
    );
  }

  Widget _buildSpeciesDropdown() {
    return DropdownButtonFormField<String>(
      value: _selectedSpecies,
      isExpanded: true,
      decoration: _underlineDecoration('Especie *'),
      dropdownColor: const Color(0xFFF5F5F0),
      style: const TextStyle(color: AppColors.textDark, fontSize: 14),
      items: _species
          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
          .toList(),
      onChanged: (v) => setState(() => _selectedSpecies = v!),
    );
  }

  Widget _buildVaccinesDropdown() {
    return DropdownButtonFormField<String>(
      value: _selectedVaccines,
      isExpanded: true,
      decoration: _underlineDecoration('Vacunas al día (opcional)'),
      dropdownColor: const Color(0xFFF5F5F0),
      style: const TextStyle(color: AppColors.textDark, fontSize: 14),
      items: Pet.vaccineOptions
          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
          .toList(),
      onChanged: (v) => setState(() => _selectedVaccines = v!),
    );
  }

  Widget _sectionTitle(String title) {
    return Text(title,
        style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: Color(0xFF007777)));
  }
}