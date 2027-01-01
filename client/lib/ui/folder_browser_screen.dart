/// Explorador de carpetas propio (Android).
///
/// En Android, el selector del sistema (SAF) devuelve URIs que el escáner
/// (`dart:io`) no puede leer, y bloquea carpetas por privacidad. Con el permiso
/// de "acceso a todos los archivos" sí podemos recorrer el almacenamiento con
/// `dart:io`, así que mostramos un explorador sencillo y devolvemos la RUTA REAL
/// de la carpeta elegida (que el escáner sí sabe leer).
///
/// Muestra las subcarpetas (navegables) y también los archivos (solo para que
/// se vea el contenido; no se eligen de uno en uno). Al pulsar "Usar esta
/// carpeta" se respalda TODO lo que hay dentro: archivos y subcarpetas.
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
  List<File> _files = const [];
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
      // Los archivos se muestran solo para que se vea que la carpeta tiene
      // contenido; no se seleccionan de uno en uno. Ocultamos los que empiezan
      // por "." (ocultos) para no abrumar.
      final files = entries.whereType<File>().where((f) {
        return !p.basename(f.path).startsWith('.');
      }).toList()
        ..sort((a, b) => p
            .basename(a.path)
            .toLowerCase()
            .compareTo(p.basename(b.path).toLowerCase()));
      setState(() {
        _dirs = dirs;
        _files = files;
        _error = null;
      });
    } catch (_) {
      setState(() {
        _dirs = const [];
        _files = const [];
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

  /// Resumen del contenido de la carpeta actual ("3 carpetas · 218 archivos").
  String get _summary {
    final parts = <String>[];
    if (_dirs.isNotEmpty) {
      parts.add('${_dirs.length} ${_dirs.length == 1 ? "carpeta" : "carpetas"}');
    }
    if (_files.isNotEmpty) {
      parts.add(
          '${_files.length} ${_files.length == 1 ? "archivo" : "archivos"}');
    }
    if (parts.isEmpty) return 'Vacía';
    return parts.join(' · ');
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
              subtitle: _error == null ? Text(_summary) : null,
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
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Text(
                  'Se respaldará todo lo que haya dentro de esta carpeta '
                  '(archivos y subcarpetas).',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(_current),
                icon: const Icon(Icons.check),
                label: Text('Respaldar «${p.basename(_current)}»'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
              ),
            ],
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
    if (_dirs.isEmpty && _files.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Esta carpeta está vacía.\nPuedes subir una carpeta o elegir otra.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ),
      );
    }
    // Primero las carpetas (navegables), luego los archivos (solo informativos).
    return ListView.separated(
      itemCount: _dirs.length + _files.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        if (i < _dirs.length) {
          final d = _dirs[i];
          return ListTile(
            leading: Icon(Icons.folder, color: theme.colorScheme.primary),
            title: Text(p.basename(d.path)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _enter(d),
          );
        }
        final f = _files[i - _dirs.length];
        return ListTile(
          leading: Icon(_fileIcon(f.path), color: theme.colorScheme.outline),
          title: Text(
            p.basename(f.path),
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
          trailing: Text(
            _fileSize(f),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
          // Los archivos no se seleccionan de uno en uno: se respalda la carpeta
          // entera. Solo se muestran para que se vea el contenido.
          enabled: false,
        );
      },
    );
  }

  /// Icono según la extensión (solo estético, para reconocer fotos/vídeos/etc.).
  IconData _fileIcon(String path) {
    final ext = p.extension(path).toLowerCase();
    const images = {'.jpg', '.jpeg', '.png', '.gif', '.webp', '.heic', '.bmp'};
    const videos = {'.mp4', '.mov', '.mkv', '.avi', '.3gp', '.webm'};
    const audio = {'.mp3', '.wav', '.ogg', '.m4a', '.flac', '.aac'};
    const docs = {'.pdf', '.doc', '.docx', '.txt', '.xls', '.xlsx', '.odt'};
    if (images.contains(ext)) return Icons.image_outlined;
    if (videos.contains(ext)) return Icons.movie_outlined;
    if (audio.contains(ext)) return Icons.music_note_outlined;
    if (docs.contains(ext)) return Icons.description_outlined;
    return Icons.insert_drive_file_outlined;
  }

  /// Tamaño legible del archivo ("1,2 MB"). Si no se puede leer, cadena vacía.
  String _fileSize(File f) {
    int bytes;
    try {
      bytes = f.statSync().size;
    } catch (_) {
      return '';
    }
    if (bytes < 1024) return '$bytes B';
    const units = ['KB', 'MB', 'GB', 'TB'];
    double size = bytes / 1024;
    var u = 0;
    while (size >= 1024 && u < units.length - 1) {
      size /= 1024;
      u++;
    }
    final text = size >= 10 ? size.toStringAsFixed(0) : size.toStringAsFixed(1);
    return '${text.replaceAll('.', ',')} ${units[u]}';
  }
}
