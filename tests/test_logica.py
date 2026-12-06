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


# ---- música y ventanas ----
from claudito.logica import Pulso, cornisas, linea_en, parse_lrc, posicion


def test_lrc_varias_marcas_y_etiquetas():
    l = parse_lrc("[ar:Alguien]\n[00:05.50]hola\r\n[00:01.00][01:00.00] coro \n[00:03:20]dos puntos\nsin marca")
    assert l == [(1.0, "coro"), (3.2, "dos puntos"), (5.5, "hola"), (60.0, "coro")]


def test_lrc_vacio_o_texto_que_parece_marca_pero_no():
    assert parse_lrc("") == [] and parse_lrc(None) == []
    assert parse_lrc("la hora es [12:30 pm]\n[ab:cd] nada") == []      # parece marca, no es


def test_linea_en_busca_la_ultima_que_ya_sono():
    l = [(1.0, "a"), (3.0, "b"), (5.0, "c")]
    assert linea_en(l, 0.5) == "" and linea_en(l, 1.0) == "a" and linea_en(l, 4.9) == "b" and linea_en(l, 99) == "c"
    assert linea_en([], 3) == ""


def test_posicion_extrapola_solo_si_suena_y_es_creible():
    assert posicion(10.0, 2.5, True, 200) == 12.5
    assert posicion(10.0, 2.5, False, 200) == 10.0
    assert posicion(10.0, 1e9, True, 200) == 10.0        # fecha "1601" de apps que no la llenan
    assert posicion(10.0, -3, True, 200) == 10.0


def test_pulso_detecta_golpes_y_no_en_ruido_parejo():
    p = Pulso()
    t = 0.0
    for _ in range(40):                                  # ruido parejo: sin golpes
        assert p.oir(0.2, t) is None
        t += 0.033
    assert p.oir(0.8, t) is not None                     # golpe
    assert p.oir(0.8, t + 0.05) is None                  # demasiado pegado al anterior
    q = Pulso()
    assert all(q.oir(0.0, i * 0.033) is None for i in range(30))   # silencio


def test_cornisas_anchas_bajas_y_sin_nada_encima():
    a = {"addr": "a", "x1": 100, "x2": 600, "y": 300, "h": 400}
    angosta = {"addr": "b", "x1": 700, "x2": 850, "y": 300, "h": 300}
    maximizada = {"addr": "c", "x1": 0, "x2": 1900, "y": 0, "h": 1000}
    assert [w["addr"] for w in cornisas([a, angosta])] == ["a"]
    encima = {"addr": "d", "x1": 200, "x2": 500, "y": 150, "h": 200}      # tapa el borde de a
    assert [w["addr"] for w in cornisas([a, encima])] == ["d"]
    assert cornisas([maximizada]) == []
