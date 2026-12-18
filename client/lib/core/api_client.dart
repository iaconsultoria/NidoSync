/// Cliente HTTP de NidoSync con fijación (pinning) del certificado TLS.
///
/// El servidor usa un certificado propio (autofirmado), por lo que NO lo
/// validamos contra las CA del sistema. En su lugar comparamos la huella
/// SHA-256 del certificado (en formato DER) con la que fijamos al emparejar:
/// así sabemos que hablamos con ESE servidor y no con otro que suplante la IP.
///
/// - Las llamadas autenticadas (check, upload, status, report) usan pinning
///   ESTRICTO: si la huella no coincide, el handshake falla y nunca se envía
///   el token.
/// - La comprobación "en casa" usa una sonda a /whoami que acepta cualquier
///   certificado solo para OBSERVAR su huella y el server_id (no envía ningún
///   secreto); con esos datos decide si estamos en casa.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'hashing.dart';
import 'home_check.dart';
import 'models.dart';

/// Error de la API (incluye el código HTTP y el detalle del servidor).
class ApiException implements Exception {
  final int? statusCode;
  final String message;
  const ApiException(this.message, {this.statusCode});
  @override
  String toString() =>
      'ApiException(${statusCode ?? '-'}): $message';
}

/// El certificado presentado no coincide con el fijado (posible suplantación).
class CertMismatchException extends ApiException {
  final String? observedCertSha256;
  const CertMismatchException(this.observedCertSha256)
      : super('El certificado del servidor no coincide con el fijado');
}

/// La huella del contenido no coincidió al finalizar la subida (HTTP 409):
/// hay que reintentar la subida desde cero.
class HashMismatchException extends ApiException {
  const HashMismatchException(super.message) : super(statusCode: 409);
}

/// Parte de la API que necesita el [Uploader]. Se extrae como interfaz para
/// poder inyectar un servidor falso en las pruebas sin usar red real.
abstract interface class UploadApi {
  Future<CheckResult> check({
    required String path,
    required String sha256,
    required int size,
  });
  Future<UploadResult> uploadChunk({
    required String path,
    required String sha256,
    required int offset,
    required int total,
    required List<int> bytes,
  });
}

/// Parte de la API que necesita el orquestador de copia (`BackupRunner`):
/// además de subir ([UploadApi]), comprobar "estás en casa" e informar del
/// resultado. Se extrae como interfaz para poder probar el orquestador sin red.
abstract interface class BackupApi implements UploadApi {
  Future<HomeResult> homeCheck(HomeExpectation expected);
  Future<void> report(UploadReport report);
}

class ApiClient implements BackupApi {
  final Uri baseUri;

  /// Huella fijada (hex minúsculas). Si es null, no se puede operar en estricto.
  final String? pinnedCertSha256;

  /// Token Bearer para las llamadas autenticadas.
  final String? token;

  final Duration connectTimeout;

  /// Última huella observada del certificado (útil al emparejar/comprobar).
  String? lastObservedCertSha256;

  ApiClient({
    required this.baseUri,
    this.pinnedCertSha256,
    this.token,
    this.connectTimeout = const Duration(seconds: 8),
  });

  Uri _url(String path, [Map<String, dynamic>? query]) =>
      baseUri.replace(
        path: path,
        queryParameters: query?.map((k, v) => MapEntry(k, '$v')),
      );

  HttpClient _httpClient({required bool acceptAnyCert}) {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    client.badCertificateCallback = (cert, host, port) {
      final fp = sha256Bytes(cert.der).toLowerCase();
      lastObservedCertSha256 = fp;
      if (acceptAnyCert) return true;
      final pin = pinnedCertSha256;
      return pin != null && fp == pin;
    };
    return client;
  }

  Future<_Response> _send(
    String method,
    Uri uri, {
    List<int>? body,
    ContentType? contentType,
    bool auth = false,
    bool acceptAnyCert = false,
  }) async {
    final client = _httpClient(acceptAnyCert: acceptAnyCert);
    try {
      final req = await client.openUrl(method, uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (auth) {
        final t = token;
        if (t == null || t.isEmpty) {
          throw const ApiException('Falta el token de este equipo');
        }
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $t');
      }
      if (body != null) {
        req.headers.contentType = contentType ?? ContentType.binary;
        req.add(body);
      }
      final resp = await req.close();
      final text = await resp.transform(utf8.decoder).join();
      return _Response(resp.statusCode, text);
    } on HandshakeException {
      // El handshake falló: en estricto, por huella que no coincide.
      throw CertMismatchException(lastObservedCertSha256);
    } on TlsException {
      throw CertMismatchException(lastObservedCertSha256);
    } finally {
      client.close(force: true);
    }
  }

  Map<String, dynamic> _json(_Response r) {
    final body = r.body.isEmpty ? '{}' : r.body;
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw ApiException('Respuesta inesperada del servidor',
          statusCode: r.statusCode);
    }
    return decoded;
  }

  String _detail(_Response r) {
    try {
      final j = jsonDecode(r.body);
      if (j is Map && j['detail'] != null) return '${j['detail']}';
    } catch (_) {}
    return 'Error del servidor (HTTP ${r.statusCode})';
  }

  // --- Sonda de identidad (acepta cualquier cert; no envía secretos) ---

  /// Observa la identidad del servidor y la huella de su certificado.
  /// Lanza si no es accesible.
  Future<({WhoAmI whoami, String certSha256})> observeWhoAmI() async {
    final r = await _send('GET', _url('/api/v1/whoami'), acceptAnyCert: true);
    if (r.statusCode != 200) {
      throw ApiException(_detail(r), statusCode: r.statusCode);
    }
    return (
      whoami: WhoAmI.fromJson(_json(r)),
      certSha256: lastObservedCertSha256 ?? '',
    );
  }

  /// Comprobación "en casa": accesible + certificado fijado + server_id.
  /// Nunca lanza por red; devuelve un HomeResult describiendo el motivo.
  @override
  Future<HomeResult> homeCheck(HomeExpectation expected) async {
    try {
      final obs = await observeWhoAmI();
      return evaluateHome(
        expected,
        HomeObservation(
          reachable: true,
          certFingerprintSha256: obs.certSha256,
          serverId: obs.whoami.serverId,
        ),
      );
    } on SocketException {
      return evaluateHome(expected, const HomeObservation(reachable: false));
    } on TimeoutException {
      return evaluateHome(expected, const HomeObservation(reachable: false));
    } on HttpException {
      return evaluateHome(expected, const HomeObservation(reachable: false));
    }
  }

  // --- Emparejamiento (pinning contra la huella del QR) ---

  Future<PairResponse> pair(String code, String deviceName) async {
    final r = await _send(
      'POST',
      _url('/api/v1/pair'),
      body: utf8.encode(jsonEncode({'code': code, 'device_name': deviceName})),
      contentType: ContentType.json,
    );
    if (r.statusCode != 200) {
      throw ApiException(_detail(r), statusCode: r.statusCode);
    }
    return PairResponse.fromJson(_json(r));
  }

  // --- Llamadas autenticadas (pinning estricto) ---

  Future<WhoAmI> whoami() async {
    final r = await _send('GET', _url('/api/v1/whoami'));
    if (r.statusCode != 200) {
      throw ApiException(_detail(r), statusCode: r.statusCode);
    }
    return WhoAmI.fromJson(_json(r));
  }

  @override
  Future<CheckResult> check({
    required String path,
    required String sha256,
    required int size,
  }) async {
    final r = await _send(
      'POST',
      _url('/api/v1/check'),
      body: utf8.encode(
          jsonEncode({'path': path, 'sha256': sha256, 'size': size})),
      contentType: ContentType.json,
      auth: true,
    );
    if (r.statusCode != 200) {
      throw ApiException(_detail(r), statusCode: r.statusCode);
    }
    return CheckResult.fromJson(_json(r));
  }

  @override
  Future<UploadResult> uploadChunk({
    required String path,
    required String sha256,
    required int offset,
    required int total,
    required List<int> bytes,
  }) async {
    final r = await _send(
      'POST',
      _url('/api/v1/upload', {
        'path': path,
        'sha256': sha256,
        'offset': offset,
        'total': total,
      }),
      body: bytes,
      contentType: ContentType.binary,
      auth: true,
    );
    if (r.statusCode == 409) {
      throw HashMismatchException(_detail(r));
    }
    if (r.statusCode != 200) {
      throw ApiException(_detail(r), statusCode: r.statusCode);
    }
    return UploadResult.fromJson(_json(r));
  }

  Future<StatusResponse> status() async {
    final r = await _send('GET', _url('/api/v1/status'), auth: true);
    if (r.statusCode != 200) {
      throw ApiException(_detail(r), statusCode: r.statusCode);
    }
    return StatusResponse.fromJson(_json(r));
  }

  @override
  Future<void> report(UploadReport report) async {
    final r = await _send(
      'POST',
      _url('/api/v1/report', {
        'files_uploaded': report.filesUploaded,
        'files_skipped': report.filesSkipped,
        'bytes_uploaded': report.bytesUploaded,
        'ok': report.ok,
        'message': report.message,
      }),
      auth: true,
    );
    if (r.statusCode != 200) {
      throw ApiException(_detail(r), statusCode: r.statusCode);
    }
  }
}

class _Response {
  final int statusCode;
  final String body;
  const _Response(this.statusCode, this.body);
}
