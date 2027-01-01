/// Copia diaria en segundo plano (Android) con WorkManager.
///
/// En Android, el `Timer` del [DailyScheduler] solo corre con la app abierta.
/// Para que la copia se haga sola aunque la app esté cerrada, registramos una
/// tarea periódica en WorkManager con una sola restricción: **solo con WiFi**
/// (red sin coste). La tarea reaprovecha la misma decisión ([shouldRunBackup]) y
/// el mismo motor ([AppState.backupNow]) que el escritorio.
///
/// WorkManager vuelve a programar la tarea por sí mismo tras reiniciar el móvil,
/// así que no hace falta un receptor de arranque propio.
///
/// IMPORTANTE: para que WorkManager llegue a ejecutarse en móviles con gestor de
/// batería agresivo, la app debe estar **excluida de la optimización de batería**
/// (botón "Permitir trabajar en segundo plano" en Ajustes). Si no, el sistema
/// congela la tarea y la copia automática no salta.
library;

import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../app_state.dart';
import 'daily_scheduler.dart';

const _taskUnique = 'nidosync.daily-backup.periodic';
const _taskName = 'nidosync.daily-backup';

/// Punto de entrada del isolate de segundo plano (lo invoca WorkManager).
@pragma('vm:entry-point')
void backgroundCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) => runScheduledBackup());
}

/// Ejecuta la copia si toca (misma regla que el horario de escritorio).
///
/// Devuelve `true` si todo fue bien o si no tocaba todavía; `false` si la copia
/// falló, para que WorkManager la reintente más tarde.
Future<bool> runScheduledBackup() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final state = await AppState.create();
    if (!state.isPaired || !state.settings.autoEnabled) return true;

    final due = shouldRunBackup(
      autoEnabled: state.settings.autoEnabled,
      isBackingUp: false,
      scheduleHour: state.settings.scheduleHour,
      scheduleMinute: state.settings.scheduleMinute,
      lastRunIso: state.settings.lastRunIso,
      lastRunOk: state.settings.lastRunOk,
      now: DateTime.now(),
      // La periodicidad de WorkManager (y sus restricciones) ya limita la
      // frecuencia; no necesitamos el anti-machaque del Timer de escritorio.
      lastAttempt: null,
    );
    if (!due) return true;

    await state.backupNow();
    return state.lastOutcome?.ok ?? false;
  } catch (_) {
    return false; // que WorkManager lo reintente
  }
}

/// Inicializa WorkManager. Llamar una vez al arrancar (no hace nada fuera de Android).
Future<void> initBackgroundBackup() async {
  if (!Platform.isAndroid) return;
  await Workmanager().initialize(backgroundCallbackDispatcher);
}

/// Programa (o actualiza) la tarea diaria con la condición de **solo WiFi**.
///
/// Antes exigía además estar cargando (`requiresCharging`), y por eso la copia
/// automática no saltaba si el móvil no estaba enchufado. Ahora basta con estar
/// en WiFi (red sin coste), sin tener que cargar.
///
/// Usamos [ExistingPeriodicWorkPolicy.update] (no `keep`) para que, en móviles
/// donde ya quedó registrada la tarea vieja (con "requiere cargando"), se
/// actualice con la nueva condición sin tener que reinstalar.
Future<void> scheduleDailyBackup() async {
  if (!Platform.isAndroid) return;
  await Workmanager().registerPeriodicTask(
    _taskUnique,
    _taskName,
    frequency: const Duration(hours: 1),
    constraints: Constraints(
      networkType: NetworkType.unmetered, // WiFi (sin datos móviles), sin cargar
    ),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    backoffPolicy: BackoffPolicy.linear,
    backoffPolicyDelay: const Duration(minutes: 15),
  );
}

/// Cancela la tarea diaria (al desactivar la copia automática o desemparejar).
Future<void> cancelDailyBackup() async {
  if (!Platform.isAndroid) return;
  await Workmanager().cancelByUniqueName(_taskUnique);
}
