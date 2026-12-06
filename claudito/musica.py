"""Lo que suena en Windows: canción (SMTC, la misma fuente que el panel de volumen), golpes (medidor de audio
de los parlantes) y letra sincronizada (LRCLIB, sin clave: solo se envían artista, título y duración).
Cada fuente corre en su propio hilo; la app solo lee los atributos. Fuera de Windows no arranca nada."""
import asyncio
import json
import threading
import time
import urllib.parse
import urllib.request
from datetime import datetime, timezone

from .logica import Pulso, linea_en, parse_lrc, posicion
from .sistema_windows import ES_WINDOWS


class Musica:
    def __init__(self):
        self.sonando, self.titulo, self.artista, self.dur = False, "", "", 0.0
        self.letra = []                    # [(segundos, línea)]
        self.golpes, self.kick, self.nivel = 0, 0.0, 0.0
        self.errores = []                  # por qué alguna fuente no funciona (sale en el log de prueba)
        self._reloj = (0.0, time.monotonic())   # (posición en s, cuándo se leyó): una tupla, se cambia de un golpe
        self._pedida = ""
        self._vivo = True

    def iniciar(self) -> None:
        if not ES_WINDOWS:
            return
        threading.Thread(target=self._sesion, daemon=True, name="smtc").start()
        threading.Thread(target=self._medidor, daemon=True, name="medidor").start()

    def detener(self) -> None:
        self._vivo = False

    def linea(self) -> str:
        if not self.sonando or not self.letra:
            return ""
        pos, t = self._reloj
        return linea_en(self.letra, pos + time.monotonic() - t + 0.25)

    def _fallo(self, fuente: str, e: Exception) -> None:
        msg = f"{fuente}: {e!r}"
        if msg not in self.errores:
            self.errores.append(msg)

    # ---- canción: SMTC ----
    def _sesion(self) -> None:
        try:
            from winrt.windows.media.control import GlobalSystemMediaTransportControlsSessionManager as Gestor
            from winrt.windows.media.control import GlobalSystemMediaTransportControlsSessionPlaybackStatus as Estado
        except Exception as e:      # noqa: BLE001 — sin SMTC Claudito sigue, solo no baila
            self._fallo("falta smtc", e)
            return
        asyncio.run(self._sondear(Gestor, Estado))

    async def _sondear(self, Gestor, Estado) -> None:
        gestor = None
        while self._vivo:
            try:
                gestor = gestor or await Gestor.request_async()
                s = gestor.get_current_session()
                if s is None:
                    self.sonando = False
                else:
                    sonando = s.get_playback_info().playback_status == Estado.PLAYING
                    props = await s.try_get_media_properties_async()
                    tl = s.get_timeline_properties()
                    dur = (tl.end_time - tl.start_time).total_seconds()
                    hecho = tl.last_updated_time
                    if hecho.tzinfo is None:
                        hecho = hecho.replace(tzinfo=timezone.utc)
                    hace = (datetime.now(timezone.utc) - hecho).total_seconds()
                    self._reloj = (posicion(tl.position.total_seconds(), hace, sonando, dur), time.monotonic())
                    self.titulo = (props.title or "") if props else ""
                    self.artista = (props.artist or "") if props else ""
                    self.dur, self.sonando = dur, sonando
                    self._pedir_letra()
            except Exception as e:  # noqa: BLE001 — la app de música se cerró a medias: se reintenta
                self._fallo("smtc", e)
                gestor, self.sonando = None, False
            await asyncio.sleep(1)

    # ---- letra: LRCLIB ----
    def _pedir_letra(self) -> None:
        clave = f"{self.artista}\x01{self.titulo}"
        if clave == self._pedida:
            return
        self._pedida, self.letra = clave, []
        # sin artista real (videos del navegador) no se pregunta: LRCLIB no tendría nada
        if self.artista and self.titulo:
            threading.Thread(target=self._bajar_letra, args=(clave, self.artista, self.titulo, self.dur),
                             daemon=True, name="letra").start()

    def _bajar_letra(self, clave: str, artista: str, titulo: str, dur: float) -> None:
        q = {"artist_name": artista, "track_name": titulo}
        if dur > 0:
            q["duration"] = round(dur)
        req = urllib.request.Request("https://lrclib.net/api/get?" + urllib.parse.urlencode(q),
                                     headers={"User-Agent": "Claudito"})
        try:
            with urllib.request.urlopen(req, timeout=8) as r:
                synced = json.load(r).get("syncedLyrics") or ""
        except (OSError, ValueError, AttributeError):
            synced = ""             # 404 = canción sin letra; sin red, igual
        if self._pedida == clave:   # cambió de canción mientras bajaba: se descarta
            self.letra = parse_lrc(synced)

    # ---- golpes: medidor de pico de los parlantes ----
    def _medidor(self) -> None:
        try:
            from ctypes import POINTER, cast

            import comtypes
            from pycaw.api.endpointvolume import IAudioMeterInformation
            from pycaw.api.mmdeviceapi import IMMDeviceEnumerator
            from pycaw.constants import CLSID_MMDeviceEnumerator
            comtypes.CoInitialize()
        except Exception as e:      # noqa: BLE001 — sin medidor baila igual, a 120 bpm (Pet.qml)
            self._fallo("falta medidor", e)
            return
        pulso, medidor, desde = Pulso(), None, 0.0
        while self._vivo:
            if not self.sonando:
                self.kick = self.nivel = 0.0
                time.sleep(0.5)
                continue
            try:
                # se vuelve a pedir cada 10 s: si cambias a audífonos, el de antes queda mudo
                if medidor is None or time.monotonic() - desde > 10:
                    enum = comtypes.CoCreateInstance(CLSID_MMDeviceEnumerator, IMMDeviceEnumerator,
                                                     comtypes.CLSCTX_INPROC_SERVER)
                    disp = enum.GetDefaultAudioEndpoint(0, 1)     # eRender, eMultimedia
                    medidor = cast(disp.Activate(IAudioMeterInformation._iid_, comtypes.CLSCTX_ALL, None),
                                   POINTER(IAudioMeterInformation))
                    desde = time.monotonic()
                pico = float(medidor.GetPeakValue())
            except Exception as e:  # noqa: BLE001 — sin parlantes conectados, etc.
                self._fallo("medidor", e)
                medidor = None
                time.sleep(2)
                continue
            k = pulso.oir(pico, time.monotonic())
            self.kick = max(k or 0.0, self.kick * 0.85)
            self.nivel = self.nivel * 0.7 + pico * 0.3
            if k is not None:
                self.golpes += 1
            time.sleep(0.033)
