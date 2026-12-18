import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nidosync_client/core/api_client.dart';
import 'package:nidosync_client/core/backup_runner.dart';
import 'package:nidosync_client/core/home_check.dart';
import 'package:nidosync_client/core/models.dart';
import 'package:nidosync_client/core/settings.dart';
import 'package:nidosync_client/core/uploader.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _homeOk = HomeResult(
  reachable: true,
  certMatch: true,
  serverIdMatch: true,
  reason: 'En casa',
);
const _notHome = HomeResult(
  reachable: false,
  certMatch: false,
  serverIdMatch: false,
  reason: 'No se encuentra el servidor en la red local',
);
const _dummyExpectation =
    HomeExpectation(serverId: 's1', certFingerprintSha256: 'abc');

/// Servidor falso que implementa toda la API que usa el orquestador:
/// comprobar "en casa", subir (igual que en uploader_test) e informar.
class FakeBackupServer implements BackupApi {
  HomeResult home;
  bool reportThrows = false;

  final Map<String, List<int>> _temp = {}; // sha -> bytes recibidos
  final Map<String, String> stored = {}; // path -> sha guardado
  final Map<String, List<int>> storedBytes = {}; // path -> contenido
  final List<UploadReport> reports = [];

  FakeBackupServer({this.home = _homeOk});

  @override
  Future<HomeResult> homeCheck(HomeExpectation expected) async => home;

  @override
  Future<void> report(UploadReport report) async {
    if (reportThrows) throw const ApiException('sin red al informar');
    reports.add(report);
  }

  @override
  Future<CheckResult> check({
    required String path,
    required String sha256,
    required int size,
  }) async {
    if (stored[path] == sha256) {
      return const CheckResult(action: 'skip', reason: 'present', offset: 0);
    }
    final offset = _temp[sha256]?.length ?? 0;
    final reason = stored.containsKey(path) ? 'changed' : 'absent';
    return CheckResult(action: 'upload', reason: reason, offset: offset);
  }

  @override
  Future<UploadResult> uploadChunk({
    required String path,
    required String sha256,
    required int offset,
    required int total,
    required List<int> bytes,
  }) async {
    final cur = _temp[sha256] ?? <int>[];
    final buf = <int>[...cur.sublist(0, offset), ...bytes];
    _temp[sha256] = buf;
    final received = buf.length;
    if (received < total) {
      return UploadResult(status: 'partial', received: received, complete: false);
    }
    stored[path] = sha256;
    storedBytes[path] = buf;
    _temp.remove(sha256);
    return UploadResult(status: 'stored', received: received, complete: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late Settings settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.load();
    tmp = await Directory.systemTemp.createTemp('nidosync_br_');
  });
  tearDown(() async => tmp.delete(recursive: true));

  Future<void> writeFile(String name, List<int> bytes) async {
    await File('${tmp.path}/$name').writeAsBytes(bytes, flush: true);
  }

  BackupRunner runnerWith(FakeBackupServer server) => BackupRunner(
        api: server,
        homeExpectation: _dummyExpectation,
        settings: settings,
      );

  test('sin carpetas no sube nada ni guarda registro', () async {
    final server = FakeBackupServer();
    final outcome = await runnerWith(server).run();

    expect(outcome.noFolders, isTrue);
    expect(outcome.ok, isFalse);
    expect(server.reports, isEmpty);
    expect(server.storedBytes, isEmpty);
    expect(settings.lastRunIso, isNull); // no se registra una no-copia
  });

  test('fuera de casa no sube, pero deja registro del intento', () async {
    await writeFile('a.txt', [1, 2, 3]);
    await settings.setFolders([tmp.path]);
    final server = FakeBackupServer(home: _notHome);

    final outcome = await runnerWith(server).run();

    expect(outcome.notHome, isTrue);
    expect(outcome.ok, isFalse);
    expect(server.storedBytes, isEmpty);
    expect(server.reports, isEmpty); // no informamos si no llegamos
    expect(settings.lastRunIso, isNotNull);
    expect(settings.lastRunOk, isFalse);
  });

  test('en casa: sube las carpetas, informa y registra el resultado', () async {
    await writeFile('a.txt', [1, 2, 3]);
    await writeFile('b.txt', [4, 5, 6, 7]);
    await settings.setFolders([tmp.path]);
    final server = FakeBackupServer();

    final phases = <BackupPhase>[];
    final outcome =
        await runnerWith(server).run(onProgress: (p) => phases.add(p.phase));

    expect(outcome.ok, isTrue);
    expect(outcome.report, isNotNull);
    expect(outcome.report!.filesUploaded, 2);
    expect(server.storedBytes.length, 2);
    expect(server.reports.length, 1);
    expect(settings.lastRunOk, isTrue);
    expect(settings.lastRunIso, isNotNull);
    // Se pasó por comprobar-en-casa y por subir.
    expect(phases, contains(BackupPhase.checkingHome));
    expect(phases, contains(BackupPhase.uploading));
  });

  test('si falla informar al servidor, la copia sigue siendo correcta',
      () async {
    await writeFile('a.txt', [1, 2, 3]);
    await settings.setFolders([tmp.path]);
    final server = FakeBackupServer()..reportThrows = true;

    final outcome = await runnerWith(server).run();

    expect(outcome.ok, isTrue);
    expect(server.storedBytes.length, 1);
    expect(server.reports, isEmpty); // el informe falló, pero no pasa nada
    expect(settings.lastRunOk, isTrue);
  });

  test('se puede cancelar la copia', () async {
    await writeFile('a.txt', [1, 2, 3]);
    await writeFile('b.txt', [4, 5, 6]);
    await settings.setFolders([tmp.path]);
    final server = FakeBackupServer();
    final cancel = CancelToken()..cancel();

    final outcome = await runnerWith(server).run(cancel: cancel);

    expect(outcome.cancelled, isTrue);
    expect(outcome.ok, isFalse);
    expect(server.reports, isEmpty);
  });
}
