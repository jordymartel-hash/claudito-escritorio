"""Claudito de escritorio: el árbol pixel con Claudito y su amigo Michi, en una ventana transparente
siempre encima que solo atrapa el mouse sobre ellos. QML de ~/dotfiles/quickshell (Pet, Buddy, PixelTree)."""
import argparse
import json
import os
import sys
import time
from datetime import date
from pathlib import Path

import psutil
from PySide6.QtCore import (Property, QLockFile, QObject, QPointF, QStandardPaths, Qt, QTimer, QUrl, Signal,
                            Slot, qInstallMessageHandler)
from PySide6.QtGui import QColor, QCursor, QIcon, QPainter, QPixmap
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuick import QQuickWindow, QSGRendererInterface
from PySide6.QtWidgets import QApplication, QInputDialog, QMenu, QSystemTrayIcon

from . import sistema_windows as win
from .logica import actualizar_estado, cornisas, frutos, nuevas
from .musica import Musica

# por defecto: Lima (cambiable en config.json, junto al estado)
CONFIG_INICIAL = {"nombre": "", "ciudad": "Lima", "lat": -12.05, "lon": -77.04}


def recurso(rel: str) -> Path:
    """Ruta a un archivo del paquete, también dentro del .exe de PyInstaller (sys._MEIPASS)."""
    base = Path(getattr(sys, "_MEIPASS", Path(__file__).resolve().parent.parent))
    return base / rel


def carpeta_datos() -> Path:
    d = Path(QStandardPaths.writableLocation(QStandardPaths.AppDataLocation))
    d.mkdir(parents=True, exist_ok=True)
    return d


def leer_json(ruta: Path, defecto: dict) -> dict:
    try:
        datos = json.loads(ruta.read_text(encoding="utf-8"))
        return {**defecto, **datos} if isinstance(datos, dict) else dict(defecto)
    except (OSError, ValueError):
        return dict(defecto)


def escribir_json(ruta: Path, datos: dict) -> None:
    tmp = ruta.with_suffix(".tmp")
    tmp.write_text(json.dumps(datos, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(tmp, ruta)          # atómico: un corte de luz no deja el archivo a medias


def dibujar_icono(px: int = 64) -> QPixmap:
    """Claudito en 16×16, para la bandeja y el .ico."""
    pm = QPixmap(px, px)
    pm.fill(Qt.transparent)
    p = QPainter(pm)
    c = px / 16
    def s(x, y, col):
        p.fillRect(int(x * c), int(y * c), int(c + 0.99), int(c + 0.99), QColor(col))
    for y, a, b in [(4, 5, 9), (5, 4, 10), (6, 3, 11), (7, 3, 11), (8, 3, 11), (9, 3, 11), (10, 4, 10)]:
        for x in range(a, b + 1):
            s(x, y + 2, "#d97757")
    for x, y in [(7, 1), (6, 2), (8, 2), (7, 3)]:
        s(x, y + 1, "#f5ece4")
    for x in (5, 9):
        s(x, 9, "#1f1e1d"); s(x, 10, "#1f1e1d")
    p.end()
    return pm


class Sistema(QObject):
    cambio = Signal()
    cursorCambio = Signal()
    terminalAbierta = Signal()
    llamarMichi = Signal()
    pedirPronostico = Signal()
    pruebaAccion = Signal(str)
    musicaCambio = Signal()
    ritmoCambio = Signal()
    ventanasCambio = Signal()

    def __init__(self, config: dict, estado: dict, ruta_estado: Path):
        super().__init__()
        self._cfg, self._estado, self._ruta_estado = config, estado, ruta_estado
        self._bat, self._carga, self._cpu, self._ram, self._disco, self._uptime = -1, False, 0.0, 0.0, 0.0, 0.0
        self._full, self._oculto, self._cursor, self._terms = False, False, QPointF(-9999, -9999), 0
        self.ventana = None
        self._vistas = win.terminales_abiertas()
        self._wins, self._cornisas = [], []
        self.musica = Musica()
        self._mus, self._golpes, self._kick = (False, "", ""), 0, 0.0
        if self._estado.get("dia") != date.today().isoformat():
            self._estado = {**self._estado, "minutos": 0}     # día nuevo: los frutos de ayer no se muestran
        psutil.cpu_percent(None)       # la primera lectura siempre da 0: se descarta

    # ---- propiedades que lee el QML ----
    nombre = Property(str, lambda s: s._cfg.get("nombre") or "amiga", notify=cambio)
    ciudad = Property(str, lambda s: str(s._cfg.get("ciudad", "Lima")), notify=cambio)
    lat = Property(float, lambda s: float(s._cfg.get("lat", -12.05)), notify=cambio)
    lon = Property(float, lambda s: float(s._cfg.get("lon", -77.04)), notify=cambio)
    bateria = Property(int, lambda s: s._bat, notify=cambio)
    cargando = Property(bool, lambda s: s._carga, notify=cambio)
    cpu = Property(float, lambda s: s._cpu, notify=cambio)
    ram = Property(float, lambda s: s._ram, notify=cambio)
    disco = Property(float, lambda s: s._disco, notify=cambio)
    uptimeH = Property(float, lambda s: s._uptime, notify=cambio)
    pantallaCompleta = Property(bool, lambda s: s._full, notify=cambio)
    oculto = Property(bool, lambda s: s._oculto, notify=cambio)
    terminales = Property(int, lambda s: s._terms, notify=cambio)
    frutos = Property(int, lambda s: frutos(s._estado.get("minutos", 0)), notify=cambio)
    racha = Property(int, lambda s: int(s._estado.get("racha", 0)), notify=cambio)
    minutos = Property(int, lambda s: int(s._estado.get("minutos", 0)), notify=cambio)
    cursor = Property(QPointF, lambda s: s._cursor, notify=cursorCambio)
    sonando = Property(bool, lambda s: s._mus[0], notify=musicaCambio)
    cancion = Property(str, lambda s: s._mus[1], notify=musicaCambio)
    letra = Property(str, lambda s: s._mus[2], notify=musicaCambio)
    golpes = Property(int, lambda s: s._golpes, notify=ritmoCambio)
    kick = Property(float, lambda s: s._kick, notify=ritmoCambio)
    nivel = Property(float, lambda s: s.musica.nivel, notify=ritmoCambio)
    ventanas = Property("QVariantList", lambda s: s._wins, notify=ventanasCambio)
    cornisas = Property("QVariantList", lambda s: s._cornisas, notify=ventanasCambio)

    @Slot(bool)
    def setInteractivo(self, si: bool) -> None:
        if self.ventana is not None:
            win.atravesable(int(self.ventana.winId()), not si)

    def set_oculto(self, si: bool) -> None:
        self._oculto = si
        self.cambio.emit()

    # ---- sondeos ----
    def leer_cursor(self) -> None:
        if self.ventana is None:
            return
        g, w = QCursor.pos(), self.ventana.position()
        p = QPointF(g.x() - w.x(), g.y() - w.y())
        if p != self._cursor:
            self._cursor = p
            self.cursorCambio.emit()

    def leer_stats(self) -> None:
        self._cpu = psutil.cpu_percent(None) / 100
        self._ram = psutil.virtual_memory().percent / 100
        try:
            self._disco = psutil.disk_usage(os.environ.get("SystemDrive", "C:") + "\\" if win.ES_WINDOWS else "/").percent / 100
        except OSError:
            self._disco = 0.0
        b = psutil.sensors_battery()
        self._bat, self._carga = (int(b.percent), bool(b.power_plugged)) if b else (-1, False)
        self._uptime = (time.time() - psutil.boot_time()) / 3600
        self.cambio.emit()

    def leer_ventanas(self) -> None:
        full = win.hay_pantalla_completa(int(self.ventana.winId())) if self.ventana is not None else False
        ahora = win.terminales_abiertas()
        abiertas = nuevas(self._vistas, ahora)
        self._vistas = ahora
        if full != self._full or len(ahora) != self._terms:
            self._full, self._terms = full, len(ahora)
            self.cambio.emit()
        if abiertas:
            self.terminalAbierta.emit()
        self.leer_cornisas()

    def leer_cornisas(self) -> None:
        if self.ventana is None:
            return
        # Win32 da píxeles físicos y Qt lógicos
        # shortcut: divide por la escala del monitor principal (origen 0,0); en un 2.º monitor con otra escala se corre
        k = self.ventana.screen().devicePixelRatio() if self.ventana.screen() else 1.0
        ox, oy, w, h = self.ventana.x(), self.ventana.y(), self.ventana.width(), self.ventana.height()
        arriba = None
        wins = []
        for hwnd, izq, sup, der, inf, clase in win.ventanas(int(self.ventana.winId())):
            x1, x2, y, y2 = izq / k - ox, der / k - ox, sup / k - oy, inf / k - oy
            if x2 <= 0 or x1 >= w or y2 <= 0 or y >= h:
                continue                     # en otro monitor
            arriba = arriba or hwnd
            wins.append({"addr": str(hwnd), "x1": round(x1), "x2": round(x2), "y": round(y), "h": round(y2 - y),
                         "cls": clase, "focus": hwnd == arriba})
        if wins != self._wins:
            self._wins, self._cornisas = wins, cornisas(wins)
            self.ventanasCambio.emit()

    def leer_musica(self) -> None:
        m = self.musica
        mus = (m.sonando, m.titulo if m.sonando else "", m.linea())
        if mus != self._mus:
            self._mus = mus
            self.musicaCambio.emit()

    def leer_ritmo(self) -> None:
        g, k = self.musica.golpes, round(self.musica.kick, 2)
        if g != self._golpes or k != self._kick:
            self._golpes, self._kick = g, k
            self.ritmoCambio.emit()

    def contar_minuto(self) -> None:
        if self._oculto or self._full:
            return
        self._estado = actualizar_estado(self._estado, date.today(), 1)
        try:
            escribir_json(self._ruta_estado, self._estado)
        except OSError:
            pass                       # sin disco no se pierde nada importante: solo la racha
        self.cambio.emit()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--prueba", type=float, help="segundos y salir (pruebas)")
    ap.add_argument("--captura", help="guardar una imagen de la ventana al terminar la prueba")
    ap.add_argument("--accion", action="append", default=[], help="acción de Claudito a disparar en la prueba")
    ap.add_argument("--amigo", action="store_true", help="llamar a Michi en la prueba")
    ap.add_argument("--log", help="escribir avisos y errores a este archivo (el .exe no tiene consola)")
    args = ap.parse_args()

    salida = open(args.log, "w", encoding="utf-8") if args.log else sys.stderr   # en el .exe sin consola, stderr es None
    def escribir(t):
        if salida:
            salida.write(t + "\n")
            salida.flush()

    avisos, errores = [], []
    def capturar(modo, ctx, msg):
        if "qml" in msg.lower() or (ctx.file or "").endswith(".qml") or (ctx.category or "").startswith("qt.network"):
            avisos.append(msg)
        escribir(msg)
    qInstallMessageHandler(capturar)
    def excepcion(tipo, valor, tb):
        import traceback
        errores.append(valor)
        escribir("".join(traceback.format_exception(tipo, valor, tb)))
    sys.excepthook = excepcion          # una excepción dentro de un temporizador no cierra la app: se anota

    if args.prueba and os.environ.get("QT_QPA_PLATFORM", "").startswith("offscreen"):
        QQuickWindow.setGraphicsApi(QSGRendererInterface.Software)   # sin GPU (CI/Linux); en Windows se prueba el render real
    app = QApplication(sys.argv)
    app.setApplicationName("Claudito")
    app.setOrganizationName("Claudito")
    app.setQuitOnLastWindowClosed(False)
    icono = QIcon(dibujar_icono())
    app.setWindowIcon(icono)

    datos = carpeta_datos()
    candado = QLockFile(str(datos / "claudito.lock"))
    if not args.prueba and not candado.tryLock(100):
        return 0                       # ya hay un Claudito corriendo

    ruta_cfg, ruta_estado = datos / "config.json", datos / "estado.json"
    config = leer_json(ruta_cfg, CONFIG_INICIAL)
    primera_vez = not ruta_cfg.exists()
    if args.prueba:
        config["nombre"] = config["nombre"] or "Prueba"
    elif not config["nombre"]:
        nombre, ok = QInputDialog.getText(None, "Claudito", "¡Hola! Soy Claudito 🧡\n¿Cómo te llamas?")
        config["nombre"] = nombre.strip()[:24] if ok and nombre.strip() else "amiga"
    if not args.prueba:
        escribir_json(ruta_cfg, config)
        if primera_vez:
            win.poner_inicio_automatico(True)     # regalo: que aparezca solo al prender la laptop

    sistema = Sistema(config, leer_json(ruta_estado, {}), ruta_estado)
    sistema.leer_stats()
    sistema.musica.iniciar()

    engine = QQmlApplicationEngine()
    engine.setInitialProperties({"sistema": sistema})
    engine.load(QUrl.fromLocalFile(str(recurso("qml/Main.qml"))))
    if not engine.rootObjects():
        return 1
    ventana = engine.rootObjects()[0]
    sistema.ventana = ventana

    def ajustar():
        g = app.primaryScreen().availableGeometry()    # sin la barra de tareas
        ventana.setGeometry(g)
    ajustar()
    def seguir_pantalla(pantalla):
        pantalla.availableGeometryChanged.connect(lambda _: ajustar())
        ajustar()
    seguir_pantalla(app.primaryScreen())
    app.primaryScreenChanged.connect(seguir_pantalla)     # monitor externo, dock
    win.preparar_ventana(int(ventana.winId()))

    t = []
    for ms, fn in [(50, sistema.leer_cursor), (3000, sistema.leer_stats), (500, sistema.leer_ventanas), (60000, sistema.contar_minuto),
                  (250, sistema.leer_musica), (33, sistema.leer_ritmo)]:
        tm = QTimer(interval=ms)
        tm.timeout.connect(fn)
        tm.start()
        t.append(tm)

    # bandeja: lo que ella puede hacer sin abrir nada
    bandeja = QSystemTrayIcon(icono)
    bandeja.setToolTip("Claudito")
    menu = QMenu()
    menu.addAction("Llamar a Michi", sistema.llamarMichi.emit)
    menu.addAction("¿Qué clima hace?", sistema.pedirPronostico.emit)
    ocultar = menu.addAction("Ocultar a Claudito")
    ocultar.setCheckable(True)
    ocultar.toggled.connect(sistema.set_oculto)
    if win.ES_WINDOWS and getattr(sys, "frozen", False):
        auto = menu.addAction("Iniciar con Windows")
        auto.setCheckable(True)
        auto.setChecked(win.inicio_automatico())
        auto.toggled.connect(win.poner_inicio_automatico)
    menu.addSeparator()
    menu.addAction("Salir", app.quit)
    bandeja.setContextMenu(menu)
    if not args.prueba:
        bandeja.show()

    if args.prueba:
        if args.amigo:
            QTimer.singleShot(1500, sistema.llamarMichi.emit)
        for i, a in enumerate(args.accion):
            QTimer.singleShot(2500 + i * 4000, lambda a=a: sistema.pruebaAccion.emit(a))
        def terminar():
            if args.captura:
                ventana.grabWindow().save(args.captura)
            sistema.leer_cornisas()
            escribir(f"ventanas: {len(sistema.ventanas)}, cornisas: {len(sistema.cornisas)}, "
                     f"música: {'suena ' + sistema.cancion if sistema.sonando else 'nada'}")
            for e in sistema.musica.errores:
                escribir(e)
                if e.startswith("falta"):          # el .exe salió sin winrt/pycaw: eso sí es un error
                    errores.append(e)
            sin_clima = args.prueba >= 8 and ventana.property("wcode") == -1
            if sin_clima:
                escribir("el clima no llegó (¿falta el plugin TLS de Qt o no hay red?)")
            app.exit(3 if errores else 2 if avisos else 4 if sin_clima else 0)
        QTimer.singleShot(int(args.prueba * 1000), terminar)

    codigo = app.exec()
    if avisos or errores:
        escribir(f"{len(avisos)} avisos de QML, {len(errores)} errores de Python")
    return codigo


if __name__ == "__main__":
    sys.exit(main())
