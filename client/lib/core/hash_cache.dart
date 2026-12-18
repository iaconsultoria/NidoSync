/// Caché local de huellas SHA-256 de archivos.
///
/// Igual que la del servidor: la clave es la ruta absoluta y se guarda tamaño,
/// fecha de modificación y huella. Si el archivo cambió (otro tamaño o fecha),
/// se recalcula. Evita rehashear en cada copia los archivos que no cambiaron.
///
/// La caché se persiste en un archivo JSON cuyo `File` se inyecta (así es
/// testeable); la app lo ubica en su carpeta de soporte con `path_provider`.
library;

import 'dart:convert';
import 'dart:io';

import 'hashing.dart';

class HashCache {
  final File cacheFile;
  final Map<String, Map<String, dynamic>> _data = {};
  bool _loaded = false;
  bool _dirty = false;

  HashCache(this.cacheFile);

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await cacheFile.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        decoded.forEach((k, v) {
          if (v is Map) _data[k as String] = Map<String, dynamic>.from(v);
        });
      }
    } catch (_) {
      // No hay caché o está corrupta: empezamos vacía.
    }
  }

  /// Huella del archivo, usando la caché si sigue válida.
  Future<String> shaOf(File file) async {
    await _ensureLoaded();
    final key = file.absolute.path;
    final stat = await file.stat();
    final entry = _data[key];
    final mtime = stat.modified.microsecondsSinceEpoch;
    if (entry != null &&
        entry['size'] == stat.size &&
        entry['mtime'] == mtime) {
      return entry['sha256'] as String;
    }
    final digest = await sha256File(file);
    _data[key] = {'size': stat.size, 'mtime': mtime, 'sha256': digest};
    _dirty = true;
    return digest;
  }

  /// Guarda la caché en disco si hubo cambios.
  Future<void> flush() async {
    if (!_dirty) return;
    try {
      await cacheFile.parent.create(recursive: true);
      final tmp = File('${cacheFile.path}.tmp');
      await tmp.writeAsString(jsonEncode(_data), flush: true);
      await tmp.rename(cacheFile.path);
      _dirty = false;
    } catch (_) {
      // Si no se puede guardar la caché, no es crítico: se recalculará.
    }
  }
}
