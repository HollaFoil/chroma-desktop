pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// The wallpaper library (~/Pictures/Wallpapers, recursive), the one on screen
// (as setwall recorded it) and the way to apply one (setwall, which recolours
// everything). A video plays in Desktop/VideoWallpaper, paused while the
// session is locked or any screen shows a fullscreen window (a game).
Singleton {
    id: root
    readonly property string home: Quickshell.env("HOME")
    readonly property string dir: Quickshell.env("WALLSTRIP_DIR") || (home + "/Pictures/Wallpapers")
    readonly property string setwall: home + "/.local/bin/setwall"
    readonly property string framer: home + "/.local/bin/wallpaper-frame"
    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")) + "/quickshell/wallpaper"
    property var files: []
    property string current: ""
    property var stills: ({})   // video path -> its still (wallpaper-frame)

    readonly property string video: isVideo(current) ? current : ""
    readonly property bool videoPaused: Lock.locked || Hyprland.monitors.values.some(m => m.activeWorkspace?.hasFullscreen ?? false)

    function isVideo(path) { return /\.(mp4|mkv|webm|mov|m4v)$/i.test(path) }
    // an image's own file, a video's still once there is one
    function preview(path) {
        if (!isVideo(path)) return "file://" + path
        return stills[path] ? "file://" + stills[path] : ""
    }

    function refresh() {
        record.reload()
        Proc.run(["find", dir, "-type", "f", "!", "-name", ".*"], (code, out) => {
            files = out.split("\n").filter(l => l.length > 0).sort()
            const missing = files.filter(f => isVideo(f) && !stills[f])
            if (missing.length) Proc.run([framer].concat(missing), (c, o) => {
                const lines = o.split("\n"), s = Object.assign({}, stills)
                missing.forEach((f, i) => { if (lines[i]) s[f] = lines[i] })
                stills = s
            })
        })
    }
    function apply(path) {
        current = path
        Proc.detach([setwall, path])
    }
    function stem(path) { return path.split("/").pop().replace(/\.[^.]+$/, "") }

    // before setwall's first run there is no record; awww knows the picture
    FileView {
        id: record
        path: root.statePath
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.current = text().trim()
        onLoadFailed: Proc.run(["awww", "query"], (code, out) => {
            const m = out.match(/image: (.*)/)
            if (m) root.current = m[1].trim()
        })
    }
    Component.onCompleted: refresh()
}
