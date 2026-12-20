# NidoSync

**Automatic daily backups of your PC and phone to your own home server, over the local network only.**

NidoSync uploads the new or changed files from your Windows PC and Android phone to a
server you keep at home, once a day. Everything happens **inside your local network**:
never over the internet, no router ports opened, no cloud, no third parties.

> 🇪🇸 Versión en español: [README.md](README.md)

> **License:** [PolyForm Perimeter 1.0.1](LICENSE) · Source-available: free to use, paid to resell. Author: **Carmen Prieto Mendoza**; commercial exploitation managed by **IA-Consultoría**.

---

## Screenshots

Desktop client UI (Windows). Images use **sample data**.

| Pair with your server | Home: status and backup in progress |
|:---:|:---:|
| ![Pair](docs/screenshots/01-emparejar.png) | ![Home](docs/screenshots/02-inicio.png) |
| **Folders to back up** | **Backup history** |
| ![Folders](docs/screenshots/03-carpetas.png) | ![History](docs/screenshots/05-historial.png) |
| **Settings** | |
| ![Settings](docs/screenshots/04-ajustes.png) | |

---

## What it does (and doesn't)

- ✅ **One-way upload**, device → server. Not a two-way sync.
- ✅ **Never deletes or overwrites** anything on the server:
  - Same content already there (same SHA-256)? It **skips** it.
  - Changed? It uploads the new one and **moves the old one aside** into a dated versions folder.
  - Delete a file on the device? **Nothing happens** on the server.
- ✅ **Crash-safe:** each file is written to a temporary name and only put in place if its
  **hash matches**. Interrupted uploads **resume**.
- ✅ **Home only:** before uploading it checks you are on the local network and that **your**
  server answers (its own certificate, pinned at pairing time), not a different one.
- ✅ **Automatic and daily** at your chosen time (default **14:00**), with retries.
- ✅ **Privacy:** the repository contains no IPs, tokens, certificates or real folder names.
  All of that is created at install time.

---

## Architecture

```
   Windows 11 PC ─┐
                  │   encrypted HTTPS, LAN only
   Android phone ─┴───────────────►  Server (Ubuntu, fixed LAN IP)
                                      · NidoSync service (FastAPI + systemd)
                                      · Listens only on your LAN IP
                                      · Low priority (nice / ionice)
                                      · Stores under ~/Servidor/NidoSync/<device>/
                                         └─ included in your 09:00 daily backup
```

- **One token per device**, revocable.
- **TLS with a self-signed certificate** whose fingerprint the device pins at pairing time.
- **Sanitized paths:** a device can never write outside its own folder.

### Project status by phase

| Phase | Component | Status |
|-------|-----------|--------|
| 1 | **Server** (Python / FastAPI / systemd) | ✅ Working, tested |
| 2 | **Windows client** (Flutter) | ✅ Working (tested) |
| 3 | **Android client** (Flutter) | ✅ Working (tested on a real phone) |

---

## Install the server (Ubuntu 24.04)

Your server needs a **fixed LAN IP** (e.g. `192.168.1.50`).

The repository is public, so the easiest way is to clone it on the server (you can
also copy the `server/` folder with a USB stick or `scp`):

```bash
git clone https://github.com/iaconsultoria/NidoSync.git
cd NidoSync/server
sudo bash install.sh --bind-host 192.168.1.50
```

Then pair a device:

```bash
sudo -u YOUR_USER /opt/nidosync/venv/bin/nidosync-admin pair --config /etc/nidosync/config.yaml
```

Scan the QR (or type the code) in the app. See status / revoke:

```bash
nidosync-admin status --config /etc/nidosync/config.yaml
nidosync-admin revoke --config /etc/nidosync/config.yaml --device DeviceName
```

---

## Development & tests (server)

```bash
cd server
python3 -m venv .venv
.venv/bin/pip install -r requirements-dev.txt
.venv/bin/pytest
```

Tests cover: no-overwrite, versioning, resumable uploads, rejecting unsafe paths,
doing nothing when not at home, and a full flow over real TLS.

---

## License

NidoSync is **source-available software** —not "open source" in the strict sense,
because it restricts reselling— released under the **PolyForm Perimeter License 1.0.1**.
See [LICENSE](LICENSE).

In plain words:

- ✅ **Use it for free** for any purpose (at home or inside your company) and modify it for yourself.
- ✅ You may share it **keeping the credits** (the author's copyright notice).
- ❌ You may **not resell it** or offer a product/service that **competes** with NidoSync.
- 💼 Commercial use or reselling? Talk to the association: **info@ia-consultoria.com**.

A work by **Carmen Prieto Mendoza** (author and rights holder). The **commercial
exploitation** is assigned to the **Asociación para la innovación y automatización en
consultoría tecnológica e inteligencia artificial (IA-Consultoría)** for as long as the
association exists; if it is dissolved, the rights revert to the author.

> Required Notice: Copyright © 2026 Carmen Prieto Mendoza · Commercial exploitation and
> licensing assigned to the Asociación IA-Consultoría
> (https://ia-consultoria.com · info@ia-consultoria.com)
