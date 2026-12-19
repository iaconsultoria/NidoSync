/// Acceso al almacenamiento para leer las carpetas a respaldar.
///
/// En Android hace falta el permiso especial "acceso a todos los archivos"
/// (`MANAGE_EXTERNAL_STORAGE`) para que el escáner (que usa `dart:io`) pueda leer
/// las carpetas que el usuario elige. El selector de carpetas del sistema (SAF)
/// no sirve: devuelve URIs que `dart:io` no puede abrir y bloquea carpetas por
/// privacidad. En Windows no hace falta ningún permiso.
library;

import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

class StorageAccess {
  /// ¿Podemos leer las carpetas del usuario? En Windows siempre sí.
  static Future<bool> isGranted() async {
    if (!Platform.isAndroid) return true;
    return Permission.manageExternalStorage.isGranted;
  }

  /// Pide el acceso (en Android abre la pantalla de Ajustes de "acceso a todos
  /// los archivos"). Devuelve si quedó concedido. En Windows no hace nada.
  static Future<bool> request() async {
    if (!Platform.isAndroid) return true;
    final status = await Permission.manageExternalStorage.request();
    return status.isGranted;
  }

  /// Abre los ajustes de la app (por si el usuario lo denegó para siempre).
  static Future<void> openSettingsScreen() => openAppSettings();
}
