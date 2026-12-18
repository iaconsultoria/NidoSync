/// Integración con el escritorio de Windows: ventana e icono en la bandeja.
///
/// - Al pulsar la "X" de la ventana, la app NO se cierra: se oculta a la
///   bandeja (junto al reloj), para poder seguir haciendo la copia diaria.
/// - El icono de la bandeja tiene un menú: abrir, subir ahora y salir.
///
/// Todo esto es solo para escritorio (Windows). En Android no se usa.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../app_state.dart';

class WindowsIntegration with WindowListener, TrayListener {
  final AppState appState;
  WindowsIntegration(this.appState);

  /// Prepara la ventana antes de mostrarla. Se llama una vez al arrancar.
  static Future<void> initWindow() async {
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      size: Size(860, 680),
      minimumSize: Size(560, 520),
      center: true,
      title: 'NidoSync',
      titleBarStyle: TitleBarStyle.normal,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
    // Interceptamos el cierre para ocultar a la bandeja en vez de salir.
    await windowManager.setPreventClose(true);
  }

  /// Registra los escuchadores y crea el icono de la bandeja.
  Future<void> start() async {
    windowManager.addListener(this);
    trayManager.addListener(this);
    await trayManager.setIcon('assets/tray_icon.ico');
    await trayManager.setToolTip('NidoSync');
    await _refreshMenu();
  }

  Future<void> _refreshMenu() async {
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'show', label: 'Abrir NidoSync'),
      MenuItem(key: 'backup', label: 'Subir ahora'),
      MenuItem.separator(),
      MenuItem(key: 'exit', label: 'Salir'),
    ]));
  }

  Future<void> _show() async {
    await windowManager.show();
    await windowManager.focus();
  }

  /// Cierre de verdad (desde el menú "Salir").
  Future<void> _quit() async {
    await trayManager.destroy();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  // --- WindowListener ---

  @override
  void onWindowClose() async {
    // La "X" oculta a la bandeja (no cierra), si el cierre está interceptado.
    if (await windowManager.isPreventClose()) {
      await windowManager.hide();
    }
  }

  // --- TrayListener ---

  @override
  void onTrayIconMouseDown() => _show();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        _show();
      case 'backup':
        appState.backupNow();
      case 'exit':
        _quit();
    }
  }
}
