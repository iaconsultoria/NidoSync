/// Horario diario de copia (para la app de escritorio).
///
/// Mientras la app vive (en la bandeja), un temporizador comprueba cada minuto
/// si toca hacer la copia del día. La DECISIÓN está en [shouldRunBackup], una
/// función pura y fácil de probar; la clase [DailyScheduler] solo la conecta a
/// un `Timer` y al estado de la app.
///
/// Reglas:
///  - Solo si la copia automática está activada.
///  - A partir de la hora configurada, si hoy aún no ha habido una copia
///    correcta.
///  - Si falla (p. ej. no estás en casa), reintenta cada [retryInterval], sin
///    machacar: no vuelve a intentarlo hasta que pase ese rato.
library;

import 'dart:async';

import '../app_state.dart';

/// ¿Debe lanzarse ahora una copia automática? Función pura (sin red ni reloj
/// propio) para poder probar todos los casos.
bool shouldRunBackup({
  required bool autoEnabled,
  required bool isBackingUp,
  required int scheduleHour,
  required int scheduleMinute,
  required String? lastRunIso,
  required bool lastRunOk,
  required DateTime now,
  required DateTime? lastAttempt,
  Duration retryInterval = const Duration(minutes: 15),
}) {
  if (!autoEnabled || isBackingUp) return false;

  // ¿Ya pasó la hora de hoy?
  final scheduledToday =
      DateTime(now.year, now.month, now.day, scheduleHour, scheduleMinute);
  if (now.isBefore(scheduledToday)) return false;

  // ¿Ya hubo una copia CORRECTA hoy?
  if (_succeededOn(lastRunIso, lastRunOk, now)) return false;

  // No machacar: respetar el intervalo de reintento entre intentos.
  if (lastAttempt != null && now.difference(lastAttempt) < retryInterval) {
    return false;
  }
  return true;
}

bool _succeededOn(String? iso, bool ok, DateTime now) {
  if (iso == null || !ok) return false;
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return false;
  return dt.year == now.year && dt.month == now.month && dt.day == now.day;
}

class DailyScheduler {
  final AppState appState;
  final Duration checkInterval;
  final Duration retryInterval;

  Timer? _timer;
  DateTime? _lastAttempt;

  DailyScheduler(
    this.appState, {
    this.checkInterval = const Duration(minutes: 1),
    this.retryInterval = const Duration(minutes: 15),
  });

  void start() => _timer ??= Timer.periodic(checkInterval, (_) => _tick());

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _tick() async {
    if (!appState.isPaired) return;
    final s = appState.settings;
    final run = shouldRunBackup(
      autoEnabled: s.autoEnabled,
      isBackingUp: appState.isBackingUp,
      scheduleHour: s.scheduleHour,
      scheduleMinute: s.scheduleMinute,
      lastRunIso: s.lastRunIso,
      lastRunOk: s.lastRunOk,
      now: DateTime.now(),
      lastAttempt: _lastAttempt,
      retryInterval: retryInterval,
    );
    if (!run) return;
    _lastAttempt = DateTime.now();
    await appState.backupNow();
  }
}
