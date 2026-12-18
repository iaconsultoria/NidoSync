import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nidosync_client/core/api_client.dart';
import 'package:nidosync_client/core/hashing.dart';
import 'package:nidosync_client/core/models.dart';
import 'package:nidosync_client/core/scanner.dart';
import 'package:nidosync_client/core/uploader.dart';

/// Servidor falso que reproduce la semántica de `storage.py`:
/// acumula bytes en un temporal por huella (reanudable) y, al completarse,
/// verifica que la huella del contenido coincide antes de "guardar".
class FakeServer implements UploadApi {
  final Map<String, List<int>> temp = {}; // sha -> bytes recibidos
  final Map<String, String> stored = {}; // path -> sha guardado
  final Map<String, List<int>> storedBytes = {}; // path -> contenido
  int bytesWritten = 0; // total de bytes efectivamente enviados
  bool failFinalizeOnce = false;

  @override
  Future<CheckResult> check({
    required String path,
    required String sha256,
    required int size,
  }) async {
    if (stored[path] == sha256) {
      return const CheckResult(action: 'skip', reason: 'present', offset: 0);
    }
    final offset = temp[sha256]?.length ?? 0;
    final reason = stored.containsKey(path) ? 'changed' : 'absent';
    return CheckResult(action: 'upload', reason: reason, offset: offset);
  }

  @override
  Future<UploadResult> uploadChunk({
    required String path,
    required String sha256,
    required int offset,
    required int total,
    required List<int> bytes,
  }) async {
    final cur = temp[sha256] ?? <int>[];
    if (offset > cur.length) {
      throw const ApiException('hueco en la subida', statusCode: 400);
    }
    bytesWritten += bytes.length;
    final buf = <int>[...cur.sublist(0, offset), ...bytes];
    temp[sha256] = buf;
    final received = buf.length;
    if (received < total) {
      return UploadResult(status: 'partial', received: received, complete: false);
    }
    if (failFinalizeOnce) {
      failFinalizeOnce = false;
      temp.remove(sha256);
      throw const HashMismatchException('la huella no coincide');
    }
    final real = sha256Bytes(buf);
    if (real != sha256) {
      temp.remove(sha256);
      throw const HashMismatchException('la huella no coincide');
    }
    final existed = stored[path];
    stored[path] = sha256;
    storedBytes[path] = buf;
    temp.remove(sha256);
    return UploadResult(
      status: existed == sha256 ? 'unchanged' : 'stored',
      received: received,
      complete: true,
    );
  }
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('nidosync_up_');
  });
  tearDown(() async => tmp.delete(recursive: true));

  Future<ScanItem> item(String name, List<int> bytes) async {
    final f = File('${tmp.path}/$name');
    await f.writeAsBytes(bytes, flush: true);
    return ScanItem(file: f, relativePath: 'C/$name', size: bytes.length);
  }

  Stream<ScanItem> one(ScanItem it) => Stream.fromIterable([it]);

  test('sube un archivo multi-trozo y el contenido llega íntegro', () async {
    final data = List<int>.generate(25, (i) => i);
    final it = await item('f.bin', data);
    final server = FakeServer();
    final up = Uploader(server, chunkSize: 10);

    final report = await up.run(one(it));

    expect(report.ok, isTrue);
    expect(report.filesUploaded, 1);
    expect(report.filesSkipped, 0);
    expect(server.storedBytes['C/f.bin'], data);
    expect(report.bytesUploaded, 25);
  });

  test('salta el archivo si el servidor ya lo tiene (misma huella)', () async {
    final data = [1, 2, 3, 4];
    final it = await item('f.bin', data);
    final server = FakeServer()..stored['C/f.bin'] = sha256Bytes(data);
    final up = Uploader(server, chunkSize: 10);

    final report = await up.run(one(it));

    expect(report.filesSkipped, 1);
    expect(report.filesUploaded, 0);
  });

  test('reanuda desde el offset que indica el servidor', () async {
    final data = List<int>.generate(25, (i) => i);
    final it = await item('f.bin', data);
    final sha = sha256Bytes(data);
    final server = FakeServer()..temp[sha] = data.sublist(0, 10); // ya tiene 10
    final up = Uploader(server, chunkSize: 10);

    final report = await up.run(one(it));

    expect(report.ok, isTrue);
    expect(server.storedBytes['C/f.bin'], data);
    // Solo debería haber enviado los 15 bytes que faltaban.
    expect(server.bytesWritten, 15);
  });

  test('archivo vacío se completa correctamente', () async {
    final it = await item('vacio.bin', const []);
    final server = FakeServer();
    final up = Uploader(server, chunkSize: 10);

    final report = await up.run(one(it));

    expect(report.filesUploaded, 1);
    expect(server.storedBytes['C/vacio.bin'], isEmpty);
  });

  test('reintenta desde cero si la huella no coincide al finalizar (409)',
      () async {
    final data = List<int>.generate(12, (i) => i);
    final it = await item('f.bin', data);
    final server = FakeServer()..failFinalizeOnce = true;
    final up = Uploader(server, chunkSize: 100);

    final report = await up.run(one(it));

    expect(report.ok, isTrue);
    expect(report.filesUploaded, 1);
    expect(server.storedBytes['C/f.bin'], data);
  });

  test('un archivo que falla no aborta la copia del resto', () async {
    final good = await item('bueno.bin', [1, 2, 3]);
    final missing = ScanItem(
      file: File('${tmp.path}/no-existe.bin'),
      relativePath: 'C/no-existe.bin',
      size: 10,
    );
    final server = FakeServer();
    final up = Uploader(server, chunkSize: 10);

    final report = await up.run(Stream.fromIterable([good, missing]));

    expect(report.filesUploaded, 1);
    expect(report.ok, isFalse);
    expect(server.storedBytes.containsKey('C/bueno.bin'), isTrue);
  });

  test('se puede cancelar la copia', () async {
    final a = await item('a.bin', [1, 2, 3]);
    final b = await item('b.bin', [4, 5, 6]);
    final server = FakeServer();
    final up = Uploader(server, chunkSize: 10);
    final cancel = CancelToken()..cancel();

    expect(
      () => up.run(Stream.fromIterable([a, b]), cancel: cancel),
      throwsA(isA<CancelledException>()),
    );
  });
}
