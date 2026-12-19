/// Explorador de carpetas propio (Android).
///
/// En Android, el selector del sistema (SAF) devuelve URIs que el escáner
/// (`dart:io`) no puede leer, y bloquea carpetas por privacidad. Con el permiso
/// de "acceso a todos los archivos" sí podemos recorrer el almacenamiento con
/// `dart:io`, así que mostramos un explorador sencillo y devolvemos la RUTA REAL
/// de la carpeta elegida (que el escáner sí sabe leer).
library;

import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

class FolderBrowserScreen extends StatefulWidget {
  /// Carpeta raíz desde la que se empieza; no se puede subir por encima de ella.
  final String rootPath;

  const FolderBrowserScreen({super.key, this.rootPath = '/storage/emulated/0'});

  @override
  State<FolderBrowserScreen> createState() => _FolderBrowserScreenState();
}

class _FolderBrowserScreenState extends State<FolderBrowserScreen> {
  late String _current;
  List<Directory> _dirs = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _current = widget.rootPath;
    _load();
  }

  void _load() {
    try {
      final entries = Directory(_current).listSync(followLinks: false);
      final dirs = entries.whereType<Directory>().toList()
        ..sort((a, b) => p
            .basename(a.path)
            .toLowerCase()
            .compareTo(p.basename(b.path).toLowerCase()));
      setState(() {
        _dirs = dirs;
        _error = null;
      });
    } catch (_) {
      setState(() {
        _dirs = const [];
        _error = 'No se puede abrir esta carpeta (sin permiso o sin acceso).';
      });
    }
  }

  // Estamos por debajo de la raíz → se puede subir.
  bool get _canGoUp => p.isWithin(widget.rootPath, _current);

  void _goUp() {
    if (!_canGoUp) return;
    _current = p.dirname(_current);
    _load();
  }

  void _enter(Directory d) {
    _current = d.path;
    _load();
  }

  String get _label {
    if (_current == widget.rootPath) return 'Almacenamiento interno';
    return 'Almacenamiento interno/'
        '${p.relative(_current, from: widget.rootPath)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Elegir carpeta')),
      body: Column(
        children: [
          Material(
            color: theme.colorScheme.surfaceContainerHighest,
            child: ListTile(
              leading: const Icon(Icons.folder_open),
              title: Text(_label, overflow: TextOverflow.ellipsis),
              trailing: _canGoUp
                  ? IconButton(
                      icon: const Icon(Icons.arrow_upward),
                      tooltip: 'Subir una carpeta',
                      onPressed: _goUp,
                    )
                  : null,
            ),
          ),
          const Divider(height: 1),
          Expanded(child: _buildList(theme)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(_current),
            icon: const Icon(Icons.check),
            label: const Text('Usar esta carpeta'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildList(ThemeData theme) {
    if (_error != null) {
      return Center(
        child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)),
      );
    }
    if (_dirs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No hay subcarpetas aquí.\nPuedes elegir esta misma carpeta.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ),
      );
    }
    return ListView.separated(
      itemCount: _dirs.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final d = _dirs[i];
        return ListTile(
          leading: const Icon(Icons.folder),
          title: Text(p.basename(d.path)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _enter(d),
        );
      },
    );
  }
}
