import 'package:flutter_test/flutter_test.dart';
import 'package:nidosync_client/core/pathsafe.dart';

void main() {
  group('normalizeRelative', () {
    test('unifica separadores de Windows a /', () {
      expect(normalizeRelative(r'Fotos\2026\a.jpg'), 'Fotos/2026/a.jpg');
    });

    test('ignora . y partes vacías', () {
      expect(normalizeRelative('a/./b//c.txt'), 'a/b/c.txt');
    });

    test('rechaza ..', () {
      expect(() => normalizeRelative('a/../b'),
          throwsA(isA<UnsafePathError>()));
    });

    test('rechaza rutas absolutas', () {
      expect(() => normalizeRelative('/etc/passwd'),
          throwsA(isA<UnsafePathError>()));
    });

    test('rechaza letra de unidad', () {
      expect(() => normalizeRelative(r'C:\Windows\x'),
          throwsA(isA<UnsafePathError>()));
    });

    test('rechaza byte nulo', () {
      expect(() => normalizeRelative('a\x00b'),
          throwsA(isA<UnsafePathError>()));
    });

    test('rechaza vacío', () {
      expect(() => normalizeRelative('   '),
          throwsA(isA<UnsafePathError>()));
    });
  });

  group('safeDeviceName', () {
    test('mantiene letras, números, guion, guion bajo y punto', () {
      expect(safeDeviceName('Mi-PC_2.0'), 'Mi-PC_2.0');
    });

    test('sustituye el resto por guion y recorta', () {
      expect(safeDeviceName('  PC de César!!  '), 'PC-de-César');
    });

    test('admite acentos', () {
      expect(safeDeviceName('Ordenador-Niño'), 'Ordenador-Niño');
    });

    test('rechaza nombre vacío', () {
      expect(() => safeDeviceName('   '),
          throwsA(isA<UnsafePathError>()));
    });

    test('rechaza nombre que queda vacío tras limpiar', () {
      expect(() => safeDeviceName('...'),
          throwsA(isA<UnsafePathError>()));
    });
  });
}
