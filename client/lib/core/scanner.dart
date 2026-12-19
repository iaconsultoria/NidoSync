/// Escáner de carpetas: decide qué archivos entran en la copia.
///
/// Recorre cada carpeta elegida por el usuario y produce, por cada archivo,
/// su ruta RELATIVA (con separadores '/') tal como se enviará al servidor.
/// Cada carpeta recibe un prefijo único y legible (su nombre), de modo que dos
/// carpetas distintas nunca se mezclen en el servidor. Las exclusiones (por
/// defecto + las del usuario) saltan archivos y directorios de "basura".
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'pathsafe.dart';

/// Directorios que se saltan por completo (comparando el nombre, sin importar
/// mayúsculas). Son carpetas de sistema, control de versiones o caché.
const Set<String> kDefaultExcludedDirs = {
  '.git',
  '.svn',
  '.hg',
  '.nidosync',
  'node_modules',
  '__pycache__',
  r'$RECYCLE.BIN',
  'System Volume Information',
};

/// Patrones (glob) de archivos que se excluyen por defecto.
const List<String> kDefaultExcludedGlobs = [
  'Thumbs.db',
  'desktop.ini',
  '.DS_Store',
  '*.tmp',
  '*.temp',
  '*.part',
  '*.crdownload',
  r'~$*', // archivos temporales de Office
];

/// Un archivo seleccionado para la copia.
class ScanItem {
  final File file;

  /// Ruta relativa (posix) que se enviará al servidor, ya saneada.
  final String relativePath;

  /// Tamaño en bytes.
  final int size;

  const ScanItem({
    required this.file,
    required this.relativePath,
    required this.size,
  });
}

/// Convierte un glob sencillo (con '*' y '?') en una expresión regular.
RegExp _globToRegExp(String glob) {
  final sb = StringBuffer('^');
  for (final ch in glob.split('')) {
    switch (ch) {
      case '*':
        sb.write('.*');
        break;
      case '?':
        sb.write('.');
        break;
      default:
        sb.write(RegExp.escape(ch));
    }
  }
  sb.write(r'$');
  return RegExp(sb.toString(), caseSensitive: false);
}

class Scanner {
  final Set<String> excludedDirs;
  final List<RegExp> excludedFileGlobs;

  Scanner({
    List<String> userExclusions = const [],
    Set<String>? excludedDirs,
  })  : excludedDirs = {
          ...kDefaultExcludedDirs,
          ...?excludedDirs,
        },
        excludedFileGlobs = [
          ...kDefaultExcludedGlobs.map(_globToRegExp),
          ...userExclusions.map(_globToRegExp),
        ];

  bool _isDirExcluded(String name) => excludedDirs
      .any((d) => d.toLowerCase() == name.toLowerCase());

  bool _isFileExcluded(String name) =>
      excludedFileGlobs.any((re) => re.hasMatch(name));

  /// Último segmento de una ruta, admitiendo separadores de Windows (`\`) y
  /// POSIX (`/`) con independencia del sistema donde se ejecute. No usamos
  /// `p.basename`, que parte según la plataforma (en Linux no reconoce `\`),
  /// para que el prefijo de una carpeta Windows sea estable en cualquier lado.
  static String _lastSegment(String path) {
    final parts = path
        .replaceAll('\\', '/')
        .split('/')
        .where((s) => s.isNotEmpty && s != '.')
        .toList();
    return parts.isEmpty ? '' : parts.last;
  }

  /// Calcula un prefijo único y seguro por cada carpeta (su nombre; si dos
  /// carpetas comparten nombre, se añade un sufijo numérico).
  static Map<String, String> prefixesFor(List<String> folders) {
    final result = <String, String>{};
    final used = <String>{};
    for (final folder in folders) {
      // Raíz de unidad ("C:\\") → safeDeviceName deja la letra ("C");
      // ruta vacía o "/" → base vacía → cae al 'carpeta' de reserva.
      final base = _lastSegment(folder);
      String prefix;
      try {
        prefix = safeDeviceName(base);
      } catch (_) {
        prefix = 'carpeta';
      }
      var candidate = prefix;
      var n = 2;
      while (used.contains(candidate.toLowerCase())) {
        candidate = '$prefix-$n';
        n++;
      }
      used.add(candidate.toLowerCase());
      result[folder] = candidate;
    }
    return result;
  }

  /// Recorre una carpeta y emite sus archivos no excluidos.
  ///
  /// La recursión es manual (no `Directory.list(recursive:true)`) para poder
  /// saltar directorios excluidos y sobrevivir a carpetas sin permisos.
  Stream<ScanItem> scanFolder(String folderPath, String prefix) async* {
    final root = Directory(folderPath);
    if (!await root.exists()) return;

    final stack = <Directory>[root];
    while (stack.isNotEmpty) {
      final dir = stack.removeLast();
      final List<FileSystemEntity> entries;
      try {
        entries = await dir.list(followLinks: false).toList();
      } on FileSystemException {
        // Carpeta sin permisos u otro problema: la saltamos sin abortar todo.
        continue;
      }
      for (final entity in entries) {
        final name = p.basename(entity.path);
        if (entity is Directory) {
          if (_isDirExcluded(name)) continue;
          stack.add(entity);
        } else if (entity is File) {
          if (_isFileExcluded(name)) continue;
          final int size;
          try {
            size = await entity.length();
          } on FileSystemException {
            continue; // archivo ilegible: lo saltamos.
          }
          final rel = p.relative(entity.path, from: folderPath);
          final relPosix = p.split(rel).join('/');
          final String relativePath;
          try {
            relativePath = normalizeRelative('$prefix/$relPosix');
          } on UnsafePathError {
            continue; // nombre raro que no pasa el saneado: lo saltamos.
          }
          yield ScanItem(
            file: entity,
            relativePath: relativePath,
            size: size,
          );
        }
      }
    }
  }

  /// Recorre todas las carpetas configuradas.
  Stream<ScanItem> scanAll(List<String> folders) async* {
    final prefixes = prefixesFor(folders);
    for (final folder in folders) {
      yield* scanFolder(folder, prefixes[folder]!);
    }
  }
}
