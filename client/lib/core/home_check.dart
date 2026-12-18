/// Verificación "estás en casa" (contrato compartido con el servidor).
///
/// Réplica exacta de `server/nidosync_server/homecheck.py`. Antes de subir
/// nada, el equipo comprueba que:
///   1. Llega al servidor en la red local (reachable).
///   2. El certificado TLS coincide con el fijado al emparejar (certMatch).
///   3. El `server_id` de /whoami coincide con el emparejado (serverIdMatch).
/// Si algo falla, NO se sube nada (no está en casa / no es su servidor).
library;

/// Lo que el equipo guardó al emparejar.
class HomeExpectation {
  final String serverId;
  final String certFingerprintSha256;
  const HomeExpectation({
    required this.serverId,
    required this.certFingerprintSha256,
  });
}

/// Lo que el equipo observa ahora al contactar con la IP guardada.
class HomeObservation {
  final bool reachable;
  final String? certFingerprintSha256;
  final String? serverId;
  const HomeObservation({
    required this.reachable,
    this.certFingerprintSha256,
    this.serverId,
  });
}

/// Resultado de la comprobación "en casa".
class HomeResult {
  final bool reachable;
  final bool certMatch;
  final bool serverIdMatch;
  final String reason;
  const HomeResult({
    required this.reachable,
    required this.certMatch,
    required this.serverIdMatch,
    required this.reason,
  });

  bool get isHome => reachable && certMatch && serverIdMatch;
}

/// Decide si el equipo está en casa frente a SU servidor.
HomeResult evaluateHome(HomeExpectation expected, HomeObservation observed) {
  if (!observed.reachable) {
    return const HomeResult(
      reachable: false,
      certMatch: false,
      serverIdMatch: false,
      reason: 'No se encuentra el servidor en la red local',
    );
  }

  final certMatch = observed.certFingerprintSha256 != null &&
      observed.certFingerprintSha256 == expected.certFingerprintSha256;
  if (!certMatch) {
    return const HomeResult(
      reachable: true,
      certMatch: false,
      serverIdMatch: false,
      reason: 'El certificado no coincide: podría no ser tu servidor',
    );
  }

  final serverIdMatch = observed.serverId == expected.serverId;
  if (!serverIdMatch) {
    return const HomeResult(
      reachable: true,
      certMatch: true,
      serverIdMatch: false,
      reason: 'Responde otro servidor distinto al emparejado',
    );
  }

  return const HomeResult(
    reachable: true,
    certMatch: true,
    serverIdMatch: true,
    reason: 'En casa',
  );
}
