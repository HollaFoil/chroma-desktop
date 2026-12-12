pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The clips behind the Clips window (Overlays/ClipsWindow.qml): instant
// replays and recordings, newest first, each with a poster and a filmstrip
// (ffmpeg, cached), and the one export that runs at a time
// (~/.local/bin/clip-export: a cut at the source's quality, or one sized for
// Discord). Deleting moves to the trash. The folders are only read while the
// window is open.
Singleton {
    id: root
    readonly property string home: Quickshell.env("HOME")
    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || (home + "/.cache")) + "/quickshell/clips"
    property var files: []        // { path, name, size, modified (ms) }, newest first
    property var meta: ({})       // path -> { size, duration (s), poster, strip } once probed
    signal openRequested(string path)

    function open(path) { openRequested(path || "") }

    // ── library: read on open and every 2 s while open ──
    property bool active: false   // the Clips window is open
    onActiveChanged: if (active) scan()
    Timer { interval: 2000; repeat: true; running: root.active; onTriggered: root.scan() }
    property bool scanning: false
    property string listed: ""
    function scan() {
        if (scanning) return
        scanning = true
        Proc.run(["find", home + "/Videos/Replays", home + "/Videos/Recordings", "-maxdepth", "1", "-type", "f",
                  "(", "-iname", "*.mp4", "-o", "-iname", "*.mkv", "-o", "-iname", "*.webm", "-o", "-iname", "*.mov", ")",
                  "-printf", "%T@\t%s\t%p\n"], (code, out) => {
            scanning = false
            // a file written in the last 3 s is still being recorded
            const settled = Date.now() - 3000
            const list = []
            for (const line of out.split("\n")) {
                const a = line.indexOf("\t"), b = line.indexOf("\t", a + 1)
                if (a < 0 || b < 0) continue
                const modified = Math.round(parseFloat(line.slice(0, a)) * 1000), path = line.slice(b + 1)
                if (modified > settled) continue
                list.push({ path: path, name: path.slice(path.lastIndexOf("/") + 1), size: parseInt(line.slice(a + 1, b)), modified: modified })
            }
            list.sort((x, y) => y.modified - x.modified)
            const key = JSON.stringify(list)
            if (key !== listed) { listed = key; files = list }
        })
    }
    function find(path) { return files.find(f => f.path === path) ?? null }

    // ── posters, filmstrips, durations: two ffmpeg jobs at a time ──
    readonly property string probeScript: '
        f=$1; p=$2
        d=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$f")
        [ -n "$d" ] || exit 1
        mkdir -p "${p%/*}"
        [ -s "$p.jpg" ] || nice -n 19 ffmpeg -nostdin -v error -y -ss "$(awk -v d="$d" "BEGIN { print d / 2 }")" -i "$f" -frames:v 1 -vf scale=-2:180 -q:v 4 "$p.jpg"
        [ -s "$p.strip.jpg" ] || nice -n 19 ffmpeg -nostdin -v error -y -skip_frame nokey -i "$f" -vf "fps=16/$d,scale=-2:90,tile=16x1" -frames:v 1 -q:v 5 "$p.strip.jpg"
        echo "$d"'
    property var queue: []
    property int running: 0
    property var pending: ({})
    // the cache file is named by the clip and its size, so a clip that is replaced gets new pictures
    function cacheKey(f) { return cacheDir + "/" + f.name + "-" + f.size }
    function probe(path) {
        const f = find(path)
        if (!f || pending[path] || meta[path]?.size === f.size) return
        pending[path] = true
        queue = queue.concat([f])
        pump()
    }
    function pump() {
        while (running < 2 && queue.length) {
            const f = queue[0]
            queue = queue.slice(1)
            running++
            const key = cacheKey(f)
            Proc.run(["sh", "-c", probeScript, "sh", f.path, key], (code, out) => {
                running--
                delete pending[f.path]
                const d = parseFloat(out.trim())
                if (code === 0 && d > 0) {
                    const m = Object.assign({}, meta)
                    m[f.path] = { size: f.size, duration: d, poster: "file://" + key + ".jpg", strip: "file://" + key + ".strip.jpg" }
                    meta = m
                }
                pump()
            })
        }
    }

    // ── export ──
    property bool exporting: false
    property real progress: 0
    property string exportKind: ""      // cut | discord
    property string exportSource: ""
    property string lastExport: ""      // the file the last export wrote
    property string exportError: ""
    function exportClip(path, from, to, discord) {
        if (exporting) return
        exporting = true; progress = 0; exportError = ""; lastExport = ""
        exportKind = discord ? "discord" : "cut"; exportSource = path
        const cmd = [home + "/.local/bin/clip-export", "--progress", "--from", from.toFixed(3), "--to", to.toFixed(3)]
        if (discord) cmd.push("--discord")
        exporter.command = cmd.concat(["--", path])
        exporter.running = true
    }
    Process {
        id: exporter
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("progress ")) root.progress = parseFloat(line.slice(9))
                else if (line.startsWith("saved ")) root.lastExport = line.slice(6)
                else if (line.startsWith("error ")) root.exportError = line.slice(6)
            }
        }
        onExited: (code, st) => {
            root.exporting = false
            if (!root.lastExport && !root.exportError) root.exportError = code === 0 ? "nothing was written" : "stopped"
        }
    }

    // ── the file itself ──
    function uri(path) { return "file://" + encodeURI(path).replace(/#/g, "%23").replace(/\?/g, "%3F") }
    // a file reference Discord (and file managers) take on Ctrl+V
    function copy(path) { Proc.detach(["wl-copy", "--type", "text/uri-list", uri(path) + "\r\n"]) }
    function showInFolder(path) {
        Proc.run(["gdbus", "call", "--session", "--dest", "org.freedesktop.FileManager1", "--object-path", "/org/freedesktop/FileManager1",
                  "--method", "org.freedesktop.FileManager1.ShowItems", "['" + uri(path).replace(/'/g, "%27") + "']", ""],
                 code => { if (code !== 0) Proc.detach(["xdg-open", path.substring(0, path.lastIndexOf("/"))]) })
    }
    function trash(path) { Proc.run(["gio", "trash", path], () => scan()) }
}
