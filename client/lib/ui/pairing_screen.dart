/// Pantalla de emparejamiento.
///
/// En Windows no hay cámara, así que el usuario pega el texto que aparece bajo
/// el QR al ejecutar `nidosync-admin pair` (un JSON que empieza por `{`). La
/// pantalla lo interpreta, CONFIRMA la identidad del servidor (huella del
/// certificado + server_id) antes de enviar nada, y al emparejar guarda el
/// token y los datos del servidor en el almacén seguro.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:io';

import '../app_state.dart';
import '../core/api_client.dart';
import '../core/models.dart';
import '../core/pathsafe.dart';
import '../core/secure_store.dart';
import '../platform/background_backup.dart';
import 'qr_scan_screen.dart';

class PairingScreen extends StatefulWidget {
  const PairingScreen({super.key});

  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends State<PairingScreen> {
  final _dataController = TextEditingController();
  final _nameController = TextEditingController();

  PairingInfo? _parsed;
  String? _parseError;
  String? _actionError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _nameController.text = _defaultDeviceName();
    _dataController.addListener(_onDataChanged);
  }

  @override
  void dispose() {
    _dataController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  String _defaultDeviceName() {
    try {
      final host = Platform.localHostname.trim();
      // En Android, localHostname suele ser "localhost" (poco útil como nombre
      // de carpeta en el servidor); usamos un genérico editable por el usuario.
      if (Platform.isAndroid &&
          (host.isEmpty || host.toLowerCase() == 'localhost')) {
        return 'MiMovil';
      }
      return safeDeviceName(host);
    } catch (_) {
      return Platform.isAndroid ? 'MiMovil' : 'MiPC';
    }
  }

  void _onDataChanged() {
    final text = _dataController.text.trim();
    if (text.isEmpty) {
      setState(() {
        _parsed = null;
        _parseError = null;
      });
      return;
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      setState(() {
        _parsed = PairingInfo.fromJson(decoded);
        _parseError = null;
      });
    } catch (_) {
      setState(() {
        _parsed = null;
        _parseError =
            'No reconozco esos datos. Pega el texto que aparece bajo el QR '
            '(empieza por "{").';
      });
    }
  }

  /// Abre la cámara para leer el QR (solo Android) y, si lee algo, lo vuelca en
  /// el cuadro de datos (que a su vez lo interpreta como si se hubiera pegado).
  Future<void> _scanQr() async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const QrScanScreen()),
    );
    if (result != null && result.isNotEmpty) {
      _dataController.text = result;
    }
  }

  Future<void> _pair() async {
    final info = _parsed;
    if (info == null) return;

    final String deviceName;
    try {
      deviceName = safeDeviceName(_nameController.text);
    } catch (_) {
      setState(() => _actionError =
          'El nombre del equipo no es válido. Usa letras, números, guion o punto.');
      return;
    }

    setState(() {
      _busy = true;
      _actionError = null;
    });

    final appState = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);

    final api = ApiClient(
      baseUri: Uri(scheme: 'https', host: info.host, port: info.port),
      pinnedCertSha256: info.certSha256,
    );

    try {
      // 1) Confirmar que respondemos con ESE servidor (anti-suplantación).
      final obs = await api.observeWhoAmI();
      if (obs.certSha256 != info.certSha256) {
        throw const _FriendlyError(
          'El certificado del servidor no coincide con el del código. '
          'Por seguridad no sigo: podría no ser tu servidor.',
        );
      }
      if (obs.whoami.serverId != info.serverId) {
        throw const _FriendlyError(
          'El servidor que responde no es el del código. No continúo.',
        );
      }

      // 2) Canjear el código y obtener el token.
      final resp = await api.pair(info.code, deviceName);

      // 3) Guardar el emparejamiento.
      final server = PairedServer(
        host: info.host,
        port: info.port,
        serverId: resp.serverId,
        serverName: resp.serverName,
        certSha256: info.certSha256,
        deviceName: resp.deviceName,
      );
      await appState.savePairing(server, resp.token);

      // En Android, dejar programada la copia diaria en segundo plano.
      if (Platform.isAndroid && appState.settings.autoEnabled) {
        await scheduleDailyBackup();
      }

      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Emparejado con "${resp.serverName}" '
              'como "${resp.deviceName}".'),
        ),
      );
      // _RootGate cambiará solo a la pantalla de inicio.
    } catch (e) {
      if (!mounted) return;
      setState(() => _actionError = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendly(Object e) {
    if (e is _FriendlyError) return e.message;
    if (e is CertMismatchException) {
      return 'El certificado del servidor no coincide con el del código. '
          'Por seguridad no sigo.';
    }
    if (e is ApiException) {
      if (e.statusCode == 400) {
        return 'El código no es válido o ha caducado. Genera uno nuevo en el '
            'servidor y vuelve a intentarlo.';
      }
      return e.message;
    }
    if (e is SocketException) {
      return 'No encuentro el servidor en la red local. ¿Estás en casa y el '
          'servidor está encendido?';
    }
    return 'No se pudo emparejar. Revisa los datos e inténtalo de nuevo.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = _parsed;
    final canPair = info != null && !_busy;

    return Scaffold(
      appBar: AppBar(title: const Text('Emparejar con tu servidor')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                'Conecta este equipo con tu servidor de casa',
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'En el servidor, ejecuta el comando de emparejar y verás un '
                'código QR y un texto. Escanéalo con la cámara, o pega el texto '
                '(el que empieza por "{").',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 24),
              if (Platform.isAndroid) ...[
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _scanQr,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Escanear QR con la cámara'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'O pega el texto del código a mano:',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: _dataController,
                minLines: 3,
                maxLines: 6,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Datos de emparejamiento',
                  hintText: '{"v":1,"server_id":"...","host":"192.168.1.50",...}',
                  border: const OutlineInputBorder(),
                  errorText: _parseError,
                  prefixIcon: const Icon(Icons.qr_code_2),
                ),
              ),
              const SizedBox(height: 16),
              if (info != null) _ServerPreview(info: info),
              const SizedBox(height: 16),
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Nombre de este equipo',
                  helperText:
                      'Así se llamará su carpeta en el servidor. Puedes cambiarlo.',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.computer),
                ),
              ),
              const SizedBox(height: 24),
              if (_actionError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _ErrorBanner(message: _actionError!),
                ),
              FilledButton.icon(
                onPressed: canPair ? _pair : null,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.link),
                label: Text(_busy ? 'Emparejando…' : 'Emparejar'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServerPreview extends StatelessWidget {
  final PairingInfo info;
  const _ServerPreview({required this.info});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.dns, color: theme.colorScheme.onSecondaryContainer),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    info.serverName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Dirección: ${info.host}:${info.port}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: theme.colorScheme.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: theme.colorScheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// Error con mensaje ya listo para mostrar al usuario.
class _FriendlyError implements Exception {
  final String message;
  const _FriendlyError(this.message);
}
