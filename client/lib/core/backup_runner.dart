/// Orquestador de una copia completa.
///
/// Une las piezas del núcleo en el orden correcto y con las garantías del
/// proyecto:
///   1. Si no hay carpetas elegidas, no hace nada (avisa).
///   2. Comprueba que estamos "en casa" (servidor accesible + certificado y
///      server_id correctos). Si no, NO sube nada.
///   3. Escanea las carpetas elegidas y las sube con el [Uploader]
///      (no borra, no sobrescribe, reanudable).
///   4. Informa del resultado al servidor (mejor esfuerzo).
///   5. Guarda un resumen de la última copia en los ajustes.
///
/// Se apoya en [BackupApi], que un servidor falso puede implementar para
/// probar todo el flujo sin red real.
library;

import 'api_client.dart';
import 'hash_cache.dart';
import 'home_check.dart';
import 'models.dart';
import 'scanner.dart';
import 'settings.dart';
import 'uploader.dart';

/// En qué punto de la copia estamos (para mostrarlo en la interfaz).
enum BackupPhase { checkingHome, scanning, uploading, reporting }

/// Progreso de una copia en curso.
class BackupProgress {
  final BackupPhase phase;
  final UploadProgress upload;
  const BackupProgress(this.phase, [this.upload = const UploadProgress()]);
}

/// Resultado final de una copia.
class BackupOutcome {
  final bool ok;
  final String message;

  /// Resumen enviado al servidor; null si no se llegó a subir (sin carpetas,
  /// fuera de casa o cancelada antes de empezar).
  final UploadReport? report;

  /// No se subió porque no estábamos en casa.
  final bool notHome;

  /// No se subió porque no hay carpetas elegidas.
  final bool noFolders;

  /// El usuario canceló la copia.
  final bool cancelled;

  const BackupOutcome({
    required this.ok,
    required this.message,
    this.report,
    this.notHome = false,
    this.noFolders = false,
    this.cancelled = false,
  });
}

class BackupRunner {
  final BackupApi api;
  final HomeExpectation homeExpectation;
  final Settings settings;
  final HashCache? hashCache;
  final int chunkSize;

  BackupRunner({
    required this.api,
    required this.homeExpectation,
    required this.settings,
    this.hashCache,
    this.chunkSize = 4 * 1024 * 1024,
  });

  /// Ejecuta una copia completa. No lanza por fallos previstos (fuera de casa,
  /// sin carpetas, cancelación, archivos sueltos): los describe en el
  /// [BackupOutcome] para que la interfaz los muestre con claridad.
  Future<BackupOutcome> run({
    void Function(BackupProgress)? onProgress,
    CancelToken? cancel,
    DateTime? now,
  }) async {
    final folders = settings.folders;
    if (folders.isEmpty) {
      return const BackupOutcome(
        ok: false,
        message: 'Aún no has elegido ninguna carpeta para copiar.',
        noFolders: true,
      );
    }

    // 1) ¿Estamos en casa, frente a NUESTRO servidor?
    onProgress?.call(const BackupProgress(BackupPhase.checkingHome));
    final home = await api.homeCheck(homeExpectation);
    if (!home.isHome) {
      final outcome = BackupOutcome(
        ok: false,
        message: home.reason,
        notHome: true,
      );
      await _saveLastRun(outcome, now);
      return outcome;
    }

    // 2) Escanear + subir (interleaved: el uploader consume el escáner).
    onProgress?.call(const BackupProgress(BackupPhase.scanning));
    final scanner = Scanner(userExclusions: settings.userExclusions);
    final uploader = Uploader(api, hashCache: hashCache, chunkSize: chunkSize);

    UploadProgress lastUpload = const UploadProgress();
    final UploadReport report;
    try {
      report = await uploader.run(
        scanner.scanAll(folders),
        cancel: cancel,
        onProgress: (p) {
          lastUpload = p;
          onProgress?.call(BackupProgress(BackupPhase.uploading, p));
        },
      );
    } on CancelledException {
      final outcome = const BackupOutcome(
        ok: false,
        message: 'Copia cancelada.',
        cancelled: true,
      );
      await _saveLastRun(outcome, now);
      return outcome;
    }

    // 3) Informar al servidor (mejor esfuerzo: si falla, la copia ya se hizo).
    onProgress?.call(BackupProgress(BackupPhase.reporting, lastUpload));
    try {
      await api.report(report);
    } catch (_) {
      // Sin conexión al informar no invalida una copia ya realizada.
    }

    final outcome = BackupOutcome(
      ok: report.ok,
      message: report.message,
      report: report,
    );
    await _saveLastRun(outcome, now);
    return outcome;
  }

  Future<void> _saveLastRun(BackupOutcome o, DateTime? now) async {
    final iso = (now ?? DateTime.now()).toIso8601String();
    await settings.setLastRun(iso: iso, ok: o.ok, message: o.message);
  }
}
