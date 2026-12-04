from datetime import date

from claudito.logica import actualizar_estado, es_pantalla_completa, frutos, nuevas

HOY = date(2026, 12, 4)


def test_primer_dia_empieza_racha_en_1():
    e = actualizar_estado({}, HOY, 1)
    assert e == {"dia": "2026-12-04", "minutos": 1, "racha": 1, "ultimo": "2026-12-04"}


def test_mismo_dia_suma_minutos_sin_tocar_racha():
    e = actualizar_estado({"dia": "2026-12-04", "minutos": 10, "racha": 3, "ultimo": "2026-12-04"}, HOY, 1)
    assert e["minutos"] == 11 and e["racha"] == 3


def test_dia_siguiente_sigue_la_racha_y_reinicia_minutos():
    e = actualizar_estado({"dia": "2026-12-03", "minutos": 90, "racha": 3, "ultimo": "2026-12-03"}, HOY, 1)
    assert e["minutos"] == 1 and e["racha"] == 4 and e["dia"] == "2026-12-04"


def test_un_dia_sin_usarla_corta_la_racha():
    e = actualizar_estado({"dia": "2026-12-01", "minutos": 5, "racha": 7, "ultimo": "2026-12-01"}, HOY, 1)
    assert e["racha"] == 1


def test_estado_corrupto_no_revienta():
    e = actualizar_estado({"dia": "basura", "minutos": "x", "racha": None, "ultimo": 42}, HOY, 1)
    assert e == {"dia": "2026-12-04", "minutos": 1, "racha": 1, "ultimo": "2026-12-04"}


def test_frutos_uno_cada_media_hora_con_tope():
    assert frutos(0) == 0
    assert frutos(29) == 0
    assert frutos(30) == 1
    assert frutos(10_000) == 12


def test_pantalla_completa_cuando_cubre_el_monitor():
    assert es_pantalla_completa((0, 0, 1920, 1080), (0, 0, 1920, 1080))
    assert es_pantalla_completa((-8, -8, 1928, 1088), (0, 0, 1920, 1080))   # bordes invisibles de Windows


def test_ventana_maximizada_no_es_pantalla_completa():
    # maximizada deja visible la barra de tareas: no cubre el monitor entero
    assert not es_pantalla_completa((0, 0, 1920, 1040), (0, 0, 1920, 1080))


def test_segundo_monitor():
    assert es_pantalla_completa((1920, 0, 3840, 1080), (1920, 0, 3840, 1080))
    assert not es_pantalla_completa((0, 0, 1920, 1080), (1920, 0, 3840, 1080))


def test_nuevas_solo_las_que_no_estaban():
    assert nuevas({1, 2}, {1, 2, 3}) == {3}
    assert nuevas({1, 2}, {2}) == set()
    assert nuevas(set(), {5}) == {5}
