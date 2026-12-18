import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nidosync_client/core/hashing.dart';

void main() {
  test('sha256Bytes coincide con el valor conocido de "abc"', () {
    // SHA-256("abc") es un valor estándar bien conocido.
    expect(
      sha256Bytes('abc'.codeUnits),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });

  test('sha256File coincide con sha256Bytes para el mismo contenido', () async {
    final tmp = await Directory.systemTemp.createTemp('nidosync_hash_');
    try {
      // Contenido mayor que un bloque (1 MiB) para ejercitar la lectura por trozos.
      final data = List<int>.generate(3 * kHashChunk + 123, (i) => i % 256);
      final file = File('${tmp.path}/grande.bin');
      await file.writeAsBytes(data, flush: true);

      final fromFile = await sha256File(file);
      final fromBytes = sha256Bytes(data);
      expect(fromFile, fromBytes);
    } finally {
      await tmp.delete(recursive: true);
    }
  });

  test('sha256File de archivo vacío', () async {
    final tmp = await Directory.systemTemp.createTemp('nidosync_hash_');
    try {
      final file = File('${tmp.path}/vacio.bin');
      await file.writeAsBytes(const [], flush: true);
      expect(
        await sha256File(file),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
    } finally {
      await tmp.delete(recursive: true);
    }
  });
}
