# Estado del proyecto NidoSync

_Última actualización: 2027-01-01_

Documento de trabajo para seguir el avance por fases. (No es documentación de uso;
para eso está el [README](../README.md).)

---

## ✅ Android: explorador de carpetas y 2º plano VERIFICADOS en el móvil (2027-01-01)

Dos arreglos cerrados y probados en el móvil real (ZTE, Android 13):

### 🗂️ Explorador de carpetas: ahora muestra los archivos
La autora reportó que al elegir carpetas en Android muchas salían **vacías** y no
podía respaldar fotos, vídeos, Download ni Documents. **Causa:** el explorador propio
(`lib/ui/folder_browser_screen.dart`) solo listaba **subcarpetas**, nunca archivos; así,
carpetas con archivos sueltos (Download, DCIM/Camera…) parecían vacías. **Arreglo:** el
explorador ahora lista también los **archivos** (icono por tipo + tamaño), muestra un
**resumen** ("N carpetas · M archivos") y un botón claro "Respaldar «carpeta»" con la
leyenda "Se respaldará todo lo que haya dentro". Añadido `test/folder_browser_test.dart`
(4 pruebas). **Verificado en el móvil:** al entrar en la carpeta de prueba se veían los
archivos con su tamaño; en `DCIM/Camera` mostró "8 carpetas · 210 archivos".

### 📱 Copia en 2º plano: aguanta con la pantalla apagada
El arreglo del 28-dic (servicio en primer plano `flutter_foreground_task` + solo WiFi)
quedó **probado de extremo a extremo en el móvil real**, contra el servidor de casa,
usando **solo una carpeta de prueba** (las carpetas reales se apartaron y se restauraron
al terminar; no se subió ninguna foto de la autora):
- Al pulsar "Subir ahora" arranca el **servicio en primer plano** (`dumpsys`:
  `isForeground=true`, `foregroundId=1001`, canal `nidosync_backup`) y pide el permiso de
  notificaciones (Android 13+).
- Con **120 MB de datos únicos**, se apagó la pantalla con la copia a medias (iba por
  4 subidos de 30); **con la pantalla apagada la copia siguió y completó los 30** ("30
  subidos, 0 sin cambios"). Antes se cortaba al apagar la pantalla.

**Limpieza:** la carpeta de prueba se borró del móvil; la configuración real de carpetas
(DCIM/Camera, DCIM, Movies) se restauró verificándola por captura. ⚠️ Quedó en el
**servidor** la carpeta de prueba `MiMovil/NidoSyncPrueba` (~206 MB, append-only): la
autora puede borrarla a mano del `data_dir` cuando quiera.

**Diagnóstico extra:** el botón flotante "Añadir carpeta" no respondía a `adb input tap`
porque cae en la **zona de gestos** del sistema (no es un bug de la app: con el dedo va
bien; en automatización se resolvió cambiando a navegación de 3 botones).

### 📆 Copia automática (Android): por qué no saltaba
El job de WorkManager estaba **bien registrado** (confirmado con `dumpsys jobscheduler`:
`Network type: NOT_METERED` = solo WiFi, `Required constraints: TIMING_DELAY CONNECTIVITY`,
sin exigir cargar). La causa real de que **no saltara** era que la app **NO estaba excluida
de la optimización de batería** (`dumpsys deviceidle whitelist` no la listaba); en móviles
con gestor de batería agresivo el sistema congela la tarea. Se excluyó por adb; **la autora
debe dejarlo marcado desde el botón "Permitir trabajar en segundo plano" de Ajustes** para
que sea permanente. Comentario de `background_backup.dart` aclarado (PR #5). Falta solo
observar un salto real (ventana ~1 h con el móvil en reposo + WiFi).

### 🪟 Windows: arrancar con el sistema (para la copia programada)
La copia **programada** de escritorio solo corre con la app abierta (el `DailyScheduler` es
un `Timer`). Se comprobó que la app de escritorio estaba instalada
(`%LOCALAPPDATA%\Programs\NidoSync\nidosync_client.exe`) pero **sin** entrada de arranque.
Se creó la entrada en `HKCU\...\Run` (nombre `nidosync_client`, valor = ruta del exe entre
comillas, idéntica a la de `launch_at_startup`), así la app arranca en bandeja al iniciar
sesión y el horario diario queda activo. La autora puede verificar el interruptor "Arrancar
con Windows" en Ajustes (saldrá activado).

### 🏷️ Release v0.1.0 PUBLICADA
Primera versión oficial. Tag `v0.1.0` en `main` → `build.yml` compiló el `.exe` portable de
Windows y el `.apk` de Android y creó la **Release** en GitHub con ambos adjuntos.

### ⏳ Único pendiente (depende de la autora)
Limpiar la carpeta de prueba del **servidor** (`<data_dir>/MiMovil/NidoSyncPrueba`, ~206 MB,
append-only). No hay acceso SSH por clave desde el PC (pide contraseña); la autora lo borra
a mano cuando quiera: `rm -rf ~/Servidor/NidoSync/MiMovil/NidoSyncPrueba` (solo esa carpeta).

---

## 📱 Android en segundo plano (2026-12-28 → VERIFICADO 2027-01-01)

La autora reportó que **la copia manual se cortaba al apagar la pantalla o cambiar de
app**, y que **la copia automática tampoco saltaba**. Diagnóstico y arreglo:

**Causa (manual):** "Subir ahora" corre en el isolate de la interfaz; al pasar a
segundo plano Android **congela el proceso** y la subida se detiene. (No se corrompe
nada: la copia es reanudable y append-only; simplemente no terminaba.)

**Causa (automática):** la tarea de WorkManager exigía `requiresCharging: true` (solo
enchufado) + WiFi `unmetered`; si el móvil no estaba cargando, **nunca saltaba**.
Además la política era `keep`, así que la tarea vieja no se actualizaba.

**Arreglo implementado:**
- **Servicio en primer plano** (`flutter_foreground_task ^11.0.3`) que mantiene vivo el
  proceso + *wake lock* mientras dura la copia manual, con notificación fija
  ("Copia en curso…"). Nuevo `client/lib/platform/foreground_service.dart` (handler
  vacío de *keep-alive*; la copia sigue en `AppState.backupNow`, el progreso se ve igual).
  Arranca al empezar "Subir ahora" y se para al terminar (`app_state.dart`); se
  inicializa en `main.dart`. Es "mejor esfuerzo": si no puede arrancar, la copia sigue.
- **Manifiesto Android:** permisos `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC`,
  `WAKE_LOCK`, `POST_NOTIFICATIONS` + `<service ... foregroundServiceType="dataSync">`.
- **Automática:** quitado `requiresCharging` → **solo WiFi, sin cargar** (decisión de la
  autora). Política cambiada a `ExistingPeriodicWorkPolicy.update` para que la tarea ya
  registrada en el móvil se actualice sola al abrir la app (sin reinstalar).
  `client/lib/platform/background_backup.dart`.

**Verificado:** `flutter analyze` limpio; 49 pruebas funcionales en verde (los 2 fallos
*golden* de capturas los excluye el CI); **APK release compila** (69,1 MB) bajo AGP 9.

**✅ PROBADO EN EL MÓVIL REAL (2027-01-01):** la copia **manual** aguanta con la pantalla
apagada (ver la sección de arriba: 30/30 archivos con la pantalla apagada). La copia
**automática** (WorkManager, ventana ~1 h, solo WiFi) no se probó a fondo en esta sesión:
sigue dependiendo de que la app esté excluida de la optimización de batería; pendiente de
observar un salto real con el móvil en reposo + WiFi.

---

## 🏠 Despliegue en producción (2026-12-20)

NidoSync pasó de "probado" a **funcionando en casa de verdad**:

- **Servidor real instalado** en el PC Ubuntu de casa (host `Asus-N550JK`, IP LAN
  `192.168.0.19`, usuario `usuario`, Ubuntu 24.04, Python 3.12). Lo instaló la autora
  a mano: clonó el repo en el servidor (`gh auth login` + `gh repo clone`) y ejecutó
  `sudo bash install.sh --bind-host 192.168.0.19`. Escucha en `https://192.168.0.19:8787`
  (solo LAN), con su certificado propio. **Verificado alcanzable** desde el PC Windows
  (`GET /api/v1/whoami` → 200).
- 🐛→✅ **Bug del instalador arreglado (PR #2):** `/etc/nidosync` se creaba como root pero
  `nidosync-admin init` corre como el usuario del servicio → `PermissionError` al escribir
  `config.yaml`. Arreglado creando la carpeta con `install -d -o RUN_USER`.
- **Equipos emparejados con el servidor real:** móvil **Android** (por QR) y **PC Windows**
  (pegando el JSON de emparejado). **Copia real confirmada por el servidor** (`nidosync-admin
  status`). En Android hizo falta conceder el permiso "Acceso a todos los archivos"
  (`MANAGE_EXTERNAL_STORAGE`) para que el explorador viera los archivos.
- **App de escritorio instalada de forma permanente** en `%LOCALAPPDATA%\Programs\NidoSync`
  (se usó el `.exe` portable del CI), con accesos directos en Escritorio y Menú Inicio. El
  emparejado sobrevive a mover la carpeta porque el token vive en el Almacén de credenciales
  de Windows.
- **GitHub Actions actualizadas (PR #1):** checkout v7, setup-python v7, setup-java v6,
  upload-artifact v7, download-artifact v8, action-gh-release v3 (quita el aviso de Node 20).
- **Repo hecho PÚBLICO** (antes privado), tras verificar que no hay secretos versionados.
  Política: las aportaciones de terceros solo se fusionan **tras revisión** (los de fuera
  forkean y abren PR; fusionar es privilegio de colaboradores). Sin protección de rama por ahora.

### ⏳ Pendiente tras el despliegue
- **La copia PROGRAMADA (automática a una hora) no saltó** en la prueba. A depurar:
  - **Windows:** el `DailyScheduler` solo corre con la app abierta en la bandeja → hay que
    activar "arrancar con Windows" y no cerrarla del todo.
  - **Android:** WorkManager **no es puntual** (ventana de ~1 h) y la app debe estar
    **excluida de la optimización de batería** (botón "trabajar en segundo plano" en Ajustes).
    👉 Actualizado el 2026-12-28 (ver sección "Android en segundo plano"): la copia **manual**
    ahora aguanta con la pantalla apagada (servicio en primer plano) y la automática ya **no
    exige cargar** (solo WiFi). Pendiente de probar en el móvil real.
- Copia servidor→disco externo: la gestiona la autora por su cuenta (el externo se apaga tras
  copiar); NidoSync guarda en el disco interno, siempre disponible.

---

## ✅ Fase 1 — Servidor (COMPLETA y probada)

Carpeta: `server/`

- Servicio en Python (FastAPI) con todas las garantías:
  - Subida en una dirección; **no borra ni sobrescribe**.
  - No duplica (SHA-256), **aparta versiones** con fecha al cambiar.
  - **Verificación por huella** + escritura atómica (temporal → renombrado).
  - **Reanudación** de subidas cortadas.
  - **Rutas saneadas** (sin `..`, ni absolutas, ni letras de unidad).
  - Token por equipo **revocable** (guardado solo como huella).
  - TLS con **certificado propio**; lógica "solo en casa" (`homecheck.py`).
- CLI `nidosync-admin`: `init`, `pair` (código + QR), `status`, `revoke`.
- `install.sh` (Ubuntu) + servicio **systemd** con prioridad baja (nice/ionice),
  escuchando solo en la IP de la LAN.
- **40 pruebas en verde**, incluida una de extremo a extremo con TLS real.

### Cómo probar el servidor
```bash
cd server
py -3.11 -m venv .venv                     # ya creado
./.venv/Scripts/python.exe -m pip install -r requirements-dev.txt
./.venv/Scripts/python.exe -m pytest       # 40 passed
```

---

## 🚧 Fase 2 — Cliente Windows (EN CURSO)

Carpeta: `client/` (proyecto Flutter, una sola base de código Windows + Android)

Hecho:
- Proyecto creado con `flutter create` (org `com.nidosync`, plataformas windows + android).
- `pubspec.yaml` con las dependencias necesarias y `flutter pub get` correcto.

### ✅ Bloqueo resuelto
El **Modo de desarrollador** de Windows (necesario para los symlinks de Flutter)
quedó **activado** el 2026-12-17 con permiso de administrador (clave de registro
`HKLM\...\AppModelUnlock\AllowDevelopmentWithoutDevLicense = 1`).

### ⚠️→✅ Requisito para compilar el .exe en Windows: componente ATL (2026-12-18)
`flutter_secure_storage` (guarda el token cifrado) usa en Windows la clase `CA2W`
de **ATL**, así que la compilación falla con `error C1083: 'atlstr.h' No such file`
si no está. **Todas las versiones del plugin lo necesitan** (probado con 4.1.0 de la
v10; también usa `atlstr.h`). Las **pruebas (`flutter test`) NO lo necesitan** (no
compilan el plugin nativo); solo hace falta para `flutter run`/build del .exe.
De paso se subió `flutter_secure_storage` 9.2.4 → **10.3.4** (en v10 ya no hace falta
`encryptedSharedPreferences` en Android; se quitó de `secure_store.dart`).

**El lío en esta máquina (y cómo se resolvió):** había 3 toolsets MSVC: 14.30
(con ATL pero SIN compilador), 14.38 y 14.44 (con compilador pero SIN ATL). El
instalador de VS puso el ATL en el toolset equivocado (14.30) y en modo `--quiet`
no completaba. CMake usa por defecto el **14.38**. Solución aplicada: copiar la
carpeta `atlmfc` (cabeceras + `atls.lib`) de `14.30.30705` a `14.38.33130` (y a
`14.44.35207`) con permisos de admin (`robocopy`). Tras eso, `flutter run -d windows`
compila y arranca. **Pendiente de solución limpia** para publicar: que GitHub Actions
compile en un runner con ATL en el toolset por defecto (o reparar la instalación de
VS para que el ATL caiga en el toolset que usa el build).

### ✅ Prueba de extremo a extremo EN LA APP REAL de escritorio (2026-12-18)
Ejecutada por el usuario a mano en la ventana de Windows, contra el servidor de
prueba en `127.0.0.1`:
- Emparejar (pegando el código) → `POST /pair 200`. **Nota:** copiar el código desde
  el chat lo partía y daba "el certificado no coincide"; copiándolo desde un archivo
  de texto emparejó a la primera (no era bug, era el pegado).
- "Subir ahora" → **86 archivos, ~145 MB** subidos por HTTPS con pinning (`report ok`).
- Segunda copia → **0 subidos, 86 sin cambios** (garantía "no duplica" en vivo).
- Historial (`GET /status 200`) mostró la copia.

### Plan de la Fase 2 (tareas)
1. ✅ Dependencias del cliente (`pubspec.yaml` + `pub get`).
2. ✅ Núcleo compartido (`client/lib/core/`): `models`, `pathsafe`, `hashing`,
   `home_check`, `secure_store` (token + cert fijado + servidor, en el almacén
   cifrado), `settings`, `hash_cache`, `api_client` con **pinning TLS** (SHA-256
   del cert en DER) e interfaz `UploadApi`, `scanner` con exclusiones y prefijo
   único por carpeta, `uploader` reanudable (reintento 409 y cancelación).
3. ✅ Pruebas en Dart: **41 pruebas en verde** (`flutter test`).
   Cubren rutas, hashing, home_check, exclusiones del scanner, el flujo del
   uploader (skip, reanudar desde offset, archivo vacío, reintento 409, fallo
   aislado, cancelación), el **orquestador de copia** (`backup_runner`: sin
   carpetas, fuera de casa, copia completa+informe, informe que falla,
   cancelación) y las **utilidades de formato** (tamaños y fechas), con un
   servidor falso en memoria.
4. ✅ Pantallas (completas):
   - ✅ **Emparejar** (`ui/pairing_screen.dart`): pega el texto del QR, confirma
     identidad del servidor (cert + server_id) y guarda token.
   - ✅ **Estado + "Subir ahora"** (`ui/home_screen.dart`): tarjeta del servidor,
     nº de carpetas, botón con **progreso en vivo y cancelar**, y resumen de la
     última copia. Se apoya en `core/backup_runner.dart` (motor que une
     home_check → scanner → uploader → report → guardar resumen) y en el estado
     de `app_state.dart` (`backupNow`/`cancelBackup`).
   - ✅ **Carpetas** (`ui/folders_screen.dart`): añadir/quitar carpetas
     con el selector del sistema (`file_picker`).
   - ✅ **Ajustes** (`ui/settings_screen.dart`): arrancar con Windows (solo en
     Windows), hora de la copia, auto on/off, exclusiones propias.
   - ✅ **Historial** (`ui/history_screen.dart`): lee `GET /status` y lista las
     subidas por equipo (más reciente arriba), con reintento si falla la red.
   - Navegación desde la barra superior de inicio (iconos + menú). Utilidades
     de fecha/tamaño compartidas en `ui/format.dart`.
5. ✅ Integración Windows (código hecho; **49 pruebas en verde**; bandeja, cierre
   a bandeja, menú y arranque con Windows **verificados por el usuario** 2026-12-18):
   - ✅ **Bandeja + ventana** (`lib/platform/windows_integration.dart`,
     `window_manager` + `tray_manager`): la "X" oculta a la bandeja en vez de
     cerrar; icono con menú Abrir / Subir ahora / Salir; icono en
     `assets/tray_icon.ico`. Se inicializa en `main.dart` solo en Windows.
   - ✅ **Arranque con el sistema** (`launch_at_startup`): `main.dart` hace
     `setup()` con `package_info_plus`; `AppState.launchAtStartup` /
     `setLaunchAtStartup` + interruptor en Ajustes. (Import con prefijo
     `launcher` para no chocar con el getter del mismo nombre.)
   - ✅ **Horario diario + reintentos** (`lib/platform/daily_scheduler.dart`):
     `DailyScheduler` (Timer cada minuto) + función pura `shouldRunBackup`
     (probada: antes/después de la hora, ya hecha hoy, reintento tras fallo sin
     machacar, copia de ayer no cuenta). Reintento por defecto cada 15 min.
   - ⏳ **Pendiente: verificación visual** por el usuario (icono bandeja, X→oculta,
     menú, interruptor) y una prueba real de copia automática a la hora fijada.
6. ⏳ Prueba extremo a extremo Windows ↔ servidor: ✅ hecha a mano en la app real
   (ver sección de e2e). Falta compilar el ejecutable **portable** (.exe) y
   resolver de forma limpia el requisito de ATL para distribuir.

#### Notas del contrato replicado (cliente ↔ servidor)
- QR de emparejar (JSON compacto): `{"v":1,"server_id","server_name","host","port","cert_sha256","code"}`.
- Endpoints: `GET /api/v1/whoami`, `POST /pair`, `POST /check`, `POST /upload`
  (raw body + query `path,sha256,offset,total`; 409 = huella no coincide → reintentar),
  `GET /status`, `POST /report`.
- `main.dart` usa `package:flutter/material.dart` (en esta versión de Flutter el
  analizador marca una deprecación informativa hacia `material_ui`, pero ese
  paquete no está en deps ni reexporta las clases base; se ignora con un comentario).

### ✅ Prueba de extremo a extremo con TLS real (2026-12-18)
Validado el cliente real contra el servidor real (lo que el servidor falso nunca
pudo probar): **pinning del certificado autofirmado**, emparejado, subida por
HTTPS, segunda copia que **salta lo ya subido**, exclusiones e historial.
- Servidor arrancado en Windows en `127.0.0.1:8787` con zona de prueba aislada en
  `.e2e/` (config + certs + datos). Comando: desde `server/`,
  `./.venv/Scripts/python.exe -m nidosync_server --config ../.e2e/config.yaml`.
  (`nidosync-admin` se invoca como `-m nidosync_server.admin_cli ...`.)
- Prueba automática reutilizable: `client/test/e2e_live_test.dart`. Solo se activa
  con `NIDOSYNC_E2E_PAIR` (JSON del QR) y `NIDOSYNC_E2E_FOLDER` (carpeta), con
  `HttpOverrides.global=null` (si no, `flutter test` finge la red y devuelve 400).
- Resultado real: 3 archivos subidos (82 B), `basura.tmp` excluido, subcarpeta
  respetada; servidor registró "3 subidos, 0 saltados, OK".
- ⚠️ `.e2e/` contiene un token y una clave privada de prueba: borrar al terminar
  (`rm -rf .e2e`).

### Siguiente paso al retomar
Opcional: **ver la app de escritorio real** (`flutter run -d windows`) y hacer el
flujo a mano (emparejar + "Subir ahora"). Después, **Tarea 5 — integración
Windows**: bandeja, inicio con el sistema y horario diario (lo que hará "pegar" el
horario de la pantalla de Ajustes).

### Decisión: ¿apoyarnos en un proyecto de GitHub? (2026-12-17)
Se investigó si convenía reutilizar un proyecto existente. **Decisión del usuario:
seguir con nuestras propias pantallas** sobre el núcleo ya hecho y probado.
Motivos:
- Lo difícil (servidor + núcleo del cliente con pinning, reanudación, no-sobrescribir,
  "solo en casa") ya está completo y probado; lo que queda (UI + empaquetado) es lo fácil.
- Las señas de identidad de NidoSync (nunca borra/sobrescribe, pinning + "en casa",
  QR, app simple para no técnicos) son justo lo que las alternativas NO hacen.
- Alternativas valoradas y descartadas como base: **restic**/**BorgBackup** (motores CLI
  append-only, sin app sencilla ni QR), **Syncthing** (sincroniza en DOS sentidos, más
  complejo), **FreeFileSync** (escritorio, sin móvil ni servidor propio), apps Flutter
  self-hosted tipo **LocalDrive**/**HomeBox** (son "Google Drive propio", no copia diaria
  en una dirección), **AbirHasanSupta/backup_server** (concepto cercano pero stack
  distinto: React Native + Python).
- Abierto a tomar **ideas de UI** (no código: NidoSync no puede incorporar código de
  terceros con licencias incompatibles) de LocalDrive/HomeBox.

**Decisión de licencia (2026-12-18):** NidoSync pasa de GPL v3 a **PolyForm Perimeter
1.0.1** (source-available). Motivo del usuario (IA-Consultoría): quiere que sea gratis
de usar (incluso por empresas para sí) pero **reservarse la reventa/comercialización**
(doble licencia: gratis + comercial de pago negociada con la asociación). El "Required
Notice" obliga a citar a la autora. No es "open source" formal.

**Autoría (2026-12-19) — IMPORTANTE:** la **autora y titular** del software es
**Carmen Prieto Mendoza** (lo desarrolla con sus recursos, sin cobrar de la asociación).
A IA-Consultoría le **cede la explotación comercial** mientras la asociación exista; si
la asociación se disuelve, **los derechos revierten a la autora**. Carmen **no cobra** por
el software mientras lo explote la asociación. Reflejado en: `LICENSE` (Required Notice),
`README.md`, `README.en.md`, `CONTRIBUTING.md`, `server/README.md` y la metadata del `.exe`
(`client/windows/runner/Runner.rc`: CompanyName + LegalCopyright). **Contacto comercial:**
`info@ia-consultoria.com`. **Email de la autora:** `creacionescpm@gmail.com`.
Autoría de los commits: **`Carmen Prieto Mendoza <creacionescpm@gmail.com>`** (historial
reescrito a su nombre).

---

## 🚧 Fase 3 — Cliente Android (EN CURSO)

Reutiliza el núcleo compartido de la Fase 2. Se construye sobre la misma base de
código; el `.apk` ya compila en el CI (ver `build.yml`).

- ✅ **Emparejar por QR (2026-12-19):** `mobile_scanner` ^5.2.3 (resuelve sin tocar
  `win32`, sin conflicto). Nueva `lib/ui/qr_scan_screen.dart` (solo Android) que lee el
  QR y vuelca su texto en el flujo de emparejar existente. Botón "Escanear QR" en
  `pairing_screen.dart` solo con `Platform.isAndroid`; en Windows sigue el pegado. Permiso
  `CAMERA` en el manifest + `android:label="NidoSync"`.
  - ✅ **PROBADO EN MÓVIL REAL (ZTE A2023G, 2026-12-19):** vía `adb` (SDK en
    `~/AppData/Local/Android/Sdk/platform-tools`; licencias aceptadas con
    `yes | flutter doctor --android-licenses`). La cámara abre, lee el QR y rellena el
    recuadro; con QR de prueba da "no encuentro el servidor" (lo esperado). Para probar se
    generó un QR de ejemplo en SVG (`qrcode` del venv del servidor, sin PNG → `SvgPathImage`).
  - 🐛→✅ **BUG release encontrado y arreglado:** en **debug** la cámara va, pero en
    **release** (lo que distribuye el CI) fallaba con `NullPointerException` de
    `mobile_scanner` (R8/minificado de AGP 9 elimina clases que ML Kit usa por reflexión).
    **Fix:** `isMinifyEnabled = false` + `isShrinkResources = false` en el bloque `release`
    de `android/app/build.gradle.kts`. Validado en el móvil con la release local.
  - Mejora: nombre de equipo por defecto en Android pasa de "localhost" a "MiMovil".
- ✅ **Acceso a archivos (2026-12-19), decidido PROBANDO EN EL MÓVIL:** se comprobó en el
  ZTE que `file_picker.getDirectoryPath()` en Android abre el **selector del sistema (SAF)**,
  que devuelve un **URI `content://`** (que `dart:io` NO puede leer) y además **bloquea
  carpetas por privacidad** ("No se puede usar esta carpeta"). → **Decisión:** en Android NO
  se usa el selector del sistema. Se usa:
  - **Permiso `MANAGE_EXTERNAL_STORAGE`** ("acceso a todos los archivos") vía
    `permission_handler` (`lib/platform/storage_access.dart`). Se puede conceder a mano o,
    en pruebas, por `adb shell appops set <pkg> MANAGE_EXTERNAL_STORAGE allow`.
  - **Explorador de carpetas propio** (`lib/ui/folder_browser_screen.dart`, `dart:io`) que
    recorre `/storage/emulated/0` y devuelve **rutas reales** que el `scanner` sí lee.
  - `FoldersScreen` usa el explorador en Android y `file_picker` en Windows.
  - ✅ **PROBADO EN MÓVIL REAL con copia de verdad (2026-12-19):** el explorador propio
    funciona (se pudo elegir *Download*, que el selector del sistema bloquea) y `dart:io` leyó
    los archivos con el permiso concedido. Matiz: en este móvil `file_picker` también devolvió
    una ruta usable para carpetas normales, pero el explorador propio no tiene las
    restricciones de SAF → se mantiene.

### ✅ Prueba de extremo a extremo REAL en móvil (2026-12-19)
Servidor de prueba en el PC (`.e2e/`, IP de WiFi `192.168.0.12:8787`) + móvil ZTE en la
misma WiFi (`192.168.0.14`). Pasos que funcionaron:
- `nidosync-admin init/pair` (venv del servidor) → QR real (SVG abierto en pantalla).
- Móvil **emparejó por QR** → `POST /pair`. Alcance LAN confirmado antes con
  `adb shell curl -k https://192.168.0.12:8787/api/v1/whoami` (200).
- Se eligió una carpeta con el **explorador propio** y **"Subir ahora"** → copia real:
  **215 archivos / 390 MB subidos** por HTTPS con pinning, por trozos reanudables;
  2ª copia **0 subidos / sin cambios** (garantía "no duplica" en vivo en Android).
- Firewall: NO hizo falta regla (el móvil alcanzó el PC directamente en la WiFi privada).
- ⚠️ Limpieza hecha: servidor parado, **`.e2e` borrado** (contenía archivos reales + clave
  privada + token) y carpeta de prueba del móvil borrada.
- Nota: el móvil quedó con la app emparejada a un servidor de prueba que ya no existe; el
  usuario puede "Desemparejar" en la app cuando quiera.
- ✅ **Copia diaria en segundo plano (2026-12-19)** con WorkManager
  (`lib/platform/background_backup.dart`). Tarea periódica con restricciones
  **red no medida (WiFi) + cargando**, que reutiliza `shouldRunBackup` + `AppState.backupNow`
  en un isolate headless. Se programa al emparejar y al activar la copia automática; se
  cancela al desactivarla o desemparejar (ganchos en `main.dart`, `settings_screen`,
  `pairing_screen`, `home_screen`). En Windows sigue el `Timer` (`DailyScheduler`).
  - **Saga de versiones de `workmanager`:** `0.5.2` usa el embedding v1 (ya eliminado de
    Flutter) → no compila; `0.9.3` (federado) compila el plugin pero **no enlaza** bajo AGP 9
    (`GeneratedPluginRegistrant: cannot find symbol WorkmanagerPlugin`); **`^0.10.0` compila
    y enlaza bien**. API: `registerPeriodicTask(..., existingWorkPolicy: ExistingPeriodicWorkPolicy.keep)`,
    `Constraints(networkType: NetworkType.unmetered, requiresCharging: true)`.
  - **APK + .exe validados en CI** con workmanager 0.10. `analyze` limpio, 49 pruebas verdes.
  - ⏳ **Pendiente de verificar en el móvil** que la tarea queda registrada y que ejecuta la
    copia (requiere WiFi+cargando+tiempo y un servidor; el USB de pruebas va a 0,2 MB/s, lo
    que ralentiza instalar). Para probar sin UI: `adb shell dumpsys jobscheduler | grep nidosync`.
- ✅ **Re-programar tras reiniciar**: lo hace **WorkManager por sí mismo** (persiste y
  reprograma tras el reinicio); no hace falta un receptor BOOT_COMPLETED propio.
- ✅ **VERIFICADO EN MÓVIL (2026-12-19):** tras instalar la app actualizada, `dumpsys
  jobscheduler` muestra el job de WorkManager (`androidx.work...SystemJobService`) registrado
  **y ejecutado** (START→STOP, `app called jobFinished`) con el móvil cargando + en WiFi; no
  volvió a copiar porque ya había copia correcta ese día (regla "una vez al día" OK).
- ✅ **Guía de batería (2026-12-19):** permiso `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` +
  botón en Ajustes (solo Android) "Permitir trabajar en segundo plano" que pide excluir la
  app de la optimización de batería (`Permission.ignoreBatteryOptimizations`).

**→ Fase 3 COMPLETA en funciones** (emparejar QR, acceso a archivos, copia real e2e, copia
diaria en 2º plano verificada, reinicio, guía de batería). Pendiente del proyecto:
instalar el servidor real en el Ubuntu, hacer público el repo, y subir versiones de las actions.
- Antes de compilar Android en local: `flutter doctor --android-licenses` (aceptar licencias).

---

## Publicación en GitHub (2026-12-18)
- Repo **privado** `iaconsultoria/NidoSync` (ORGANIZACIÓN `iaconsultoria`, no la cuenta
  `Odoolibre`). Autora de commits (desde 2026-12-19): `Carmen Prieto Mendoza <creacionescpm@gmail.com>`
  (antes figuraba `IA-Consultoria`; historial reescrito con `git filter-branch` + force-push).
- Subida: la cuenta usa SSH pero la clave no está autorizada aquí → se usó
  `gh auth setup-git` + remote **HTTPS** (con el token de `gh`). Recordarlo al volver a subir.
- **Decisión del usuario (2026-12-18): mantener PRIVADO hasta TERMINAR el proyecto; luego
  hacerlo público** (para dar a conocer la asociación).
- Pendiente de confirmar con el usuario: la web `https://ia-consultoria.com` del
  "Required Notice" (se dedujo del email; ¿es la correcta?).

## Pendientes transversales (antes de hacerlo público)
- ✅ **GitHub Actions (2026-12-19):** creados dos workflows en `.github/workflows/`:
  - `ci.yml` — en cada push/PR a `main`: `flutter analyze` + `flutter test` (cliente)
    y `pytest` (servidor). Flutter fijado a **3.50.3**, Python a **3.11**.
  - `build.yml` — al etiquetar una versión (`v*`) o a mano: compila el **.exe portable**
    de Windows (comprime `build/windows/x64/runner/Release` en un `.zip`) y el **.apk**
    de Android (firmado con la clave de depuración, vale para sideload en casa), sube
    ambos como artefactos y, en etiquetas, los **adjunta a una Release** de GitHub.
  - **ATL resuelto de forma limpia:** el runner `windows-latest` ya trae ATL/ATLMFC en el
    toolset por defecto → no hace falta el apaño manual de copiar `atlmfc` entre toolsets.
  - `flutter analyze` verificado en local: **0 problemas**.
  - ✅ **CI en verde** (2026-12-19): cliente (análisis + 49 pruebas) y servidor (pytest).
    Hizo falta arreglar `scanner_test` en Linux: `prefixesFor` usaba `p.basename` (depende
    de la plataforma); ahora el prefijo admite `\` y `/` en cualquier sistema.
  - ✅ **`build.yml` validado de punta a punta** (2026-12-19, lanzado con `workflow_dispatch`):
    genera `NidoSync-windows-portable.zip` (~12 MB) y `NidoSync-android-apk` (~23 MB).
    - **Windows (.exe):** compila a la primera → **el ATL ya no da problema en el runner**
      (gran pendiente resuelto, sin el apaño manual del toolset).
    - **Android (.apk):** costó 4 intentos. El módulo de **`file_picker` 8.x** se compila
      contra API 34 y **`flutter_plugin_android_lifecycle`** exige **36+**. Subir `file_picker`
      a 13 choca con el `win32` de `launch_at_startup` (no se tocó, para no romper Windows).
      Solución: **forzar `compileSdk = 36` en todos los módulos Android** desde
      `android/build.gradle.kts` (por reflexión; override en su propio bloque `subprojects`
      con guarda `state.executed` para evitar el error "afterEvaluate when already evaluated").
      La app también fija `compileSdk = 36` en `android/app/build.gradle.kts`.
  - ℹ️ Aviso menor de GitHub: algunas actions usan Node 20 (obsoleto) → subir versiones más
    adelante (checkout, setup-java@v5, upload-artifact, setup-python).
- ✅ **Capturas de pantalla (2026-12-19):** en `README.md` y `README.en.md` (sección
  "Capturas"), imágenes en `docs/screenshots/`. Se generan con un test etiquetado
  `screenshots` (`client/test/screenshots_test.dart`) que **renderiza cada pantalla a PNG**
  con datos de prueba y fuentes reales (`golden_toolkit`). El CI lo **excluye**
  (`flutter test --exclude-tags screenshots`) porque los golden dependen de la plataforma.
  Regenerar en Windows: `cd client && flutter test test/screenshots_test.dart --update-goldens`
  y copiar `test/goldens/*.png` a `docs/screenshots/`. La de "inicio" se muestra con una
  copia en curso a propósito (el botón "Subir ahora", con estilo propio, saldría en cajas
  en los golden). Pequeños puntos de inyección solo-pruebas añadidos: `HistoryScreen`
  (`debugStatusFuture`) y `AppState.debugSetBackupProgress`.
- Hacer el repo **público** cuando el usuario lo diga.

## Recordatorios de trabajo acordados
- Explicar cada paso en español sencillo.
- Probar siempre con **carpetas de prueba**, nunca archivos reales, hasta nueva orden.
- Pedir permiso antes de instalar/tocar el servidor.
- Trabajar directamente (sin subagentes).
