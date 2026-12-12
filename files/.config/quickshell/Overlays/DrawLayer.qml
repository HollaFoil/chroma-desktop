import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs.Theme
import qs.Services

// One monitor's screen ink and its undo history (Services/Draw.qml has the
// focus story). Mapped only while it is drawn on or has ink: any overlay
// layer on a monitor stops Hyprland from scanning a fullscreen game out
// directly. Outside draw mode the input region is empty, so the ink is
// click-through.
//
// Strokes are Shape items made on the fly. Undo hides one (or, for a clear
// or an eraser drag, shows the strokes it took again); a new stroke after an
// undo destroys what redo could have brought back.
PanelWindow {
    id: root
    required property var modelData
    readonly property string screenName: modelData.name
    readonly property bool drawing: Draw.active && Draw.screen === screenName
    readonly property bool pointerInside: hover.hovered
    property int inkCount: 0
    property bool canUndo: false
    property bool canRedo: false

    screen: modelData
    visible: drawing || inkCount > 0
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "qs-draw"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: drawing && Draw.grabbed ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: Region { item: root.drawing ? surface : null }

    Component.onCompleted: Draw.register(screenName, root)
    Component.onDestruction: Draw.unregister(screenName, root)
    onDrawingChanged: drawing ? (firstFrame.enabled = true) : finish()
    // Draw mode shows the toolbar, so a frame follows; once it is on screen
    // the input region is too, and Draw can look for the pointer.
    Connections {
        id: firstFrame
        enabled: false
        target: surface.Window.window
        function onFrameSwapped() { firstFrame.enabled = false; Draw.probe(root) }
    }

    property var live: null              // the stroke under the pointer
    property var erased: null            // strokes the eraser has taken during this drag
    property var origin: null            // plain {x, y}: reads of a `point` property alias later writes
    property var raw: []                 // brush and arrow input points
    property var smooth: []              // their smoothed polyline, up to the last midpoint
    property var done: []                // { items: [stroke], clear: bool }; clear = the action hid them
    property var undone: []
    readonly property int historyLimit: 100

    function dist(a, b) { return Math.hypot(a.x - b.x, a.y - b.y) }
    function mid(a, b) { return Qt.point((a.x + b.x) / 2, (a.y + b.y) / 2) }

    function begin(x, y) {
        finish()
        origin = { x, y }
        const o = Qt.point(x, y)
        if (Draw.tool === "eraser") {
            erased = []
            erase(o, o)
            return
        }
        raw = [o]
        smooth = [o]
        // a brush click leaves a dot; the other tools need a drag
        live = strokeComponent.createObject(paper, {
            tool: Draw.tool, ink: Draw.ink, size: Draw.size,
            pts: Draw.tool === "brush" ? [o, Qt.point(x + 0.5, y)] : []
        })
        recount()
    }

    function extend(x, y) {
        const p = Qt.point(x, y)
        const o = Qt.point(origin.x, origin.y)
        if (erased) {
            erase(o, p)
            origin = { x, y }
            return
        }
        const s = live
        if (!s) return
        const far = dist(o, p) >= 3
        if (s.tool === "brush" || s.tool === "arrow") {
            if (dist(p, raw[raw.length - 1]) < 2) return
            raw.push(p)
            appendSmooth()
            const pts = smooth.concat([p])
            if (s.tool === "arrow") arrow(s, pts)
            else s.pts = pts
        } else if (s.tool === "line") {
            s.pts = far ? [o, p] : []
        } else if (s.tool === "circle") {
            s.pts = far ? circle(o, dist(o, p)) : []
        } else if (s.tool === "square") {
            s.pts = far ? [o, Qt.point(p.x, o.y), p, Qt.point(o.x, p.y), Qt.point(o.x, o.y)] : []
        }
    }

    function finish() {
        if (erased) {
            const taken = erased
            erased = null
            if (taken.length) commit({ items: taken, clear: true })
            return
        }
        const s = live
        if (!s) return
        live = null
        if (s.pts.length < 2) discard(s)
        else commit({ items: [s], clear: false })
    }

    // Hides every stroke the eraser touches on its way from a to b: within
    // the eraser's radius of any segment of the stroke (its arrowhead too).
    function erase(a, b) {
        const r = Draw.eraserRadius
        const x0 = Math.min(a.x, b.x) - r, x1 = Math.max(a.x, b.x) + r
        const y0 = Math.min(a.y, b.y) - r, y1 = Math.max(a.y, b.y) + r
        let hit = false
        for (const s of strokes()) {
            if (!s.shown) continue
            const box = bounds(s), reach = r + s.size / 2
            if (box.x1 + reach < x0 || box.x0 - reach > x1 || box.y1 + reach < y0 || box.y0 - reach > y1) continue
            if (touches(s.pts, a, b, reach) || touches(s.head, a, b, reach)) {
                s.shown = false
                erased.push(s)
                hit = true
            }
        }
        if (hit) recount()
    }
    function bounds(s) {
        if (s.box) return s.box
        const b = { x0: Infinity, y0: Infinity, x1: -Infinity, y1: -Infinity }
        for (const p of s.pts.concat(s.head)) {
            b.x0 = Math.min(b.x0, p.x); b.x1 = Math.max(b.x1, p.x)
            b.y0 = Math.min(b.y0, p.y); b.y1 = Math.max(b.y1, p.y)
        }
        s.box = b
        return b
    }
    function touches(pts, a, b, reach) {
        for (let i = 1; i < pts.length; i++)
            if (segmentDistance(pts[i - 1], pts[i], a, b) <= reach) return true
        return false
    }
    function pointSegment(p, a, b) {
        const dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
        const t = l2 > 0 ? Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2)) : 0
        return Math.hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }
    function segmentDistance(p, q, a, b) {
        const cross = (o, u, v) => (u.x - o.x) * (v.y - o.y) - (u.y - o.y) * (v.x - o.x)
        const d1 = cross(a, b, p), d2 = cross(a, b, q), d3 = cross(p, q, a), d4 = cross(p, q, b)
        if (((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))) return 0
        return Math.min(pointSegment(p, a, b), pointSegment(q, a, b), pointSegment(a, p, q), pointSegment(b, p, q))
    }

    // destroy() is deferred, and recount() would still see the stroke
    function discard(s) { s.shown = false; s.destroy(); recount() }

    // Quadratic segments between input midpoints, through the input points as
    // controls: smooth while drawing, at the cost of trailing half a segment.
    function appendSmooth() {
        const n = raw.length
        if (n === 2) { smooth.push(mid(raw[0], raw[1])); return }
        const a = mid(raw[n - 3], raw[n - 2]), c = raw[n - 2], b = mid(raw[n - 2], raw[n - 1])
        const steps = Math.max(1, Math.ceil((dist(a, c) + dist(c, b)) / 6))
        for (let i = 1; i <= steps; i++) {
            const t = i / steps, u = 1 - t
            smooth.push(Qt.point(u * u * a.x + 2 * u * t * c.x + t * t * b.x, u * u * a.y + 2 * u * t * c.y + t * t * b.y))
        }
    }

    function circle(c, r) {
        const n = Math.max(24, Math.min(240, Math.ceil(2 * Math.PI * r / 6)))
        const pts = []
        for (let i = 0; i <= n; i++) {
            const t = i / n * 2 * Math.PI
            pts.push(Qt.point(c.x + r * Math.cos(t), c.y + r * Math.sin(t)))
        }
        return pts
    }

    // The head points along the last head-length of the path; the shaft stops
    // inside it so its round cap does not poke through the tip.
    function arrow(s, pts) {
        const tip = pts[pts.length - 1]
        const len = Math.max(16, s.size * 3.2), half = len * 0.6
        let back = null, acc = 0
        for (let i = pts.length - 1; i > 0 && !back; i--) {
            acc += dist(pts[i], pts[i - 1])
            if (acc >= len) back = pts[i - 1]
        }
        const d = back ? dist(tip, back) : 0
        if (d < 1) { s.pts = pts; s.head = []; return }
        const ux = (tip.x - back.x) / d, uy = (tip.y - back.y) / d
        const bx = tip.x - ux * len, by = tip.y - uy * len
        s.head = [tip, Qt.point(bx - uy * half, by + ux * half), Qt.point(bx + uy * half, by - ux * half), tip]
        s.pts = trimEnd(pts, len * 0.6)
    }

    function trimEnd(pts, length) {
        let left = length
        for (let i = pts.length - 1; i > 0; i--) {
            const d = dist(pts[i], pts[i - 1])
            if (d >= left) {
                const t = left / d
                return pts.slice(0, i).concat([Qt.point(pts[i].x + (pts[i - 1].x - pts[i].x) * t, pts[i].y + (pts[i - 1].y - pts[i].y) * t)])
            }
            left -= d
        }
        return [pts[0]]
    }

    function strokes() {
        const list = []
        for (let i = 0; i < paper.children.length; i++) list.push(paper.children[i])
        return list
    }
    function recount() {
        inkCount = strokes().filter(s => s.shown).length
        canUndo = done.length > 0 || live !== null || (erased !== null && erased.length > 0)
        canRedo = undone.length > 0
    }

    function commit(entry) {
        for (const e of undone) if (!e.clear) for (const s of e.items) s.destroy()
        undone = []
        done.push(entry)
        // a clear this old can no longer be undone, so its strokes stay hidden for good
        if (done.length > historyLimit) {
            const old = done.shift()
            if (old.clear) for (const s of old.items) s.destroy()
        }
        recount()
    }

    function undo() {
        if (live) { const s = live; live = null; discard(s); return }
        finish()
        const e = done.pop()
        if (!e) return
        for (const s of e.items) s.shown = e.clear
        undone.push(e)
        recount()
    }

    function redo() {
        if (live || erased) return
        const e = undone.pop()
        if (!e) return
        for (const s of e.items) s.shown = !e.clear
        done.push(e)
        recount()
    }

    function clear() {
        finish()
        const shown = strokes().filter(s => s.shown)
        if (shown.length === 0) return
        for (const s of shown) s.shown = false
        commit({ items: shown, clear: true })
    }

    Component {
        id: strokeComponent
        Shape {
            id: stroke
            property string tool
            property int ink
            property real size
            property var pts: []
            property var head: []
            property bool shown: true
            property var box: null       // bounds, for the eraser
            readonly property color tint: Draw.inks[ink]?.color ?? "white"
            readonly property color edge: Draw.outlineFor(tint)
            visible: shown
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            // opaque outlines: a translucent one darkens where segments overlap
            ShapePath {
                strokeColor: stroke.edge
                strokeWidth: stroke.size + 3
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathPolyline { path: stroke.pts }
            }
            ShapePath {
                strokeColor: stroke.edge
                strokeWidth: 3
                fillColor: stroke.edge
                joinStyle: ShapePath.RoundJoin
                PathPolyline { path: stroke.head }
            }
            ShapePath {
                strokeColor: stroke.tint
                strokeWidth: stroke.size
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathPolyline { path: stroke.pts }
            }
            ShapePath {
                strokeColor: "transparent"
                strokeWidth: 0
                fillColor: stroke.tint
                PathPolyline { path: stroke.head }
            }
        }
    }

    Item {
        id: surface
        anchors.fill: parent
        HoverHandler { id: hover }

        Item { id: paper; anchors.fill: parent }

        MouseArea {
            id: pad
            property real wheelSum: 0
            anchors.fill: parent
            enabled: root.drawing
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.BlankCursor
            onPressed: mouse => mouse.button === Qt.RightButton ? root.undo() : root.begin(mouse.x, mouse.y)
            onPositionChanged: mouse => root.extend(mouse.x, mouse.y)
            onReleased: mouse => { if (mouse.button === Qt.LeftButton) root.finish() }
            onCanceled: root.finish()
            onWheel: w => {
                wheelSum += w.angleDelta.y
                if (Math.abs(wheelSum) < 120) return
                Draw.setSize(Draw.sizeIndex + (wheelSum > 0 ? 1 : -1))
                wheelSum = 0
            }
        }

        // the brush (or the eraser's reach), standing in for the hidden cursor
        Item {
            id: brush
            readonly property bool eraser: Draw.tool === "eraser"
            readonly property color tint: eraser ? "#ffffff" : Draw.color
            readonly property real d: eraser ? Draw.eraserRadius * 2 : Draw.size + 8
            visible: root.drawing && pad.containsMouse
            x: pad.mouseX
            y: pad.mouseY
            Rectangle {
                anchors.centerIn: parent
                width: brush.d + 2; height: width; radius: width / 2
                color: "transparent"
                border.width: 1
                border.color: Draw.outlineFor(brush.tint)
            }
            Rectangle {
                anchors.centerIn: parent
                width: brush.d; height: width; radius: width / 2
                color: brush.eraser ? Qt.rgba(1, 1, 1, 0.12) : "transparent"
                border.width: 2
                border.color: brush.tint
            }
            Rectangle {
                visible: !brush.eraser
                anchors.centerIn: parent
                width: 3; height: 3; radius: 1.5
                color: brush.tint
            }
        }

        DrawToolbar {
            board: root
            visible: root.drawing
            anchors.left: parent.left
            anchors.leftMargin: Tokens.sp4
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
