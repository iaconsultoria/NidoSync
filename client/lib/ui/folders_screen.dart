/// Pantalla de carpetas a respaldar.
///
/// El usuario elige, con el selector del sistema, qué carpetas quiere que se
/// copien al servidor. Cada carpeta se guarda en los ajustes y se respalda
/// bajo un nombre propio en el servidor (ver `scanner.dart`). Aquí solo se
/// eligen; la copia se lanza desde la pantalla de inicio.
library;

import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

import '../app_state.dart';
import '../platform/storage_access.dart';
import 'folder_browser_screen.dart';

class FoldersScreen extends StatelessWidget {
  const FoldersScreen({super.key});

  Future<void> _addFolder(BuildContext context) async {
    final appState = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    final String? path;
    if (Platform.isAndroid) {
      // Android: necesitamos "acceso a todos los archivos" y usamos un explorador
      // propio (el selector del sistema da URIs que el escáner no puede leer).
      if (!await StorageAccess.isGranted()) {
        final granted = await StorageAccess.request();
        if (!granted) {
          messenger.showSnackBar(const SnackBar(
            content: Text(
              'Necesito "acceso a todos los archivos" para leer tus carpetas. '
              'Actívalo en los ajustes de la app.',
            ),
          ));
          return;
        }
      }
      path = await navigator.push<String>(
        MaterialPageRoute<String>(builder: (_) => const FolderBrowserScreen()),
      );
    } else {
      // Windows (y otros): el selector del sistema devuelve una ruta real.
      path = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Elige una carpeta para respaldar',
      );
    }

    if (path == null) return; // el usuario canceló
    if (appState.folders.contains(path)) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Esa carpeta ya está en la lista.')),
      );
      return;
    }
    await appState.addFolder(path);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appState = AppScope.of(context);
    final folders = appState.folders;

    return Scaffold(
      appBar: AppBar(title: const Text('Carpetas a respaldar')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addFolder(context),
        icon: const Icon(Icons.create_new_folder_outlined),
        label: const Text('Añadir carpeta'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: folders.isEmpty
              ? _EmptyState(theme: theme)
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  itemCount: folders.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final path = folders[i];
                    return ListTile(
                      leading: const Icon(Icons.folder),
                      title: Text(path),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: 'Quitar de la lista',
                        onPressed: () => appState.removeFolder(path),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final ThemeData theme;
  const _EmptyState({required this.theme});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.folder_off_outlined,
              size: 64, color: theme.colorScheme.outline),
          const SizedBox(height: 16),
          Text(
            'Todavía no hay carpetas',
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'Usa el botón "Añadir carpeta" para elegir qué quieres respaldar. '
            'Solo se suben los archivos; nunca se borra ni se sobrescribe nada '
            'en el servidor.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.outline),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
