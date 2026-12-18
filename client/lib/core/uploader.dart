/// Orquesta una sesión de copia: para cada archivo, pregunta al servidor si
/// hay que subirlo y lo sube por trozos de forma reanudable.
///
/// Garantías (apoyadas en el servidor):
///  - No vuelve a subir lo que ya está (misma huella → "skip").
///  - Reanuda desde el byte que indica el servidor (subidas cortadas).
///  - Si la huella no coincide al finalizar (HTTP 409), reintenta desde cero.
///  - Antes de empezar comprueba que estamos "en casa"; si no, no sube nada.
library;

import 'dart:async';
import 'dart:typed_data';

import 'api_client.dart';
import 'hash_cache.dart';
import 'hashing.dart';
import 'models.dart';
import 'scanner.dart';

/// Permite cancelar una sesión de copia en curso.
class CancelToken {
  bool _cancelled = false;
  void cancel() => _cancelled = true;
  bool get isCancelled => _cancelled;
}

class CancelledException implements Exception {
  const CancelledException();
}

/// Progreso de la sesión de copia (para la interfaz).
class UploadProgress {
  final int filesSeen;
  final int filesUploaded;
  final int filesSkipped;
  final int filesFailed;
  final int bytesUploaded;
  final String? currentFile;
  const UploadProgress({
    this.filesSeen = 0,
    this.filesUploaded = 0,
    this.filesSkipped = 0,
    this.filesFailed = 0,
    this.bytesUploaded = 0,
    this.currentFile,
  });
}

class Uploader {
  final UploadApi api;
  final HashCache? hashCache;

  /// Tamaño del trozo de subida (por defecto 4 MiB).
  final int chunkSize;

  Uploader(this.api, {this.hashCache, this.chunkSize = 4 * 1024 * 1024});

  /// Ejecuta la copia de todos los elementos del escáner.
  ///
  /// Devuelve un resumen para registrar en el servidor (`/report`). No lanza
  /// por fallos de archivos sueltos (los cuenta como fallidos); sí propaga
  /// [CancelledException] si se cancela.
  Future<UploadReport> run(
    Stream<ScanItem> items, {
    void Function(UploadProgress)? onProgress,
    CancelToken? cancel,
  }) async {
    var seen = 0;
    var uploaded = 0;
    var skipped = 0;
    var failed = 0;
    var bytes = 0;

    void emit(String? current) {
      onProgress?.call(UploadProgress(
        filesSeen: seen,
        filesUploaded: uploaded,
        filesSkipped: skipped,
        filesFailed: failed,
        bytesUploaded: bytes,
        currentFile: current,
      ));
    }

    try {
      await for (final item in items) {
        if (cancel?.isCancelled ?? false) {
          throw const CancelledException();
        }
        seen++;
        emit(item.relativePath);
        try {
          final result = await _uploadOne(item, cancel);
          if (result.skipped) {
            skipped++;
          } else {
            uploaded++;
            bytes += item.size;
          }
        } on CancelledException {
          rethrow;
        } catch (_) {
          // Un archivo que falla no aborta toda la copia.
          failed++;
        }
        emit(item.relativePath);
      }
    } finally {
      await hashCache?.flush();
    }

    final ok = failed == 0;
    final message = ok
        ? 'Copia completada: $uploaded subidos, $skipped sin cambios.'
        : 'Copia con incidencias: $uploaded subidos, $skipped sin cambios, '
            '$failed con error.';
    return UploadReport(
      filesUploaded: uploaded,
      filesSkipped: skipped,
      bytesUploaded: bytes,
      ok: ok,
      message: message,
    );
  }

  Future<_OneResult> _uploadOne(ScanItem item, CancelToken? cancel) async {
    // Reintenta una vez si la huella no coincide al finalizar (el archivo pudo
    // cambiar entre el cálculo y la subida).
    for (var attempt = 0; attempt < 2; attempt++) {
      final sha = await _shaOf(item);
      final check =
          await api.check(path: item.relativePath, sha256: sha, size: item.size);
      if (!check.shouldUpload) {
        return const _OneResult(skipped: true);
      }
      try {
        await _sendFile(item, sha, check.offset, cancel);
        return const _OneResult(skipped: false);
      } on HashMismatchException {
        // La caché podría tener una huella obsoleta: forzamos recálculo.
        if (attempt == 0) continue;
        rethrow;
      }
    }
    return const _OneResult(skipped: false);
  }

  Future<void> _sendFile(
    ScanItem item,
    String sha,
    int serverOffset,
    CancelToken? cancel,
  ) async {
    final total = item.size;
    var offset = serverOffset;
    // Si el servidor dice tener más bytes de los que tiene el archivo, el
    // temporal es inconsistente: reiniciamos desde cero.
    if (offset > total) offset = 0;

    final raf = await item.file.open();
    try {
      await raf.setPosition(offset);
      while (true) {
        if (cancel?.isCancelled ?? false) {
          throw const CancelledException();
        }
        final remaining = total - offset;
        final toRead = remaining < chunkSize ? remaining : chunkSize;
        final List<int> chunk =
            toRead > 0 ? await raf.read(toRead) : Uint8List(0);
        final res = await api.uploadChunk(
          path: item.relativePath,
          sha256: sha,
          offset: offset,
          total: total,
          bytes: chunk,
        );
        offset = res.received;
        if (res.complete) return;
        if (await raf.position() != offset) {
          await raf.setPosition(offset);
        }
      }
    } finally {
      await raf.close();
    }
  }

  Future<String> _shaOf(ScanItem item) async {
    final cache = hashCache;
    if (cache != null) return cache.shaOf(item.file);
    return sha256File(item.file);
  }
}

class _OneResult {
  final bool skipped;
  const _OneResult({required this.skipped});
}
