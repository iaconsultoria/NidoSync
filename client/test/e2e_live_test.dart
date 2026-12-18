/// Prueba de EXTREMO A EXTREMO en vivo contra un servidor NidoSync real.
///
/// A diferencia del resto de pruebas (que usan un servidor falso en memoria),
/// esta habla con un servidor de verdad por HTTPS, ejercitando el pinning del
/// certificado autofirmado y la subida reanudable sobre red real.
///
/// Solo se ejecuta si existen las variables de entorno:
///   NIDOSYNC_E2E_PAIR   -> ruta a un JSON de emparejamiento (el del QR)
///   NIDOSYNC_E2E_FOLDER -> carpeta a respaldar (de prueba)
/// Sin ellas no registra ninguna prueba, así que `flutter test` normal no la
/// toca (sigue siendo hermético).
///
/// Nota: `flutter test` instala por defecto un HttpClient falso que devuelve
/// 400 a todo. Como aquí SÍ queremos red real, desactivamos esa intercepción
/// con `HttpOverrides.global = null`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nidosync_client/core/api_client.dart';
import 'package:nidosync_client/core/home_check.dart';
import 'package:nidosync_client/core/models.dart';
import 'package:nidosync_client/core/scanner.dart';
import 'package:nidosync_client/core/uploader.dart';

void main() {
  final pairPath = Platform.environment['NIDOSYNC_E2E_PAIR'];
  final folder = Platform.environment['NIDOSYNC_E2E_FOLDER'];
  if (pairPath == null || folder == null) {
    return; // prueba en vivo desactivada
  }

  final info = PairingInfo.fromJson(
      jsonDecode(File(pairPath).readAsStringSync()) as Map<String, dynamic>);
  final baseUri = Uri(scheme: 'https', host: info.host, port: info.port);

  test('e2e en vivo: identidad + emparejar + subir + reanudar + historial',
      () async {
    HttpOverrides.global = null; // red real, no el HttpClient falso de los tests

    // 1) Sonda de identidad: la huella REAL del certificado coincide con la
    //    del QR (esto es lo que el servidor falso nunca pudo probar).
    final probe = ApiClient(baseUri: baseUri, pinnedCertSha256: info.certSha256);
    final obs = await probe.observeWhoAmI();
    expect(obs.certSha256, info.certSha256,
        reason: 'la huella real del cert debe coincidir con la del QR');
    expect(obs.whoami.serverId, info.serverId);

    // 2) Emparejar con pinning estricto y obtener el token.
    final pairResp = await probe.pair(info.code, 'PC-Prueba');
    expect(pairResp.token, isNotEmpty);
    expect(pairResp.deviceName, 'PC-Prueba');

    final api = ApiClient(
      baseUri: baseUri,
      pinnedCertSha256: info.certSha256,
      token: pairResp.token,
    );

    // 3) "¿Estás en casa?" contra el servidor real (cert + server_id).
    final home = await api.homeCheck(HomeExpectation(
      serverId: pairResp.serverId,
      certFingerprintSha256: info.certSha256,
    ));
    expect(home.isHome, isTrue, reason: home.reason);

    // 4) Escanear la carpeta de prueba y subirla por HTTPS real.
    final scanner = Scanner();
    final report = await Uploader(api).run(scanner.scanAll([folder]));
    expect(report.ok, isTrue, reason: report.message);
    // nota1, nota2 y subcarpeta/dentro.txt (basura.tmp se excluye).
    expect(report.filesUploaded, greaterThanOrEqualTo(3));
    await api.report(report);

    // 5) Segunda copia: ya está todo subido, debe saltárselo (0 subidos).
    final report2 = await Uploader(api).run(scanner.scanAll([folder]));
    expect(report2.ok, isTrue, reason: report2.message);
    expect(report2.filesUploaded, 0);
    expect(report2.filesSkipped, greaterThanOrEqualTo(3));

    // 6) Historial: hay copias registradas para este equipo.
    final status = await api.status();
    final device =
        status.devices.firstWhere((d) => d.deviceName == 'PC-Prueba');
    expect(device.history, isNotEmpty);
  });
}
