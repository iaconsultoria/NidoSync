/// Pantalla de inicio: estado del equipo y copia bajo demanda.
///
/// Muestra con qué servidor estamos emparejados, cuántas carpetas se van a
/// respaldar, el botón "Subir ahora" (con progreso en vivo y cancelar) y el
/// resumen de la última copia. El horario automático y la bandeja llegan en el
/// paso de integración con Windows.
library;

import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/backup_runner.dart';
import '../core/secure_store.dart';
import '../platform/background_backup.dart';
import 'folders_screen.dart';
import 'format.dart';
import 'history_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<void> _confirmUnpair(BuildContext context) async {
    final appState = AppScope.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Desemparejar este equipo'),
        content: const Text(
          'Se borrará el token y los datos del servidor en este equipo. '
          'Tus archivos en el servidor NO se tocan. '
          '¿Quieres continuar?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Desemparejar'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await appState.unpair();
      if (Platform.isAndroid) await cancelDailyBackup();
    }
  }

  void _openFolders(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const FoldersScreen()),
    );
  }

  void _openSettings(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
    );
  }

  void _openHistory(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppScope.of(context);
    final server = appState.server!;

    return Scaffold(
      appBar: AppBar(
        title: const Text('NidoSync'),
        actions: [
          IconButton(
            icon: const Icon(Icons.folder_outlined),
            tooltip: 'Carpetas a respaldar',
            onPressed: () => _openFolders(context),
          ),
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'Historial de copias',
            onPressed: () => _openHistory(context),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'settings':
                  _openSettings(context);
                case 'history':
                  _openHistory(context);
                case 'unpair':
                  _confirmUnpair(context);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'settings', child: Text('Ajustes')),
              PopupMenuItem(value: 'history', child: Text('Historial de copias')),
              PopupMenuDivider(),
              PopupMenuItem(
                value: 'unpair',
                child: Text('Desemparejar este equipo'),
              ),
            ],
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              _ServerCard(server: server),
              const SizedBox(height: 16),
              _FoldersCard(
                count: appState.folders.length,
                onManage: () => _openFolders(context),
              ),
              const SizedBox(height: 16),
              _BackupSection(appState: appState),
              const SizedBox(height: 16),
              _LastRunCard(appState: appState),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tarjeta con el servidor emparejado.
class _ServerCard extends StatelessWidget {
  final PairedServer server;
  const _ServerCard({required this.server});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.check_circle, color: Colors.green),
        title: Text('Emparejado con "${server.serverName}"'),
        subtitle: Text(
          'Este equipo: "${server.deviceName}"\n'
          'Servidor: ${server.host}:${server.port}',
        ),
        isThreeLine: true,
      ),
    );
  }
}

/// Tarjeta con el número de carpetas elegidas.
class _FoldersCard extends StatelessWidget {
  final int count;
  final VoidCallback onManage;
  const _FoldersCard({required this.count, required this.onManage});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final none = count == 0;
    return Card(
      color: none ? theme.colorScheme.errorContainer : null,
      child: ListTile(
        leading: Icon(
          none ? Icons.warning_amber_rounded : Icons.folder_copy_outlined,
          color: none ? theme.colorScheme.onErrorContainer : null,
        ),
        title: Text(
          none
              ? 'Aún no has elegido carpetas'
              : (count == 1
                  ? '1 carpeta se respaldará'
                  : '$count carpetas se respaldarán'),
          style: none
              ? TextStyle(color: theme.colorScheme.onErrorContainer)
              : null,
        ),
        subtitle: Text(
          none
              ? 'Elige al menos una carpeta para poder hacer copias.'
              : 'Toca para añadir o quitar carpetas.',
          style: none
              ? TextStyle(color: theme.colorScheme.onErrorContainer)
              : null,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onManage,
      ),
    );
  }
}

/// Botón "Subir ahora" o, si hay una copia en curso, su progreso.
class _BackupSection extends StatelessWidget {
  final AppState appState;
  const _BackupSection({required this.appState});

  @override
  Widget build(BuildContext context) {
    if (appState.isBackingUp) {
      return _ProgressCard(
        progress: appState.backupProgress!,
        onCancel: appState.cancelBackup,
      );
    }
    final canBackup = appState.folders.isNotEmpty;
    return FilledButton.icon(
      onPressed: canBackup ? appState.backupNow : null,
      icon: const Icon(Icons.cloud_upload_outlined),
      label: const Text('Subir ahora'),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 18),
        textStyle: const TextStyle(fontSize: 16),
      ),
    );
  }
}

/// Tarjeta de progreso durante una copia en curso.
class _ProgressCard extends StatelessWidget {
  final BackupProgress progress;
  final VoidCallback onCancel;
  const _ProgressCard({required this.progress, required this.onCancel});

  String get _phaseText {
    switch (progress.phase) {
      case BackupPhase.checkingHome:
        return 'Comprobando que estás en casa…';
      case BackupPhase.scanning:
        return 'Revisando tus carpetas…';
      case BackupPhase.uploading:
        return 'Subiendo archivos…';
      case BackupPhase.reporting:
        return 'Finalizando…';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final u = progress.upload;
    return Card(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_phaseText,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                )),
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              'Revisados: ${u.filesSeen}   ·   Subidos: ${u.filesUploaded}'
              '   ·   Sin cambios: ${u.filesSkipped}'
              '${u.filesFailed > 0 ? '   ·   Con error: ${u.filesFailed}' : ''}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
            if (u.currentFile != null) ...[
              const SizedBox(height: 4),
              Text(
                u.currentFile!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onCancel,
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('Cancelar'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tarjeta con el resumen de la última copia (de esta sesión o la guardada).
class _LastRunCard extends StatelessWidget {
  final AppState appState;
  const _LastRunCard({required this.appState});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Preferimos el resultado de esta sesión; si no, el guardado en ajustes.
    final outcome = appState.lastOutcome;
    final bool ok;
    final String message;
    final String? iso;
    if (outcome != null) {
      ok = outcome.ok;
      message = outcome.message;
      iso = null; // recién hecha; "ahora"
    } else {
      iso = appState.settings.lastRunIso;
      if (iso == null) {
        return Text(
          'Todavía no se ha hecho ninguna copia en este equipo.',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.outline),
        );
      }
      ok = appState.settings.lastRunOk;
      message = appState.settings.lastRunMessage;
    }

    final when = iso == null ? 'Ahora mismo' : formatDateTime(iso);
    return Card(
      child: ListTile(
        leading: Icon(
          ok ? Icons.check_circle_outline : Icons.error_outline,
          color: ok ? Colors.green : theme.colorScheme.error,
        ),
        title: Text(ok ? 'Última copia correcta' : 'Última copia con avisos'),
        subtitle: Text('$when\n$message'),
        isThreeLine: true,
      ),
    );
  }
}
