pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Status chips other programs put on the bar: one JSON file per producer in
// ~/.local/state/quickshell/chips/ ({ id, icon, label, text, state, click, pid, panel }).
// state is normal, active, paused or alert; click is a shell command; a chip
// whose pid is gone is hidden. Read every 2 s, every second while a panel is open.
//
// A chip with a `panel` opens it on click (right click runs `click`):
//   { title, glyph, note, sections: [{ title, actions: [action], pick: [option], rows: [row] }] }
//   option: { text, on, run }      one pill of a picker; `on` marks the current one
//   row: { glyph, text, sub, right, wrap, dim, active, run, open, actions: [action] }
//   action: { text, run, open, confirm }   a small pill (a row's, or on a section's title
//                                          line); `confirm` wants a second click
// `run` is a shell command. With `open` it shows something elsewhere (a window,
// a log) and the panel closes; otherwise it changes state and the chips are
// read again when it exits.
Singleton {
    id: root
    readonly property string dir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/quickshell/chips"
    property var chips: []
    property string seen: ""

    Timer {
        interval: Popups.current === "chip" ? 1000 : 2000
        repeat: true; running: true; triggeredOnStart: true
        onTriggered: root.scan()
    }

    function scan() {
        const script = 'for f in "$1"/*.json; do [ -f "$f" ] && { tr -d "\\n" < "$f"; echo; }; done; '
                     + 'for p in /proc/[0-9]*; do printf "%s " "${p#/proc/}"; done'
        Proc.run(["sh", "-c", script, "sh", dir], (code, out) => {
            const lines = out.split("\n")
            const alive = new Set((lines.pop() || "").trim().split(" "))
            const list = []
            for (const line of lines) {
                if (!line.trim()) continue
                try {
                    const c = JSON.parse(line)
                    if (c.pid && !alive.has(String(c.pid))) continue
                    list.push(c)
                } catch (e) {}
            }
            list.sort((a, b) => String(a.id).localeCompare(String(b.id)))
            const key = JSON.stringify(list)
            if (key !== seen) { seen = key; chips = list }
        })
    }

    function find(id) { return chips.find(c => c.id === id) ?? null }

    function press(chip) { if (chip.click) Proc.detach(chip.click) }

    function run(item) {
        if (!item || !item.run) return
        if (item.open) {
            Popups.close()
            Proc.detach(item.run)
            return
        }
        Proc.run(["sh", "-c", item.run], () => scan())
    }
}
