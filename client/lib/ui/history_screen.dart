/// Pantalla de historial.
///
/// Pregunta al servidor (`GET /status`) qué copias ha registrado y las muestra
/// por equipo, con la más reciente arriba. Es solo de lectura.
library;

import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/api_client.dart';
import '../core/models.dart';
import 'format.dart';

class HistoryScreen extends StatefulWidget {
  /// Future opcional con datos ya resueltos, solo para pruebas y capturas: si
  /// se pasa, se usa en vez de la llamada real a la red (`fetchStatus`).
  final Future<StatusResponse>? debugStatusFuture;

  const HistoryScreen({super.key, this.debugStatusFuture});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  Future<StatusResponse>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= widget.debugStatusFuture ?? AppScope.of(context).fetchStatus();
  }

  void _reload() {
    setState(() => _future = AppScope.of(context).fetchStatus());
  }

  @override
  Widget build(BuildContext context) {
    final thisDevice = AppScope.of(context).server?.deviceName;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Historial de copias'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Actualizar',
            onPressed: _reload,
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: FutureBuilder<StatusResponse>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return _ErrorView(
                  message: _friendlyError(snap.error!),
                  onRetry: _reload,
                );
              }
              final status = snap.data!;
              return _StatusList(status: status, thisDevice: thisDevice);
            },
          ),
        ),
      ),
    );
  }

  static String _friendlyError(Object e) {
    if (e is CertMismatchException) {
      return 'El certificado del servidor no coincide con el fijado. '
          'Por seguridad no muestro el historial.';
    }
    if (e is SocketException) {
      return 'No encuentro el servidor en la red local. ¿Estás en casa y el '
          'servidor está encendido?';
    }
    if (e is ApiException) return e.message;
    return 'No se pudo leer el historial. Inténtalo de nuevo.';
  }
}

class _StatusList extends StatelessWidget {
  final StatusResponse status;
  final String? thisDevice;
  const _StatusList({required this.status, required this.thisDevice});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasAny = status.devices.any((d) => d.history.isNotEmpty);
    if (status.devices.isEmpty || !hasAny) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'Todavía no hay copias registradas en el servidor.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final device in status.devices) ...[
          _DeviceHeader(
            device: device,
            isThisDevice: device.deviceName == thisDevice,
          ),
          if (device.history.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text('Sin copias todavía.'),
            )
          else
            // Más reciente arriba.
            ...device.history.reversed.map((e) => _EventTile(event: e)),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _DeviceHeader extends StatelessWidget {
  final DeviceStatus device;
  final bool isThisDevice;
  const _DeviceHeader({required this.device, required this.isThisDevice});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 4),
      child: Row(
        children: [
          Icon(Icons.computer, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(device.deviceName, style: theme.textTheme.titleMedium),
          ),
          if (isThisDevice)
            Chip(
              label: const Text('este equipo'),
              visualDensity: VisualDensity.compact,
              side: BorderSide.none,
              backgroundColor: theme.colorScheme.secondaryContainer,
            ),
        ],
      ),
    );
  }
}

class _EventTile extends StatelessWidget {
  final UploadEvent event;
  const _EventTile({required this.event});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: Icon(
        event.ok ? Icons.check_circle_outline : Icons.error_outline,
        color: event.ok ? Colors.green : theme.colorScheme.error,
      ),
      title: Text(formatDateTime(event.timestamp)),
      subtitle: Text(
        '${event.message}\n'
        'Subidos: ${event.filesUploaded}   ·   '
        'Sin cambios: ${event.filesSkipped}   ·   '
        '${formatBytes(event.bytesUploaded)}',
      ),
      isThreeLine: true,
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.cloud_off, size: 56, color: theme.colorScheme.outline),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }
}
