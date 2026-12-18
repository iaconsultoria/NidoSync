"""Rechazar rutas peligrosas: un equipo no puede escribir fuera de su carpeta."""
import pytest

from nidosync_server.pathsafe import UnsafePathError, safe_device_name, safe_join


@pytest.mark.parametrize(
    "bad",
    [
        "../fuera.txt",
        "a/../../fuera.txt",
        "/etc/passwd",
        "\\\\servidor\\c$\\cosa",
        "C:/Windows/system32/x.dll",
        "c:\\secretos.txt",
        "..",
        "",
        "   ",
        "con\x00nulo.txt",
        "sub/../../../x",
    ],
)
def test_rutas_peligrosas_se_rechazan(tmp_path, bad):
    with pytest.raises(UnsafePathError):
        safe_join(tmp_path, bad)


@pytest.mark.parametrize(
    "good",
    [
        "documento.txt",
        "Documentos/informe.pdf",
        "fotos/2026/enero/IMG_0001.jpg",
        "carpeta con espacios/archivo ñ áéí.txt",
        "./a/./b.txt",
    ],
)
def test_rutas_normales_se_aceptan(tmp_path, good):
    resultado = safe_join(tmp_path, good)
    # Debe quedar dentro de la carpeta del equipo.
    assert str(resultado).startswith(str(tmp_path.resolve()))


def test_nombre_equipo_saneado():
    assert safe_device_name("Mi PC") == "Mi-PC"
    assert safe_device_name("  portátil/raro  ") == "portátil-raro"
    with pytest.raises(UnsafePathError):
        safe_device_name("..")
    with pytest.raises(UnsafePathError):
        safe_device_name("   ")
