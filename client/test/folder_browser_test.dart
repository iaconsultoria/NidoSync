/// Pruebas del explorador de carpetas (Android).
///
/// Comprueban el arreglo para que el explorador **muestre también los archivos**
/// (antes solo mostraba subcarpetas, así que carpetas como Download o
/// DCIM/Camera, llenas de archivos sueltos, parecían vacías).
library;

import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidosync_client/ui/folder_browser_screen.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('nidosync_browser_test');
    // Dos subcarpetas...
    Directory(p.join(tmp.path, 'Fotos')).createSync();
    Directory(p.join(tmp.path, 'Vacia')).createSync();
    // ...y varios archivos sueltos de distinto tipo (como una carpeta Download).
    File(p.join(tmp.path, 'foto1.jpg')).writeAsBytesSync(List.filled(2048, 0));
    File(p.join(tmp.path, 'video1.mp4')).writeAsBytesSync(List.filled(4096, 0));
    File(p.join(tmp.path, 'notas.txt')).writeAsStringSync('hola');
    // Un oculto, que NO debe mostrarse.
    File(p.join(tmp.path, '.oculto')).writeAsStringSync('x');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  testWidgets('muestra los archivos además de las subcarpetas', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: FolderBrowserScreen(rootPath: tmp.path),
    ));
    await tester.pumpAndSettle();

    // Las subcarpetas (navegables).
    expect(find.text('Fotos'), findsOneWidget);
    expect(find.text('Vacia'), findsOneWidget);

    // Los archivos (esto es lo que faltaba antes).
    expect(find.text('foto1.jpg'), findsOneWidget);
    expect(find.text('video1.mp4'), findsOneWidget);
    expect(find.text('notas.txt'), findsOneWidget);

    // Los ocultos no se muestran.
    expect(find.text('.oculto'), findsNothing);
  });

  testWidgets('el resumen cuenta carpetas y archivos', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: FolderBrowserScreen(rootPath: tmp.path),
    ));
    await tester.pumpAndSettle();

    // 2 carpetas (Fotos, Vacia) · 3 archivos (el oculto no cuenta).
    expect(find.text('2 carpetas · 3 archivos'), findsOneWidget);
  });

  testWidgets('el botón nombra la carpeta actual', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: FolderBrowserScreen(rootPath: tmp.path),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Respaldar «${p.basename(tmp.path)}»'), findsOneWidget);
  });

  testWidgets('una carpeta con solo archivos NO parece vacía', (tester) async {
    // Carpeta que solo contiene archivos (como Download): antes del arreglo
    // salía "No hay subcarpetas aquí"; ahora deben verse los archivos.
    final soloArchivos = Directory(p.join(tmp.path, 'Download'))..createSync();
    File(p.join(soloArchivos.path, 'a.pdf')).writeAsStringSync('a');
    File(p.join(soloArchivos.path, 'b.pdf')).writeAsStringSync('b');

    await tester.pumpWidget(MaterialApp(
      home: FolderBrowserScreen(rootPath: soloArchivos.path),
    ));
    await tester.pumpAndSettle();

    expect(find.text('a.pdf'), findsOneWidget);
    expect(find.text('b.pdf'), findsOneWidget);
    expect(find.textContaining('vacía'), findsNothing);
  });
}
