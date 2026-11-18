import 'package:flutter_test/flutter_test.dart';
import 'package:PawID/models/pet.dart';
import 'package:PawID/services/qr_data_service.dart';

void main() {
  final pet = Pet(
    id: '3f2b1c4d-1111-4222-8333-444455556666',
    name: 'Toby',
    species: 'Perro',
    breed: 'Mestizo',
    birthDate: '14/05/2020',
    ownerName: 'Ana Pérez',
    ownerPhone: '+56912345678',
    ownerEmail: 'ana@correo.cl',
  );

  group('QrDataService', () {
    test('el QR contiene solo el UUID de la mascota', () {
      final url = QrDataService.generateQrContent(pet);
      expect(Uri.parse(url).queryParameters.keys, ['id']);
      expect(url, contains(pet.id));
    });

    test('el QR no expone datos personales del dueño', () {
      final url = QrDataService.generateQrContent(pet);
      expect(url, isNot(contains('Ana')));
      expect(url, isNot(contains('56912345678')));
      expect(url, isNot(contains('correo')));
    });

    test('extraerId lee el UUID y rechaza QR ajenos', () {
      final url = QrDataService.generateQrContent(pet);
      expect(QrDataService.extraerId(url), pet.id);
      expect(QrDataService.extraerId('https://otro-sitio.cl/?id=123'), isNull);
      expect(QrDataService.extraerId('texto cualquiera'), isNull);
    });
  });
}
