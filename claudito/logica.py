"""Lógica pura (sin Qt ni Windows) para poder probarla en cualquier sistema."""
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
