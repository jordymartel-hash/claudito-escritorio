# Claudito de escritorio (Windows)

El árbol pixel con Claudito y su amigo Michi, como app de Windows: viven en el rincón inferior
izquierdo, encima de todo, y solo atrapan el mouse cuando el cursor está sobre ellos.

- **Primera vez:** Claudito pregunta el nombre y se agrega solo al inicio de Windows.
- **Bandeja (junto al reloj):** llamar a Michi, ver el clima, ocultar a Claudito, iniciar con Windows, salir.
- **Se esconde** cuando hay algo en pantalla completa (juegos, videos, presentaciones).
- **Hace:** anuncia el clima real, comenta batería/CPU/RAM/disco y días sin reiniciar, da tips de Windows,
  saca su laptop si abres una terminal, y su árbol da un fruto por cada media hora de uso del día.
- **Música:** si suena algo (Spotify, YouTube en el navegador, cualquier app que salga en el panel de volumen)
  se pone audífonos, baila al golpe real de la canción y canta la letra sincronizada de [LRCLIB](https://lrclib.net)
  (solo se envían artista, título y duración).
- **Ventanas:** camina y salta sobre el borde de tus ventanas (no las maximizadas), se asoma y comenta qué tienes abierto.

## Configuración

`%APPDATA%\Claudito\Claudito\config.json` (se crea al primer arranque):

```json
{ "nombre": "…", "ciudad": "Lima", "lat": -12.05, "lon": -77.04 }
```

`estado.json`, en la misma carpeta, guarda los minutos de hoy y la racha de días.

## Desarrollo

El QML de Claudito vive en `~/grafito-rice/quickshell` (fuente única). `./sincronizar.sh` copia
`Pet.qml`, `Buddy.qml` y `PixelTree.qml` a `qml/`.

```bash
python3 -m venv .venv && .venv/bin/pip install pyside6 psutil pytest   # + pycaw y winrt-* en Windows (ver el workflow)
.venv/bin/python -m pytest -q tests
QT_QPA_PLATFORM=offscreen .venv/bin/python -m claudito.app --prueba 8 --captura x.png --amigo --accion forecast
```

`--prueba` sale con 0 si todo bien, 2 si hubo avisos de QML y 3 si hubo errores de Python.

## El .exe

Lo arma GitHub Actions (`.github/workflows/windows.yml`) en `windows-latest`: tests, PyInstaller
`--onefile --windowed`, prueba del `.exe` con capturas, y lo sube como artefacto `Claudito`.

No está firmado: la primera vez Windows SmartScreen avisa "Windows protegió su PC" →
**Más información → Ejecutar de todas formas**.
