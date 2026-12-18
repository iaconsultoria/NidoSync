/// Saneado de rutas (contrato compartido con el servidor).
///
/// La ruta que el equipo envía al servidor es SIEMPRE relativa a la carpeta
/// de ese equipo. Replica exactamente las reglas de
/// `server/nidosync_server/pathsafe.py`: se rechazan rutas absolutas, con
/// "..", con letra de unidad (C:), con byte nulo, o vacías. Los separadores de
/// Windows (`\`) se unifican a `/`.
library;

/// Error que se lanza cuando una ruta relativa es peligrosa o no permitida.
class UnsafePathError implements Exception {
  final String message;
  const UnsafePathError(this.message);
  @override
  String toString() => 'UnsafePathError: $message';
}

final RegExp _driveRe = RegExp(r'^[A-Za-z]:');

/// Valida y normaliza una ruta relativa, devolviendo sus partes seguras.
///
/// Equivalente a `_normalize_relative` del servidor.
List<String> normalizeRelativeParts(String relativePath) {
  final raw = relativePath;
  if (raw.trim().isEmpty) {
    throw const UnsafePathError('ruta vacía');
  }
  if (raw.contains('\x00')) {
    throw const UnsafePathError('la ruta contiene un byte nulo');
  }

  // Unificamos separadores de Windows a '/'.
  final unified = raw.replaceAll('\\', '/');

  if (unified.startsWith('/')) {
    throw const UnsafePathError('no se permiten rutas absolutas');
  }
  if (_driveRe.hasMatch(unified)) {
    throw const UnsafePathError('no se permiten rutas con letra de unidad');
  }

  final parts = <String>[];
  for (final part in unified.split('/')) {
    if (part.isEmpty || part == '.') {
      // Ignoramos partes vacías ('//') y '.' (directorio actual).
      continue;
    }
    if (part == '..') {
      throw const UnsafePathError("no se permite '..' en la ruta");
    }
    parts.add(part);
  }

  if (parts.isEmpty) {
    throw const UnsafePathError('la ruta no apunta a ningún archivo');
  }
  return parts;
}

/// Ruta relativa normalizada en forma de texto con separadores '/'.
String normalizeRelative(String relativePath) =>
    normalizeRelativeParts(relativePath).join('/');

/// Normaliza el nombre de un equipo para usarlo como carpeta.
///
/// Permite letras (incluidas acentuadas), números, guion, guion bajo y punto;
/// el resto se sustituye por guion. Evita nombres vacíos, '.', '..' y rutas.
/// Equivalente a `safe_device_name` del servidor.
String safeDeviceName(String name) {
  if (name.trim().isEmpty) {
    throw const UnsafePathError('nombre de equipo vacío');
  }
  // Igual que el \w (unicode) de Python: letras y números Unicode, guion bajo,
  // punto y guion. En Dart hay que pedir \p{L}\p{N} explícitamente porque \w
  // solo cubre ASCII aunque se active el modo unicode.
  var cleaned =
      name.trim().replaceAll(RegExp(r'[^\p{L}\p{N}_.-]+', unicode: true), '-');
  cleaned = _stripChars(cleaned, '-.');
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
    throw const UnsafePathError('nombre de equipo inválido');
  }
  return cleaned;
}

/// Quita del principio y del final cualquiera de los caracteres dados.
String _stripChars(String s, String chars) {
  var start = 0;
  var end = s.length;
  while (start < end && chars.contains(s[start])) {
    start++;
  }
  while (end > start && chars.contains(s[end - 1])) {
    end--;
  }
  return s.substring(start, end);
}
