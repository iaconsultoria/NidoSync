/// Modelos de la API de NidoSync (contrato compartido con el servidor).
///
/// Reflejan los esquemas de `server/nidosync_server/models.py` y el contenido
/// del QR que genera `nidosync-admin pair`.
library;

/// Identidad del servidor que devuelve `GET /api/v1/whoami`.
class WhoAmI {
  final String serverId;
  final String serverName;
  final String version;
  const WhoAmI({
    required this.serverId,
    required this.serverName,
    required this.version,
  });

  factory WhoAmI.fromJson(Map<String, dynamic> j) => WhoAmI(
        serverId: j['server_id'] as String,
        serverName: j['server_name'] as String,
        version: j['version'] as String,
      );
}

/// Datos del QR / código de emparejamiento (payload que imprime el admin).
///
/// Formato: {"v":1,"server_id","server_name","host","port","cert_sha256","code"}
class PairingInfo {
  final int version;
  final String serverId;
  final String serverName;
  final String host;
  final int port;
  final String certSha256;
  final String code;

  const PairingInfo({
    required this.version,
    required this.serverId,
    required this.serverName,
    required this.host,
    required this.port,
    required this.certSha256,
    required this.code,
  });

  factory PairingInfo.fromJson(Map<String, dynamic> j) => PairingInfo(
        version: (j['v'] as num?)?.toInt() ?? 1,
        serverId: j['server_id'] as String,
        serverName: j['server_name'] as String,
        host: j['host'] as String,
        port: (j['port'] as num).toInt(),
        certSha256: (j['cert_sha256'] as String).toLowerCase(),
        code: j['code'] as String,
      );
}

/// Respuesta de `POST /api/v1/pair`.
class PairResponse {
  final String token;
  final String deviceName;
  final String serverId;
  final String serverName;
  const PairResponse({
    required this.token,
    required this.deviceName,
    required this.serverId,
    required this.serverName,
  });

  factory PairResponse.fromJson(Map<String, dynamic> j) => PairResponse(
        token: j['token'] as String,
        deviceName: j['device_name'] as String,
        serverId: j['server_id'] as String,
        serverName: j['server_name'] as String,
      );
}

/// Respuesta de `POST /api/v1/check`.
class CheckResult {
  final String action; // "skip" | "upload"
  final String reason; // "present" | "absent" | "changed"
  final int offset; // byte desde el que reanudar
  const CheckResult({
    required this.action,
    required this.reason,
    required this.offset,
  });

  bool get shouldUpload => action == 'upload';

  factory CheckResult.fromJson(Map<String, dynamic> j) => CheckResult(
        action: j['action'] as String,
        reason: j['reason'] as String,
        offset: (j['offset'] as num).toInt(),
      );
}

/// Respuesta de `POST /api/v1/upload`.
class UploadResult {
  final String status; // "stored" | "unchanged" | "partial"
  final int received; // bytes totales en el temporal
  final bool complete;
  final String? versioned; // ruta de la versión apartada, si hubo
  const UploadResult({
    required this.status,
    required this.received,
    required this.complete,
    this.versioned,
  });

  factory UploadResult.fromJson(Map<String, dynamic> j) => UploadResult(
        status: j['status'] as String,
        received: (j['received'] as num).toInt(),
        complete: j['complete'] as bool,
        versioned: j['versioned'] as String?,
      );
}

/// Una entrada del historial de subidas de un equipo (en `GET /api/v1/status`).
class UploadEvent {
  final String timestamp;
  final int filesUploaded;
  final int filesSkipped;
  final int bytesUploaded;
  final bool ok;
  final String message;
  const UploadEvent({
    required this.timestamp,
    required this.filesUploaded,
    required this.filesSkipped,
    required this.bytesUploaded,
    required this.ok,
    required this.message,
  });

  factory UploadEvent.fromJson(Map<String, dynamic> j) => UploadEvent(
        timestamp: (j['timestamp'] ?? '') as String,
        filesUploaded: (j['files_uploaded'] as num?)?.toInt() ?? 0,
        filesSkipped: (j['files_skipped'] as num?)?.toInt() ?? 0,
        bytesUploaded: (j['bytes_uploaded'] as num?)?.toInt() ?? 0,
        ok: (j['ok'] as bool?) ?? true,
        message: (j['message'] ?? '') as String,
      );
}

/// Estado de un equipo dentro de `GET /api/v1/status`.
class DeviceStatus {
  final String deviceName;
  final String? lastSeen;
  final List<UploadEvent> history;
  const DeviceStatus({
    required this.deviceName,
    required this.lastSeen,
    required this.history,
  });

  factory DeviceStatus.fromJson(Map<String, dynamic> j) => DeviceStatus(
        deviceName: j['device_name'] as String,
        lastSeen: j['last_seen'] as String?,
        history: ((j['history'] as List?) ?? const [])
            .map((e) => UploadEvent.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Respuesta de `GET /api/v1/status`.
class StatusResponse {
  final String serverName;
  final List<DeviceStatus> devices;
  const StatusResponse({required this.serverName, required this.devices});

  factory StatusResponse.fromJson(Map<String, dynamic> j) => StatusResponse(
        serverName: j['server_name'] as String,
        devices: ((j['devices'] as List?) ?? const [])
            .map((e) => DeviceStatus.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Resumen del resultado de una sesión de subida (para `POST /api/v1/report`).
class UploadReport {
  final int filesUploaded;
  final int filesSkipped;
  final int bytesUploaded;
  final bool ok;
  final String message;
  const UploadReport({
    this.filesUploaded = 0,
    this.filesSkipped = 0,
    this.bytesUploaded = 0,
    this.ok = true,
    this.message = '',
  });
}
