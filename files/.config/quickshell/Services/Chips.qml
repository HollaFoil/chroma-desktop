pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Status chips other programs put on the bar: one JSON file per producer in
// ~/.local/state/quickshell/chips/ ({ id, icon, label, text, state, click, pid }).
// state is normal, active, paused or alert; click is a shell command; a chip
// whose pid is gone is hidden. Read every 2 s.
Singleton {
    id: root
    readonly property string dir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/quickshell/chips"
    property var chips: []
    property string seen: ""

    Timer { interval: 2000; repeat: true; running: true; triggeredOnStart: true; onTriggered: root.scan() }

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

    function press(chip) { if (chip.click) Proc.detach(chip.click) }
}
