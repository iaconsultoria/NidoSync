import 'package:flutter_test/flutter_test.dart';
import 'package:nidosync_client/platform/daily_scheduler.dart';

void main() {
  // Un día cualquiera a las 14:00 configurado como hora de copia.
  DateTime at(int h, int m) => DateTime(2026, 12, 18, h, m);

  bool decide({
    bool autoEnabled = true,
    bool isBackingUp = false,
    int hour = 14,
    int minute = 0,
    String? lastRunIso,
    bool lastRunOk = true,
    required DateTime now,
    DateTime? lastAttempt,
    Duration retry = const Duration(minutes: 15),
  }) =>
      shouldRunBackup(
        autoEnabled: autoEnabled,
        isBackingUp: isBackingUp,
        scheduleHour: hour,
        scheduleMinute: minute,
        lastRunIso: lastRunIso,
        lastRunOk: lastRunOk,
        now: now,
        lastAttempt: lastAttempt,
        retryInterval: retry,
      );

  test('no corre si el automático está desactivado', () {
    expect(decide(autoEnabled: false, now: at(15, 0)), isFalse);
  });

  test('no corre si ya hay una copia en curso', () {
    expect(decide(isBackingUp: true, now: at(15, 0)), isFalse);
  });

  test('no corre antes de la hora', () {
    expect(decide(now: at(13, 59)), isFalse);
  });

  test('corre cuando llega la hora y aún no se hizo hoy', () {
    expect(decide(now: at(14, 0)), isTrue);
  });

  test('no corre si ya hubo una copia correcta hoy', () {
    final iso = DateTime(2026, 12, 18, 14, 1).toIso8601String();
    expect(decide(now: at(15, 0), lastRunIso: iso, lastRunOk: true), isFalse);
  });

  test('sí corre si la de hoy falló (reintento), pasado el intervalo', () {
    final iso = DateTime(2026, 12, 18, 14, 1).toIso8601String();
    expect(
      decide(
        now: at(15, 0),
        lastRunIso: iso,
        lastRunOk: false,
        lastAttempt: at(14, 1),
      ),
      isTrue,
    );
  });

  test('no machaca: no reintenta hasta pasar el intervalo de reintento', () {
    final iso = DateTime(2026, 12, 18, 14, 1).toIso8601String();
    expect(
      decide(
        now: at(14, 10), // solo 9 min desde el intento (< 15)
        lastRunIso: iso,
        lastRunOk: false,
        lastAttempt: at(14, 1),
      ),
      isFalse,
    );
  });

  test('una copia correcta de AYER no cuenta como la de hoy', () {
    final ayer = DateTime(2026, 12, 17, 14, 0).toIso8601String();
    expect(decide(now: at(14, 0), lastRunIso: ayer, lastRunOk: true), isTrue);
  });
}
