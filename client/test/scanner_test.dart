import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nidosync_client/core/scanner.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('nidosync_scan_');
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  Future<void> write(String relative, String content) async {
    final f = File(p.join(tmp.path, relative));
    await f.parent.create(recursive: true);
    await f.writeAsString(content);
  }

  test('incluye archivos normales con ruta relativa y prefijo de carpeta',
      () async {
    await write('a.txt', 'hola');
    await write(p.join('sub', 'b.txt'), 'mundo');

    final scanner = Scanner();
    final base = p.basename(tmp.path);
    final items = await scanner.scanFolder(tmp.path, base).toList();
    final paths = items.map((e) => e.relativePath).toSet();

    expect(paths, {'$base/a.txt', '$base/sub/b.txt'});
    expect(items.firstWhere((e) => e.relativePath.endsWith('a.txt')).size, 4);
  });

  test('excluye directorios de basura por defecto (.git, node_modules)',
      () async {
    await write('bueno.txt', 'x');
    await write(p.join('.git', 'config'), 'x');
    await write(p.join('node_modules', 'pkg', 'index.js'), 'x');

    final scanner = Scanner();
    final items = await scanner.scanFolder(tmp.path, 'C').toList();
    final paths = items.map((e) => e.relativePath).toList();

    expect(paths, ['C/bueno.txt']);
  });

  test('excluye archivos por patrón por defecto y del usuario', () async {
    await write('foto.jpg', 'x');
    await write('Thumbs.db', 'x');
    await write('borrador.tmp', 'x');
    await write('secreto.key', 'x');

    final scanner = Scanner(userExclusions: ['*.key']);
    final items = await scanner.scanFolder(tmp.path, 'C').toList();
    final paths = items.map((e) => e.relativePath).toSet();

    expect(paths, {'C/foto.jpg'});
  });

  test('prefijos únicos cuando dos carpetas comparten nombre', () {
    final prefixes = Scanner.prefixesFor([
      r'C:\Users\cpm\Documentos',
      r'D:\Respaldo\Documentos',
    ]);
    final values = prefixes.values.toList();
    expect(values.length, 2);
    expect(values.toSet().length, 2, reason: 'no deben colisionar');
    expect(values.first, 'Documentos');
    expect(values.last, 'Documentos-2');
  });
}
