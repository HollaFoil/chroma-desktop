pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Screen recording. gpu-screen-recorder when installed (per-app audio include
// and exclude, merged sources), wf-recorder otherwise (one audio source).
// Target: a whole screen, a window (picked with slurp from the client list)
// or a region (drawn with slurp). Files go to ~/Videos/Recordings.
// Instant replay (gpu-screen-recorder only) is further down.
Singleton {
    id: root
    property bool haveGsr: false
    readonly property string backend: haveGsr ? "gpu-screen-recorder" : "wf-recorder"
    property bool recording: false
    property bool starting: false
    property string outFile: ""
    property real startedAt: 0
    property int elapsed: 0
    property string status: ""
    readonly property string dir: Quickshell.env("HOME") + "/Videos/Recordings"

    // options, persisted
    property string target: "screen"          // screen | window | region
    property string screenName: ""
    property bool desktopAudio: true
    property bool micAudio: false
    property string appMode: "all"            // all | only | except   (gpu-screen-recorder only)
    property var apps: []                     // application names for only/except
    property int fps: 60
    property string encoder: "auto"          // auto (GPU, CPU if the GPU cannot) | cpu   (gpu-screen-recorder only)
    property string replayMode: "game"        // off | game | always
    property int replaySeconds: 60
    property bool replayDesktop: true         // replay has its own audio options
    property bool replayMic: false
    property bool replayNoDiscord: false      // desktop audio without the voice chat
    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/quickshell/recorder.json"
    FileView { id: state; path: root.statePath; printErrors: false
        onLoaded: { try { const j = JSON.parse(text()); root.target = j.target ?? root.target; root.screenName = j.screenName ?? ""; root.desktopAudio = j.desktopAudio ?? true
                          root.micAudio = j.micAudio ?? false; root.appMode = j.appMode ?? "all"; root.apps = j.apps ?? []; root.fps = j.fps ?? 60; root.encoder = j.encoder ?? "auto"
                          root.replayMode = j.replayMode ?? "game"; root.replaySeconds = j.replaySeconds ?? 60
                          root.replayDesktop = j.replayDesktop ?? true; root.replayMic = j.replayMic ?? false; root.replayNoDiscord = j.replayNoDiscord ?? false } catch (e) {} } }
    function save() {
        state.setText(JSON.stringify({ target, screenName, desktopAudio, micAudio, appMode, apps, fps, encoder,
                                       replayMode, replaySeconds, replayDesktop, replayMic, replayNoDiscord }, null, 1))
        replaySync.restart()
    }
    function toggleApp(name) { const i = apps.indexOf(name); apps = i >= 0 ? apps.filter(a => a !== name) : apps.concat([name]); save() }

    Timer { interval: 1000; running: root.recording; repeat: true; onTriggered: root.elapsed = Math.floor((Date.now() - root.startedAt) / 1000) }
    function clock() { const m = Math.floor(elapsed / 60), s = elapsed % 60; return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s }

    function toggle() { if (recording) stop(); else start() }
    function start() {
        if (recording || starting) return
        starting = true; status = ""
        const t = new Date()
        const stamp = t.getFullYear() + "-" + String(t.getMonth() + 1).padStart(2, "0") + "-" + String(t.getDate()).padStart(2, "0") + "_" + String(t.getHours()).padStart(2, "0") + "-" + String(t.getMinutes()).padStart(2, "0") + "-" + String(t.getSeconds()).padStart(2, "0")
        outFile = dir + "/" + stamp + ".mp4"
        if (target === "screen") {
            const name = screenName || (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
            launch({ output: name })
        } else if (target === "region") {
            Proc.run(["slurp", "-f", "%x,%y %wx%h"], (code, out) => { if (code !== 0 || !out.trim()) { root.abort("no region picked") } else root.launch({ geometry: out.trim() }) })
        } else {
            // the windows on screen right now (each monitor's active workspace) as rectangles slurp snaps to
            Proc.sh("ws=$(hyprctl -j monitors | jq -c '[.[].activeWorkspace.id]'); hyprctl -j clients | jq -r --argjson ws \"$ws\" '.[] | select(.mapped and (.hidden | not) and ((.workspace.id) as $w | $ws | index($w) != null)) | \"\\(.at[0]),\\(.at[1]) \\(.size[0])x\\(.size[1]) \\(.title)\"' | slurp -r -f '%x,%y %wx%h'", (code, out) => {
                if (code !== 0 || !out.trim()) root.abort("no window picked"); else root.launch({ geometry: out.trim() })
            })
        }
    }
    function abort(msg) { starting = false; status = msg }
    function command(where) {
        let cmd
        if (haveGsr) {
            // the GPU encoder can be unusable (an NVIDIA driver whose NVENC is older than gsr's FFmpeg
            // wants, VA-API missing on AMD); -fallback-cpu-encoding keeps the recording going on the CPU then
            cmd = ["gpu-screen-recorder", "-f", String(fps), "-o", outFile, "-fallback-cpu-encoding", "yes"]
            if (encoder === "cpu") cmd.push("-encoder", "cpu")
            if (where.output) cmd.push("-w", where.output)
            else { const m = where.geometry.match(/(\d+),(\d+) (\d+)x(\d+)/); cmd.push("-w", "region", "-region", m[3] + "x" + m[4] + "+" + m[1] + "+" + m[2]) }
            const a = gsrAudio(desktopAudio, micAudio, appMode, apps)
            if (a) cmd.push("-a", a)
        } else {
            cmd = ["wf-recorder", "-f", outFile, "-r", String(fps)]
            if (where.output) cmd.push("-o", where.output); else cmd.push("-g", where.geometry)
            if (desktopAudio || micAudio) {
                const dev = desktopAudio ? "@DEFAULT_MONITOR@" : "@DEFAULT_SOURCE@"
                cmd.push("--audio=" + dev)
                if (desktopAudio && micAudio) status = "wf-recorder records one audio source: desktop audio (install gpu-screen-recorder to mix in the microphone)"
            }
        }
        return cmd
    }
    // gpu-screen-recorder's -a value, "" for none
    function gsrAudio(desktopAudio, micAudio, appMode, apps) {
        const srcs = []
        if (desktopAudio) {
            if (appMode === "only") for (const a of apps) srcs.push("app:" + a)
            else if (appMode === "except") { if (apps.length) srcs.push("app-inverse:" + apps.join("|app-inverse:")); else srcs.push("default_output") }
            else srcs.push("default_output")
        }
        if (micAudio) srcs.push("default_input")
        return srcs.join("|")
    }
    function launch(where) {
        Proc.run(["mkdir", "-p", dir], () => {
            rec.command = command(where)
            rec.running = true
            startedAt = Date.now(); elapsed = 0
            recording = true; starting = false
        })
    }
    // Stop, then open the folder once the file is written. SIGINT lets the
    // recorder finish the file; a recorder still alive after 3 s gets SIGTERM.
    property bool openAfter: false
    function stop() {
        if (!recording) return
        openAfter = true
        if (rec.processId) { Proc.detach(["kill", "-INT", String(rec.processId)]); stopHard.restart() }
    }
    Timer { id: stopHard; interval: 3000; onTriggered: if (root.recording && rec.processId) Proc.detach(["kill", "-TERM", String(rec.processId)]) }
    Process {
        id: rec
        property string err: ""
        stderr: StdioCollector { onStreamFinished: rec.err = text }
        onExited: (code, st) => {
            const was = root.recording
            root.recording = false; root.starting = false
            const wanted = root.openAfter; root.openAfter = false
            if (!was) return
            stopHard.stop()
            const ok = code === 0 || code === 130 || code === 2 || code === 143
            if (ok) {
                Notify.send("Recording saved", root.outFile, "camera-video-symbolic")
                if (wanted) Proc.detach(["xdg-open", root.dir])
            } else { root.status = root.backend + " failed (" + code + "): " + (rec.err.trim().split("\n").pop() || "see journal"); Notify.send("Recording failed", root.status, "dialog-error") }
        }
    }
    Component.onCompleted: Proc.sh("command -v gpu-screen-recorder", (c) => { haveGsr = c === 0 })

    // ── instant replay ──
    // A gpu-screen-recorder replay buffer: the last replaySeconds stay in RAM
    // and saveReplay() (SUPER+G) writes them to ~/Videos/Replays, where
    // ~/.local/bin/replay-saved announces the clip (trim, shrink for Discord).
    // "game" runs it while a window has the `game` tag (hypr/conf/games.lua),
    // on that window's monitor; "always" on the record screen, else the
    // monitor focused when it starts. Frame rate and encoder are recording's,
    // audio is its own; changing any of them restarts it (the buffer starts
    // over). H.264 + AAC so clips play in Discord as they are, CBR so
    // the RAM use is fixed, a keyframe a second so LosslessCut cuts close.
    property bool replaying: false
    property string replayOn: ""              // the monitor the buffer records
    property var replayWant: null             // the command it should be running, null = none
    property string replayFailed: ""          // a command that died on its own is not retried until something changes
    readonly property string replayDir: Quickshell.env("HOME") + "/Videos/Replays"   // gsr creates it
    readonly property string replaySock: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/gsr-replay.sock"
    readonly property var discordApps: ["vesktop", "discord", "Discord", "webcord", "equibop"]
    readonly property var replayEvents: ["openwindow", "closewindow", "movewindowv2", "activewindowv2", "fullscreen", "monitoraddedv2", "monitorremovedv2"]
    Connections { target: Hyprland; function onRawEvent(ev) { if (root.replayEvents.indexOf(ev.name) >= 0) replaySync.restart() } }
    // tags land a moment after a window opens
    Timer { id: replaySync; interval: 800; onTriggered: root.syncReplay() }
    onHaveGsrChanged: replaySync.restart()

    function replaySpan() { return replaySeconds < 60 ? replaySeconds + " s" : (replaySeconds / 60) + " min" }
    function syncReplay() {
        if (!haveGsr || replayMode === "off") { wantReplay(""); return }
        if (replayMode === "always") {
            const focused = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
            wantReplay(screenName || (replayProc.running ? replayOn : focused))
            return
        }
        Hypr.json(["clients"], clients => {
            const game = (clients ?? []).find(c => (c.tags ?? []).some(t => t.replace(/\*$/, "") === "game"))
            const mon = game ? Hyprland.monitors.values.find(m => m.id === game.monitor) : null
            root.wantReplay(mon ? mon.name : "")
        })
    }
    function replayCommand(mon) {
        const cmd = ["gpu-screen-recorder", "-w", mon, "-f", String(fps), "-c", "mp4", "-k", "h264", "-ac", "aac",
                     "-r", String(replaySeconds), "-replay-storage", "ram", "-bm", "cbr", "-q", "40000", "-keyint", "1",
                     "-o", replayDir, "-ipc", replaySock, "-sc", Quickshell.env("HOME") + "/.local/bin/replay-saved",
                     "-v", "no", "-fallback-cpu-encoding", "yes"]
        if (encoder === "cpu") cmd.push("-encoder", "cpu")
        const a = gsrAudio(replayDesktop, replayMic, replayNoDiscord ? "except" : "all", discordApps)
        if (a) cmd.push("-a", a)
        return cmd
    }
    // mon "" stops it; a different command restarts it
    function wantReplay(mon) {
        replayWant = mon ? replayCommand(mon) : null
        if (!replayWant) replayFailed = ""
        if (replayProc.running) {
            if (JSON.stringify(replayProc.command) !== JSON.stringify(replayWant) && !replayProc.stopping) {
                replayProc.stopping = true
                Proc.detach(["kill", "-INT", String(replayProc.processId)])
            }
        } else startReplay()
    }
    function startReplay() {
        if (!replayWant || replayProc.running || JSON.stringify(replayWant) === replayFailed) return
        replayFailed = ""
        replayOn = replayWant[replayWant.indexOf("-w") + 1]
        replayProc.command = replayWant
        replayProc.running = true
    }
    function saveReplay() {
        if (!replaying) {
            Notify.send("Instant replay is not running",
                        replayMode === "off" ? "Turn it on in the record panel." : replayMode === "game" ? "It runs while a game is open." : (status || "It has not started."),
                        "camera-video-symbolic")
            return
        }
        Proc.run(["gsr-cli", "-ipc", replaySock, "save-replay"], (code, out, err) => {
            if (code !== 0) Notify.send("Replay not saved", (err || out).trim() || "gsr-cli failed", "dialog-error")
        })
    }
    Process {
        id: replayProc
        property bool stopping: false
        property string err: ""
        stderr: StdioCollector { onStreamFinished: replayProc.err = text }
        onStarted: root.replaying = true
        onExited: (code, st) => {
            root.replaying = false
            if (!stopping) {
                root.replayFailed = JSON.stringify(command)
                root.status = "instant replay stopped (" + code + "): " + (err.trim().split("\n").pop() || "see journal")
            }
            stopping = false
            root.startReplay()
        }
    }
}
