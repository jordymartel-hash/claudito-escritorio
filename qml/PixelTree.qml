import QtQuick

// Árbol pixel-art procedural en grises (referencia iNiR): copa de racimos con luz desde arriba a la izquierda,
// tronco con ramas y hojas que caen. Semilla fija: siempre es el mismo árbol.
Item {
    id: root
    property int cells: 64                   // la grilla es cells × cells
    readonly property real px: Math.floor(Math.min(width, height) / cells)
    property bool animate: true
    property string season: "verano"         // verano | otono | invierno | primavera (Lima)
    property real wither: 0                  // 0 sano … 1 seco (días sin chambear)
    property int fruits: 0                   // frutos en la copa (commits + foco de hoy)
    property real wind: 0                    // 0..1: empuja las hojas que caen
    property bool fireflies: false           // luciérnagas (noche sin lluvia)
    // dónde cuelga cada fruto, en celdas: los usa la mascota para ir a cosecharlos
    readonly property var fruitSpots: {
        const r = rng(55), out = [];
        for (let i = 0; i < 12; i++) {
            const c = clusters[1 + Math.floor(r() * (clusters.length - 1))];
            const a = r() * Math.PI * 2, d = c[2] * (0.35 + r() * 0.4);
            out.push([Math.round(c[0] + Math.cos(a) * d), Math.round(c[1] + Math.sin(a) * d * 0.8 + c[2] * 0.25)]);
        }
        return out;
    }
    onSeasonChanged: cv.requestPaint()
    onWitherChanged: cv.requestPaint()
    onFruitsChanged: cv.requestPaint()
    implicitWidth: 320; implicitHeight: 320

    // PRNG determinista (mulberry32)
    function rng(seed) {
        let a = seed >>> 0;
        return function () {
            a = (a + 0x6D2B79F5) >>> 0;
            let t = a;
            t = Math.imul(t ^ (t >>> 15), t | 1);
            t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
            return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
        };
    }

    // racimos de la copa: [cx, cy, r] en celdas
    readonly property var clusters: {
        const r = rng(7), out = [], C = cells;
        // copa ancha y baja, como un árbol solitario en una colina
        out.push([C * 0.50, C * 0.40, C * 0.17]);
        for (let i = 0; i < 15; i++) {
            const ang = r() * Math.PI * 2, d = C * (0.10 + r() * 0.17);
            out.push([C * 0.5 + Math.cos(ang) * d * 1.55, C * 0.40 + Math.sin(ang) * d * 0.50, C * (0.07 + r() * 0.07)]);
        }
        return out;
    }

    Canvas {
        id: cv
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const ctx = getContext("2d"), C = root.cells, P = root.px, r = root.rng(21);
            ctx.reset();
            const ox = Math.floor((width - C * P) / 2), oy = Math.floor((height - C * P) / 2);
            const cell = (x, y, col) => { ctx.fillStyle = col; ctx.fillRect(ox + x * P, oy + y * P, P, P); };

            // tronco: se angosta hacia arriba y se abre en dos ramas
            for (let y = Math.floor(C * 0.50); y < Math.floor(C * 0.86); y++) {
                const t = (y - C * 0.50) / (C * 0.36);
                const w = Math.round(2 + t * 3.5);
                const cx = Math.round(C * 0.5 + Math.sin(y * 0.18) * 1.2);
                for (let x = cx - w; x <= cx + w; x++) cell(x, y, x === cx - w ? "#6e6e73" : x >= cx + w - 1 ? "#1c1c1f" : "#3a3a3e");
            }
            for (let b = 0; b < 2; b++) {
                const dir = b === 0 ? -1 : 1;
                for (let i = 0; i < Math.floor(C * 0.16); i++) {
                    const x = Math.round(C * 0.5 + dir * i * 1.1), y = Math.round(C * 0.58 - i * 0.5);
                    cell(x, y, "#3a3a3e"); cell(x, y + 1, "#2a2a2d");
                }
            }
            // suelo: raíces y una sombra corta
            for (let x = Math.floor(C * 0.30); x < Math.floor(C * 0.70); x++)
                if (r() > 0.25) cell(x, Math.floor(C * 0.86), r() > 0.6 ? "#2a2a2d" : "#1c1c1f");

            // copa: cada celda dentro de un racimo se sombrea según la luz (arriba-izquierda) con tramado
            const tones = ["#2a2a2d", "#4a4a4f", "#6e6e73", "#9b9b9f", "#c8c8ca", "#f2f2f0"];
            // copa más rala en invierno y cuando se marchita; más oscura al secarse
            const sparse = Math.max(root.wither * 0.55, root.season === "invierno" ? 0.18 : 0);
            const dim = Math.round(root.wither * 2);
            const fl = root.rng(77);
            for (let y = 0; y < C; y++) {
                for (let x = 0; x < C; x++) {
                    let best = -1;
                    for (let k = 0; k < root.clusters.length; k++) {
                        const c = root.clusters[k];
                        const dx = (x - c[0]) / c[2], dy = (y - c[1]) / c[2];
                        const d = dx * dx + dy * dy;
                        if (d <= 1) {
                            // luz: más alta arriba-izquierda dentro de cada racimo, y más alta en racimos altos
                            const l = 0.30 - dx * 0.20 - dy * 0.30 + (C * 0.42 - c[1]) / C * 1.1 + (1 - d) * 0.10;
                            if (l > best) best = l;
                        }
                    }
                    if (best < 0) continue;
                    // borde irregular: algunas celdas del perímetro se caen
                    const n = r();
                    if (best < 0.12 && n > 0.55) continue;
                    // tramado ordenado 2×2 para pasar de un tono a otro sin bandas
                    const dither = ((x & 1) * 2 + (y & 1)) / 4 - 0.375;
                    if (sparse > 0 && r() < sparse * (1.2 - best)) continue;
                    const idx = Math.max(0, Math.min(tones.length - 1, Math.floor((best + dither * 0.22) * tones.length) - dim));
                    cell(x, y, tones[idx]);
                    // primavera: florecitas rosadas salpicadas en la copa
                    if (root.season === "primavera" && root.wither < 0.5 && fl() < 0.035) cell(x, y, fl() < 0.5 ? "#f4b6c2" : "#fbe3e8");
                }
            }
            // frutos: 2×2 terracota con brillo, en sitios fijos
            for (let i = 0; i < Math.min(root.fruits, root.fruitSpots.length); i++) {
                const f = root.fruitSpots[i];
                cell(f[0], f[1], "#e0623a"); cell(f[0] + 1, f[1], "#b04a2c"); cell(f[0], f[1] + 1, "#b04a2c"); cell(f[0] + 1, f[1] + 1, "#8f3a22");
                cell(f[0], f[1], "#f39a7a");
            }
        }
        Component.onCompleted: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }

    // hojas que caen desde la copa hasta el suelo, cada una con su ritmo
    Repeater {
        model: root.season === "otono" || root.wither > 0.3 ? 22 : 14
        delegate: Rectangle {
            id: leaf
            required property int index
            // las 5 cifras de cada hoja se sacan una sola vez, en orden fijo
            readonly property var k: { const r = root.rng(100 + index); return [r(), r(), r(), r(), r()]; }
            readonly property real sx: (0.22 + k[0] * 0.56) * root.cells * root.px + (root.width - root.cells * root.px) / 2
            readonly property real sy: (0.22 + k[1] * 0.24) * root.cells * root.px + (root.height - root.cells * root.px) / 2
            readonly property real drift: (k[2] - 0.5) * root.px * 26 + root.wind * root.px * 70
            readonly property int dur: 5200 + Math.floor(k[3] * 5200)
            readonly property int delay: Math.floor(k[4] * 6000)
            width: root.px; height: root.px
            color: index % 3 === 0 ? "#f2f2f0" : index % 3 === 1 ? "#c8c8ca" : "#9b9b9f"
            x: sx; y: sy; opacity: 0
            SequentialAnimation {
                running: root.animate && root.visible
                loops: Animation.Infinite
                PauseAnimation { duration: leaf.delay }
                ParallelAnimation {
                    NumberAnimation { target: leaf; property: "y"; from: leaf.sy; to: root.height * 0.87; duration: leaf.dur; easing.type: Easing.InQuad }
                    NumberAnimation { target: leaf; property: "x"; from: leaf.sx; to: leaf.sx + leaf.drift; duration: leaf.dur; easing.type: Easing.InOutSine }
                    SequentialAnimation {
                        NumberAnimation { target: leaf; property: "opacity"; from: 0; to: 0.95; duration: 500 }
                        PauseAnimation { duration: leaf.dur - 1300 }
                        NumberAnimation { target: leaf; property: "opacity"; to: 0; duration: 800 }
                    }
                }
            }
        }
    }

    // luciérnagas: puntitos cálidos que vagan alrededor de la copa y parpadean
    Repeater {
        model: root.fireflies ? 9 : 0
        delegate: Rectangle {
            id: ff
            required property int index
            readonly property var k: { const r = root.rng(300 + index); return [r(), r(), r(), r()]; }
            width: root.px; height: root.px; radius: root.px / 2
            color: "#ffe9a3"
            property real t: k[3] * 10
            x: root.width * (0.15 + k[0] * 0.7) + Math.sin(t * (0.5 + k[1])) * root.px * 9
            y: root.height * (0.25 + k[1] * 0.55) + Math.cos(t * (0.4 + k[0] * 0.5)) * root.px * 6
            opacity: Math.max(0, Math.sin(t * (1.2 + k[2])))
            NumberAnimation on t { from: ff.k[3] * 10; to: ff.k[3] * 10 + 60; duration: 60000; loops: Animation.Infinite; running: root.animate && root.visible }
        }
    }
}
