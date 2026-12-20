# NidoSync

**Copias de seguridad automáticas y diarias de tu PC y tu móvil a tu propio servidor de casa, solo por la red local.**

NidoSync sube una vez al día los archivos nuevos o cambiados de tu PC con Windows
y de tu móvil Android a un servidor que tienes en casa. Todo ocurre **dentro de tu
red local**: nunca por internet, sin abrir puertos en el router, sin nube y sin
intermediarios.

> 🇬🇧 English version: [README.en.md](README.en.md)

> **Licencia:** [PolyForm Perimeter 1.0.1](LICENSE) · Código visible (*source-available*): gratis para usar, de pago para revender. Autora: **Carmen Prieto Mendoza**; explotación comercial a cargo de **IA-Consultoría**.

---

## Capturas

Interfaz del cliente de escritorio (Windows). Imágenes con **datos de ejemplo**.

| Emparejar con tu servidor | Inicio: estado y copia en curso |
|:---:|:---:|
| ![Emparejar](docs/screenshots/01-emparejar.png) | ![Inicio](docs/screenshots/02-inicio.png) |
| **Carpetas a respaldar** | **Historial de copias** |
| ![Carpetas](docs/screenshots/03-carpetas.png) | ![Historial](docs/screenshots/05-historial.png) |
| **Ajustes** | |
| ![Ajustes](docs/screenshots/04-ajustes.png) | |

---

## Qué hace (y qué no hace)

- ✅ **Sube en una sola dirección**, del equipo al servidor. No es sincronización en dos sentidos.
- ✅ **Nunca borra ni sobrescribe** nada en el servidor:
  - Si un archivo ya está con el mismo contenido (misma huella SHA-256), **no lo sube**.
  - Si cambió, sube la versión nueva y **aparta la anterior** en una carpeta de versiones con la fecha.
  - Si borras un archivo en el equipo, en el servidor **no pasa nada**.
- ✅ **A prueba de cortes:** cada archivo se escribe con un nombre temporal y solo se
  coloca en su sitio si su **huella coincide**. Si una subida se corta, **se reanuda**.
- ✅ **Solo en casa:** antes de subir comprueba que estás en la red local y que responde
  **tu** servidor (certificado propio fijado al emparejar), no otro.
- ✅ **Automático y diario** a la hora que elijas (por defecto, las **14:00**), con reintentos.
- ✅ **Privacidad:** el repositorio no contiene ni IPs, ni tokens, ni certificados, ni
  nombres de tus carpetas. Todo eso se crea al instalar.

---

## Cómo funciona (arquitectura)

```
   PC Windows 11 ─┐
                  │   HTTPS cifrado, SOLO red local
   Móvil Android ─┴───────────────►  Servidor (Ubuntu, IP fija en la LAN)
                                      · Servicio NidoSync (FastAPI + systemd)
                                      · Escucha solo en la IP de tu LAN
                                      · Prioridad baja (nice / ionice)
                                      · Guarda en ~/Servidor/NidoSync/<equipo>/
                                         └─ entra en tu copia diaria de las 09:00
```

- **Un token por equipo**, revocable.
- **TLS con certificado propio**, cuya huella fija el equipo al emparejar: así sabe que
  habla con *tu* servidor y no con otro que suplante la IP.
- **Rutas saneadas:** un equipo nunca puede escribir fuera de su carpeta (se rechazan
  `..`, rutas absolutas y letras de unidad).

### Estado del proyecto por fases

| Fase | Componente | Estado |
|------|------------|--------|
| 1 | **Servidor** (Python / FastAPI / systemd) | ✅ Funcional y con pruebas |
| 2 | **Cliente Windows** (Flutter) | ✅ Funcional (probado) |
| 3 | **Cliente Android** (Flutter) | ✅ Funcional (probado en móvil real) |

---

## Instalar el servidor (Ubuntu 24.04)

> Necesitas tu servidor con una **IP fija en la red local** (por ejemplo `192.168.1.50`).

1. Pon el código en el servidor. Como el repositorio es público, lo más cómodo es
   clonarlo directamente (también puedes copiar la carpeta `server/` con un USB o `scp`):

   ```bash
   git clone https://github.com/iaconsultoria/NidoSync.git
   ```
2. Entra en la carpeta `server/` y lanza el instalador indicando la IP de tu servidor:

   ```bash
   cd NidoSync/server
   sudo bash install.sh --bind-host 192.168.1.50
   ```

   El instalador:
   - crea un entorno virtual en `/opt/nidosync` e instala el servicio;
   - genera la configuración y el **certificado propio**;
   - instala un **servicio systemd** con **prioridad baja** que escucha **solo** en esa IP;
   - lo deja arrancado y activado al encender.

3. Comprueba que está en marcha:

   ```bash
   systemctl status nidosync
   journalctl -u nidosync -f      # ver el registro en vivo
   ```

Opciones útiles: `--port`, `--server-name`, `--data-dir`, `--user`.
Ejecuta `./install.sh --help` para verlas.

### Emparejar un equipo

En el servidor, genera un código/QR de emparejamiento (válido unos minutos):

```bash
sudo -u TU_USUARIO /opt/nidosync/venv/bin/nidosync-admin pair --config /etc/nidosync/config.yaml
```

Verás un **QR** y un **código** en el terminal. En la app (Windows/Android) pulsa
«Emparejar» y escanea el QR o teclea el código. El equipo guardará de forma segura
la IP, el certificado y su token.

### Ver estado y revocar equipos

```bash
# Estado de cada equipo (última subida, archivos, errores)
sudo -u TU_USUARIO /opt/nidosync/venv/bin/nidosync-admin status --config /etc/nidosync/config.yaml

# Revocar el acceso de un equipo
sudo -u TU_USUARIO /opt/nidosync/venv/bin/nidosync-admin revoke --config /etc/nidosync/config.yaml --device NombreDelEquipo
```

---

## Instalar la app en Windows y Android

🚧 En construcción (Fases 2 y 3). Cuando estén listas:

- **Windows:** ejecutable portable y, después, instalador; icono junto al reloj con el estado.
- **Android:** APK (instalación manual desde GitHub) con tarea diaria en WiFi sin coste.

---

## Desarrollo y pruebas (servidor)

```bash
cd server
python3 -m venv .venv
.venv/bin/pip install -r requirements-dev.txt    # en Windows: .venv\Scripts\pip
.venv/bin/pytest                                  # ejecuta todas las pruebas
```

Las pruebas cubren, entre otras cosas: **no sobrescribir**, **apartar versiones**,
**reanudar subidas cortadas**, **rechazar rutas peligrosas**, **no actuar fuera de casa**
y un **flujo completo sobre TLS real**.

---

## Seguridad y privacidad

- El servidor **solo** escucha en la IP de tu red local. No abras puertos en el router.
- Comunicación cifrada (TLS) con certificado propio, fijado en el emparejamiento.
- Tokens guardados **solo como huella** en el servidor; revocables.
- Límite de tamaño por archivo configurable.
- El repositorio no incluye ningún dato privado (ver [.gitignore](.gitignore)).

---

## Licencia

NidoSync es **software de código visible (*source-available*)** —no "código abierto"
en sentido estricto, porque restringe la reventa— publicado bajo la
**PolyForm Perimeter License 1.0.1**. Consulta el archivo [LICENSE](LICENSE).

En lenguaje sencillo:

- ✅ **Úsalo gratis** para lo que quieras (en casa o dentro de tu empresa) y modifícalo para ti.
- ✅ Puedes compartirlo **conservando los créditos** (el aviso de copyright de la autora).
- ❌ **No puedes revenderlo** ni ofrecer un producto o servicio que **compita** con NidoSync.
- 💼 ¿Uso comercial o reventa? Se negocia con la asociación: **info@ia-consultoria.com**.

Obra de **Carmen Prieto Mendoza** (autora y titular). La **explotación comercial** está
cedida a la **Asociación para la innovación y automatización en consultoría tecnológica
e inteligencia artificial (IA-Consultoría)** mientras la asociación exista; si se
disuelve, los derechos revierten a la autora.

> Required Notice: Copyright © 2026 Carmen Prieto Mendoza · Explotación y licenciamiento
> comercial cedidos a la Asociación IA-Consultoría
> (https://ia-consultoria.com · info@ia-consultoria.com)
