"""No hacer nada fuera de casa: logica de verificacion del servidor propio."""
from nidosync_server.homecheck import (
    HomeExpectation,
    HomeObservation,
    evaluate_home,
)

ESPERADO = HomeExpectation(server_id="mi-servidor", cert_fingerprint_sha256="abc123")


def test_en_casa_todo_coincide():
    obs = HomeObservation(reachable=True, cert_fingerprint_sha256="abc123", server_id="mi-servidor")
    r = evaluate_home(ESPERADO, obs)
    assert r.is_home


def test_no_responde_el_servidor():
    obs = HomeObservation(reachable=False, cert_fingerprint_sha256=None, server_id=None)
    r = evaluate_home(ESPERADO, obs)
    assert not r.is_home
    assert not r.reachable


def test_otro_servidor_con_certificado_distinto():
    # Alguien responde en la misma IP pero con otro certificado.
    obs = HomeObservation(reachable=True, cert_fingerprint_sha256="distinto", server_id="mi-servidor")
    r = evaluate_home(ESPERADO, obs)
    assert not r.is_home
    assert not r.cert_match


def test_servidor_distinto_mismo_certificado_imposible_pero_id_no_cuadra():
    obs = HomeObservation(reachable=True, cert_fingerprint_sha256="abc123", server_id="otro")
    r = evaluate_home(ESPERADO, obs)
    assert not r.is_home
    assert r.cert_match and not r.server_id_match
