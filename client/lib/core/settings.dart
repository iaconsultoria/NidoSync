/// Ajustes del cliente, guardados con `shared_preferences`.
///
/// Guarda las carpetas que el usuario quiere respaldar, la hora de la copia
/// diaria, si la copia automática está activada y las exclusiones propias que
/// añada el usuario (además de las exclusiones por defecto del escáner).
library;

import 'package:shared_preferences/shared_preferences.dart';

class Settings {
  static const _kFolders = 'nidosync.folders';
  static const _kHour = 'nidosync.schedule.hour';
  static const _kMinute = 'nidosync.schedule.minute';
  static const _kAuto = 'nidosync.auto';
  static const _kExclusions = 'nidosync.exclusions';
  static const _kLastRunIso = 'nidosync.lastRun.iso';
  static const _kLastRunOk = 'nidosync.lastRun.ok';
  static const _kLastRunMsg = 'nidosync.lastRun.msg';

  final SharedPreferences _prefs;
  Settings(this._prefs);

  static Future<Settings> load() async =>
      Settings(await SharedPreferences.getInstance());

  // --- Carpetas a respaldar (rutas absolutas) ---
  List<String> get folders => _prefs.getStringList(_kFolders) ?? const [];

  Future<void> setFolders(List<String> folders) async {
    // Quitamos duplicados conservando el orden.
    final seen = <String>{};
    final unique = <String>[];
    for (final f in folders) {
      if (seen.add(f)) unique.add(f);
    }
    await _prefs.setStringList(_kFolders, unique);
  }

  Future<void> addFolder(String path) async {
    final list = List<String>.from(folders);
    if (!list.contains(path)) {
      list.add(path);
      await setFolders(list);
    }
  }

  Future<void> removeFolder(String path) async {
    final list = List<String>.from(folders)..remove(path);
    await setFolders(list);
  }

  // --- Hora de la copia diaria (por defecto 14:00) ---
  int get scheduleHour => _prefs.getInt(_kHour) ?? 14;
  int get scheduleMinute => _prefs.getInt(_kMinute) ?? 0;

  Future<void> setSchedule(int hour, int minute) async {
    await _prefs.setInt(_kHour, hour.clamp(0, 23));
    await _prefs.setInt(_kMinute, minute.clamp(0, 59));
  }

  // --- Copia automática activada ---
  bool get autoEnabled => _prefs.getBool(_kAuto) ?? true;
  Future<void> setAutoEnabled(bool value) async =>
      _prefs.setBool(_kAuto, value);

  // --- Exclusiones propias del usuario (patrones adicionales) ---
  List<String> get userExclusions =>
      _prefs.getStringList(_kExclusions) ?? const [];
  Future<void> setUserExclusions(List<String> patterns) async =>
      _prefs.setStringList(_kExclusions, patterns);

  // --- Resumen de la última ejecución (para mostrar en la pantalla de estado) ---
  String? get lastRunIso => _prefs.getString(_kLastRunIso);
  bool get lastRunOk => _prefs.getBool(_kLastRunOk) ?? true;
  String get lastRunMessage => _prefs.getString(_kLastRunMsg) ?? '';

  Future<void> setLastRun({
    required String iso,
    required bool ok,
    required String message,
  }) async {
    await _prefs.setString(_kLastRunIso, iso);
    await _prefs.setBool(_kLastRunOk, ok);
    await _prefs.setString(_kLastRunMsg, message);
  }
}
