/// Pantalla de ajustes.
///
/// Permite activar/desactivar la copia automática diaria, elegir la hora y
/// añadir exclusiones propias (patrones de archivos que no se subirán, además
/// de las exclusiones por defecto del escáner). Los ajustes se guardan al
/// momento. El horario automático empezará a funcionar cuando terminemos la
/// integración con Windows (ejecución en segundo plano, Tarea 5).
library;

import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'package:permission_handler/permission_handler.dart';

import '../app_state.dart';
import '../platform/background_backup.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  String _two(int n) => n.toString().padLeft(2, '0');

  /// Pide excluir la app de la optimización de batería (solo Android).
  Future<void> _askIgnoreBattery(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final status = await Permission.ignoreBatteryOptimizations.request();
    messenger.showSnackBar(SnackBar(
      content: Text(status.isGranted
          ? 'Hecho: NidoSync puede trabajar en segundo plano.'
          : 'Sin este permiso, la copia automática podría detenerse en reposo.'),
    ));
  }

  Future<void> _pickTime(BuildContext context) async {
    final appState = AppScope.of(context);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: appState.scheduleHour,
        minute: appState.scheduleMinute,
      ),
      helpText: 'Hora de la copia diaria',
    );
    if (picked != null) {
      await appState.setSchedule(picked.hour, picked.minute);
    }
  }

  Future<void> _addExclusion(BuildContext context) async {
    final appState = AppScope.of(context);
    final controller = TextEditingController();
    final pattern = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Añadir exclusión'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Escribe un patrón de nombre de archivo. Usa "*" para cualquier '
              'texto. Ejemplos: *.iso, *.log, copia-*.zip',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: '*.iso',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Añadir'),
          ),
        ],
      ),
    );
    if (pattern == null || pattern.isEmpty) return;
    final current = List<String>.from(appState.userExclusions);
    if (!current.contains(pattern)) {
      current.add(pattern);
      await appState.setUserExclusions(current);
    }
  }

  Future<void> _removeExclusion(BuildContext context, String pattern) async {
    final appState = AppScope.of(context);
    final current = List<String>.from(appState.userExclusions)..remove(pattern);
    await appState.setUserExclusions(current);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appState = AppScope.of(context);
    final exclusions = appState.userExclusions;

    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              if (Platform.isWindows)
                SwitchListTile(
                  secondary: const Icon(Icons.power_settings_new),
                  title: const Text('Arrancar con Windows'),
                  subtitle: const Text(
                    'Iniciar NidoSync al encender el equipo (minimizado en la '
                    'bandeja), necesario para la copia automática diaria.',
                  ),
                  value: appState.launchAtStartup,
                  onChanged: (v) => appState.setLaunchAtStartup(v),
                ),
              SwitchListTile(
                secondary: const Icon(Icons.schedule),
                title: const Text('Copia automática diaria'),
                subtitle: const Text(
                  'Hacer la copia sola, una vez al día, cuando estés en casa.',
                ),
                value: appState.autoEnabled,
                onChanged: (v) async {
                  await appState.setAutoEnabled(v);
                  // En Android, activar/cancelar la tarea de segundo plano.
                  if (v) {
                    await scheduleDailyBackup();
                  } else {
                    await cancelDailyBackup();
                  }
                },
              ),
              ListTile(
                enabled: appState.autoEnabled,
                leading: const Icon(Icons.access_time),
                title: const Text('Hora de la copia'),
                subtitle: Text(
                  '${_two(appState.scheduleHour)}:${_two(appState.scheduleMinute)}',
                ),
                trailing: const Icon(Icons.edit_outlined),
                onTap: appState.autoEnabled ? () => _pickTime(context) : null,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  Platform.isAndroid
                      ? 'La copia automática se ejecuta en segundo plano cuando el '
                          'móvil está cargando y conectado a una red WiFi.'
                      : 'La copia automática se ejecuta mientras NidoSync está '
                          'abierto (minimizado en la bandeja).',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
              if (Platform.isAndroid)
                ListTile(
                  leading: const Icon(Icons.battery_saver),
                  title: const Text('Permitir trabajar en segundo plano'),
                  subtitle: const Text(
                    'Excluye NidoSync de la optimización de batería para que la '
                    'copia automática no se detenga cuando el móvil está en reposo.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _askIgnoreBattery(context),
                ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text('Exclusiones propias',
                    style: theme.textTheme.titleMedium),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'Archivos que NO quieres subir, además de los que ya se saltan '
                  'por defecto (temporales, papelera, .git, etc.).',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
              if (exclusions.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text('No has añadido ninguna exclusión propia.'),
                )
              else
                ...exclusions.map(
                  (p) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.block, size: 20),
                    title: Text(p),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Quitar',
                      onPressed: () => _removeExclusion(context, p),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: OutlinedButton.icon(
                  onPressed: () => _addExclusion(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Añadir exclusión'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
