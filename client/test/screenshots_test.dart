/// Generador de capturas de pantalla para el README.
///
/// NO es una prueba de regresión: las imágenes "golden" dependen de la
/// plataforma (el texto se dibuja distinto en Windows y en Linux), así que
/// está etiquetado `screenshots` y el CI lo EXCLUYE (`--exclude-tags
/// screenshots`). Se genera a mano en Windows con:
///
///   flutter test test/screenshots_test.dart --update-goldens
///
/// Las imágenes caen en `test/goldens/` y luego se copian a `docs/screenshots/`.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_toolkit/golden_toolkit.dart';
import 'package:nidosync_client/app_state.dart';
import 'package:nidosync_client/core/backup_runner.dart';
import 'package:nidosync_client/core/models.dart';
import 'package:nidosync_client/core/uploader.dart';
import 'package:nidosync_client/core/secure_store.dart';
import 'package:nidosync_client/core/settings.dart';
import 'package:nidosync_client/ui/folders_screen.dart';
import 'package:nidosync_client/ui/history_screen.dart';
import 'package:nidosync_client/ui/home_screen.dart';
import 'package:nidosync_client/ui/pairing_screen.dart';
import 'package:nidosync_client/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tag = 'screenshots';
const _size = Size(1100, 760);
const _seed = Color(0xFF2E7D6B);

/// Servidor de ejemplo (datos de prueba, nada real).
const _server = PairedServer(
  host: '192.168.1.50',
  port: 8787,
  serverId: 'srv-abc123',
  serverName: 'Servidor de casa',
  certSha256: 'ab12cd34ef56...',
  deviceName: 'PC-Carmen',
);

final _sampleStatus = StatusResponse(
  serverName: 'Servidor de casa',
  devices: [
    const DeviceStatus(
      deviceName: 'PC-Carmen',
      lastSeen: '2026-12-19T14:00:00',
      history: [
        UploadEvent(
          timestamp: '2026-12-18T22:14:00',
          filesUploaded: 86,
          filesSkipped: 0,
          bytesUploaded: 152000000,
          ok: true,
          message: 'Primera copia completa.',
        ),
        UploadEvent(
          timestamp: '2026-12-19T14:00:00',
          filesUploaded: 3,
          filesSkipped: 86,
          bytesUploaded: 2048,
          ok: true,
          message: 'Todo al día.',
        ),
      ],
    ),
    const DeviceStatus(
      deviceName: 'Portatil-Salon',
      lastSeen: '2026-12-17T09:30:00',
      history: [
        UploadEvent(
          timestamp: '2026-12-17T09:30:00',
          filesUploaded: 240,
          filesSkipped: 12,
          bytesUploaded: 1073741824,
          ok: true,
          message: 'Copia completa.',
        ),
      ],
    ),
  ],
);

ThemeData _theme() => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: _seed),
      useMaterial3: true,
      // En las capturas fijamos la familia (y un fallback) para que los estilos
      // de texto que no la especifican (p. ej. el botón "Subir ahora", con
      // textStyle propio de familia nula) no caigan a la fuente de pruebas
      // "Ahem" (dibuja cajas). golden_toolkit carga la Roboto real.
      fontFamily: 'Roboto',
      fontFamilyFallback: const ['Roboto'],
    );

/// Crea un AppState emparejado con ajustes de ejemplo ya cargados.
Future<AppState> _pairedState() async {
  SharedPreferences.setMockInitialValues({});
  final settings = await Settings.load();
  await settings.setFolders([
    r'C:\Users\carmen\Documentos',
    r'C:\Users\carmen\Imágenes',
    r'D:\Proyectos',
  ]);
  await settings.setSchedule(14, 0);
  await settings.setAutoEnabled(true);
  await settings.setUserExclusions(['*.iso', '*.log']);
  await settings.setLastRun(
    iso: '2026-12-19T14:00:00',
    ok: true,
    message: '3 archivos subidos · 86 sin cambios · 145 MB.',
  );
  return AppState(
    secureStore: SecureStore(),
    settings: settings,
    server: _server,
  );
}

/// Envuelve una pantalla (de las que normalmente se abren con Navigator) con
/// el mismo tema y AppScope que usa la app.
Widget _wrap(AppState state, Widget home) => AppScope(
      state: state,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _theme(),
        home: home,
      ),
    );

Future<void> _pumpSized(
  WidgetTester tester,
  Widget app, {
  bool settle = true,
}) async {
  tester.view.physicalSize = _size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(app);
  // Con una copia en curso hay una barra de progreso indeterminada que nunca
  // "asienta", así que pintamos un solo frame en vez de pumpAndSettle.
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void main() {
  setUpAll(() async => loadAppFonts());

  testWidgets('captura: emparejar', tags: _tag, (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await Settings.load();
    final state = AppState(secureStore: SecureStore(), settings: settings);

    await _pumpSized(tester, _wrap(state, const PairingScreen()));

    // Rellenamos el cuadro con un ejemplo para que se vea la ficha del servidor.
    await tester.enterText(
      find.byType(TextField).first,
      '{"v":1,"server_id":"srv-abc123","server_name":"Servidor de casa",'
      '"host":"192.168.1.50","port":8787,"cert_sha256":"ab12cd34ef56",'
      '"code":"1234-5678"}',
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/01-emparejar.png'),
    );
  });

  testWidgets('captura: inicio (copia en curso)', tags: _tag, (tester) async {
    final state = await _pairedState();
    // Mostramos una copia en marcha: así se ve el progreso en vivo y el botón
    // "Cancelar", y evitamos el botón "Subir ahora" (cuyo texto, con estilo
    // propio, saldría en cajas en los golden).
    state.debugSetBackupProgress(
      const BackupProgress(
        BackupPhase.uploading,
        UploadProgress(
          filesSeen: 142,
          filesUploaded: 37,
          filesSkipped: 98,
          bytesUploaded: 64000000,
          currentFile: r'Documentos\informes\informe-anual-2026.pdf',
        ),
      ),
    );
    await _pumpSized(tester, _wrap(state, const HomeScreen()), settle: false);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/02-inicio.png'),
    );
  });

  testWidgets('captura: carpetas', tags: _tag, (tester) async {
    final state = await _pairedState();
    await _pumpSized(tester, _wrap(state, const FoldersScreen()));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/03-carpetas.png'),
    );
  });

  testWidgets('captura: ajustes', tags: _tag, (tester) async {
    final state = await _pairedState();
    await _pumpSized(tester, _wrap(state, const SettingsScreen()));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/04-ajustes.png'),
    );
  });

  testWidgets('captura: historial', tags: _tag, (tester) async {
    final state = await _pairedState();
    await _pumpSized(
      tester,
      _wrap(state, HistoryScreen(debugStatusFuture: Future.value(_sampleStatus))),
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/05-historial.png'),
    );
  });
}
