pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Theme

// Screen ink (SUPER + D), made for coaching over a game. Draw mode puts a
// layer over the monitor under the pointer that takes the mouse; leaving it
// keeps the ink on screen, click-through, until it is cleared. Each monitor
// keeps its own ink and undo history (Overlays/DrawLayer.qml).
//
// Focus: the layer never takes the keyboard if it can help it. Taking it
// deactivates the game's X11 window, and a fullscreen game may minimise or
// pause on that. Keys reach the shell through a Hyprland submap ("draw", in
// conf/actions.lua) whose binds fire the global shortcuts below; every other
// key still goes to the game. The one case that needs the keyboard is a game
// that has captured the mouse (pointer lock or confine): Hyprland keeps the
// pointer on the focused window, so nothing above it can get it. So once the
// layer is up, probe() warps the cursor in place, which makes Hyprland re-run
// pointer focus, and if the layer is still not hovered shortly after, it takes
// the keyboard (`grabbed`), which releases the capture until draw mode ends.
Singleton {
    id: root

    property bool active: false
    property string screen: ""           // the monitor being drawn on (the last one, after draw mode)
    property bool grabbed: false
    property var layers: ({})            // monitor name -> DrawLayer, registered by the layers

    // `action`: the keybind (conf/actions.lua, "While drawing") the toolbar names
    readonly property var tools: [
        { id: "brush",  name: "Brush",  glyph: "󰏫", action: "draw.brush" },
        { id: "arrow",  name: "Arrow",  glyph: "󰁜", action: "draw.arrow" },
        { id: "line",   name: "Line",   glyph: "󰕞", action: "draw.line" },
        { id: "circle", name: "Circle", glyph: "󰝦", action: "draw.circle" },
        { id: "square", name: "Square", glyph: "󰝣", action: "draw.square" },
        { id: "eraser", name: "Eraser", glyph: "󰇾", action: "draw.eraser" },
    ]
    // In the order of the draw.ink1-7 keybinds. The theme's three retint live.
    readonly property var inks: [
        { name: "Blue",            color: "#3b8bff" },
        { name: "Orange",          color: "#ff8a1c" },
        { name: "White",           color: "#ffffff" },
        { name: "Black",           color: "#101010" },
        { name: "Theme primary",   color: Colors.primary },
        { name: "Theme secondary", color: Colors.secondary },
        { name: "Theme tertiary",  color: Colors.tertiary },
    ]
    readonly property var sizes: [4, 7, 12]
    // dark ink gets a light edge, everything else a dark one
    function outlineFor(c) { return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b < 0.3 ? "#e8e8e8" : Colors.shadow }

    property string tool: tools.some(t => t.id === Prefs.get("draw.tool", "")) ? Prefs.get("draw.tool", "") : "brush"
    property int ink: Prefs.get("draw.ink", 0)
    property int sizeIndex: Prefs.get("draw.size", 1)
    readonly property real size: sizes[Math.max(0, Math.min(sizes.length - 1, sizeIndex))]
    readonly property color color: inks[Math.max(0, Math.min(inks.length - 1, ink))].color
    readonly property real eraserRadius: size + 6

    function setTool(t) { tool = t; Prefs.set("draw.tool", t) }
    function setInk(i) { ink = i; Prefs.set("draw.ink", i) }
    function setSize(i) { sizeIndex = Math.max(0, Math.min(sizes.length - 1, i)); Prefs.set("draw.size", sizeIndex) }
    function keysLabel(action) { return Binds.keysOf(action).map(k => Binds.prettyCombo(k)).join(" / ") }

    function register(name, layer) { const l = Object.assign({}, layers); l[name] = layer; layers = l }
    function unregister(name, layer) { if (layers[name] !== layer) return; const l = Object.assign({}, layers); delete l[name]; layers = l }
    // the monitor under the pointer, or the shell's first one when it covers no such monitor
    function pointed() {
        const f = Hyprland.focusedMonitor
        return f && layers[f.name] ? f.name : (Object.keys(layers)[0] ?? "")
    }
    function layer() { return layers[screen] ?? layers[pointed()] ?? null }

    function start() {
        const name = pointed()
        if (!name) return
        screen = name
        grabbed = false
        active = true
        Hypr.dispatchLua('hl.dsp.submap("draw")')
    }
    function stop() {
        if (!active) return
        active = false
        grabbed = false
        Hypr.dispatchLua('hl.dsp.submap("reset")')
        release.restart()
    }
    function toggle() { active ? stop() : start() }
    function undo() { layer()?.undo() }
    function redo() { layer()?.redo() }
    function clear() { layer()?.clear() }
    function clearAll() { stop(); for (const n in layers) layers[n].clear() }

    // A cursor warp to where it already is: Hyprland re-runs pointer focus.
    readonly property string warpInPlace: "function() local p = hl.get_cursor_pos(); if p then hl.dispatch(hl.dsp.cursor.move({ x = p.x, y = p.y })) end end"
    // The layer calls this once its first draw-mode frame, and with it the
    // input region, is on screen. A pointer on another monitor is just
    // elsewhere, not held.
    function probe(l) {
        if (!active || l !== layer()) return
        Proc.run(["sh", "-c", 'hyprctl dispatch "$1" >/dev/null; hyprctl cursorpos', "sh", warpInPlace], (code, out) => {
            const [x, y] = out.split(",").map(Number)
            const s = l.screen
            if (x >= s.x && x < s.x + s.width && y >= s.y && y < s.y + s.height) verdict.restart()
        })
    }
    Timer {
        id: verdict
        interval: 80
        onTriggered: {
            const l = root.layer()
            if (root.active && l && !l.pointerInside) {
                console.info("Draw: the pointer is held by the focused window; taking the keyboard to free it")
                root.grabbed = true
            }
        }
    }
    // after draw mode: the window underneath gets the pointer back without waiting for a move
    Timer {
        id: release
        interval: 100
        onTriggered: Proc.run(["hyprctl", "dispatch", root.warpInPlace])
    }

    // appid "quickshell": the binds dispatch hl.dsp.global("quickshell:draw.<name>").
    // Filled once: a binding would follow `inks`, so every palette change would
    // re-register them all.
    property var shortcuts: ({})
    Component.onCompleted: {
        const m = {
            toggle: () => toggle(), clearAll: () => clearAll(), done: () => stop(),
            undo: () => undo(), redo: () => redo(), wipe: () => clear(),
            thinner: () => setSize(sizeIndex - 1), thicker: () => setSize(sizeIndex + 1),
        }
        for (const t of tools) m[t.id] = () => setTool(t.id)
        for (let i = 0; i < inks.length; i++) m["ink" + (i + 1)] = () => setInk(i)
        shortcuts = m
    }
    Variants {
        model: Object.keys(root.shortcuts)
        GlobalShortcut {
            required property var modelData
            name: "draw." + modelData
            description: "Screen ink: " + modelData
            onPressed: root.shortcuts[modelData]()
        }
    }

    Connections { target: Overlays; function onDismissAllRequested() { root.stop() } }
    Connections { target: Lock; function onLockedChanged() { if (Lock.locked) root.stop() } }
}
