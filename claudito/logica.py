"""Lógica pura (sin Qt ni Windows) para poder probarla en cualquier sistema."""
import re
from datetime import date, timedelta


def actualizar_estado(estado: dict, hoy: date, minutos: int) -> dict:
    """Suma minutos de uso al día; la racha sigue si ayer también se usó, si no vuelve a 1."""
    d = hoy.isoformat()
    dia = estado.get("dia") if isinstance(estado.get("dia"), str) else ""
    ultimo = estado.get("ultimo") if isinstance(estado.get("ultimo"), str) else ""
    racha = estado.get("racha") if isinstance(estado.get("racha"), int) else 0
    previos = estado.get("minutos") if isinstance(estado.get("minutos"), int) and dia == d else 0
    if ultimo != d:
        racha = racha + 1 if ultimo == (hoy - timedelta(days=1)).isoformat() else 1
    return {"dia": d, "minutos": previos + minutos, "racha": max(1, racha), "ultimo": d}


def frutos(minutos: int) -> int:
    """Un fruto en el árbol por cada media hora de uso hoy, hasta 12."""
    return min(12, max(0, minutos) // 30)


def es_pantalla_completa(ventana: tuple, monitor: tuple, holgura: int = 10) -> bool:
    """(izq, arriba, der, abajo): la ventana cubre todo el monitor (juego, video), no solo maximizada."""
    return (ventana[0] <= monitor[0] + holgura and ventana[1] <= monitor[1] + holgura
            and ventana[2] >= monitor[2] - holgura and ventana[3] >= monitor[3] - holgura)


def nuevas(antes: set, ahora: set) -> set:
    return ahora - antes


# ---- música (Windows: SMTC + medidor de audio + letras de LRCLIB) ----
_MARCA = re.compile(r"^\s*\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]")


def parse_lrc(texto) -> list:
    """LRC sincronizado → [(segundos, línea)] ordenado; varias marcas por línea, ignora [ar:...]. Igual que parse.js."""
    out = []
    for fila in str(texto or "").splitlines():
        marcas, resto = [], fila
        while (m := _MARCA.match(resto)):
            marcas.append(int(m[1]) * 60 + float(m[2].replace(":", ".")))
            resto = resto[m.end():]
        out += [(t, resto.strip()) for t in marcas]
    return sorted(out)


def linea_en(lineas: list, pos: float) -> str:
    """La línea que suena en `pos` segundos ("" antes de la primera)."""
    actual = ""
    for t, l in lineas:
        if t > pos:
            break
        actual = l
    return actual


def posicion(pos: float, hace: float, sonando: bool, duracion: float) -> float:
    """Windows da la posición del último aviso de la app: se le suma lo que pasó desde entonces si suena."""
    if not sonando or hace < 0 or hace > max(duracion, 1):
        return pos           # apps que no llenan la fecha mandan 1601: no se extrapola
    return pos + hace


class Pulso:
    """Golpes de la música a partir del pico de volumen (~30 lecturas por segundo), como el kick de cava."""

    def __init__(self):
        self.media, self.ultimo = None, -9.0

    def oir(self, pico: float, t: float):
        """Fuerza 0..1 si este pico es un golpe, si no None."""
        media = pico if self.media is None else self.media
        self.media = media * 0.9 + pico * 0.1
        if pico < 0.04 or pico < media * 1.5 or t - self.ultimo < 0.28:
            return None
        self.ultimo = t
        return min(1.0, (pico - media) / max(media, 0.05))


# ---- ventanas = cornisas por donde camina (misma regla que PetLayer.qml) ----
def cornisas(wins: list) -> list:
    """Anchas, no pegadas arriba (maximizadas no) y sin otra ventana tapando el borde ni el sitio encima."""
    return [l for l in wins if l["x2"] - l["x1"] > 200 and l["y"] > 130
            and not any(w["addr"] != l["addr"] and w["x1"] < l["x2"] and w["x2"] > l["x1"]
                        and w["y"] < l["y"] and w["y"] + w["h"] > l["y"] - 100 for w in wins)]
