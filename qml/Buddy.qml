import QtQuick

// Michi: el amigo de Claudito. Llega cuando Claudito se siente solo (o con `qs ipc call mascota amigo`),
// lo sigue por donde vaya (árbol, ventanas, piso) saltando entre superficies, y se va a los pocos minutos.
// Pet.qml lo maneja (come/leave/hop/say/mode); aquí solo vive su cuerpo: seguir, saltar, dibujarse.
Item {
    id: m
    property Item pet: null
    property bool running: true
    property string fontFamily: "monospace"
    readonly property real u: pet ? Math.max(2, Math.round(pet.u * 0.8)) : 3
    readonly property alias hit: box

    property bool here: false
    property string mode: "follow"              // follow | sit | chase | flee | leave
    property real gx: -100
    property real gy: -100
    property int face: 1
    property bool moving: false
    property real sayLeft: 0
    property real clock: 0
    property real stayLeft: 0                   // segundos que le quedan de visita
    signal arrived()
    signal gone()
    signal leaving()

    // salto balístico entre superficies: (sx,sy) → (tx,ty) en `jt` segundos
    property bool jumping: false
    property real jt: 0
    property real jd: 0.7
    property real sx: 0
    property real sy: 0
    property real tx: 0
    property real ty: 0
    property real arc: 0

    function say(t, secs) { txt.text = t; sayLeft = secs || Math.max(2, t.length * 0.09); }
    function hop() { if (!jumping) jumpTo(gx, gy, 18 * u, 0.45); }
    function jumpTo(x, y, h, d) { sx = gx; sy = gy; tx = x; ty = y; arc = h; jd = d; jt = 0; jumping = true; }
    function come() {
        if (here || !pet) return;
        here = true; mode = "follow"; stayLeft = 150 + Math.random() * 150;
        gx = pet.fx < pet.width / 2 ? pet.fx + 60 * u : pet.fx - 60 * u; gy = -30 * u;   // cae del cielo
        jumpTo(pet.fx - pet.face * 12 * u, pet.fy, 0, 0.9);
        say("¡miau! (llegué)", 2.4);
    }
    function leave() {
        if (!here) return;
        mode = "leave"; leaving(); say(["¡chau, miau!", "me voy, nos vemos", "mañana vuelvo"][Math.floor(Math.random() * 3)], 2.2);
        jumpTo(gx + (gx < (pet ? pet.width / 2 : 500) ? -1 : 1) * 120 * u, -40 * u, 40 * u, 1.1);
    }

    readonly property bool petGrounded: pet && ["ground", "top", "win", "floor"].indexOf(pet.loc) >= 0

    function step(dt) {
        clock += dt;
        sayLeft = Math.max(0, sayLeft - dt);
        if (!here || !pet) return;
        if (mode !== "leave") { stayLeft -= dt; if (stayLeft <= 0) { leave(); return; } }
        if (jumping) {
            jt += dt;
            const s = Math.min(1, jt / jd);
            gx = sx + (tx - sx) * s;
            gy = sy + (ty - sy) * s - 4 * arc * s * (1 - s);
            face = tx >= sx ? 1 : -1;
            if (s >= 1) {
                jumping = false;
                if (mode === "leave") { here = false; gone(); }
                else if (sy < -20 * u) arrived();
            }
            return;
        }
        if (mode === "sit") { moving = false; return; }
        // a dónde va: detrás de Claudito (follow), pegado a él (chase) o alejándose (flee)
        let want = mode === "flee" ? pet.fx + (gx >= pet.fx ? 1 : -1) * 70 * u : pet.fx - pet.face * (mode === "chase" ? 4 : 12) * u;
        want = Math.max(6 * u, Math.min(pet.width - 6 * u, want));
        if (petGrounded) { const sp = pet.span(); want = Math.max(sp[0], Math.min(sp[1], want)); }   // no caminar en el aire fuera de la cornisa
        if (petGrounded && Math.abs(pet.fy - gy) > 3 * u) { jumpTo(want, pet.fy, 14 * u + Math.max(0, gy - pet.fy) * 0.6, 0.65); return; }
        const d = want - gx, spd = (mode === "chase" || mode === "flee" ? 34 : 20) * u;
        moving = Math.abs(d) > 2 * u;
        if (moving) { face = d > 0 ? 1 : -1; gx += Math.sign(d) * Math.min(Math.abs(d), spd * dt); }
        else face = pet.fx >= gx ? 1 : -1;       // quieto: mira a Claudito
    }
    Timer {
        interval: 33; repeat: true; running: m.running && m.visible
        property double last: 0
        onRunningChanged: last = 0
        onTriggered: { const now = Date.now(), dt = last ? Math.min(0.1, (now - last) / 1000) : 0.033; last = now; m.step(dt); }
    }

    // ---- dibujo: gato pixel gris (12×9 celdas), cola que se mueve, patitas al caminar ----
    readonly property int fr: Math.floor(clock * 6)
    readonly property string key: [mode, moving, jumping, fr % 2, face, Math.floor(clock * 2) % 2].join()
    onKeyChanged: cv.requestPaint()
    Item {
        id: box
        visible: m.here
        // si una ventana tapa el árbol y Claudito no está en una superficie, Michi no se queda flotando encima de ella
        opacity: !m.pet || !m.pet.treeCovered || m.jumping || (m.petGrounded && Math.abs(m.gy - m.pet.fy) < 3 * m.u) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        width: 12 * m.u; height: 9 * m.u
        x: Math.round(m.gx - 6 * m.u); y: Math.round(m.gy - 9 * m.u)
        transform: Scale { origin.x: 6 * m.u; xScale: m.face }
        Canvas {
            id: cv
            anchors.fill: parent
            renderStrategy: Canvas.Cooperative
            onAvailableChanged: if (available) requestPaint()
            onPaint: {
                const g = getContext("2d"), u = m.u; g.reset();
                const s = (x, y, c) => { g.fillStyle = c; g.fillRect(x * u, y * u, u, u); };
                const F = "#b9b9c0", Dk = "#7d7d86", K = "#1f1e1d", W = "#f2f2f0", PK = "#ff9fae";
                const sit = m.mode === "sit", o = m.fr % 2, wag = Math.floor(m.clock * 2) % 2;
                // cuerpo
                for (let x = 2; x <= 8; x++) for (let y = sit ? 5 : 4; y <= 6; y++) s(x, y, F);
                for (let x = 3; x <= 7; x++) s(x, sit ? 4 : 3, F);
                s(4, 5, Dk); s(6, 5, Dk);                               // rayitas
                // cabeza (a la derecha) y orejas
                for (let x = 7; x <= 10; x++) for (let y = 1; y <= 4; y++) s(x, y, F);
                s(7, 0, F); s(10, 0, F); s(7, 1, PK); s(10, 1, PK);
                // ojos y nariz
                if (m.sayLeft > 0 && o) { s(8, 2, K); s(10, 2, K); }       // parpadeo al hablar
                else { s(8, 2, K); s(8, 3, K); s(10, 2, K); s(10, 3, K); }
                s(9, 3, PK);
                // patas
                if (m.jumping) { s(3, 7, Dk); s(7, 7, Dk); }
                else if (sit) { s(2, 7, Dk); s(8, 7, Dk); s(3, 7, Dk); s(7, 7, Dk); }
                else if (m.moving) { s(o ? 2 : 3, 7, Dk); s(o ? 4 : 5, 7, Dk); s(o ? 7 : 6, 7, Dk); s(o ? 8 : 9, 7, Dk); }
                else { s(3, 7, Dk); s(4, 7, Dk); s(7, 7, Dk); s(8, 7, Dk); }
                // cola
                if (wag) { s(1, 4, Dk); s(0, 3, Dk); s(0, 2, Dk); }
                else { s(1, 4, Dk); s(1, 3, Dk); s(1, 2, Dk); s(2, 1, Dk); }
            }
        }
        HoverHandler { id: hov }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: { m.hop(); m.say(["¡miau!", "prrr", "¿mrrr?", "*ronronea*"][Math.floor(Math.random() * 4)], 1.6); }
        }
    }
    // ronroneo si le dejas el cursor encima
    property real hoverT: 0
    Timer { interval: 400; repeat: true; running: m.here && hov.hovered; onTriggered: { m.hoverT += 0.4; if (m.hoverT >= 1.2 && m.sayLeft <= 0) { m.say("prrrrr ♥", 1.8); m.hoverT = 0; } } }

    // globito
    Rectangle {
        visible: m.here && opacity > 0.01
        opacity: m.sayLeft > 0 ? 0.94 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        // si choca con el globo de Claudito: al costado donde está Michi, si no cabe al otro, y si tampoco, encima
        readonly property point pos: {
            const w = width, h = height, W = m.width, gap = m.u;
            let x = Math.max(4, Math.min(W - w - 4, m.gx - w / 2)), y = Math.max(4, m.gy - 11 * m.u - h);
            const p = m.pet;
            if (!p || !p.talking) return Qt.point(x, y);
            const r = p.talkRect;
            const vg = 3 * m.u;                       // abajo va la colita del globo de Claudito: más aire vertical
            const hit = (px, py) => px < r.x + r.width + gap && px + w + gap > r.x && py < r.y + r.height + vg && py + h + vg > r.y;
            if (!hit(x, y)) return Qt.point(x, y);
            const right = r.x + r.width + gap, left = r.x - w - gap, fitsR = right + w <= W - 4, fitsL = left >= 4;
            if (m.gx >= p.fx ? fitsR : !fitsL && fitsR) return Qt.point(right, y);
            if (fitsL) return Qt.point(left, y);
            return Qt.point(x, Math.max(4, r.y - h - gap));
        }
        x: Math.round(pos.x)
        y: Math.round(pos.y)
        width: txt.implicitWidth + 4 * m.u; height: txt.implicitHeight + 2 * m.u
        color: "#1c1c1f"
        border { color: "#b9b9c0"; width: Math.max(1, Math.round(m.u / 2)) }
        Text { id: txt; anchors.centerIn: parent; color: "#f2f2f0"; font { family: m.fontFamily; pixelSize: Math.round(m.u * 3); weight: Font.Medium } }
    }
}
