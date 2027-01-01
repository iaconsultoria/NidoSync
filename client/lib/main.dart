import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'app.dart';
import 'app_state.dart';
import 'platform/background_backup.dart';
import 'platform/daily_scheduler.dart';
import 'platform/foreground_service.dart';
import 'platform/windows_integration.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // En Windows: preparar la ventana (tamaño, cierre a bandeja) y dejar listo el
  // "arranque con el sistema". En otras plataformas no se toca nada de esto.
  if (Platform.isWindows) {
    await WindowsIntegration.initWindow();
    final info = await PackageInfo.fromPlatform();
    launchAtStartup.setup(
      appName: info.appName,
      appPath: Platform.resolvedExecutable,
    );
  }

  // En Android, preparar la copia en segundo plano (WorkManager) y el servicio
  // en primer plano que protege la copia manual al apagar la pantalla.
  if (Platform.isAndroid) {
    await initBackgroundBackup();
    initForegroundService();
  }

  final state = await AppState.create();

  final integration = Platform.isWindows ? WindowsIntegration(state) : null;

  runApp(NidoSyncApp(state: state));

  // El icono de la bandeja y el horario diario se activan tras arrancar la
  // interfaz (solo en escritorio Windows).
  if (integration != null) {
    await integration.start();
    DailyScheduler(state).start();
  }

  // En Android, programar la copia diaria en segundo plano si procede.
  if (Platform.isAndroid &&
      state.isPaired &&
      state.settings.autoEnabled) {
    await scheduleDailyBackup();
  }
}
