import QtQuick
import QtQuick.Window

// Ventana transparente sobre todo el escritorio (sin la barra de tareas): el árbol en el rincón inferior
// izquierdo, Claudito y Michi encima. app.py vuelve la ventana "atravesable" salvo con el cursor sobre ellos.
Window {
    id: root
    required property var sistema
    // nace atravesable (Qt la configura layered en Windows); app.py solo apaga/prende el paso de clics
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    color: "transparent"
    visible: true
    title: "Claudito"

    readonly property bool activo: !sistema.pantallaCompleta && !sistema.oculto
    readonly property string fuente: Qt.platform.os === "windows" ? "Consolas" : "monospace"

    // ---- clima real (Open-Meteo, sin clave), como Weather.qml del escritorio ----
    property int wcode: -1
    property int wtemp: 20
    property int wwind: 0
    property string wdesc: ""
    property var whours: []
    function describe(c) {
        return c === 0 ? "Despejado" : c <= 2 ? "Parcialmente nublado" : c === 3 ? "Nublado" : c <= 48 ? "Neblina"
             : c <= 57 ? "Llovizna" : c <= 67 ? "Lluvia" : c <= 77 ? "Nieve" : c <= 82 ? "Chubascos" : "Tormenta";
    }
    function pedirClima() {
        const x = new XMLHttpRequest();
        x.onreadystatechange = () => {
            if (x.readyState !== XMLHttpRequest.DONE || x.status !== 200) return;
            try {
                const j = JSON.parse(x.responseText);
                root.wtemp = Math.round(j.current.temperature_2m);
                root.wwind = Math.round(j.current.wind_speed_10m);
                root.wcode = j.current.weather_code;
                root.wdesc = root.describe(root.wcode);
                const hs = [];
                for (let i = 1; i < j.hourly.time.length; i++)
                    hs.push({ h: j.hourly.time[i].slice(11, 13), t: Math.round(j.hourly.temperature_2m[i]),
                              c: j.hourly.weather_code[i], p: j.hourly.precipitation_probability[i] || 0 });
                root.whours = hs;
            } catch (e) { console.warn("clima: respuesta inválida", e); }
        };
        x.open("GET", "https://api.open-meteo.com/v1/forecast?latitude=" + sistema.lat + "&longitude=" + sistema.lon
            + "&current=temperature_2m,wind_speed_10m,weather_code"
            + "&hourly=temperature_2m,weather_code,precipitation_probability&forecast_hours=13&timezone=auto");
        x.send();
    }
    Timer { interval: 30 * 60 * 1000; repeat: true; running: true; triggeredOnStart: true; onTriggered: root.pedirClima() }

    // ---- hora y estación (hemisferio según la latitud) ----
    property date ahora: new Date()
    Timer { interval: 60000; repeat: true; running: true; onTriggered: root.ahora = new Date() }
    readonly property bool noche: ahora.getHours() >= 19 || ahora.getHours() < 6
    readonly property string estacion: {
        const m = (ahora.getMonth() + (sistema.lat >= 0 ? 6 : 0)) % 12;
        return m === 11 || m <= 1 ? "verano" : m <= 4 ? "otono" : m <= 7 ? "invierno" : m <= 10 ? "primavera" : "verano";
    }
    readonly property bool lluvia: (wcode >= 61 && wcode <= 67) || (wcode >= 80 && wcode <= 82) || wcode >= 95

    function fueraDelArbol(l) {
        return l.x1 >= tree.x + tree.width || l.x2 <= tree.x || l.y + l.h <= tree.y || l.y >= tree.y + tree.height;
    }

    // ---- el árbol: abajo a la izquierda, con los pies justo sobre la barra de tareas ----
    readonly property real lado: Math.round(Math.max(220, Math.min(360, height * 0.36)))
    PixelTree {
        id: tree
        x: 4; y: root.height - root.lado * 0.88
        width: root.lado; height: root.lado
        animate: root.activo
        season: root.estacion
        fruits: root.sistema.frutos
        wind: Math.min(1, root.wwind / 40)
        fireflies: root.noche && !root.lluvia
        opacity: root.activo ? 0.95 : 0
        Behavior on opacity { NumberAnimation { duration: 260 } }
    }

    Pet {
        id: pet
        anchors.fill: parent
        tree: tree
        windows: true
        owner: root.sistema.nombre
        city: root.sistema.ciudad
        fontFamily: root.fuente
        running: root.activo
        visible: opacity > 0.01
        opacity: root.activo ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 260 } }
        cursor: root.sistema.cursor
        battery: root.sistema.bateria
        charging: root.sistema.cargando
        cpu: root.sistema.cpu
        ram: root.sistema.ram
        disk: root.sistema.disco
        uptimeH: root.sistema.uptimeH
        rain: root.lluvia
        wind: Math.min(1, root.wwind / 40)
        temp: root.wtemp
        night: root.noche
        season: root.estacion
        fruits: root.sistema.frutos
        streak: root.sistema.racha
        focusMin: root.sistema.minutos
        wcode: root.wcode
        wdesc: root.wdesc
        whours: root.whours
        termOpen: root.sistema.terminales > 0
        // música de Windows (SMTC + medidor de audio + LRCLIB), como Media/Cava/Lyrics en el escritorio
        music: root.sistema.sonando
        track: root.sistema.cancion
        lyric: root.sistema.letra
        beat: root.sistema.golpes
        kick: root.sistema.kick
        level: root.sistema.nivel
        // aquí el árbol va encima de las ventanas (en Linux, debajo): nunca queda tapado, y una ventana
        // detrás del árbol no le quita el suelo ni sirve de cornisa
        ledges: root.sistema.cornisas.filter(root.fueraDelArbol)
        wins: root.sistema.ventanas.filter(root.fueraDelArbol)
        buddy: michi
    }
    Buddy {
        id: michi
        anchors.fill: parent
        pet: pet
        running: pet.running
        visible: pet.visible
        opacity: pet.opacity
        fontFamily: root.fuente
        onArrived: pet.soft("greetbuddy")
        onLeaving: pet.soft("byebuddy")
        onGone: pet.lastTouch = pet.clock
    }
    Connections {
        target: root.sistema
        function onTerminalAbierta() { pet.terminalOpened(); }
        function onLlamarMichi() { if (michi.here) michi.leave(); else michi.come(); }
        function onPedirPronostico() { pet.interrupt("forecast"); }
        function onPruebaAccion(n) { pet.interrupt(n); }
    }

    // ---- solo Claudito y Michi atrapan el mouse; el resto de la ventana deja pasar los clics ----
    function sobre(it, p) {
        if (!it || !it.visible || it.opacity < 0.5) return false;
        const q = it.mapToItem(root.contentItem, 0, 0);
        return p.x >= q.x && p.x <= q.x + it.width && p.y >= q.y && p.y <= q.y + it.height;
    }
    property bool interactivo: false
    onInteractivoChanged: sistema.setInteractivo(interactivo)
    onActivoChanged: if (!activo) interactivo = false     // escondido no puede quedarse comiendo los clics
    Timer {
        interval: 60; repeat: true; running: root.activo
        onTriggered: root.interactivo = root.sobre(pet.hit, root.sistema.cursor) || (michi.here && root.sobre(michi.hit, root.sistema.cursor))
    }
}
