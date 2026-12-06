"""Win32 por ctypes. Fuera de Windows todo es no-op, para poder correr y probar la app en Linux."""
import sys

from .logica import es_pantalla_completa

ES_WINDOWS = sys.platform == "win32"

if ES_WINDOWS:
    import ctypes
    import winreg
    from ctypes import wintypes

    user32 = ctypes.windll.user32
    GWL_EXSTYLE = -20
    WS_EX_TRANSPARENT = 0x00000020
    WS_EX_TOOLWINDOW = 0x00000080        # sin botón en la barra de tareas ni en Alt+Tab
    WS_EX_NOACTIVATE = 0x08000000        # clicarlo no le roba el foco a la ventana en la que escribe
    MONITOR_DEFAULTTONEAREST = 2
    user32.GetWindowLongPtrW.restype = ctypes.c_ssize_t
    user32.GetWindowLongPtrW.argtypes = [wintypes.HWND, ctypes.c_int]
    user32.SetWindowLongPtrW.restype = ctypes.c_ssize_t
    user32.SetWindowLongPtrW.argtypes = [wintypes.HWND, ctypes.c_int, ctypes.c_ssize_t]
    # handles de 64 bits: sin restype/argtypes ctypes los trunca a int de 32
    user32.GetForegroundWindow.restype = wintypes.HWND
    user32.GetForegroundWindow.argtypes = []
    user32.MonitorFromWindow.restype = wintypes.HMONITOR
    user32.MonitorFromWindow.argtypes = [wintypes.HWND, wintypes.DWORD]
    user32.GetMonitorInfoW.argtypes = [wintypes.HMONITOR, ctypes.c_void_p]
    user32.GetClassNameW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
    user32.GetWindowRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
    user32.IsWindowVisible.argtypes = [wintypes.HWND]
    ENUM_PROC = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    user32.EnumWindows.argtypes = [ENUM_PROC, wintypes.LPARAM]
    shell32 = ctypes.windll.shell32
    GWL_STYLE = -16
    WS_CAPTION = 0x00C00000
    user32.IsIconic.argtypes = [wintypes.HWND]
    user32.GetWindowTextLengthW.argtypes = [wintypes.HWND]
    dwmapi = ctypes.windll.dwmapi
    dwmapi.DwmGetWindowAttribute.argtypes = [wintypes.HWND, wintypes.DWORD, ctypes.c_void_p, wintypes.DWORD]
    DWMWA_EXTENDED_FRAME_BOUNDS = 9      # el borde visible, sin la sombra invisible de Windows 10/11
    DWMWA_CLOAKED = 14                   # en otro escritorio virtual o app de la tienda suspendida

    class MONITORINFO(ctypes.Structure):
        _fields_ = [("cbSize", wintypes.DWORD), ("rcMonitor", wintypes.RECT),
                    ("rcWork", wintypes.RECT), ("dwFlags", wintypes.DWORD)]

RUN_KEY = r"Software\Microsoft\Windows\CurrentVersion\Run"
NOMBRE_RUN = "Claudito"
# Windows Terminal y la consola clásica (cmd, PowerShell)
CLASES_TERMINAL = {"CASCADIA_HOSTING_WINDOW_CLASS", "ConsoleWindowClass"}
CLASES_ESCRITORIO = {"Progman", "WorkerW", "Shell_TrayWnd"}


def preparar_ventana(hwnd: int) -> None:
    """La ventana ya nace con Qt.WindowTransparentForInput: Qt la deja layered y atravesable como corresponde
    (ponerle WS_EX_LAYERED a mano sin SetLayeredWindowAttributes la deja invisible). Aquí solo se le quita la
    barra de tareas/Alt+Tab y que robe el foco."""
    if not ES_WINDOWS:
        return
    ex = user32.GetWindowLongPtrW(hwnd, GWL_EXSTYLE)
    user32.SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE)


def atravesable(hwnd: int, si: bool) -> None:
    """si=True: los clics pasan a lo de abajo. Se apaga solo mientras el cursor está sobre Claudito o Michi."""
    if not ES_WINDOWS:
        return
    ex = user32.GetWindowLongPtrW(hwnd, GWL_EXSTYLE)
    nuevo = ex | WS_EX_TRANSPARENT if si else ex & ~WS_EX_TRANSPARENT
    if nuevo != ex:
        user32.SetWindowLongPtrW(hwnd, GWL_EXSTYLE, nuevo)


def _clase(hwnd) -> str:
    buf = ctypes.create_unicode_buffer(256)
    user32.GetClassNameW(hwnd, buf, 256)
    return buf.value


def hay_pantalla_completa(propia: int) -> bool:
    """La ventana activa (juego, video, presentación) tapa todo su monitor."""
    if not ES_WINDOWS:
        return False
    # lo que Windows mismo considera "no molestar": app a pantalla completa, D3D exclusivo o presentación
    estado = ctypes.c_int(0)
    if shell32.SHQueryUserNotificationState(ctypes.byref(estado)) == 0 and estado.value in (2, 3, 4):
        return True
    hwnd = user32.GetForegroundWindow()
    if not hwnd or int(hwnd) == int(propia or 0) or _clase(hwnd) in CLASES_ESCRITORIO:
        return False
    if user32.GetWindowLongPtrW(hwnd, GWL_STYLE) & WS_CAPTION:
        return False      # con barra de título es una ventana maximizada, no pantalla completa (barra de tareas oculta)
    r = wintypes.RECT()
    if not user32.GetWindowRect(hwnd, ctypes.byref(r)):
        return False
    mi = MONITORINFO()
    mi.cbSize = ctypes.sizeof(MONITORINFO)
    if not user32.GetMonitorInfoW(user32.MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), ctypes.byref(mi)):
        return False
    m = mi.rcMonitor
    return es_pantalla_completa((r.left, r.top, r.right, r.bottom), (m.left, m.top, m.right, m.bottom))


def terminales_abiertas() -> set:
    """Identificadores de las ventanas visibles de terminal."""
    if not ES_WINDOWS:
        return set()
    vistas = set()

    @ENUM_PROC
    def cada(hwnd, _):
        if user32.IsWindowVisible(hwnd) and _clase(hwnd) in CLASES_TERMINAL:
            vistas.add(int(hwnd))
        return True

    user32.EnumWindows(cada, 0)
    return vistas


def ventanas(propia: int) -> list:
    """Ventanas normales a la vista, de la de más arriba a la de más abajo: (hwnd, izq, arriba, der, abajo, clase)."""
    if not ES_WINDOWS:
        return []
    out = []

    @ENUM_PROC
    def cada(hwnd, _):
        if (int(hwnd) == int(propia or 0) or not user32.IsWindowVisible(hwnd) or user32.IsIconic(hwnd)
                or not user32.GetWindowTextLengthW(hwnd)
                or user32.GetWindowLongPtrW(hwnd, GWL_EXSTYLE) & WS_EX_TOOLWINDOW):
            return True
        c = _clase(hwnd)
        if c in CLASES_ESCRITORIO:
            return True
        oculta = wintypes.DWORD(0)
        dwmapi.DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, ctypes.byref(oculta), ctypes.sizeof(oculta))
        if oculta.value:
            return True
        r = wintypes.RECT()
        if (dwmapi.DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, ctypes.byref(r), ctypes.sizeof(r)) != 0
                and not user32.GetWindowRect(hwnd, ctypes.byref(r))):
            return True
        if r.right > r.left and r.bottom > r.top:
            out.append((int(hwnd), r.left, r.top, r.right, r.bottom, c))
        return True

    user32.EnumWindows(cada, 0)
    return out


def inicio_automatico() -> bool:
    if not ES_WINDOWS:
        return False
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, RUN_KEY) as k:
            winreg.QueryValueEx(k, NOMBRE_RUN)
            return True
    except OSError:
        return False


def poner_inicio_automatico(si: bool) -> None:
    """Solo tiene sentido en el .exe empaquetado: sys.executable es el propio Claudito.exe."""
    if not ES_WINDOWS or not getattr(sys, "frozen", False):
        return
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, RUN_KEY, 0, winreg.KEY_SET_VALUE) as k:
        if si:
            winreg.SetValueEx(k, NOMBRE_RUN, 0, winreg.REG_SZ, f'"{sys.executable}"')
        else:
            try:
                winreg.DeleteValue(k, NOMBRE_RUN)
            except FileNotFoundError:
                pass
