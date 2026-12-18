/// Almacén seguro del emparejamiento (token, huella del certificado, servidor).
///
/// El token es secreto, así que se guarda en el almacén cifrado del sistema
/// (en Windows, el Administrador de credenciales) mediante
/// `flutter_secure_storage`. Junto a él guardamos los datos del servidor
/// emparejado: su `server_id`, la huella SHA-256 del certificado que fijamos
/// (pinning), host/puerto y el nombre con el que nos registró. Su integridad
/// importa para detectar suplantaciones, por eso también va en el almacén
/// seguro.
library;

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'home_check.dart';

/// Datos del servidor con el que estamos emparejados.
class PairedServer {
  final String host;
  final int port;
  final String serverId;
  final String serverName;

  /// Huella SHA-256 (hex minúsculas) del certificado fijado al emparejar.
  final String certSha256;

  /// Nombre que el servidor asignó a este equipo.
  final String deviceName;

  const PairedServer({
    required this.host,
    required this.port,
    required this.serverId,
    required this.serverName,
    required this.certSha256,
    required this.deviceName,
  });

  /// URL base `https://host:port` del servidor.
  Uri get baseUri => Uri(scheme: 'https', host: host, port: port);

  /// Expectativa para la comprobación "en casa".
  HomeExpectation get homeExpectation => HomeExpectation(
        serverId: serverId,
        certFingerprintSha256: certSha256,
      );

  Map<String, dynamic> toJson() => {
        'host': host,
        'port': port,
        'server_id': serverId,
        'server_name': serverName,
        'cert_sha256': certSha256,
        'device_name': deviceName,
      };

  factory PairedServer.fromJson(Map<String, dynamic> j) => PairedServer(
        host: j['host'] as String,
        port: (j['port'] as num).toInt(),
        serverId: j['server_id'] as String,
        serverName: j['server_name'] as String,
        certSha256: (j['cert_sha256'] as String).toLowerCase(),
        deviceName: j['device_name'] as String,
      );
}

class SecureStore {
  static const _kToken = 'nidosync.token';
  static const _kServer = 'nidosync.server';

  final FlutterSecureStorage _storage;

  // Desde flutter_secure_storage v10, Android usa cifrado propio por defecto
  // (ya no hace falta `encryptedSharedPreferences`); en Windows guarda el
  // secreto con la API de credenciales del sistema. Usamos las opciones por
  // defecto en ambas plataformas.
  SecureStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  /// Guarda el emparejamiento completo (servidor + token).
  Future<void> savePairing(PairedServer server, String token) async {
    await _storage.write(key: _kServer, value: jsonEncode(server.toJson()));
    await _storage.write(key: _kToken, value: token);
  }

  /// Devuelve el servidor emparejado, o null si no hay emparejamiento.
  Future<PairedServer?> loadServer() async {
    final raw = await _storage.read(key: _kServer);
    if (raw == null) return null;
    try {
      return PairedServer.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Devuelve el token, o null si no hay.
  Future<String?> loadToken() async => _storage.read(key: _kToken);

  /// ¿Hay un emparejamiento válido (servidor + token)?
  Future<bool> isPaired() async {
    final token = await loadToken();
    final server = await loadServer();
    return token != null && token.isNotEmpty && server != null;
  }

  /// Borra el emparejamiento (desemparejar este equipo).
  Future<void> clear() async {
    await _storage.delete(key: _kToken);
    await _storage.delete(key: _kServer);
  }
}
