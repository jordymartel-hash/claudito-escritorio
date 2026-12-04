import QtQuick

// Claudito: mascota pixel que vive junto al árbol del escritorio.
// Usa la geometría real del árbol (copa, tronco y suelo) para caminar, trepar, colgarse y esconderse.
// Cada acción es una línea de tiempo de pasos {d, p, s, e, go, f}; el cerebro elige la siguiente
// según dónde está, la hora, si suena música y dónde está el cursor.
// QtQuick puro (sin Quickshell) para poder probarlo fuera de la barra.
Item {
    id: root
    required property Item tree
    property bool running: true                 // false = congelado (escritorio tapado)
    property bool music: false
    property point cursor: Qt.point(-9999, -9999) // cursor en coordenadas de este item
    property string fontFamily: "monospace"
    property var notif: null                    // última notificación {app, summary, time}
    property bool dnd: false                    // no molestar: no avisa notificaciones
    property string track: ""                   // canción que suena
    property int beat: 0                        // contador de golpes del audio (Cava.beat)
    property real kick: 0                       // fuerza del golpe 0..1 (Cava.kick)
    property real level: 0                      // energía de la música 0..1 (Cava.level)
    property string lyric: ""                   // línea de la letra que suena (karaoke)
    property real cpu: 0                        // 0..1
    property real cpuTemp: 0                    // °C
    property real disk: 0                       // 0..1 usado
    property int battery: -1                    // % (-1 = sin batería)
    property bool charging: false
    property bool rain: false                   // llueve en la ciudad
    property string owner: "Jordy"              // a quién le habla
    property string city: "Lima"
    property bool windows: false                // frases y tips de Windows en vez de Linux/Arch
    property real wind: 0                       // 0..1
    property int temp: 20                       // °C afuera
    property bool night: false
    property string season: "verano"
    property int fruits: 0                      // frutos del árbol (commits + foco de hoy)
    property int streak: 0                      // días seguidos chambeando
    property real wither: 0                     // 0..1 árbol marchito
    property var ledges: []                     // cornisas donde se puede parar: [{x1, x2, y, h, addr, cls, focus}]
    property var wins: ledges                   // todas las ventanas (tapan el suelo aunque no sirvan de cornisa)
    property bool treeCovered: false            // una ventana tapa el árbol: se muda a las ventanas
    // ---- clima real (Garden.code) y la laptop ----
    property int wcode: -1                      // código WMO (-1 = sin dato)
    property string wdesc: ""
    property var whours: []                     // próximas horas [{h, t, c, p}]
    property real ram: 0                        // 0..1
    property real uptimeH: 0
    property int updates: -1                    // paquetes por actualizar (-1 = sin dato)
    property int focusMin: 0
    property int notifCount: 0
    property bool termOpen: false               // hay una terminal en este escritorio
    property Item buddy: null                   // Michi (Buddy.qml)
    property real lastTouch: 0                  // última vez que lo tocaron (segundos de clock)
    readonly property alias hit: box
    // globo visible y su caja: Michi acomoda el suyo para no taparlo
    readonly property bool talking: bubble.visible
    readonly property rect talkRect: Qt.rect(bubble.x, bubble.y, bubble.width, bubble.height)
    readonly property string wx: wcat(wcode)
    function wcat(c) {
        return c < 0 ? "none" : c <= 1 ? "clear" : c <= 3 ? "cloud" : c <= 48 ? "fog" : c <= 57 ? "drizzle"
             : c <= 67 || (c >= 80 && c <= 82) ? "rain" : c <= 77 || c === 85 || c === 86 ? "snow" : "storm";
    }
    // accesorio según el momento: gorro al dormir, audífonos con música, bufanda con frío, lentes con sol
    readonly property string wear: lastAct === "sleep" || lastAct === "nap" ? "cap"
        : music && lastAct !== "karaoke" ? "phones"
        : wx === "snow" || temp < 15 ? "scarf"
        : wx === "clear" && !night && temp >= 22 ? "shades" : ""
    readonly property real breath: loc === "air" || loc === "held" ? 1 : 1 + 0.025 * Math.sin(clock * 2.4)

    // ---------- geometría del árbol (mismas cuentas que PixelTree) ----------
    property real size: 1.2                      // tamaño del sprite respecto a la celda del árbol
    readonly property real tu: Math.max(2, tree.px)        // celda del árbol (geometría)
    readonly property real u: Math.round(tu * size)        // celda del sprite
    readonly property int cn: tree.cells
    readonly property real ox: tree.x + Math.floor((tree.width - cn * tu) / 2)
    readonly property real oy: tree.y + Math.floor((tree.height - cn * tu) / 2)
    readonly property real ground: oy + (Math.floor(cn * 0.86) + 1) * tu
    readonly property real trunkX: ox + (cn * 0.5 + 0.5) * tu
    readonly property real minX: Math.max(10 * u, ox - 30 * u)
    readonly property real maxX: Math.max(minX + 60 * u, Math.min(width * 0.26, ox + cn * tu + 60 * u))

    // [arriba, abajo] de la copa en la columna x (px), o null si no hay copa
    function canopy(x) {
        const cx = (x - ox) / tu - 0.5, cl = tree.clusters;
        let t = 1e9, b = -1e9;
        for (let k = 0; k < cl.length; k++) {
            const c = cl[k], dx = (cx - c[0]) / c[2];
            if (dx * dx >= 0.8) continue;           // bordes ralos: no se pisan
            const h = c[2] * Math.sqrt(1 - dx * dx);
            t = Math.min(t, c[1] - h); b = Math.max(b, c[1] + h);
        }
        return t > 1e8 ? null : [oy + Math.ceil(t + 0.6) * tu, oy + Math.floor(b - 0.6) * tu];
    }
    function topSpan() {
        let a = -1, z = -1;
        for (let x = ox; x < ox + cn * tu; x += tu) if (canopy(x)) { if (a < 0) a = x; z = x; }
        return [a + 5 * u, z - 5 * u];
    }

    // ---------- estado ----------
    property real fx: minX + 20 * u        // pies (centro abajo)
    property real fy: ground
    property real vx: 0
    property real vy: 0
    property int face: 1
    property string loc: "ground"           // ground | top | hang | trunk | air | held
    property bool inside: false             // dentro de la copa: se dibuja detrás del árbol
    property real rot: 0
    property real sq: 1                     // squash & stretch (vuelve solo a 1)
    property real lift: 0                   // flotar (meditar)
    property int fr: 0                      // cuadro de animación (4 por segundo)
    property real clock: 0

    // pose
    property string eyes: "open"            // open closed happy wide x heart
    property string legs: "stand"           // stand w1 w2 sit kick tuck dangle
    property string arms: "down"            // down up wave hold type dance climb hang
    property string mouth: ""               // "" o smile
    property string prop: ""                // "" leaf laptop book cup
    property bool blush: false
    property int lookX: 0
    property int lookY: 0
    property bool blink: false

    property var a: null                    // acción en curso
    property string lastAct: ""
    property real sayLeft: 0
    property real hoverT: 0
    property bool petted: false
    property real awayAt: 0
    property var clicks: []
    property real leafX: 0
    property real leafY: -1                 // hoja (o fruta) que cae para atraparla (-1 = ninguna)
    property color leafColor: "#c8c8ca"

    readonly property bool cursorNear: Math.abs(cursor.x - fx) < 260 && Math.abs(cursor.y - (fy - 6 * u)) < 200

    // ---------- utilidades ----------
    function rnd(a, b) { return a + Math.random() * (b - a); }
    function pick(l) { return l[Math.floor(Math.random() * l.length)]; }
    function chance(p) { return Math.random() < p; }
    function hour() { return new Date().getHours(); }
    function say(t, secs) { bubbleText.text = t; sayLeft = secs || Math.max(2.2, t.length * 0.09); }
    function emote(ch) { const it = emotes.itemAt(emoteIdx); emoteIdx = (emoteIdx + 1) % 5; if (it) it.fire(ch); }
    property int emoteIdx: 0
    function pose(p) {
        eyes = p.eyes || "open"; legs = p.legs || "stand"; arms = p.arms || "down";
        mouth = p.mouth || ""; prop = p.prop !== undefined ? p.prop : ""; blush = !!p.blush;
        lookX = p.look ? p.look[0] : 0; lookY = p.look ? p.look[1] : 0;
    }
    // ---------- mundo: suelo del árbol, copa, cornisas de ventanas y el piso de la pantalla ----------
    property string ledgeAddr: ""
    property real ledgeDy: 0                    // > 0 = colgado debajo del borde (asomándose)
    property real ledgeX1: 0
    readonly property real floorY: height - 4 * u
    function ledge() { for (const l of ledges) if (l.addr === ledgeAddr) return l; return null; }
    function groundOk(x) {                      // el suelo del árbol existe si ninguna ventana lo tapa ahí
        if (treeCovered) return false;
        for (const l of wins) if (x > l.x1 && x < l.x2 && ground > l.y && ground < l.y + l.h) return false;
        return true;
    }
    function surf() {
        if (loc === "win") { const l = ledge(); return l ? l.y + ledgeDy : fy; }
        if (loc === "floor") return floorY;
        const c = canopy(fx); return loc === "top" && c ? c[0] : ground;
    }
    // el extremo derecho queda libre: ahí están los botones de la barra de la ventana (cerrar, maximizar)
    function ledgeSpan() { const l = ledge(); return l ? [l.x1 + 6 * u, Math.max(l.x1 + 6 * u, l.x2 - 110)] : [fx, fx]; }
    function otherLedge() {
        const o = ledges.filter(l => l.addr !== ledgeAddr);
        return o.length ? pick(o) : null;
    }
    // salto balístico hasta (tx, ty): sube por encima del destino y cae sobre él
    function leapTo(tx, ty) {
        const g = 2200, h = Math.max(20 * u, fy - ty + 14 * u);
        const vy0 = -Math.sqrt(2 * g * h), ta = -vy0 / g, td = Math.sqrt(2 * Math.max(1, h - (fy - ty)) / g);
        launch((tx - fx) / (ta + td), vy0, true);
    }

    // caminar sobre la superficie actual; true al llegar
    function walkTo(tx, spd, dt) {
        const d = tx - fx;
        if (Math.abs(d) < 1.5) { fx = tx; legs = "stand"; return true; }
        face = d > 0 ? 1 : -1;
        fx += Math.sign(d) * Math.min(Math.abs(d), spd * dt);
        legs = Math.floor(fx / (2 * u)) % 2 ? "w1" : "w2";
        if (loc === "ground") { fy = ground; if (!groundOk(fx)) { launch(face * 40, -100, true); return true; } }
        if (loc === "floor") fy = floorY;
        if (loc === "win") {
            const l = ledge();
            if (!l || fx < l.x1 + 2 * u || fx > l.x2 - 2 * u) { launch(face * 60, -160, true); return true; }   // borde: cae
            fy = l.y;
        }
        if (loc === "top") {
            const c = canopy(fx);
            if (!c) { launch(face * 40, -150, true); return true; }   // se acabó la copa: cae
            fy = c[0];
        }
        return false;
    }
    function launch(vx0, vy0, through) { vx = vx0; vy = vy0; loc = "air"; airThrough = !!through; legs = "tuck"; }
    property bool airThrough: false
    property real spin: 0
    // física del salto/caída; true al aterrizar
    function air(dt) {
        const prev = fy;
        vy += 2200 * dt; fx += vx * dt; fy += vy * dt; rot += spin * dt;
        fx = Math.max(8 * u, Math.min(width - 8 * u, fx));
        legs = vy < 0 ? "tuck" : "dangle";
        let floor = 1e9, where = "", addr = "";
        const cross = y => prev <= y && fy >= y && y < floor;
        for (const l of ledges) if (vy > 0 && fx > l.x1 + u && fx < l.x2 - u && cross(l.y)) { floor = l.y; where = "win"; addr = l.addr; }
        const c = airThrough || treeCovered ? null : canopy(fx);
        if (c && cross(c[0])) { floor = c[0]; where = "top"; }
        if (groundOk(fx) && cross(ground)) { floor = ground; where = "ground"; }
        if (fy >= floorY && floorY < floor) { floor = floorY; where = "floor"; }
        if (where === "") return false;
        fy = floor; loc = where; rot = 0; spin = 0; vx = 0; ledgeDy = 0;
        if (where === "win") { ledgeAddr = addr; ledgeX1 = ledge().x1; }
        sq = vy > 1100 ? 0.55 : 0.72; legs = "stand";
        if (vy > 1300) { eyes = "x"; say(pick(["¡auch!", "toy bien, toy bien", "aterrizaje de emergencia"])); }
        vy = 0;
        return true;
    }

    // ---------- cerebro ----------
    function start(name) {
        lastAct = name; rot = 0; lift = 0; spin = 0; inside = false; leafY = -1; leafColor = "#c8c8ca"; ledgeDy = 0;
        if (buddy && buddy.here && buddy.mode !== "leave") buddy.mode = "follow";   // una acción cortada no deja a Michi sentado/persiguiendo
        const steps = acts[name] ? acts[name]() : acts.idle();
        a = { n: name, steps: steps, i: 0, t: 0, fresh: true };
    }
    property bool autopilot: true            // false = se queda quieto entre acciones (pruebas)
    function next() {
        if (loc === "air" || loc === "held") { start("fall"); return; }
        if (loc === "trunk" || loc === "inside" || loc === "wclimb") { loc = "air"; airThrough = true; start("fall"); return; }
        if (!autopilot) { start("idle"); return; }
        const h = hour(), late = h >= 23 || h < 6, eve = h >= 19 || h < 5;
        const sing = music && lyric !== "" ? 10 : 0, wet = rain ? 1 : 0, lowBat = battery >= 0 && battery < 20 && !charging;
        // con el árbol tapado, si está en el mundo del árbol se muda a las ventanas
        if (treeCovered && (loc === "ground" || loc === "top" || loc === "hang")) { start("evacuate"); return; }
        if (clock - termAt < 25 && loc !== "hang") { start("termcode"); return; }
        let o;
        if (loc === "hang") o = [["swing", 4], ["drop", 3], ["pullup", 2], ["hangwave", cursorNear ? 3 : 0.5]];
        else if (loc === "win") o = [["idle", 4], ["walk", 7], ["wsit", 5], ["wpeek", 3], ["wjump", ledges.length > 1 ? 4 : 0], ["wdown", treeCovered ? 1 : 4],
            ["wcomment", 2.5], ["sleep", late ? 6 : 1], ["nap", 1], ["dance", music ? 20 : 0.3], ["karaoke", sing], ["think", 1.5], ["wave", cursorNear ? 2 : 0.3],
            ["stretch", 1], ["coffee", 1], ["umbrella", wet * 8], ["tired", lowBat ? 8 : 0], ["windy", wind > 0.6 ? 3 : 0]];
        else if (loc === "floor") o = [["walk", 4], ["wclimb", ledges.length ? 6 : 0], ["superjump", treeCovered ? 0 : 6], ["idle", 3], ["sit", 2],
            ["dance", music ? 10 : 0], ["karaoke", sing], ["umbrella", wet * 4], ["sleep", late ? 6 : 1], ["nap", 1], ["think", 1.5],
            ["stretch", 1], ["wave", cursorNear ? 2 : 0.3], ["coffee", 1], ["tired", lowBat ? 8 : 0]];
        else if (loc === "top") o = [["idle", 4], ["walk", 6], ["sit", 5], ["sleep", late ? 8 : 1.5], ["sing", 2], ["dance", music ? 8 : 0.3],
            ["view", 3], ["jumpdown", 2.5], ["hang", 3], ["climbdown", 3], ["think", 1.5], ["stargaze", eve ? 3 : 0], ["jump", 1.5], ["wave", cursorNear ? 2 : 0.3],
            ["karaoke", sing], ["fireflies", night && !rain ? 2 : 0], ["windy", wind > 0.6 ? 3 : 0]];
        else o = [["idle", 6], ["walk", 9], ["run", 2], ["sit", 4], ["sleep", late ? 12 : 1.2], ["jump", 2], ["backflip", 1.2], ["spin", 1],
            ["climb", 5], ["peek", 2], ["catch", 3], ["code", termOpen ? 7 : 3], ["read", 2], ["coffee", h < 12 ? 3 : 1], ["think", 3],
            ["dance", music ? 22 : 0.4], ["sing", music ? 4 : 1], ["meditate", 1.5], ["sneeze", 0.7], ["trip", 0.7],
            ["pushups", 1], ["stretch", 1.5], ["wave", cursorNear ? 3 : 0.6], ["stargaze", eve ? 2 : 0], ["sweep", disk > 0.9 ? 4 : 1.2],
            ["hiccup", 0.6], ["chase", cursorNear && cursor.y > ground - 260 ? 4 : 0], ["kick", 1.2], ["nap", late ? 0 : 0.8],
            ["lunch", h >= 12 && h < 15 ? 6 : 0], ["water", 1.2], ["home", fx > maxX || fx < minX ? 50 : 0],
            ["karaoke", sing], ["umbrella", wet * 10], ["fireflies", night && !rain ? 5 : 0], ["windy", wind > 0.6 ? 4 : 0],
            ["cold", temp < 17 ? 3 : 0], ["heat", temp >= 28 ? 3 : 0], ["harvest", fruits > 0 ? 3 : 0], ["streakbrag", streak >= 2 ? 0.8 : 0],
            ["watertree", wither > 0.15 ? 8 * wither : 0], ["tired", lowBat ? 8 : 0], ["seasonal", 1],
            ["visit", ledges.length && !rain ? 2 : 0]];
        if (loc !== "hang") {
            const gr = loc === "ground" || loc === "floor", bh = !!(buddy && buddy.here && buddy.mode !== "leave");
            o = o.concat([["forecast", 1.5], ["pcinfo", 2.5], ["tip", 2], ["code", termOpen && loc !== "ground" ? 4 : 0],
                ["shrug", 1], ["facepalm", 0.8], ["thumbsup", 1], ["clap", music ? 2 : 0.8], ["juggle", 1.2], ["selfie", 0.8],
                ["guitar", music ? 3 : 0.8], ["peekaboo", cursorNear ? 2 : 0.4],
                ["moonwalk", gr ? (music ? 3 : 0.6) : 0], ["cartwheel", gr ? 0.8 : 0], ["sneak", gr ? 0.8 : 0],
                ["garua", wx === "drizzle" ? 4 : 0], ["cloudy", wx === "cloud" ? 1.2 : 0], ["lantern", wx === "fog" ? 4 : 0],
                ["snowplay", wx === "snow" && gr ? 6 : 0], ["sunbathe", wx === "clear" && !night && gr ? 2.5 : 0], ["scared", wx === "storm" ? 2 : 0],
                ["lonely", buddy && !buddy.here && clock - lastTouch > 600 ? 6 : 0],
                ["highfive", bh ? 4 : 0], ["chat", bh ? 4 : 0], ["tag", bh && gr ? 3 : 0], ["sitwith", bh ? 3 : 0]]);
        }
        let tot = 0; for (const e of o) tot += e[1];
        let name = "idle";
        for (let tries = 0; tries < 3; tries++) {
            let r = Math.random() * tot;
            for (const e of o) { r -= e[1]; if (r <= 0) { name = e[0]; break; } }
            if (name !== lastAct || name === "walk") break;
        }
        start(name);
    }
    function interrupt(name) {
        if (loc === "air" || loc === "held" || loc === "trunk" || loc === "wclimb" || inside) return;
        if (lastAct === "evacuate" && treeCovered) return;   // mudándose: no se queda en la copa encima de la ventana
        start(name);
    }

    // frases
    readonly property var idleLines: ["¿y si refactorizamos?", "esto lo arreglo en una línea", "no es bug, es feature",
        "¿tomaste agua hoy?", "pausa activa, " + owner, "commit y a dormir", "¿y los tests?",
        "sin caché no hay paraíso", "hoy toca chambear", "¿qué tal tu día?", "me gusta este árbol",
        "segundo intento de compilar…", "ctrl+s, ctrl+s, ctrl+s", "funciona en mi máquina", "¿y si lo hacemos en Rust?",
        "un café y seguimos", "rm -rf… no, mejor no", "git push --force… es broma", "leyendo la documentación (de verdad)"]
    readonly property var thinkLines: ["mmm…", "pensando…", "¿y si…?", "déjame ver…", "procesando tokens…", "calculando…"]
    readonly property var codeLines: ["tik tik tik", "compilando…", "0 errores. sospechoso.", "¿quién escribió esto? ah, yo",
        "un test más", "npm install… sigue…", "refactor en progreso", "TODO: arreglar luego", "segfault… otra vez", "commit: fix fix fix"]
    function notifLine() {
        const app = String(notif && notif.app || "").toLowerCase();
        if (app.indexOf("whatsapp") >= 0 || app.indexOf("telegram") >= 0 || app.indexOf("discord") >= 0)
            return pick(["¡oe, te escribieron!", "mensaje nuevo, ¿quién será?", "¡responde, que esperan!"]);
        if (app.indexOf("spotify") >= 0) return "♪ ¡nueva canción!";
        if (app.indexOf("mail") >= 0 || app.indexOf("thunderbird") >= 0) return "te llegó un correo";
        return pick(["¡oe, notificación!", "¡mira arriba!", "algo pasó, revisa"]) + (app ? " (" + notif.app + ")" : "");
    }
    function notifDetail() {
        const sm = String(notif && notif.summary || "");
        return sm ? String(notif.app || "notificación") + ": " + (sm.length > 30 ? sm.slice(0, 29) + "…" : sm) : "";
    }
    readonly property var termLines: ["git commit -m 'ahora sí'", "vim… ¿cómo se sale?", "cd .. && cd .. && cd ..", "npm run dev",
        "ssh a producción… mejor no", "exit… no, espera", "claude, ayúdame"].concat(windows
        ? ["dir, dir, dir", "winget upgrade --all y que sea lo que Dios quiera", "powershell o cmd, esa es la cuestión", "cls, cls, cls", "taskmgr: todo en verde"]
        : ["sudo make me a sandwich", "ls, ls, ls", "pacman -Syu y que sea lo que Dios quiera", "grep -r 'bug' .", "htop: todo en verde",
           "chmod 777… NO", "fish o zsh, esa es la cuestión"])
    readonly property var chatLines: ["Michi, ¿viste el commit de " + owner + "?", "¿sabías que los gatos duermen 16 h?", "hoy aprendí un atajo nuevo",
        "¿jugamos a algo?", "el árbol tiene frutos nuevos", "¿te gusta esta canción?", "dicen que va a llover", "¿qué tal tu día, Michi?"]
    readonly property var michiLines: ["miau", "mrrr… sí", "miau miau (traducción: claro)", "prrr", "¿mrrr?", "*bosteza*", "miau, totalmente"]
    readonly property var tips: [
        "20-20-20: cada 20 min mira algo a 6 m durante 20 s", "espalda recta y la pantalla a la altura de los ojos",
        "toma agua, que el cerebro es 75% agua", "levántate y camina 5 minutos cada hora",
        "git switch - te regresa a la rama anterior", "git commit --amend --no-edit arregla el último commit",
        "git stash guarda tus cambios sin commitear", "git log --oneline --graph para ver el árbol de commits",
        "git diff --staged muestra lo que vas a commitear", "git restore archivo descarta sus cambios",
        "cd - te regresa a la carpeta anterior", "ctrl+r busca en tu historial de comandos",
        "un test que falla primero vale más que diez que pasan", "commits chicos, mensajes claros",
        "lee el error completo antes de googlear", "si lo copias dos veces, hazlo función; tres, ya era tarde",
        "nombra variables para tu yo del futuro", "haz backup antes de tocar producción",
        "nunca subas el .env al repo", "la primera versión no tiene que ser perfecta",
        "rubber duck: explícame el bug, yo escucho", "duerme: el bug de hoy se arregla solo mañana"].concat(windows
        ? ["Win+V abre el historial del portapapeles", "Win+Shift+S para recortar la pantalla", "Win+. abre los emojis 😄",
           "Win+D muestra el escritorio (y me ves a mí)", "Ctrl+Shift+Esc abre el Administrador de tareas",
           "Win+L bloquea la compu cuando te paras", "Alt+Tab para cambiar de ventana rapidito",
           "Win+flechas acomodan la ventana a un lado", "winget upgrade --all actualiza tus programas",
           "Liberador de espacio en disco borra lo que no sirve"]
        : ["ctrl+l limpia la terminal", "du -sh * | sort -h te dice qué pesa más",
           "ss -tlnp muestra qué puertos están escuchando", "journalctl -b -p err: errores de este arranque",
           "paccache -r limpia la caché de pacman", "pacman -Qdtq lista paquetes huérfanos",
           "systemctl --failed muestra servicios caídos", "htop (o btop) para ver qué come tu CPU"])
    function weatherLine() {
        const c = ({ clear: "día de lentes oscuros", cloud: "cielo panza de burro", fog: "neblina total", drizzle: "ni moja ni seca",
                     rain: "¡llueve de verdad! saca el paraguas", snow: "¿¡nieve!? ¿dónde estamos?", storm: "tormenta: cuida los equipos" })[wx];
        return wx === "none" ? "aún no sé el clima…" : "afuera: " + temp + "°, " + wdesc.toLowerCase() + (c ? " · " + c : "");
    }
    function forecastLine() {
        if (!whours || !whours.length) return "el pronóstico no llega todavía";
        let best = whours[0], lo = 99, hi = -99;
        for (const h of whours) { if (h.p > best.p) best = h; lo = Math.min(lo, h.t); hi = Math.max(hi, h.t); }
        return best.p >= 40 ? "a las " + best.h + ":00, " + best.p + "% de lluvia: lleva paraguas"
             : "próximas horas: " + lo + "° a " + hi + "°, sin lluvia a la vista";
    }
    // dato de la laptop: primero las alertas (si hay), si no algo curioso
    function laptopLine() {
        const warn = [], info = [];
        if (battery >= 0) {
            if (!charging && battery < 30) warn.push("batería al " + battery + "%, busca el cargador");
            else if (charging && battery >= 95) warn.push("batería al " + battery + "%: ya puedes desenchufar");
            else info.push((charging ? "cargando: " : "batería: ") + battery + "%");
        }
        info.push("CPU al " + Math.round(cpu * 100) + "%" + (cpuTemp > 0 ? ", " + Math.round(cpuTemp) + "°C" : ""));
        if (ram > 0.85) warn.push("RAM al " + Math.round(ram * 100) + "%… ¿cierras unas pestañas?"); else if (ram > 0) info.push("RAM al " + Math.round(ram * 100) + "%");
        if (disk > 0.85) warn.push("disco al " + Math.round(disk * 100) + "%: " + (windows ? "toca liberar espacio" : "paccache -r ayuda")); else if (disk > 0) info.push("disco al " + Math.round(disk * 100) + "%, hay espacio");
        if (uptimeH >= 72) warn.push("llevas " + Math.floor(uptimeH / 24) + " días sin reiniciar, ¿no?");
        else if (uptimeH >= 1) info.push("encendida hace " + (uptimeH < 24 ? Math.floor(uptimeH) + " h" : Math.floor(uptimeH / 24) + " días"));
        if (updates > 30) warn.push(updates + " actualizaciones pendientes: " + (windows ? "revisa Windows Update" : "sudo pacman -Syu"));
        else if (updates > 0) info.push(updates + " actualizaciones esperando");
        else if (updates === 0) info.push("sistema al día, cero actualizaciones");
        if (wins.length >= 6) warn.push(wins.length + " ventanas abiertas aquí, ¿ordenamos?");
        if (focusMin >= 90) warn.push("llevas " + Math.floor(focusMin / 60) + " h de foco hoy: pausa de 5 min");
        else if (focusMin >= 10) info.push(focusMin + " min de foco hoy");
        if (notifCount >= 3) warn.push("tienes " + notifCount + " notificaciones sin ver");
        return warn.length && chance(0.75) ? pick(warn) : pick(info.length ? info : warn);
    }
    function span() { return loc === "top" ? topSpan() : loc === "win" ? ledgeSpan() : loc === "floor" ? [8 * u, width * 0.3] : [minX, maxX]; }
    // la terminal se abre justo cuando está ocupado (en el aire, colgado, mudándose): queda pendiente hasta su próxima acción
    property real termAt: -1000
    function terminalOpened() {
        if (lastAct === "code" || lastAct === "termcode") return;
        termAt = clock; soft("termcode");
    }
    // como interrupt, pero colgado de la rama no: ahí esperan a su próxima acción (no se sienta en el aire)
    function soft(name) { if (loc !== "hang") interrupt(name); }
    property real scaredAt: -1000
    function thunderNow() {
        if (clock - scaredAt < 40) return;          // en tormenta truena cada pocos segundos: no vive asustado
        scaredAt = clock;
        if (chance(0.5)) soft("scared"); else emote("!");
    }
    property string lastWx: "none"
    onWxChanged: {
        const was = lastWx; lastWx = wx;
        if (a && was !== "none" && wx !== "rain" && wx !== "none") soft("weathernews");   // la lluvia ya tiene su reacción (rainstart)
    }
    property string chimeLine: ""
    property int lastHour: -1
    property real lastNotif: 0
    Timer {
        interval: 20000; repeat: true; running: root.running; triggeredOnStart: true
        onTriggered: {
            const h = root.hour();
            if (root.lastHour < 0 || h === root.lastHour) { root.lastHour = h; return; }
            root.lastHour = h;
            const l = { 8: "¡buenos días, " + owner + "! a chambear", 13: "¡hora del almuerzo, " + owner + "!", 16: "pausa activa: estira las piernas",
                        18: "¿ya fue suficiente chamba por hoy?", 23: owner + ", ya duérmete", 0: "medianoche… ¿sigues ahí?" }[h];
            if (!l) return;
            root.chimeLine = l; root.interrupt("chime");
        }
    }
    onNotifChanged: {
        if (!a || !notif || dnd || notif.time === lastNotif) return;
        lastNotif = notif.time; interrupt("notify");
    }
    onTrackChanged: if (a && music && track !== "" && chance(0.6)) interrupt("song")
    // ---------- ritmo ----------
    property int dbeat: 0
    property string dmove: "bob"
    property real lastLive: -10                 // último golpe real (segundos de clock)
    function pickMove() {
        const hi = ["hop", "headbang", "spin", "step", "bob"], mid = ["bob", "step", "wave", "spin", "hop"], lo = ["sway", "wave", "bob"];
        return pick(level > 0.45 ? hi : level > 0.18 ? mid : lo);
    }
    onBeatChanged: { lastLive = clock; pulse(Math.max(0.4, kick)); }
    function pulse(k) {
        if (!music || loc === "air" || loc === "held" || loc === "trunk" || inside) return;
        const busy = ["sleep", "nap", "meditate", "code", "read", "lunch"].indexOf(lastAct) >= 0;
        if (lastAct !== "dance" && lastAct !== "hype" && lastAct !== "wakeup" && lastAct !== "song") {
            if (!busy) sq = Math.min(sq, 1 - 0.07 * k);      // cabeceo al ritmo, haga lo que haga
            return;
        }
        if (a && a.n !== "dance" && a.steps[a.i] && !a.steps[a.i].f) return;   // aún en la intro (hype/wakeup)
        dbeat++;
        if (dbeat % 8 === 0) { dmove = pickMove(); emote(pick(["♪", "♫"])); }
        const odd = dbeat % 2;
        eyes = "happy"; if (loc !== "air") legs = "stand";
        switch (dmove) {
        case "bob": arms = odd ? "dance" : "up"; sq = 0.82 - 0.1 * k; break;
        case "step": {
            const dir = Math.floor(dbeat / 2) % 2 ? 1 : -1, nx = fx + dir * 3 * u;
            const ok = loc === "top" ? canopy(nx) !== null : nx > minX && nx < maxX;
            if (ok) { fx = nx; if (loc === "top") fy = canopy(nx)[0]; }
            face = dir; legs = odd ? "w1" : "w2"; arms = odd ? "dance" : "down"; sq = 0.88; break;
        }
        case "hop": if (loc === "ground" || loc === "top") launch(0, -(260 + 260 * k), false); arms = "up"; break;
        case "spin": face = -face; arms = odd ? "up" : "dance"; sq = 0.85; break;
        case "headbang": rot = (odd ? 1 : -1) * 14 * k; eyes = "closed"; arms = "up"; sq = 0.9; break;
        case "wave": arms = "wave"; rot = (odd ? 1 : -1) * 6; sq = 0.9; break;
        case "sway": eyes = "closed"; arms = odd ? "dance" : "down"; sq = 0.95; break;
        }
        if (k > 0.85 && dbeat % 4 === 0) emote("♪");
    }
    function hypeNow() { if (music) interrupt("hype"); }
    function greetLine() {
        const h = hour();
        return h < 6 ? "¿todavía sin dormir, causa?" : h < 12 ? pick(["buenos días, " + owner, "¡buen día!", "a darle con todo hoy"])
             : h < 19 ? pick(["buenas tardes", "¿ya almorzaste?", "¡hola, hola!"]) : pick(["buenas noches", "ya es tarde, eh", "¡hola, ave nocturna!"]);
    }

    // ---------- acciones: cada una devuelve sus pasos ----------
    // paso: d = duración (s), p = pose, s = dice, e = emote, go() al empezar, f(dt, t) por cuadro (true = termina antes)
    readonly property var acts: ({
        idle: () => [
            { d: rnd(1.2, 2.4), p: {}, go: () => { if (chance(0.18)) say(pick(idleLines)); } },
            { d: rnd(0.8, 1.6), p: { look: [-1, 0] } },
            { d: rnd(0.8, 1.6), p: { look: [1, chance(0.3) ? -1 : 0] } },
            { d: 0.6, p: { look: [0, 0] } }],
        walk: () => {
            const s = span(), tx = rnd(s[0], s[1]);
            return [{ p: {}, f: dt => walkTo(tx, 15 * u, dt) }, { d: 0.3, p: {} }];
        },
        home: () => { const tx = rnd(minX + 10 * u, maxX - 10 * u); return [{ p: {}, s: "mejor regreso a mi árbol", f: dt => walkTo(tx, 18 * u, dt) }]; },
        run: () => {
            const tx = chance(0.5) ? rnd(minX, minX + 15 * u) : rnd(maxX - 15 * u, maxX);
            const st = [{ p: { arms: "up" }, e: "!", f: dt => walkTo(tx, 42 * u, dt) }];
            if (chance(0.25)) st.push(...acts.trip());
            return st;
        },
        trip: () => [
            { d: 0.2, p: { eyes: "wide" }, f: (dt, t) => { rot = face * Math.min(90, t * 450); fy = surf(); } },
            { d: 1.6, p: { eyes: "x", legs: "dangle" }, go: () => say(pick(["nadie vio eso", "auch", "el piso estaba resbaloso"])) },
            { d: 0.4, p: {}, go: () => { rot = 0; sq = 0.7; } }],
        sit: () => [{ d: rnd(4, 9), p: { legs: "sit" }, f: (dt, t) => { legs = Math.floor(t * 2) % 4 === 1 ? "sitkick" : "sit"; } }],
        sleep: () => {
            const d = hour() >= 23 || hour() < 6 ? rnd(30, 70) : rnd(14, 26);
            return [{ d: 1.2, p: { legs: "sit", mouth: "o", eyes: "closed" }, s: "*bostezo*" },
                { d: d, p: { legs: "sit", eyes: "closed" }, f: (dt, t) => { if (Math.floor(t / 1.4) !== Math.floor((t - dt) / 1.4)) emote("z"); } },
                { d: 1, p: { legs: "sit", arms: "up", eyes: "closed", mouth: "o" }, go: () => { sq = 1.15; say(pick(["aaah, qué rico", "¿cuánto dormí?", "5 minutitos más…"])); } }];
        },
        nap: () => [{ d: rnd(8, 14), p: { eyes: "closed" }, f: (dt, t) => { sq = 1 + Math.sin(t * 2.4) * 0.03; if (Math.floor(t / 1.6) !== Math.floor((t - dt) / 1.6)) emote("z"); } },
            { d: 0.5, p: { eyes: "wide" }, s: "¡no estaba durmiendo!" }],
        jump: () => [{ d: 0.15, p: {}, go: () => { sq = 0.75; } },
            { p: { eyes: "happy" }, go: () => launch(0, -rnd(450, 650), false), air: true, f: dt => air(dt) }, { d: 0.3, p: {} }],
        backflip: () => [{ d: 0.2, p: {}, go: () => { sq = 0.65; } },
            { p: { eyes: "happy" }, go: () => { launch(face * 30, -720, false); spin = -face * 560; }, air: true, f: dt => air(dt) },
            { d: 1.2, p: { arms: "up", eyes: "happy" }, s: "¡tadaa!", go: () => emote("✦") }],
        spin: () => [{ d: 1.6, p: { eyes: "wide" }, s: "persiguiendo mi colita", f: (dt, t) => { face = Math.floor(t * 8) % 2 ? 1 : -1; } },
            { d: 1, p: { eyes: "x" }, s: "mareado…" }],
        climb: () => [
            { p: {}, f: dt => walkTo(trunkX, 18 * u, dt) },
            { p: { arms: "climb", legs: "dangle" }, go: () => { loc = "trunk"; },
              f: dt => {
                  fy -= 12 * u * dt;
                  const c = canopy(trunkX);
                  inside = c && fy < c[1] + 4 * u;
                  if (c && fy <= c[0]) { fy = c[0]; inside = false; loc = "top"; return true; }
                  return !c && fy < ground - 30 * u;
              } },
            { d: 1.2, p: { arms: "up", eyes: "happy" }, go: () => { sq = 0.75; say(pick(["¡llegué!", "¡conquisté la cima!", "qué alto…"])); } }],
        climbdown: () => [
            { p: {}, f: dt => walkTo(trunkX, 15 * u, dt) },
            { p: { arms: "climb", legs: "dangle" }, go: () => { loc = "trunk"; },
              f: dt => {
                  fy += 14 * u * dt;
                  const c = canopy(trunkX);
                  inside = c && fy < c[1] + 12 * u;
                  if (fy >= ground) { fy = ground; inside = false; loc = "ground"; return true; }
                  return false;
              } },
            { d: 0.4, p: {} }],
        peek: () => {
            const side = chance(0.5) ? 1 : -1;
            return [{ p: {}, f: dt => walkTo(trunkX, 18 * u, dt) },
                { d: 0.3, p: {}, go: () => { inside = true; } },
                { d: 2.2, p: { eyes: "wide" }, go: () => { face = -side; }, f: (dt, t) => { fx = trunkX + side * Math.min(5, t * 12) * u; } },
                { d: 1, p: { eyes: "happy", mouth: "smile" }, s: pick(["¿me ves?", "¡bu!", "no estoy aquí"]) },
                { d: 0.4, p: {}, f: (dt, t) => { fx = trunkX + side * (5 + t * 30) * u; } },
                { d: 0.1, p: {}, go: () => { inside = false; } }];
        },
        catch: () => {
            const c0 = canopy(trunkX);
            const tx = Math.max(minX, Math.min(maxX, trunkX + rnd(-14, 14) * u));
            return [{ p: {}, f: dt => walkTo(tx, 16 * u, dt) },
                { d: 0.8, p: { look: [0, -1], eyes: "wide" }, go: () => { const c = canopy(fx) || c0; leafX = fx + face * 3 * u; leafY = c ? c[1] - u : ground - 40 * u; } },
                { p: { look: [0, -1], arms: "up" },
                  f: (dt, t) => {
                      leafY += 22 * u * dt; leafX += Math.sin(t * 3) * 10 * u * dt;
                      fx += Math.sign(leafX - fx) * Math.min(Math.abs(leafX - fx), 10 * u * dt);
                      if (leafY >= fy - 10 * u) { leafY = -1; return true; }
                      return false;
                  } },
                ...(chance(0.5)
                    ? [{ d: 1, p: { prop: "leaf", arms: "hold", eyes: "happy" }, s: pick(["¡la tengo!", "¡mía!", "otra pa' la colección"]) },
                       { d: 1.6, p: { prop: "leaf", arms: "hold", mouth: "o" }, s: "ñam ñam", f: (dt, t) => { sq = 1 + Math.sin(t * 18) * 0.05; } },
                       { d: 0.8, p: { eyes: "happy", blush: true }, s: "sabe a otoño" }]
                    : [{ d: 1, p: { prop: "leaf", arms: "hold", eyes: "happy" }, s: pick(["¡atrapada!", "reflejos de gato"]) },
                       { d: 0.5, p: { arms: "up" }, go: () => { sq = 0.8; emote("~"); } }])];
        },
        code: () => [
            { d: 0.6, p: { legs: "sit", prop: "laptop" } },
            { d: rnd(7, 12), p: { legs: "sit", prop: "laptop", arms: "type", look: [1, 1] },
              f: (dt, t) => { if (Math.floor(t / 3.2) !== Math.floor((t - dt) / 3.2)) say(pick(codeLines), 2.4); } },
            ...(chance(0.6) ? [{ d: 1.2, p: { legs: "sit", prop: "laptop", arms: "up", eyes: "happy" }, s: "¡compila!", go: () => emote("✦") }]
                            : [{ d: 1.4, p: { legs: "sit", prop: "laptop", eyes: "x" }, s: "un bug…", go: () => emote("!") }])],
        read: () => [{ d: rnd(6, 11), p: { legs: "sit", prop: "book", arms: "hold", look: [1, 1] },
            f: (dt, t) => { if (Math.floor(t / 4) !== Math.floor((t - dt) / 4)) say(pick(["mmm, interesante", "*pasa página*", "este libro no tiene tests", "capítulo 3: los punteros"]), 2); } }],
        coffee: () => [{ d: rnd(5, 8), p: { legs: "sit", prop: "cup", arms: "hold" },
            f: (dt, t) => { mouth = Math.floor(t) % 3 === 0 ? "o" : ""; if (Math.floor(t / 1.2) !== Math.floor((t - dt) / 1.2)) emote("~"); } },
            { d: 1, p: { legs: "sit", eyes: "happy", blush: true }, s: pick(["café peruano, del bueno", "ahora sí, a chambear", "ahh, cafecito"]) }],
        think: () => [{ d: 2.4, p: { look: [1, -1] }, e: "?", s: pick(thinkLines) },
            { d: 1.4, p: { look: [-1, -1] }, e: "?" },
            { d: 1.2, p: { arms: "up", eyes: "happy" }, e: "!", s: pick(["¡ya sé!", "eureka", "nah, mejor no"]) }],
        dance: () => [{ d: rnd(12, 22), air: true, p: { eyes: "happy", mouth: "smile" },
            s: music ? pick(["¡temazo!", "a bailar", "esta me la sé", "¡sube, sube!", "modo fiesta"]) : "♪ la la la",
            go: () => { dbeat = 0; dmove = pickMove(); },
            f: (dt, t) => {
                if (loc === "air") air(dt);
                else if (dmove !== "headbang" && dmove !== "sway") rot += (0 - rot) * Math.min(1, dt * 8);
                if (dmove === "sway") rot = Math.sin(t * 2.4) * 7;
                if (!music && t > 2) { say(pick(["¿y la música?", "ponla otra vez", "se acabó la fiesta"])); return loc !== "air"; }
                return false;
            } }],
        hype: () => [{ d: 0.2, p: { eyes: "wide" }, go: () => { sq = 0.6; } },
            { air: true, p: { eyes: "happy", arms: "up" }, s: pick(["¡DROOOP!", "¡AHÍ VIENE!", "¡wuuu!"]), go: () => { launch(0, -760, false); spin = -face * 620; emote("✦"); }, f: dt => air(dt) },
            ...acts.dance()],
        wakeup: () => [{ d: 1.4, p: { eyes: "wide", legs: "sit" }, e: "!", s: pick(["¿quién puso música?", "¡me despertaste con un temazo!", "¿ya es de día?"]) },
            ...acts.dance()],
        sing: () => [{ d: rnd(5, 9), p: { eyes: "closed" }, f: (dt, t) => { mouth = Math.floor(t * 3) % 2 ? "o" : ""; if (Math.floor(t / 0.9) !== Math.floor((t - dt) / 0.9)) emote(pick(["♪", "♫"])); } }],
        meditate: () => [{ d: rnd(6, 10), p: { legs: "sit", eyes: "closed" }, s: "ommm…", f: (dt, t) => { lift = (1 - Math.cos(t * 1.6)) * 2.5 * u; } },
            { d: 0.6, p: { legs: "sit" }, go: () => { lift = 0; sq = 0.8; } }],
        sneeze: () => [{ d: 0.8, p: { eyes: "closed", mouth: "o" }, s: "a… a…", f: (dt, t) => { sq = 1 + t * 0.15; } },
            { d: 0.25, p: { eyes: "closed" }, s: "¡ACHÍS!", go: () => { sq = 0.7; }, f: dt => { fx -= face * 30 * u * dt; } },
            { d: 0.8, p: { blush: true }, s: "salud, yo" }],
        pushups: () => [{ d: rnd(4, 6), p: { arms: "down", legs: "tuck" }, go: () => { rot = face * 90; fy = surf(); },
            f: (dt, t) => { sq = 0.85 + Math.abs(Math.sin(t * 3)) * 0.15; if (Math.floor(t * 3 / Math.PI) !== Math.floor((t - dt) * 3 / Math.PI)) say(String(Math.floor(t * 3 / Math.PI) + 1) + "…", 0.9); } },
            { d: 1, p: { eyes: "x" }, go: () => { rot = 0; say(pick(["suficiente por hoy", "¡fuerza!", "mañana más"])); } }],
        stretch: () => [{ d: 1.4, p: { arms: "up", eyes: "closed", mouth: "o" }, s: "aaah", f: (dt, t) => { sq = 1 + Math.sin(Math.min(1, t) * Math.PI) * 0.16; } }],
        hiccup: () => [{ d: 2.8, p: { eyes: "wide" }, f: (dt, t) => { if (Math.floor(t / 0.9) !== Math.floor((t - dt) / 0.9)) { sq = 1.2; say("¡hip!", 0.6); } } },
            { d: 0.8, p: { blush: true }, s: "perdón" }],
        wave: () => [{ d: 2, p: { arms: "wave", eyes: "happy", mouth: "smile" }, s: greetLine(),
            go: () => { if (cursor.x > -9000) face = cursor.x > fx ? 1 : -1; } }],
        greet: () => [{ d: 0.2, p: {}, go: () => { sq = 0.7; } },
            { d: 2.2, p: { arms: "wave", eyes: "happy", mouth: "smile" }, s: pick(["¡volviste!", "te extrañé", "¿ya terminaste de chambear?", "¡hola de nuevo!"]) }],
        stargaze: () => [{ d: rnd(5, 9), p: { legs: "sit", look: [face, -1] },
            go: () => say(pick(["mira, una estrella", "¿cuántos tokens tendrá el universo?", "qué bonita la noche", "pide un deseo"])) }],
        sweep: () => {
            const x0 = fx;
            return [{ d: rnd(4, 6), p: { prop: "leaf", arms: "hold" }, s: "barriendo hojitas…",
                f: (dt, t) => { fx = Math.max(minX, Math.min(maxX, x0 + Math.sin(t * 2.5) * 8 * u)); face = Math.cos(t * 2.5) > 0 ? 1 : -1; legs = Math.floor(t * 5) % 2 ? "w1" : "w2"; } },
                { d: 0.8, p: { eyes: "happy" }, s: "limpiecito" }];
        },
        kick: () => [{ d: 0.5, p: { legs: "kick" }, go: () => { leafX = fx + face * 4 * u; leafY = fy - u; } },
            { d: 1.4, p: { eyes: "happy" }, s: pick(["¡gol!", "¡goool de Perú!", "pateando hojitas"]),
              f: (dt, t) => { leafX += face * 40 * u * dt; leafY = fy - u - Math.sin(Math.min(1, t) * Math.PI) * 20 * u; if (t >= 1) leafY = -1; } },
            { d: 0.1, p: {}, go: () => { leafY = -1; } }],
        chase: () => [{ d: 6, p: { eyes: "wide" }, s: pick(["¡te atrapo!", "¡cursor, ven acá!", "¡quieto!"]),
            f: dt => walkTo(Math.max(minX, Math.min(maxX + 40 * u, cursor.x)), 30 * u, dt) && cursorNear },
            { p: { eyes: "happy" }, go: () => launch(0, -560, false), air: true, f: dt => air(dt) },
            { d: 1, p: { eyes: "happy" }, s: pick(["¡casi!", "algún día te atrapo", "eres muy rápido"]) }],
        view: () => [{ d: rnd(5, 9), p: { legs: "sit", look: [1, 0] },
            go: () => say(pick(["qué buena vista", "desde aquí se ve todo tu escritorio", "el aire es más puro acá arriba", "¿ves ese reloj? lo cuido yo"])),
            f: (dt, t) => { lookX = Math.floor(t / 2) % 2 ? -1 : 1; } }],
        jumpdown: () => [{ d: 0.3, p: { eyes: "wide" }, s: pick(["¡wiii!", "¡ahí voy!", "¡gerónimo!"]), go: () => { sq = 0.7; } },
            { p: { eyes: "happy", arms: "up" }, go: () => launch(face * rnd(60, 140), -480, true), air: true, f: dt => air(dt) }, { d: 0.4, p: {} }],
        hang: () => {
            const s = topSpan(), tx = chance(0.5) ? rnd(s[0], trunkX - 8 * u) : rnd(trunkX + 8 * u, s[1]);
            return [{ p: {}, f: dt => walkTo(tx, 15 * u, dt) },
                { p: { arms: "hang", legs: "dangle" }, go: () => { inside = true; loc = "trunk"; },
                  f: dt => { const c = canopy(fx); if (!c) { inside = false; launch(0, 0, true); return true; } fy += 10 * u * dt; if (fy >= c[1] + 10 * u) { fy = c[1] + 10 * u; inside = false; loc = "hang"; return true; } return false; } },
                { d: 0.6, p: { arms: "hang", legs: "dangle", eyes: "happy" }, s: pick(["modo murciélago", "colgadito", "¡mira sin pies!"]) }];
        },
        swing: () => [{ d: rnd(4, 7), p: { arms: "hang", legs: "dangle", eyes: "happy" }, f: (dt, t) => { rot = Math.sin(t * 3.2) * 14; } }],
        pullup: () => [{ d: 3.6, p: { arms: "hang", legs: "dangle" }, go: () => { fy0 = fy; },
            f: (dt, t) => { fy = fy0 - Math.abs(Math.sin(t * 2.6)) * 2.5 * u; if (Math.floor(t * 2.6 / Math.PI) !== Math.floor((t - dt) * 2.6 / Math.PI)) say(String(Math.floor(t * 2.6 / Math.PI) + 1), 0.8); } },
            { d: 0.1, p: { arms: "hang", legs: "dangle" }, go: () => { fy = fy0; } }],
        hangwave: () => [{ d: 2, p: { arms: "wave", legs: "dangle", eyes: "happy" }, s: pick(["¡hola desde aquí!", "¡oe, mira!"]) },
            { d: 0.3, p: { arms: "hang", legs: "dangle" } }],
        drop: () => [{ d: 0.3, p: { arms: "hang", legs: "dangle", eyes: "wide" }, s: pick(["¡suelta!", "¡wiii!", "3, 2, 1…"]) },
            { p: { arms: "up", eyes: "happy" }, go: () => launch(0, 0, true), air: true, f: dt => air(dt) }, { d: 0.4, p: {} }],
        held: () => [{ p: { eyes: "wide", arms: "up", legs: "dangle" }, s: pick(["¡oe, bájame!", "¿a dónde vamos?", "¡wiii!", "tengo miedo a las alturas", "cuidado, que soy frágil"]),
            f: (dt, t) => { legs = Math.floor(t * 6) % 2 ? "dangle" : "kick"; return false; } }],
        fall: () => [{ p: { eyes: "wide", arms: "up" }, air: true, f: dt => air(dt) },
            { d: 1, p: { eyes: "happy" }, go: () => { if (eyes !== "x") say(pick(["¡otra vez!", "eso fue divertido", "¡de nuevo, de nuevo!"])); } }],
        pet: () => [{ p: { eyes: "happy", blush: true, mouth: "smile" }, s: pick(["jeje", "más, más", "prrr… digo, ¡hola!", "qué rico"]),
            f: (dt, t) => { if (Math.floor(t / 0.7) !== Math.floor((t - dt) / 0.7)) emote("♥"); sq = 1 + Math.sin(t * 6) * 0.04; return !hov.hovered; } }],
        poke: () => [{ d: 0.15, p: { eyes: "wide" }, go: () => { sq = 0.7; } },
            { p: { eyes: "wide", arms: "up" }, s: pick(["¡oe!", "¡ay!", "cosquillas", "¿qué pasó?", "¡presente!"]), go: () => launch(0, -420, false), air: true, f: dt => air(dt) },
            { d: 0.8, p: { eyes: "happy" }, go: () => emote(pick(["♥", "!", "✦"])) }],
        notify: () => [{ d: 0.15, p: { eyes: "wide" }, e: "!", go: () => { sq = 0.65; } },
            { p: { eyes: "wide", arms: "up" }, go: () => launch(0, -520, false), air: true, f: dt => air(dt) },
            { d: 2.6, p: { arms: "wave", eyes: "wide", look: [0, -1] }, s: notifLine() },
            ...(notifDetail() ? [{ d: 3, p: { prop: "phone", arms: "phone", look: [1, -1] }, s: notifDetail() }] : [])],
        lunch: () => [{ d: 0.6, p: { legs: "sit", prop: "plate" }, s: pick(["un cevichito", "lomo saltado time", "ají de gallina, mi favorito", "arroz con pollo", "¿y tú ya almorzaste?"]) },
            { d: rnd(6, 9), p: { legs: "sit", prop: "plate", arms: "type" },
              f: (dt, t) => { mouth = Math.floor(t * 3) % 2 ? "o" : ""; if (Math.floor(t / 1.5) !== Math.floor((t - dt) / 1.5)) emote(pick(["~", "ñam"])); } },
            { d: 1.6, p: { legs: "sit", eyes: "happy", blush: true }, s: pick(["¡qué rico!", "ahora una siestita", "provecho"]) }],
        water: () => [{ d: rnd(3, 5), p: { prop: "glass", arms: "hold" }, f: (dt, t) => { mouth = Math.floor(t) % 2 ? "o" : ""; } },
            { d: 2, p: { arms: "wave", eyes: "happy" }, s: pick(["¡toma agua tú también!", "hidratación: ✓", "2 litros al día, " + owner]) }],
        chime: () => [{ d: 0.2, p: { eyes: "wide" }, go: () => { sq = 0.7; } },
            { d: 3, p: { arms: "wave", eyes: "happy" }, s: chimeLine },
            ...(chimeLine.indexOf("almuerzo") >= 0 && loc === "ground" ? acts.lunch() : [])],
        song: () => [{ d: 1.4, p: { eyes: "happy", look: [0, -1] }, e: "♪", s: pick(["¡esta me gusta!", "temazo", "sube el volumen", "esta va pa' la playlist"]) },
            ...acts.dance()],
        // ---- karaoke: canta la línea que suena (onLyricChanged la va diciendo) ----
        karaoke: () => [{ d: rnd(16, 28), p: { eyes: "closed", arms: "up" }, go: () => { if (lyric) say("♪ " + lyric, 4); },
            f: (dt, t) => { mouth = kick > 0.3 || Math.floor(t * 4) % 2 ? "o" : ""; arms = Math.floor(t * 1.2) % 2 ? "up" : "dance"; return !music || lyric === ""; } },
            { d: 1.2, p: { eyes: "happy", blush: true }, s: pick(["¡gracias, gracias!", "¿otra?", "*reverencia*"]) }],
        // ---- la PC ----
        hot: () => [{ d: 4, p: { eyes: "x", arms: "wave", mouth: "o" }, s: pick(["tu CPU está que arde (" + Math.round(cpu * 100) + "%)", "¿qué estás compilando?", "qué calor aquí adentro"]),
            f: (dt, t) => { if (Math.floor(t / 0.8) !== Math.floor((t - dt) / 0.8)) emote("~"); sq = 1 + Math.sin(t * 14) * 0.03; } }],
        tired: () => [{ d: rnd(5, 8), p: { eyes: "closed", legs: "sit" }, s: "batería al " + battery + "%… enchúfame",
            f: (dt, t) => { sq = 0.92 + Math.sin(t * 1.5) * 0.04; if (Math.floor(t / 2) !== Math.floor((t - dt) / 2)) emote("z"); } }],
        charged: () => [{ d: 0.2, p: { eyes: "wide" }, go: () => { sq = 0.7; } },
            { d: 2, p: { eyes: "happy", arms: "up", blush: true }, s: pick(["¡ñam, electricidad!", "recargando energías", "¡gracias por enchufarme!"]), e: "✦" }],
        // ---- clima ----
        rainstart: () => [{ d: 2.2, p: { eyes: "wide", look: [0, -1] }, e: "!", s: pick(["¡está lloviendo en " + city + "!", "¿lluvia? ¿en " + city + "?", "milagro: llueve"]) },
            ...acts.umbrella()],
        umbrella: () => {
            const s2 = loc === "win" ? ledgeSpan() : loc === "floor" ? [8 * u, width * 0.3] : [minX, maxX], tx = rnd(s2[0], s2[1]);
            return [{ p: { prop: "umbrella", arms: "hold" }, s: pick(["con paraguas, como debe ser", "plic, plic, plic", "que no se moje la chispa"]),
                      f: dt => walkTo(tx, 12 * u, dt) },
                    { d: rnd(3, 6), p: { prop: "umbrella", arms: "hold", look: [0, -1] } }];
        },
        windy: () => [{ d: rnd(3, 5), p: { eyes: "closed", arms: "up" }, s: pick(["¡qué ventarrón!", "¡me lleva el viento!", "agárrate, chispa"]),
            f: (dt, t) => { rot = -face * (8 + Math.sin(t * 9) * 4); if (loc === "ground") { fx = Math.max(minX, Math.min(maxX, fx + face * 6 * u * dt)); } } }],
        cold: () => [{ d: rnd(3, 5), p: { eyes: "closed", mouth: "o", arms: "hold" }, s: pick(["qué friito, " + temp + "°", "brrr", "¿y mi chompa?"]),
            f: (dt, t) => { fx += Math.sin(t * 60) * 0.6; } }],
        heat: () => [{ d: rnd(3, 5), p: { eyes: "closed", arms: "wave", mouth: "o" }, s: pick(["qué calor, " + temp + "° en " + city, "un raspadillo, por favor", "verano limeño, pues"]) }],
        fireflies: () => [{ d: rnd(6, 10), p: { eyes: "wide", look: [0, -1] }, s: pick(["¡luciérnagas!", "mira cómo brillan", "una, dos, tres…"]),
            f: (dt, t) => { if (loc === "ground") fx = Math.max(minX, Math.min(maxX, fx + Math.sin(t * 1.3) * 18 * u * dt)); face = Math.cos(t * 1.3) > 0 ? 1 : -1;
                            if (loc === "ground" && Math.floor(t / 2.5) !== Math.floor((t - dt) / 2.5)) { sq = 0.7; } lookX = Math.sin(t * 2) > 0 ? 1 : -1; } }],
        seasonal: () => [{ d: 2.6, p: { eyes: "happy" }, s: ({ verano: pick(["verano en " + city + ": playa y ceviche", "el sol está bravo hoy"]),
            otono: pick(["otoño: caen más hojas", "a barrer se ha dicho"]), invierno: pick(["invierno limeño: gris pero bonito", "neblina, neblina"]),
            primavera: pick(["¡primavera! mira las flores", "todo florece"]) })[season] || "qué bonito día" }],
        // ---- el jardín de tu chamba ----
        harvest: () => {
            const sp = tree.fruitSpots[Math.floor(Math.random() * Math.min(fruits, tree.fruitSpots.length))];
            const fxw = ox + (sp[0] + 1) * tu, fyw = oy + (sp[1] + 1) * tu;
            const tx = Math.max(minX, Math.min(maxX, fxw));
            return [{ p: {}, f: dt => walkTo(tx, 16 * u, dt) },
                { d: 0.8, p: { look: [0, -1], eyes: "wide" }, s: "mmm, una fruta", go: () => { leafX = fxw; leafY = fyw; leafColor = "#e0623a"; } },
                { p: { look: [0, -1], arms: "up" }, f: (dt, t) => { leafY += 26 * u * dt; leafX += (fx - leafX) * Math.min(1, dt * 3); if (leafY >= fy - 10 * u) { leafY = -1; return true; } return false; } },
                { d: 1.8, p: { prop: "fruit", arms: "hold", mouth: "o" }, s: pick(["fruto de tus " + fruits + " commits", "ñam, sabe a productividad", "cosecha del día"]),
                  f: (dt, t) => { sq = 1 + Math.sin(t * 16) * 0.05; } },
                { d: 0.8, p: { eyes: "happy", blush: true }, e: "♥" }];
        },
        fruitnew: () => [{ d: 2.6, p: { eyes: "wide", arms: "up", look: [0, -1] }, e: "✦",
            s: newFruits === 1 ? "¡salió el primer fruto del día!" : pick(["¡otro fruto! van " + newFruits, "¡tu árbol creció!", "eso, a seguir así"]) }],
        streakbrag: () => [{ d: 2.6, p: { eyes: "happy", arms: "up", mouth: "smile" }, e: "✦", s: "¡racha de " + streak + " días chambeando!" }],
        watertree: () => [{ p: { prop: "glass", arms: "hold", eyes: "closed" }, s: pick(["tu árbol está triste…", "lo tienes abandonado", "hay que regarlo"]),
            f: dt => walkTo(trunkX - face * 9 * u, 14 * u, dt) },
            { d: 2.5, p: { prop: "glass", arms: "up" }, s: "glu glu glu", f: (dt, t) => { if (Math.floor(t / 0.5) !== Math.floor((t - dt) / 0.5)) emote("~"); } },
            { d: 2, p: { eyes: "closed" }, s: pick(["haz un commit y revive", "vuelve pronto, ¿ya?"]) }],
        // ---- ventanas ----
        evacuate: () => {
            // sin cornisas útiles (todo maximizado): baja al piso de la pantalla, por la izquierda, lejos del dock
            const l = ledges.length ? pick(ledges) : { x1: 4 * u, x2: width * 0.3, y: floorY };
            return [{ d: 0.7, p: { eyes: "wide" }, e: "!", s: pick(["¡me tapaste el árbol!", "¡oe, una ventana!", "me mudo arriba"]) },
                { d: 0.1, p: {}, go: () => { inside = true; } },
                { air: true, p: { eyes: "happy", arms: "up" }, go: () => { inside = false; fx = rnd(l.x1 + 10 * u, l.x2 - 10 * u); fy = -20 * u; launch(0, 200, true); },
                  f: dt => air(dt) },
                { d: 1, p: { eyes: "happy" }, s: pick(["¡aterricé en tu ventana!", "buena vista desde aquí", "¿qué hacemos hoy?"]) }];
        },
        wcomment: () => {
            const l = ledge(), c = l ? l.cls.toLowerCase() : "";
            const line = c.indexOf("firefox") >= 0 || c.indexOf("chrom") >= 0 || c.indexOf("brave") >= 0 ? pick(["¿otra pestaña más?", "no te distraigas, ¿eh?", "investigando, ya veo"])
                : c.indexOf("kitty") >= 0 || c.indexOf("alacritty") >= 0 || c.indexOf("foot") >= 0 || c.indexOf("terminal") >= 0 ? pick(["¿qué estás programando?", "hacker mode", "cuidado con ese rm -rf"])
                : c.indexOf("code") >= 0 || c.indexOf("zed") >= 0 ? pick(["a programar se ha dicho", "¿y los tests?"])
                : c.indexOf("spotify") >= 0 ? pick(["¿qué escuchamos?", "pon algo bailable"])
                : c.indexOf("obsidian") >= 0 ? "tomando notas, qué ordenado" : c.indexOf("discord") >= 0 || c.indexOf("whatsapp") >= 0 ? "¿chismeando?"
                : pick(["qué ventana tan cómoda", "sentadito aquí arriba", "¿qué haces?"]);
            return [{ d: 2.8, p: { legs: "sit", look: [0, 1] }, s: line }];
        },
        wsit: () => {
            const sp = ledgeSpan(), tx = chance(0.5) ? sp[0] : sp[1];
            return [{ p: {}, f: dt => walkTo(tx, 14 * u, dt) },
                { d: rnd(5, 10), p: { legs: "sit", look: [0, 1] }, go: () => { face = tx === sp[0] ? -1 : 1; },
                  f: (dt, t) => { legs = Math.floor(t * 2) % 4 === 1 ? "sitkick" : "sit"; } }];
        },
        wpeek: () => {
            const sp = ledgeSpan(), side = chance(0.5) ? 0 : 1, tx = sp[side];
            return [{ p: {}, f: dt => walkTo(tx, 14 * u, dt) },
                { d: 0.4, p: { eyes: "wide" }, go: () => { face = side ? 1 : -1; } },
                { d: rnd(3, 5), p: { arms: "hang", legs: "dangle", eyes: "wide", look: [0, 1] },
                  go: () => { ledgeDy = 10 * u; say(pick(["¿qué estás haciendo?", "*espía*", "no me hagas caso", "¡bu!"])); },
                  f: (dt, t) => { rot = Math.sin(t * 2.5) * 6; } },
                { d: 0.3, p: {}, go: () => { ledgeDy = 0; rot = 0; sq = 0.8; } }];
        },
        wjump: () => {
            const l = otherLedge();
            if (!l) return acts.idle();
            const tx = rnd(l.x1 + 10 * u, l.x2 - 10 * u);
            return [{ d: 0.4, p: { eyes: "wide" }, s: pick(["¡salto!", "a la otra ventana", "¡hop!"]), go: () => { face = tx > fx ? 1 : -1; sq = 0.7; } },
                { air: true, p: { eyes: "happy", arms: "up", legs: "tuck" }, go: () => leapTo(tx, l.y), f: dt => air(dt) },
                { d: 0.4, p: {} }];
        },
        wdown: () => {
            const sp = ledgeSpan(), home = !treeCovered, tx = home ? (Math.abs(sp[0] - minX) < Math.abs(sp[1] - minX) ? sp[0] : sp[1]) : (chance(0.5) ? sp[0] : sp[1]);
            return [{ p: {}, f: dt => walkTo(tx, 15 * u, dt) },
                { d: 0.3, p: { eyes: "wide" }, s: home ? "¡a mi árbol!" : "¡wiii!", go: () => { sq = 0.7; } },
                { air: true, p: { eyes: "happy", arms: "up" }, go: () => launch((home ? (minX < fx ? -1 : 1) : (tx === sp[0] ? -1 : 1)) * 160, -420, true), f: dt => air(dt) },
                { d: 0.4, p: {} }];
        },
        wclimb: () => {
            let best = null, bx = 0;
            for (const l of ledges) for (const x of [l.x1 - 3 * u, l.x2 + 3 * u]) if (x > 8 * u && x < width - 8 * u && (!best || Math.abs(x - fx) < Math.abs(bx - fx))) { best = l; bx = x; }
            if (!best) return acts.idle();
            const lx = best, side = bx < lx.x1 ? 1 : -1;
            return [{ p: {}, f: dt => walkTo(bx, 18 * u, dt) },
                { p: { arms: "climb", legs: "dangle" }, go: () => { loc = "wclimb"; face = side; },
                  f: dt => { const l = ledges.find(q => q.addr === lx.addr); if (!l) { launch(0, 0, true); return true; }
                             fy -= 14 * u * dt; if (fy <= l.y) { fy = l.y; fx = side > 0 ? l.x1 + 4 * u : l.x2 - 4 * u; loc = "win"; ledgeAddr = l.addr; ledgeX1 = l.x1; return true; } return false; } },
                { d: 1, p: { eyes: "happy", arms: "up" }, s: pick(["¡arriba!", "escalador profesional", "uff, qué alto"]), go: () => { sq = 0.75; } }];
        },
        superjump: () => {
            const tx = rnd(minX + 8 * u, maxX - 8 * u);
            return [{ p: {}, f: dt => walkTo(tx, 20 * u, dt) },
                { d: 0.6, p: { eyes: "closed", legs: "tuck" }, s: "súper… salto…", go: () => { sq = 0.5; } },
                { air: true, p: { eyes: "wide", arms: "up" }, go: () => launch(0, -Math.sqrt(2 * 2200 * (fy - ground + 24 * u)), true), f: dt => air(dt) },
                { d: 1, p: { eyes: "happy" }, s: "¡de vuelta a casa!" }];
        },
        visit: () => {
            const l = pick(ledges);
            return [{ d: 0.6, p: { look: [l.x1 > fx ? 1 : -1, -1] }, s: pick(["voy a visitar tu ventana", "¿qué hay por allá?"]) },
                { d: 0.3, p: { eyes: "wide" }, go: () => { sq = 0.65; } },
                { air: true, p: { eyes: "happy", arms: "up", legs: "tuck" }, go: () => leapTo(rnd(l.x1 + 10 * u, l.x2 - 10 * u), l.y), f: dt => air(dt) },
                { d: 0.6, p: {} }];
        },
        dizzy: () => [{ d: 2.2, p: { eyes: "x" }, s: "ya pe, me mareas", f: (dt, t) => { rot = Math.sin(t * 9) * 10; } }],
        // ---- clima: lo anuncia con su cartelito y reacciona a cada tipo ----
        forecast: () => [{ d: 0.5, p: { prop: "sign", arms: "hold" }, go: () => { sq = 0.8; } },
            { d: 3.4, p: { prop: "sign", arms: "hold", eyes: "happy" }, s: weatherLine() },
            { d: 3.4, p: { prop: "sign", arms: "hold", look: [0, -1] }, s: forecastLine() }],
        weathernews: () => [{ d: 0.2, p: { eyes: "wide" }, e: "!", go: () => { sq = 0.7; } },
            { d: 0.8, p: { eyes: "wide", look: [0, -1] }, s: "¡cambió el clima!" }, ...acts.forecast()],
        garua: () => [{ d: rnd(3, 5), p: { arms: "hold", look: [0, -1] }, s: pick(["garúa limeña: ni moja ni seca", "esto no es lluvia, es humedad con ganas", "llovizna… ¿paraguas o no?"]),
            f: (dt, t) => { if (Math.floor(t / 1.1) !== Math.floor((t - dt) / 1.1)) emote("·"); } },
            { d: 1.2, p: { eyes: "closed", mouth: "o" }, s: "me cayó una gotita" }],
        cloudy: () => [{ d: rnd(3.5, 5), p: { legs: "sit", look: [0, -1] }, s: pick(["cielo panza de burro, clásico", "nublado, como siempre en " + city, "¿y el sol? se fue de vacaciones"]) }],
        lantern: () => {
            const s = span(), tx = rnd(s[0], s[1]);
            return [{ p: { prop: "lantern", arms: "hold", eyes: "wide" }, s: pick(["no veo nada con esta neblina", "¿hay alguien ahí?", "neblina nivel Silent Hill"]), f: dt => walkTo(tx, 8 * u, dt) },
                { d: 2.5, p: { prop: "lantern", arms: "hold" }, f: (dt, t) => { lookX = Math.sin(t * 2) > 0 ? 1 : -1; } }];
        },
        snowplay: () => [{ d: 2.2, p: { look: [0, -1], mouth: "o", arms: "up" }, s: pick(["¡NIEVE! ¿en " + city + "?", "¡copos de verdad!", "¡atrapo uno!"]),
              f: (dt, t) => { if (Math.floor(t / 0.5) !== Math.floor((t - dt) / 0.5)) { emote("*"); sq = 0.85; } } },
            { d: 1, p: { prop: "snowball", arms: "hold", eyes: "happy" }, s: "bola de nieve…" },
            { d: 0.3, p: { arms: "up" }, go: () => { leafX = fx + face * 3 * u; leafY = fy - 10 * u; leafColor = "#f2f2f0"; } },
            { d: 1, p: { eyes: "happy" }, s: "¡fiuuu!", f: (dt, t) => { leafX += face * 60 * u * dt; leafY -= (20 - t * 40) * u * dt; if (t > 0.9) leafY = -1; } }],
        sunbathe: () => [{ d: rnd(7, 12), p: { legs: "sit", eyes: "closed", mouth: "smile" }, s: pick(["solcito rico", "bronceándome", "vitamina D, pe"]), go: () => { rot = -face * 70; fy = surf(); } },
            { d: 0.4, p: {}, go: () => { rot = 0; sq = 0.8; } }],
        scared: () => [{ d: 0.15, p: { eyes: "wide" }, go: () => { sq = 0.6; } },
            { d: 2, p: { arms: "cover", eyes: "closed" }, s: pick(["¡TRUENO!", "¡mamá!", "¿eso fue un rayo?", "me escondo"]), f: (dt, t) => { fx += Math.sin(t * 70) * 0.7; } },
            { d: 1.2, p: { eyes: "wide" }, s: pick(["ya pasó… creo", "desenchufa el cargador por si acaso", "tormenta en " + city + ", qué raro"]) }],
        // ---- gestos ----
        shrug: () => [{ d: 1.8, p: { arms: "shrug", mouth: "o" }, s: pick(["¿qué será?", "ni idea", "¯\\_(ツ)_/¯", "depende"]), go: () => { sq = 1.08; } }],
        facepalm: () => [{ d: 2.2, p: { arms: "face", eyes: "closed" }, s: pick(["olvidé el punto y coma", "era un typo…", "push a main… sin querer", "3 horas por un import"]) }],
        thumbsup: () => [{ d: 1.8, p: { arms: "thumb", eyes: "happy", mouth: "smile" }, e: "✦", s: pick(["¡vas bien!", "buen trabajo", "aprobado", "LGTM"]) }],
        clap: () => [{ d: rnd(2, 3), p: { arms: "clap", eyes: "happy", mouth: "smile" }, s: pick(["¡bravo!", "¡eso!", "aplausos para " + owner]),
            f: (dt, t) => { if (Math.floor(t * 4) !== Math.floor((t - dt) * 4)) sq = 0.93; } }],
        juggle: () => [{ d: rnd(4, 6), p: { prop: "balls", arms: "up", look: [0, -1] }, s: pick(["malabares con bugs", "uno, dos, tres…", "talento oculto"]) },
            ...(chance(0.35) ? [{ d: 1.2, p: { eyes: "x" }, e: "!", s: "se me cayeron" }] : [{ d: 1, p: { arms: "up", eyes: "happy" }, e: "✦", s: "¡tadaa!" }])],
        selfie: () => [{ d: 1.2, p: { prop: "phone", arms: "phone", mouth: "smile", eyes: "happy" }, s: pick(["selfie con el árbol", "pa'l Insta", "sonríe, " + owner]) },
            { d: 0.25, p: { prop: "phone", arms: "phone", eyes: "closed" }, e: "✦", go: () => flash.restart() },
            { d: 1.2, p: { prop: "phone", arms: "phone", eyes: "happy" }, s: pick(["salí bien", "esa va de perfil"]) }],
        guitar: () => [{ d: rnd(5, 9), p: { prop: "guitar", arms: "strum", eyes: "closed", legs: "sit" }, s: music ? "acompañando la canción" : pick(["♪ un valsecito criollo", "♪ do re mi", "unplugged"]),
            f: (dt, t) => { if (Math.floor(t / 0.6) !== Math.floor((t - dt) / 0.6)) emote(pick(["♪", "♫"])); mouth = Math.floor(t * 2) % 2 ? "o" : ""; } }],
        moonwalk: () => {
            const s = span(), tx = rnd(s[0], s[1]);
            return [{ p: { arms: "dance", eyes: "happy" }, s: pick(["moonwalk", "hee-hee", "¡suave!"]),
                      f: dt => { const back = tx > fx ? -1 : 1, r = walkTo(tx, 9 * u, dt); face = back; return r; } },
                    { d: 0.8, p: { arms: "up", eyes: "happy" }, e: "✦" }];
        },
        cartwheel: () => {
            const s = span(), dir = fx < (s[0] + s[1]) / 2 ? 1 : -1, tx = Math.max(s[0], Math.min(s[1], fx + dir * 40 * u));
            return [{ d: 0.2, p: {}, go: () => { sq = 0.8; face = dir; } },
                { p: { arms: "up", legs: "tuck", eyes: "happy" }, s: "¡rueda!", f: dt => { rot += dir * 720 * dt; const r = walkTo(tx, 30 * u, dt); legs = "tuck"; face = dir; if (r) rot = 0; return r; } },
                { d: 0.8, p: { arms: "up", eyes: "happy" }, s: pick(["¡10 de 10!", "¿viste eso?"]), go: () => { rot = 0; sq = 0.8; } }];
        },
        sneak: () => {
            const s = span(), tx = rnd(s[0], s[1]);
            return [{ p: { eyes: "closed", arms: "up" }, s: pick(["sigilo…", "shhh", "modo ninja"]), f: dt => { const r = walkTo(tx, 5 * u, dt); sq = 0.9; return r; } },
                { d: 0.6, p: { eyes: "happy" }, e: "!" }];
        },
        peekaboo: () => [{ d: 1.6, p: { arms: "cover", eyes: "closed" }, s: "¿dónde está Claudito?" },
            { d: 1.2, p: { arms: "up", eyes: "wide", mouth: "smile" }, s: "¡aquí está!", go: () => { sq = 0.8; emote("!"); } }],
        // ---- la laptop ----
        termcode: () => [{ d: 0.3, p: { eyes: "wide" }, e: "!", go: () => { sq = 0.7; } },
            { d: 1.3, p: { legs: "sit", prop: "laptopc", eyes: "happy" }, s: pick(["¡abriste la terminal! saco mi laptop", "¿terminal? ¡a codear!", "modo hacker: activado"]) },
            { d: 0.5, p: { legs: "sit", prop: "laptop", look: [1, 1] } },
            { d: rnd(10, 16), p: { legs: "sit", prop: "laptop", arms: "type", look: [1, 1] }, go: () => { termAt = -1000; },
              f: (dt, t) => { if (Math.floor(t / 3) !== Math.floor((t - dt) / 3)) say(pick(codeLines.concat(termLines)), 2.4); } },
            { d: 1.2, p: { legs: "sit", prop: "laptop", arms: "up", eyes: "happy" }, s: pick(["¡compila!", "push hecho", "listo, a producción (mentira)"]), e: "✦" }],
        pcinfo: () => [{ d: 0.5, p: { look: [0, 1], eyes: "wide" }, go: () => { sq = 0.85; } },
            { d: 3.6, p: { arms: "thumb", eyes: "happy" }, s: laptopLine() }],
        tip: () => [{ d: 0.4, p: { arms: "up" }, e: "!", go: () => { sq = 0.8; } },
            { d: 4.4, p: { arms: "wave", eyes: "happy" }, s: "tip: " + pick(tips) }],
        // ---- Michi, el amigo ----
        lonely: () => [{ d: 3, p: { legs: "sit", eyes: "sad", look: [0, 1] }, s: pick(["me siento solito…", "nadie me hace caso", "¿y si llamo a un amigo?"]),
              f: (dt, t) => { sq = 0.95 + Math.sin(t * 1.4) * 0.02; } },
            { d: 1.4, p: { prop: "phone", arms: "phone" }, s: "le escribo a Michi…" },
            { d: 2.4, p: { arms: "up", eyes: "happy", look: [0, -1] }, s: "¡viene en camino!", go: () => { if (buddy) buddy.come(); } }],
        greetbuddy: () => [{ d: 2.2, p: { arms: "wave", eyes: "happy", mouth: "smile" }, e: "♥", s: pick(["¡Michi! viniste", "¡mi amigo!", "ya no estoy solito"]),
            go: () => { if (buddy) face = buddy.gx > fx ? 1 : -1; } }],
        byebuddy: () => [{ d: 2, p: { arms: "wave", eyes: "happy" }, s: pick(["¡chau, Michi!", "vuelve pronto", "gracias por venir"]) }],
        highfive: () => {
            const s = span(), tx = buddy ? Math.max(s[0], Math.min(s[1], buddy.gx + (buddy.gx > fx ? -5 : 5) * u)) : fx;
            return [{ p: {}, f: dt => walkTo(tx, 18 * u, dt) },
                { d: 0.4, p: { arms: "up" }, go: () => { if (buddy) { face = buddy.gx > fx ? 1 : -1; buddy.hop(); } sq = 0.75; } },
                { d: 1.4, p: { arms: "up", eyes: "happy", mouth: "smile" }, e: "✦", s: pick(["¡choca esos cinco!", "¡equipo!", "¡high five!"]) }];
        },
        chat: () => [{ d: 2.4, p: { eyes: "happy" }, s: pick(chatLines), go: () => { if (buddy) face = buddy.gx > fx ? 1 : -1; } },
            { d: 2.4, p: {}, go: () => { if (buddy) buddy.say(pick(michiLines), 2.2); } },
            { d: 2.2, p: { eyes: "happy", mouth: "o" }, s: pick(["jajaja", "¿en serio?", "no te creo", "igualito"]) }],
        tag: () => {
            const s = span(), tx = fx < (s[0] + s[1]) / 2 ? s[1] - 5 * u : s[0] + 5 * u;
            return [{ d: 0.5, p: { eyes: "wide" }, s: "¡a que no me atrapas!", go: () => { if (buddy && buddy.mode !== "leave") buddy.mode = "chase"; } },
                { p: { arms: "up", eyes: "happy" }, f: dt => { const r = walkTo(tx, 36 * u, dt); if (buddy && buddy.mode !== "leave") buddy.mode = "chase"; return r; } },
                { d: 1.4, p: { eyes: "x" }, s: pick(["¡me atrapó!", "uff, qué rápido", "¡tú la llevas!"]), go: () => { if (buddy) buddy.say("¡te tengo!", 1.6); } }];
        },
        sitwith: () => [{ d: rnd(6, 10), p: { legs: "sit", eyes: "happy" }, s: pick(["qué bueno tener compañía", "tú y yo, Michi", "el mejor equipo"]),
            go: () => { if (buddy && buddy.mode !== "leave") buddy.mode = "sit"; }, f: (dt, t) => { if (buddy && buddy.mode !== "leave") buddy.mode = "sit"; if (Math.floor(t / 2) !== Math.floor((t - dt) / 2)) emote("♥"); } }]
    })
    property real fy0: 0
    property real hotT: 0
    property real hotAt: -1000
    // ---------- disparadores ----------
    onLyricChanged: if (lastAct === "karaoke" && lyric !== "") say("♪ " + lyric, 4)
    onBatteryChanged: if (a && !charging && (battery === 19 || battery === 9)) interrupt("tired")
    onChargingChanged: if (a && charging && battery >= 0 && battery < 40) interrupt("charged")
    onRainChanged: if (a && rain) interrupt("rainstart")
    onTreeCoveredChanged: if (a && treeCovered && (loc === "ground" || loc === "top" || loc === "hang")) interrupt("evacuate")
    property int newFruits: 0
    function fruitGrew(n) { newFruits = n; if (a) interrupt("fruitnew"); }

    // ---------- bucle ----------
    property real blinkIn: 3
    Timer {
        interval: 33; repeat: true; running: root.running && root.visible
        property double last: 0
        onRunningChanged: last = 0
        onTriggered: {
            const now = Date.now(), dt = last ? Math.min(0.1, (now - last) / 1000) : 0.033;
            last = now;
            root.step(dt);
        }
    }
    onRunningChanged: {
        if (!a) return;                      // aún construyéndose: el ámbito JS no está completo (Date = undefined)
        if (!running) awayAt = new Date().getTime();
        else if (awayAt && new Date().getTime() - awayAt > 15000 && chance(0.7)) interrupt("greet");
    }
    onMusicChanged: {
        if (!music || !a) return;
        if (lastAct === "sleep" || lastAct === "nap") interrupt("wakeup");
        else if (chance(0.6) && (loc === "ground" || loc === "top")) interrupt("dance");
    }

    function step(dt) {
        clock += dt;
        fr = Math.floor(clock * 4);
        if (!a) { fy = ground; start(treeCovered ? "evacuate" : streak >= 2 && chance(0.5) ? "streakbrag" : "wave"); return; }
        // paso actual de la acción
        const st = a.steps[a.i];
        if (a.fresh) { a.fresh = false; if (st.p) pose(st.p); if (st.s) say(st.s); if (st.e) emote(st.e); if (st.go) st.go(); }
        a.t += dt;
        const early = st.f ? st.f(dt, a.t) === true : false;
        // red de seguridad: en el aire sin un paso que aplique física → caer
        if (loc === "air" && !st.air) { start("fall"); return; }   // en el aire sin paso con física (air: true) → caer
        if (early || (st.d !== undefined && a.t >= st.d)) {
            a.i++; a.t = 0; a.fresh = true;
            if (a.i >= a.steps.length) next();
        }
        // parado en una ventana: la sigue si se mueve; si se cierra, se cae
        if (loc === "win") {
            const l = ledge();
            if (!l) { say(pick(["¿y mi ventana?", "¡wiii!", "¿a dónde se fue?"])); launch(0, 0, true); start("fall"); return; }
            fx += l.x1 - ledgeX1; ledgeX1 = l.x1;
            if (!st.air) fy = l.y + ledgeDy;
            if (fx < l.x1 || fx > l.x2) { launch(0, 0, true); start("fall"); return; }   // la ventana se encogió debajo
        }
        // una ventana nueva tapa el suelo donde está parado: no se queda dibujado encima de su contenido
        if (loc === "ground" && !st.air && !groundOk(fx) && lastAct !== "evacuate") {
            if (treeCovered) start("evacuate"); else { launch(0, 0, true); start("fall"); }
            return;
        }
        // la PC sufre: CPU al tope un rato seguido (o muy caliente)
        hotT = cpu > 0.85 || cpuTemp > 88 ? hotT + dt : 0;
        if (hotT > 6 && clock - hotAt > 300) { hotAt = clock; interrupt("hot"); }
        // sin golpes reales (cava pausado o música muy suave): pulso a ~120 bpm
        if (music && clock - lastLive > 1.5 && Math.floor(clock * 2) !== Math.floor((clock - dt) * 2)) pulse(0.6);
        // vida de fondo
        sq += (1 - sq) * Math.min(1, dt * 9);
        sayLeft = Math.max(0, sayLeft - dt);
        blinkIn -= dt;
        if (blinkIn <= 0) { blink = !blink; blinkIn = blink ? 0.12 : rnd(2, 5.5); }
        if (cursor.x > -9000 && cursorNear && (eyes === "open" || eyes === "wide") && lastAct !== "catch" && lastAct !== "code") {
            lookX = face * (cursor.x > fx + 30 ? 1 : cursor.x < fx - 30 ? -1 : 0);
            lookY = cursor.y < fy - 18 * u ? -1 : 0;
        }
        // caricias: el cursor quieto encima un rato
        hoverT = hov.hovered ? hoverT + dt : 0;
        if (hoverT > 0.7 && !petted && lastAct !== "pet") { petted = true; lastTouch = clock; interrupt("pet"); }
        if (!hov.hovered) petted = false;
    }
    Component.onCompleted: { fx = minX + (maxX - minX) * 0.35; }

    // ---------- dibujo ----------
    readonly property string poseKey: [eyes, legs, arms, mouth, prop, blush, lookX, lookY, blink, prop === "balls" ? fr % 4 : fr % 2, face, wear, wx].join()
    onPoseKeyChanged: cv.requestPaint()

    // sombrita bajo los pies cuando pisa algo
    Rectangle {
        visible: !root.inside && ["ground", "top", "win", "floor"].indexOf(root.loc) >= 0
        width: (9 - Math.min(4, root.lift / root.u)) * root.u; height: root.u; radius: root.u / 2
        x: Math.round(root.fx - width / 2); y: Math.round(root.fy - root.u * 0.4)
        color: "#000000"; opacity: 0.28
    }
    // flash de la selfie
    Rectangle {
        id: flashR
        width: 7 * root.u; height: width; radius: width / 2
        x: root.fx + root.face * 6 * root.u - width / 2; y: root.fy - 17 * root.u
        color: "#ffffff"; opacity: 0
    }
    SequentialAnimation {
        id: flash
        NumberAnimation { target: flashR; property: "opacity"; to: 0.9; duration: 40 }
        NumberAnimation { target: flashR; property: "opacity"; to: 0; duration: 320; easing.type: Easing.OutQuad }
    }

    Item {
        id: box
        width: 16 * root.u; height: 14 * root.u
        x: Math.round(root.fx - 7.5 * root.u)
        y: Math.round(root.fy - root.lift - 13 * root.u)
        rotation: root.rot
        opacity: root.inside ? 0 : 1            // dentro de la copa: la capa va encima de todo, así que se oculta
        Behavior on opacity { NumberAnimation { duration: 140 } }
        transformOrigin: root.arms === "hang" ? Item.Top : Item.Bottom
        transform: [
            Scale { origin.x: 7.5 * root.u; xScale: root.face },
            Scale { origin.x: 7.5 * root.u; origin.y: 13 * root.u; yScale: root.sq * root.breath; xScale: 1 / Math.sqrt(root.sq * root.breath) }
        ]

        Canvas {
            id: cv
            anchors.fill: parent
            renderStrategy: Canvas.Cooperative
            onAvailableChanged: if (available) requestPaint()
            onWidthChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d"), u = root.u;
                ctx.reset();
                const s = (x, y, c) => { ctx.fillStyle = c; ctx.fillRect(x * u, y * u, u, u); };
                const B = "#d97757", L = "#ee9d7f", D = "#a9533a", K = "#1f1e1d", W = "#f5ece4", PK = "#ff9fae";
                const sit = root.legs.startsWith("sit") ? 1 : 0;
                const dy = sit;
                const o = root.fr % 2;
                // cuerpo: [fila, desde, hasta]
                const rows = [[4, 5, 9], [5, 4, 10], [6, 3, 11], [7, 3, 11], [8, 3, 11], [9, 3, 11], [10, 4, 10]];
                // contorno oscuro: se lee igual sobre el fondo negro que sobre una ventana clara
                const O = "#4e2416", body = new Set();
                for (const r of rows) for (let x = r[1]; x <= r[2]; x++) body.add(x + "," + r[0]);
                for (const r of rows) for (let x = r[1]; x <= r[2]; x++)
                    for (const q of [[1, 0], [-1, 0], [0, 1], [0, -1]])
                        if (!body.has((x + q[0]) + "," + (r[0] + q[1]))) s(x + q[0], r[0] + q[1] + dy, O);
                for (const r of rows) for (let x = r[1]; x <= r[2]; x++) s(x, r[0] + dy, B);
                s(5, 4 + dy, L); s(6, 4 + dy, L); s(4, 5 + dy, L); s(5, 5 + dy, L); s(3, 6 + dy, L); s(3, 7 + dy, L);
                for (let y = 6; y <= 9; y++) s(11, y + dy, D);
                s(10, 5 + dy, D); for (let x = 4; x <= 10; x++) s(x, 10 + dy, D);
                // la chispa de Claude en la cabeza
                s(7, 1 + dy, W); s(6, 2 + dy, W); s(7, 2 + dy, B); s(8, 2 + dy, W); s(7, 3 + dy, W);
                // piernas
                const lg = root.legs;
                if (lg === "stand") { s(5, 11, D); s(5, 12, K); s(9, 11, D); s(9, 12, K); }
                else if (lg === "w1") { s(5, 11, D); s(4, 12, K); s(9, 11, D); s(10, 11, K); }
                else if (lg === "w2") { s(5, 11, D); s(6, 11, K); s(9, 11, D); s(10, 12, K); }
                else if (lg === "sit") { s(4, 12, K); s(10, 12, K); }
                else if (lg === "sitkick") { s(4, 12, K); s(11, 11, K); }
                else if (lg === "kick") { s(5, 11, D); s(5, 12, K); s(10, 11, K); s(11, 10, K); }
                else if (lg === "tuck") { s(5, 11, K); s(9, 11, K); }
                else if (lg === "dangle") { s(5, 11, D); s(5 - o, 12, K); s(9, 11, D); s(9 + o, 12, K); }
                // ojos
                const ex = root.lookX, ey = root.lookY + dy;
                const ev = root.blink && (root.eyes === "open" || root.eyes === "wide") ? "closed" : root.eyes;
                for (const cx of [5, 9]) {
                    const x = cx + ex;
                    if (ev === "open") { s(x, 7 + ey, K); s(x, 8 + ey, K); }
                    else if (ev === "wide") { s(x - 1, 7 + ey, W); s(x, 7 + ey, K); s(x - 1, 8 + ey, K); s(x, 8 + ey, K); }
                    else if (ev === "closed") { s(cx - 1, 8 + dy, K); s(cx, 8 + dy, K); }
                    else if (ev === "happy") { s(cx - 1, 8 + dy, K); s(cx, 7 + dy, K); s(cx + 1, 8 + dy, K); }
                    else if (ev === "x") { s(cx - 1, 6 + dy, K); s(cx + 1, 6 + dy, K); s(cx, 7 + dy, K); s(cx - 1, 8 + dy, K); s(cx + 1, 8 + dy, K); }
                    else if (ev === "sad") { s(cx, 8 + dy, K); s(cx === 5 ? cx - 1 : cx + 1, 7 + dy, K); }
                    else if (ev === "heart") { s(cx - 1, 6 + dy, PK); s(cx + 1, 6 + dy, PK); s(cx - 1, 7 + dy, PK); s(cx, 7 + dy, PK); s(cx + 1, 7 + dy, PK); s(cx, 8 + dy, PK); }
                }
                if (root.blush) { s(3, 9 + dy, PK); s(11, 9 + dy, PK); }
                if (root.mouth === "o") s(7, 9 + dy, K);
                else if (root.mouth === "smile") s(7, 10 + dy, K);
                // brazos (mirando a la derecha; el espejo lo hace el transform)
                const ar = root.arms;
                if (ar === "down") { s(2, 9 + dy, D); s(12, 9 + dy, D); }
                else if (ar === "up") { s(2, 5 + dy, D); s(2, 6 + dy, D); s(12, 5 + dy, D); s(12, 6 + dy, D); }
                else if (ar === "wave") { s(2, 9 + dy, D); s(12, 7 + dy, D); s(12 + o, 6 + dy, D); s(12 + o, 5 + dy, D); }
                else if (ar === "hold") { s(2, 9 + dy, D); s(12, 8 + dy, D); s(13, 8 + dy, D); }
                else if (ar === "type") { s(12, 9 + dy, D); s(13, 9 + dy + o, D); s(2, 9 + dy, D); }
                else if (ar === "dance") { s(2, 9 + dy, D); s(1, 10 + dy, D); s(12, 5 + dy, D); s(12, 6 + dy, D); }
                else if (ar === "climb") { s(2, (o ? 5 : 8) + dy, D); s(12, (o ? 8 : 5) + dy, D); }
                else if (ar === "hang") { s(4, 3, D); s(4, 2, D); s(10, 3, D); s(10, 2, D); }
                else if (ar === "shrug") { s(1, 7 + dy, D); s(2, 8 + dy, D); s(12, 8 + dy, D); s(13, 7 + dy, D); }
                else if (ar === "face") { s(2, 9 + dy, D); s(11, 9 + dy, D); s(10, 8 + dy, D); s(9, 7 + dy, D); s(10, 7 + dy, D); }
                else if (ar === "thumb") { s(2, 9 + dy, D); s(12, 8 + dy, D); s(13, 8 + dy, D); s(13, 7 + dy, L); s(13, 6 + dy, L); }
                else if (ar === "clap") { s(3, 4 + dy, D); s(11, 4 + dy, D); s(o ? 4 : 5, 2 + dy, D); s(o ? 10 : 9, 2 + dy, D); }
                else if (ar === "cover") { s(3, 8 + dy, D); s(11, 8 + dy, D); s(4, 7 + dy, D); s(5, 7 + dy, D); s(9, 7 + dy, D); s(10, 7 + dy, D); }
                else if (ar === "phone") { s(2, 9 + dy, D); s(12, 7 + dy, D); s(12, 6 + dy, D); }
                else if (ar === "strum") { s(2, 9 + dy, D); s(11, 9 + dy + o, D); s(12, 8 + dy, D); }
                // objetos
                const pr = root.prop;
                if (pr === "leaf") { s(13, 7 + dy, "#c8c8ca"); s(14, 6 + dy, "#9b9b9f"); s(14, 7 + dy, "#f2f2f0"); }
                else if (pr === "book") { for (let y = 7; y <= 9; y++) { s(12, y + dy, W); s(13, y + dy, "#c8c8ca"); } s(14, 8 + dy, "#6e6e73"); }
                else if (pr === "cup") { s(13, 7 + dy, W); s(14, 7 + dy, W); s(13, 8 + dy, W); s(14, 8 + dy, W); s(15, 7 + dy, "#c8c8ca"); }
                else if (pr === "plate") {
                    for (let x = 11; x <= 15; x++) s(x, 12, W);
                    s(12, 11, "#f3e3b0"); s(13, 11, "#f3e3b0"); s(14, 11, "#e0623a"); s(13, 10, "#7fb069");
                }
                else if (pr === "fruit") { s(13, 7 + dy, "#f39a7a"); s(14, 7 + dy, "#e0623a"); s(13, 8 + dy, "#e0623a"); s(14, 8 + dy, "#b04a2c"); }
                else if (pr === "umbrella") {
                    for (let x = 10; x <= 14; x++) s(x, 0, x % 2 ? "#f2f2f0" : "#e0623a");
                    for (let x = 9; x <= 15; x++) s(x, 1, x % 2 ? "#e0623a" : "#f2f2f0");
                    for (let y = 2; y <= 8; y++) s(12, y + dy, "#6e6e73");
                }
                else if (pr === "glass") { s(13, 7 + dy, "#bfe3ff"); s(13, 8 + dy, "#7cc4ff"); s(14, 7 + dy, "#bfe3ff"); s(14, 8 + dy, "#7cc4ff"); }
                else if (pr === "laptop") {
                    for (let x = 11; x <= 15; x++) s(x, 12, "#4a4a4f");
                    for (let y = 8; y <= 11; y++) s(15, y, "#9b9b9f");
                    s(14, 9 + o, "#cfe8ff");
                }
                else if (pr === "laptopc") { for (let x = 11; x <= 15; x++) { s(x, 12, "#4a4a4f"); s(x, 11, "#6e6e73"); } }
                else if (pr === "phone") { s(13, 3 + dy, K); s(13, 4 + dy, K); s(13, 5 + dy, K); s(14, 4 + dy, "#cfe8ff"); s(14, 3 + dy, K); s(14, 5 + dy, K); }
                else if (pr === "snowball") { s(13, 7 + dy, W); s(14, 7 + dy, W); s(13, 8 + dy, "#dfe3ea"); s(14, 8 + dy, "#dfe3ea"); }
                else if (pr === "lantern") {
                    const Y = "#f3d27a";
                    s(13, 6 + dy, "#4a4a4f"); s(13, 7 + dy, Y); s(14, 7 + dy, "#fff1bf"); s(13, 8 + dy, Y); s(14, 8 + dy, Y); s(13, 9 + dy, "#4a4a4f"); s(14, 9 + dy, "#4a4a4f");
                }
                else if (pr === "balls") {
                    const pos = [[3, 1], [6, 0], [9, 0], [12, 1]], cols = ["#e0623a", "#f3d27a", "#7cc4ff"], ph = root.fr % 4;
                    for (let i = 0; i < 3; i++) { const p = pos[(ph + i) % 4]; s(p[0], p[1], cols[i]); }
                }
                else if (pr === "guitar") {
                    const G = "#5e3a22", N = "#d9b48a";   // madera oscura y mástil claro: contrastan con el cuerpo naranja
                    s(8, 10 + dy, G); s(9, 9 + dy, G); s(10, 9 + dy, G); s(9, 10 + dy, K); s(10, 10 + dy, G); s(9, 11 + dy, G);
                    s(11, 8 + dy, N); s(12, 7 + dy, N); s(13, 6 + dy, N); s(14, 5 + dy, "#4a4a4f");
                }
                else if (pr === "sign") {
                    // cartelito con el ícono del clima real
                    for (let y = 4; y <= 9; y++) s(14, y + dy, "#8a6a4a");
                    for (let x = 12; x <= 15; x++) for (let y = 0; y <= 3; y++) s(x, y + dy, "#2b2b30");
                    const Y = "#f3d27a", C = "#c8c8ca", Bl = "#7cc4ff", wxc = root.wx;
                    if (wxc === "clear") { s(13, 1 + dy, Y); s(14, 1 + dy, Y); s(13, 2 + dy, Y); s(14, 2 + dy, Y); s(12, 0 + dy, Y); s(15, 3 + dy, Y); }
                    else if (wxc === "fog") { for (let x = 12; x <= 15; x++) { s(x, 1 + dy, C); if (x > 12) s(x, 3 + dy, C); } }
                    else if (wxc !== "none") {
                        const cc = wxc === "storm" ? "#6e6e73" : C;
                        s(13, 0 + dy, cc); s(14, 0 + dy, cc); for (let x = 12; x <= 15; x++) s(x, 1 + dy, cc);
                        if (wxc === "rain") { s(12, 3 + dy, Bl); s(14, 3 + dy, Bl); s(13, 2 + dy, Bl); s(15, 2 + dy, Bl); }
                        else if (wxc === "drizzle") { s(13, 3 + dy, Bl); }
                        else if (wxc === "snow") { s(12, 3 + dy, W); s(14, 2 + dy, W); s(15, 3 + dy, W); }
                        else if (wxc === "storm") { s(14, 2 + dy, Y); s(13, 3 + dy, Y); }
                        else { s(12, 2 + dy, cc); s(13, 2 + dy, cc); s(14, 2 + dy, cc); }   // nublado
                    }
                }
                // accesorios del momento
                const wr = root.wear;
                if (wr === "shades") {
                    for (const x of [4, 5, 8, 9]) { s(x, 7 + dy, K); s(x, 8 + dy, K); }
                    s(6, 7 + dy, K); s(7, 7 + dy, K); s(4, 7 + dy, "#6e6e73"); s(8, 7 + dy, "#6e6e73");
                } else if (wr === "phones") {
                    const P = "#2b2b30";
                    s(4, 3 + dy, P); s(5, 3 + dy, P); s(9, 3 + dy, P); s(10, 3 + dy, P); s(3, 4 + dy, P); s(11, 4 + dy, P);
                    s(2, 6 + dy, P); s(2, 7 + dy, P); s(12, 6 + dy, P); s(12, 7 + dy, P); s(3, 5 + dy, P); s(11, 5 + dy, P);
                } else if (wr === "scarf") {
                    for (let x = 3; x <= 11; x++) s(x, 9 + dy, x % 2 ? "#e0623a" : "#b04a2c");
                    s(10, 10 + dy, "#e0623a"); s(10, 11 + dy, "#b04a2c");
                } else if (wr === "cap") {
                    const C2 = "#6e7fb8";
                    for (let x = 4; x <= 10; x++) s(x, 4 + dy, C2);
                    for (let x = 5; x <= 9; x++) s(x, 3 + dy, C2);
                    s(6, 2 + dy, C2); s(7, 2 + dy, C2); s(8, 1 + dy, C2); s(9, 1 + dy, C2); s(10, 2 + dy, W);
                }
            }
        }
        HoverHandler { id: hov }
        MouseArea {
            anchors.fill: parent
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property point at
            property real lastT: 0
            property bool dragging: false
            onPressed: m => { at = Qt.point(m.x, m.y); dragging = false; root.lastTouch = root.clock; }
            onPositionChanged: m => {
                if (!pressed) return;
                const p = mapToItem(root, m.x, m.y);
                if (!dragging && Math.hypot(m.x - at.x, m.y - at.y) > 6) {
                    dragging = true; loc = "held"; inside = false; rot = 0; start("held");
                }
                if (dragging) {
                    const now = Date.now(), dtm = Math.max(0.016, (now - lastT) / 1000);
                    root.vx = (p.x - root.fx) / dtm * 0.5; root.vy = (p.y + 10 * u - root.fy) / dtm * 0.5;
                    lastT = now;
                    root.fx = p.x; root.fy = p.y + 10 * u;
                }
            }
            onCanceled: if (dragging) { dragging = false; loc = "air"; airThrough = false; start("fall"); }
            onReleased: {
                if (dragging) {
                    root.vx = Math.max(-900, Math.min(900, root.vx)); root.vy = Math.max(-900, Math.min(900, root.vy));
                    loc = "air"; airThrough = false; start("fall");
                    return;
                }
                const now = Date.now();
                clicks = clicks.filter(t => now - t < 1500).concat([now]);
                if (clicks.length >= 4) { clicks = []; interrupt("dizzy"); }
                else if (clicks.length >= 2 && now - clicks[clicks.length - 2] < 350) interrupt("backflip");
                else interrupt("poke");
            }
        }
    }

    // hoja suelta (la que atrapa o patea)
    Rectangle {
        visible: root.leafY >= 0
        x: root.leafX; y: root.leafY; width: root.u * (root.leafColor === "#c8c8ca" ? 1 : 2); height: width
        color: root.leafColor
    }

    // emotes que suben y se desvanecen: z ♪ ♥ ! ? ✦ ~
    Repeater {
        id: emotes
        model: 5
        delegate: Text {
            id: em
            required property int index
            function fire(ch) {
                text = ch; x = root.fx + root.rnd(-2, 4) * root.u; y = root.fy - root.lift - 14 * root.u;
                ay.from = y; ay.to = y - root.u * 9; ax.from = x; ax.to = x + root.u * 3; up.restart();
            }
            color: text === "♥" ? "#ff9fae" : "#f2f2f0"
            font { family: root.fontFamily; pixelSize: Math.round(root.u * 4); bold: true }
            opacity: 0
            ParallelAnimation {
                id: up
                NumberAnimation { id: ay; target: em; property: "y"; duration: 1300; easing.type: Easing.OutCubic }
                NumberAnimation { id: ax; target: em; property: "x"; duration: 1300; easing.type: Easing.InOutSine }
                SequentialAnimation {
                    NumberAnimation { target: em; property: "opacity"; to: 1; duration: 150 }
                    PauseAnimation { duration: 700 }
                    NumberAnimation { target: em; property: "opacity"; to: 0; duration: 450 }
                }
            }
        }
    }

    // globo de diálogo pixel
    Rectangle {
        id: bubble
        readonly property real want: root.fx - width / 2
        x: Math.round(Math.max(4, Math.min(root.width - width - 4, want)))
        y: Math.round(Math.max(4, root.fy - root.lift - 15 * root.u - height))
        width: bubbleText.implicitWidth + 2.5 * root.u * 2
        height: bubbleText.implicitHeight + 1.5 * root.u * 2
        color: "#1c1c1f"
        border { color: "#f2f2f0"; width: Math.max(1, Math.round(root.u / 2)) }
        opacity: root.sayLeft > 0 ? 0.94 : 0
        scale: root.sayLeft > 0 ? 1 : 0.85
        visible: opacity > 0.01
        transformOrigin: Item.Bottom
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
        Text {
            id: bubbleText
            anchors.centerIn: parent
            color: "#f2f2f0"
            font { family: root.fontFamily; pixelSize: Math.round(root.u * 3); weight: Font.Medium }
        }
        // colita del globo apuntando a la cabeza
        Rectangle {
            width: root.u; height: root.u; color: "#f2f2f0"
            x: Math.max(root.u, Math.min(bubble.width - 2 * root.u, root.fx - bubble.x - root.u / 2)); y: bubble.height
        }
    }
}
