/// Servicio en primer plano (Android) para que una copia MANUAL no se detenga
/// al apagar la pantalla o cambiar de aplicación.
///
/// Android "congela" las apps que pasan a segundo plano para ahorrar batería,
/// y eso cortaba la subida a medias. Un **servicio en primer plano** (con una
/// notificación fija, como la de Spotify o la de subir fotos) mantiene el
/// proceso vivo y, con el *wake lock*, la CPU despierta: así la subida —que
/// corre en el isolate de la interfaz— sigue y termina aunque bloquees el móvil
/// o te vayas a otra app.
///
/// El servicio en sí NO hace la copia; solo mantiene el proceso vivo. La copia
/// se ejecuta donde ya estaba ([AppState.backupNow]), de modo que el progreso
/// se sigue viendo igual en la pantalla.
///
/// No hace nada fuera de Android.
library;

import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Punto de entrada del isolate del servicio (lo invoca el plugin al arrancar
/// el servicio). Debe ser una función de nivel superior anotada `vm:entry-point`.
@pragma('vm:entry-point')
void backupServiceCallback() {
  FlutterForegroundTask.setTaskHandler(_KeepAliveTaskHandler());
}

/// Manejador vacío: no hacemos trabajo en el isolate del servicio; su único
/// cometido es que exista un servicio en primer plano que mantenga vivo el
/// proceso mientras dura la copia.
class _KeepAliveTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

/// Configura el canal de notificación del servicio. Llamar una vez al arrancar
/// la app (en el isolate de la interfaz).
void initForegroundService() {
  if (!Platform.isAndroid) return;
  // Prepara el canal de comunicación con el isolate del servicio (paso estándar
  // del plugin). No intercambiamos datos, pero deja todo listo para arrancar.
  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'nidosync_backup',
      channelName: 'Copia de NidoSync',
      channelDescription: 'Aparece mientras una copia está en curso.',
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(
      showNotification: false,
      playSound: false,
    ),
    foregroundTaskOptions: ForegroundTaskOptions(
      // No necesitamos trabajo periódico en el isolate del servicio.
      eventAction: ForegroundTaskEventAction.nothing(),
      allowWakeLock: true, // CPU despierta con la pantalla apagada
      allowWifiLock: true, // mantener la WiFi activa durante la subida
    ),
  );
}

/// Pide el permiso de notificaciones (Android 13+). Sin él no se puede mostrar
/// la notificación del servicio. Devuelve true si queda concedido.
Future<bool> ensureNotificationPermission() async {
  if (!Platform.isAndroid) return true;
  final status = await FlutterForegroundTask.checkNotificationPermission();
  if (status == NotificationPermission.granted) return true;
  final result = await FlutterForegroundTask.requestNotificationPermission();
  return result == NotificationPermission.granted;
}

/// Arranca el servicio en primer plano con una notificación fija. Es "mejor
/// esfuerzo": si Android lo impide (p. ej. al llamarlo desde segundo plano o en
/// un isolate sin plugins), NO interrumpe la copia; solo deja de protegerla.
Future<void> startBackupForegroundService() async {
  if (!Platform.isAndroid) return;
  try {
    if (await FlutterForegroundTask.isRunningService) return;
    await ensureNotificationPermission();
    await FlutterForegroundTask.startService(
      serviceId: 1001,
      notificationTitle: 'NidoSync',
      notificationText: 'Copia en curso…',
      callback: backupServiceCallback,
    );
  } catch (_) {
    // Si no se puede arrancar el servicio, la copia continúa igualmente.
  }
}

/// Detiene el servicio en primer plano (al terminar la copia).
Future<void> stopBackupForegroundService() async {
  if (!Platform.isAndroid) return;
  try {
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.stopService();
    }
  } catch (_) {
    // Si ya no estaba corriendo o falla el canal, no pasa nada.
  }
}
