/// Pequeñas ayudas de formato para la interfaz (fechas y tamaños), pensadas
/// para que el usuario las lea con naturalidad y en español.
library;

/// Formatea una fecha ISO-8601 como "d/m/aaaa a las HH:MM" en hora local.
/// Si no se puede interpretar, devuelve el texto original.
String formatDateTime(String iso) {
  final dt = DateTime.tryParse(iso);
  if (dt == null) return iso;
  final l = dt.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.day}/${l.month}/${l.year} a las ${two(l.hour)}:${two(l.minute)}';
}

/// Formatea una cantidad de bytes como "1,2 MB" (base 1024).
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final text = value >= 10
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1).replaceAll('.', ',');
  return '$text ${units[unit]}';
}
