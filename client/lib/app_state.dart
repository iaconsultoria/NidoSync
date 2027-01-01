/// Estado global de la app: emparejamiento y ajustes.
///
/// Se expone a los widgets mediante [AppScope] (un InheritedNotifier), de modo
/// que al emparejar o desemparejar la interfaz se reconstruye sola.
library;

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:launch_at_startup/launch_at_startup.dart' as launcher;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'core/api_client.dart';
import 'core/backup_runner.dart';
import 'core/hash_cache.dart';
import 'core/models.dart';
import 'core/secure_store.dart';
import 'core/settings.dart';
import 'core/uploader.dart';
import 'platform/foreground_service.dart';

class AppState extends ChangeNotifier {
  final SecureStore secureStore;
  final Settings settings;
  PairedServer? _server;

  // --- Estado de la copia en curso ---
  BackupProgress? _backupProgress; // null = no hay copia en curso
  BackupOutcome? _lastOutcome; // resumen de la última copia de esta sesión
  CancelToken? _cancel;

  // --- Arranque con el sistema (solo Windows) ---
  bool _launchAtStartup = false;

  AppState({
    required this.secureStore,
    required this.settings,
    PairedServer? server,
  }) :
        // ignore: prefer_initializing_formals
        _server = server;

  /// Carga el estado persistido (ajustes + emparejamiento) al arrancar.
  static Future<AppState> create() async {
    final secure = SecureStore();
    final settings = await Settings.load();
    final server = await secure.loadServer();
    final token = await secure.loadToken();
    final state = AppState(
      secureStore: secure,
      settings: settings,
      server: (server != null && token != null && token.isNotEmpty)
          ? server
          : null,
    );
    await state._loadLaunchAtStartup();
    return state;
  }

  PairedServer? get server => _server;
  bool get isPaired => _server != null;

  bool get isBackingUp => _backupProgress != null;
  BackupProgress? get backupProgress => _backupProgress;
  BackupOutcome? get lastOutcome => _lastOutcome;

  Future<String?> token() => secureStore.loadToken();

  /// Lanza una copia ahora mismo. No hace nada si ya hay una en curso o si no
  /// estamos emparejados. La interfaz se actualiza sola (progreso y resultado).
  Future<void> backupNow() async {
    if (isBackingUp) return;
    final server = _server;
    if (server == null) return;
    final token = await secureStore.loadToken();
    if (token == null || token.isEmpty) return;

    final cancel = CancelToken();
    _cancel = cancel;
    _backupProgress = const BackupProgress(BackupPhase.checkingHome);
    _lastOutcome = null;
    notifyListeners();

    // En Android, un servicio en primer plano mantiene viva la copia aunque se
    // apague la pantalla o se cambie de app. Es "mejor esfuerzo": si no se puede
    // arrancar, la copia sigue igualmente. (No hace nada fuera de Android.)
    await startBackupForegroundService();

    final runner = BackupRunner(
      api: ApiClient(
        baseUri: server.baseUri,
        pinnedCertSha256: server.certSha256,
        token: token,
      ),
      homeExpectation: server.homeExpectation,
      settings: settings,
      hashCache: await _openHashCache(),
    );

    try {
      _lastOutcome = await runner.run(
        cancel: cancel,
        onProgress: (p) {
          _backupProgress = p;
          notifyListeners();
        },
      );
    } catch (e) {
      _lastOutcome = BackupOutcome(
        ok: false,
        message: 'No se pudo completar la copia: $e',
      );
    } finally {
      await stopBackupForegroundService();
      _backupProgress = null;
      _cancel = null;
      notifyListeners();
    }
  }

  /// Pide cancelar la copia en curso (surte efecto en el siguiente archivo).
  void cancelBackup() => _cancel?.cancel();

  /// Solo para pruebas y capturas del README: fija el progreso mostrado (o null)
  /// sin lanzar una copia real. No se usa en la app.
  @visibleForTesting
  void debugSetBackupProgress(BackupProgress? progress) {
    _backupProgress = progress;
    notifyListeners();
  }

  // --- Carpetas a respaldar (delegado en Settings, avisando a la interfaz) ---
  List<String> get folders => settings.folders;

  Future<void> addFolder(String path) async {
    await settings.addFolder(path);
    notifyListeners();
  }

  Future<void> removeFolder(String path) async {
    await settings.removeFolder(path);
    notifyListeners();
  }

  // --- Ajustes (delegado en Settings, avisando a la interfaz) ---
  int get scheduleHour => settings.scheduleHour;
  int get scheduleMinute => settings.scheduleMinute;
  bool get autoEnabled => settings.autoEnabled;
  List<String> get userExclusions => settings.userExclusions;

  Future<void> setSchedule(int hour, int minute) async {
    await settings.setSchedule(hour, minute);
    notifyListeners();
  }

  Future<void> setAutoEnabled(bool value) async {
    await settings.setAutoEnabled(value);
    notifyListeners();
  }

  Future<void> setUserExclusions(List<String> patterns) async {
    await settings.setUserExclusions(patterns);
    notifyListeners();
  }

  // --- Arranque con el sistema (solo Windows) ---
  bool get launchAtStartup => _launchAtStartup;

  Future<void> _loadLaunchAtStartup() async {
    if (!Platform.isWindows) return;
    try {
      _launchAtStartup = await launcher.launchAtStartup.isEnabled();
    } catch (_) {
      // Si el paquete no está listo (p. ej. en pruebas), lo dejamos en false.
    }
  }

  Future<void> setLaunchAtStartup(bool value) async {
    if (!Platform.isWindows) return;
    try {
      if (value) {
        await launcher.launchAtStartup.enable();
      } else {
        await launcher.launchAtStartup.disable();
      }
      _launchAtStartup = value;
      notifyListeners();
    } catch (_) {
      // Si falla, no cambiamos el estado mostrado.
    }
  }

  // --- Historial en el servidor ---

  /// Lee el estado/historial del servidor (`GET /status`). Lanza si no estamos
  /// emparejados o si hay un problema de red/servidor (la pantalla lo muestra).
  Future<StatusResponse> fetchStatus() async {
    final server = _server;
    if (server == null) {
      throw StateError('Este equipo no está emparejado.');
    }
    final token = await secureStore.loadToken();
    if (token == null || token.isEmpty) {
      throw StateError('Falta el token de este equipo.');
    }
    final api = ApiClient(
      baseUri: server.baseUri,
      pinnedCertSha256: server.certSha256,
      token: token,
    );
    return api.status();
  }

  /// Abre la caché de huellas en la carpeta de soporte de la app. Si no se
  /// puede (p. ej. en pruebas sin plugins), se sigue sin caché.
  Future<HashCache?> _openHashCache() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return HashCache(File(p.join(dir.path, 'hash_cache.json')));
    } catch (_) {
      return null;
    }
  }

  /// Guarda un emparejamiento nuevo y avisa a la interfaz.
  Future<void> savePairing(PairedServer server, String token) async {
    await secureStore.savePairing(server, token);
    _server = server;
    notifyListeners();
  }

  /// Borra el emparejamiento (desemparejar este equipo).
  Future<void> unpair() async {
    await secureStore.clear();
    _server = null;
    notifyListeners();
  }
}

/// Acceso al [AppState] desde el árbol de widgets.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({
    super.key,
    required AppState state,
    required super.child,
  }) : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'No se encontró AppScope en el árbol de widgets');
    return scope!.notifier!;
  }
}
