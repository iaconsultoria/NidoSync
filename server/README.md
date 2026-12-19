# NidoSync · servidor

Servicio del servidor de NidoSync: recibe subidas de una sola dirección
(equipo → servidor) por la red local. **Nunca borra ni sobrescribe**; si un
archivo cambia, aparta la versión anterior. Pensado para un servidor modesto
(Ubuntu), con prioridad baja y escuchando solo en la IP de la red local.

La documentación completa (instalación, emparejamiento, arquitectura) está en el
[README principal del proyecto](../README.md).

## Instalación rápida

```bash
sudo ./install.sh --bind-host 192.168.1.50
```

## Desarrollo

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements-dev.txt
.venv/bin/pytest
```

Licencia: [PolyForm Perimeter 1.0.1](../LICENSE) (código visible; gratis para usar,
de pago para revender). Autora: Carmen Prieto Mendoza; explotación comercial a cargo
de IA-Consultoría (info@ia-consultoria.com).
