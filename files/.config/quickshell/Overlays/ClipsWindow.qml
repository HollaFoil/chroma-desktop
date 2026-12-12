import QtQuick
import QtQuick.Layouts
import QtMultimedia
import Quickshell
import qs.Theme
import qs.Widgets
import qs.Services

// Clips (SUPER+SHIFT+G): every instant replay and recording, to watch, cut
// and send. A plain window, floated by hypr/conf/rules.lua, so Discord can sit
// beside it: a finished export drags straight in, or Copy and paste it.
//     ┌────────────┬─────────────────────────────────────────┐
//     │ 󰑙 Clips    │ Replay_… · Today 15:02 · 92 MB   󰉋 󰆏 󰩺 │
//     │ ▢ 15:02    │ ┌─────────────────────────────────────┐ │
//     │ ▢ 14:40    │ │                video                │ │
//     │ ▢ …        │ └─────────────────────────────────────┘ │
//     │            │ 󰐊 0:04.2 / 0:18.8        cut 0:03 – 0:12 │
//     │            │ ▕▓▓▓[ filmstrip, handles, playhead ]▓▓▓▏│
//     │            │ Save cut  Discord          result chip  │
//     └────────────┴─────────────────────────────────────────┘
// Space plays, ←/→ a second (Shift: a frame), I / O cut at the playhead,
// Enter saves the cut, D makes the Discord copy, Esc closes.
FloatingWindow {
    id: win
    title: "Clips"
    property bool isOpen: false
    visible: isOpen
    implicitWidth: 1280
    implicitHeight: 800
    minimumSize: Qt.size(900, 600)
    color: Tokens.alpha(Colors.surface, Tokens.aSettings)
    onClosed: isOpen = false
    onVisibleChanged: if (!visible) { isOpen = false; player.pause() }
    onIsOpenChanged: Clips.active = isOpen

    property string path: ""
    property bool listed: false                   // path has been in the library
    readonly property var info: { Clips.files; return Clips.find(path) }
    readonly property var meta: Clips.meta[path] ?? null
    readonly property real duration: player.duration > 0 ? player.duration / 1000 : (meta ? meta.duration : 0)
    readonly property real pos: player.position / 1000
    property real cutIn: 0
    property real cutOut: 0                       // 0: the end
    readonly property real cutEnd: cutOut > 0 ? cutOut : duration
    readonly property bool cutSet: cutIn > 0 || cutOut > 0
    readonly property bool exportHere: Clips.exportSource === path && path !== ""
    property bool confirmDelete: false

    function show(p) {
        if (!p && !path && Clips.files.length) p = Clips.files[0].path
        if (p) select(p)
        isOpen = true
        keys.forceActiveFocus()
    }
    function toggle() { if (isOpen) isOpen = false; else show("") }
    function select(p) {
        if (p === path) return
        path = p; listed = !!Clips.find(p); cutIn = 0; cutOut = 0; confirmDelete = false
        player.source = Clips.uri(p)
        player.play()
        Clips.probe(p)
    }
    function seek(t) { player.setPosition(Math.round(Math.max(0, Math.min(duration, t)) * 1000)) }
    function playPause() {
        if (player.playing) { player.pause(); return }
        if (pos < cutIn || pos >= cutEnd - 0.05) seek(cutIn)
        player.play()
    }
    function setIn(t) { cutIn = Math.max(0, Math.min(t, cutEnd - 0.2)) }
    function setOut(t) { const v = Math.min(duration, Math.max(t, cutIn + 0.2)); cutOut = v >= duration - 0.01 ? 0 : v }
    function exportCut(discord) { if (path && !Clips.exporting) Clips.exportClip(path, cutIn, cutEnd, discord) }

    function clock(t) {
        const m = Math.floor(t / 60), s = t - m * 60
        return m + ":" + (s < 10 ? "0" : "") + s.toFixed(1)
    }
    function span(t) { return t < 60 ? Math.round(t) + " s" : Math.floor(t / 60) + ":" + String(Math.round(t % 60)).padStart(2, "0") }
    function when(ms) {
        const d = new Date(ms), now = new Date()
        const day = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
        const time = Qt.formatTime(d, "HH:mm")
        if (ms >= day) return "Today " + time
        if (ms >= day - 86400000) return "Yesterday " + time
        return Qt.formatDate(d, "d MMM") + " " + time
    }
    function mb(bytes) { return bytes >= 1e9 ? (bytes / 1e9).toFixed(1) + " GB" : Math.max(1, Math.round(bytes / 1e6)) + " MB" }
    function kind(name) { return /-discord(-\d+)?\.mp4$/.test(name) ? "Discord" : /-cut(-\d+)?\.mp4$/.test(name) ? "Cut" : "" }

    Connections { target: Clips; function onOpenRequested(p) { win.show(p) } }
    // nothing picked yet, or the clip was trashed or moved: the newest one
    Connections {
        target: Clips
        function onFilesChanged() {
            if (Clips.find(win.path)) { win.listed = true; return }
            if (win.path && !win.listed) return   // just saved, not listed yet
            win.path = ""; player.stop()
            if (Clips.files.length) win.select(Clips.files[0].path)
        }
    }

    MediaPlayer {
        id: player
        videoOutput: video
        audioOutput: AudioOutput { volume: Prefs.get("clips.volume", 0.6); muted: Prefs.get("clips.muted", false) }
        // play the cut on a loop once there is one
        onPositionChanged: if (playing && win.cutSet && win.pos >= win.cutEnd - 0.02) win.seek(win.cutIn)
    }

    FocusScope {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            const frame = 1 / 60
            switch (event.key) {
            case Qt.Key_Space: win.playPause(); break
            case Qt.Key_Left: player.pause(); win.seek(win.pos - (event.modifiers & Qt.ShiftModifier ? frame : 1)); break
            case Qt.Key_Right: player.pause(); win.seek(win.pos + (event.modifiers & Qt.ShiftModifier ? frame : 1)); break
            case Qt.Key_I: win.setIn(win.pos); break
            case Qt.Key_O: win.setOut(win.pos); break
            case Qt.Key_Return: case Qt.Key_Enter: win.exportCut(false); break
            case Qt.Key_D: win.exportCut(true); break
            case Qt.Key_Up: case Qt.Key_Down: {
                const i = Clips.files.findIndex(f => f.path === win.path) + (event.key === Qt.Key_Down ? 1 : -1)
                if (i >= 0 && i < Clips.files.length) { win.select(Clips.files[i].path); list.positionViewAtIndex(i, ListView.Contain) }
                break
            }
            case Qt.Key_Escape: win.isOpen = false; break
            default: return
            }
            event.accepted = true
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: Tokens.sp4
            spacing: Tokens.sp4

            // ── library ──
            ColumnLayout {
                Layout.preferredWidth: 270
                Layout.maximumWidth: 270
                Layout.fillHeight: true
                spacing: Tokens.sp2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.sp2
                    Glyph { text: "󰑙"; color: Colors.primary }
                    Label { text: "Clips"; size: Tokens.fontSizeHeading; Layout.fillWidth: true }
                    Label { text: Clips.files.length; size: Tokens.fontSizeTiny; dim: true; regular: true }
                }
                ListView {
                    id: list
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 4
                    boundsBehavior: Flickable.StopAtBounds
                    model: Clips.files
                    delegate: Rectangle {
                        id: row
                        required property var modelData
                        readonly property bool current: modelData.path === win.path
                        readonly property var m: Clips.meta[modelData.path] ?? null
                        width: list.width
                        height: 70
                        radius: Tokens.rSm
                        color: current ? Tokens.alpha(Colors.primary, Tokens.aActive) : rma.containsMouse ? Tokens.alpha(Colors.primary, Tokens.aHover) : "transparent"
                        Component.onCompleted: Clips.probe(modelData.path)
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: Tokens.sp2
                            Rectangle {
                                Layout.preferredWidth: 104; Layout.preferredHeight: 58
                                radius: Tokens.rXxs
                                color: Colors.surfaceContainerHighest
                                clip: true
                                Image { anchors.fill: parent; source: row.m ? row.m.poster : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.height: 116 }
                                Label {
                                    visible: !!row.m
                                    anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 3
                                    text: row.m ? win.span(row.m.duration) : ""
                                    size: Tokens.fontSizeMicro
                                    color: "white"
                                    style: Text.Outline; styleColor: "#80000000"
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Label { text: win.when(row.modelData.modified); size: Tokens.fontSizeSmall; color: row.current ? Colors.primary : Colors.surfaceFg; Layout.fillWidth: true; elide: Text.ElideRight }
                                Label { text: win.mb(row.modelData.size); size: Tokens.fontSizeTiny; dim: true; regular: true }
                                Label {
                                    readonly property string k: win.kind(row.modelData.name) || (row.modelData.path.indexOf("/Videos/Recordings/") >= 0 ? "Recording" : "")
                                    visible: k !== ""
                                    text: k
                                    size: Tokens.fontSizeMicro
                                    color: Colors.tertiary
                                }
                            }
                        }
                        MouseArea { id: rma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { win.select(row.modelData.path); keys.forceActiveFocus() } }
                    }
                }
                Label {
                    visible: Clips.files.length === 0
                    Layout.fillWidth: true
                    text: "No clips yet. While a game runs, " + (Binds.keysOf("util.replay").map(k => Binds.prettyCombo(k))[0] ?? "the save key") + " keeps the last moments; they land here."
                    size: Tokens.fontSizeSmall; dim: true; regular: true; wrapMode: Text.Wrap
                }
            }

            // ── player ──
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Tokens.sp3

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.sp2
                    Label { text: win.info ? win.info.name : ""; size: Tokens.fontSizeTitle; elide: Text.ElideMiddle; Layout.fillWidth: true }
                    Label { visible: !!win.info; text: win.info ? win.when(win.info.modified) + "  ·  " + win.mb(win.info.size) : ""; size: Tokens.fontSizeTiny; dim: true; regular: true }
                    IconButton { glyph: "󰉋"; kind: "action"; enabled: !!win.info; onClicked: Clips.showInFolder(win.path) }
                    IconButton { glyph: "󰆏"; kind: "action"; enabled: !!win.info; onClicked: { Clips.copy(win.path); Notify.send("Clip copied", "Paste it into Discord with Ctrl+V.", "camera-video-symbolic") } }
                    IconButton {
                        glyph: win.confirmDelete ? "󰗠" : "󰩺"
                        kind: win.confirmDelete ? "danger" : "action"
                        enabled: !!win.info
                        onClicked: { if (win.confirmDelete) { win.confirmDelete = false; Clips.trash(win.path) } else { win.confirmDelete = true; unconfirm.restart() } }
                        Timer { id: unconfirm; interval: 3000; onTriggered: win.confirmDelete = false }
                    }
                    Label { visible: win.confirmDelete; text: "again to trash it"; size: Tokens.fontSizeTiny; color: Colors.error }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Tokens.rMd
                    color: "black"
                    clip: true
                    VideoOutput { id: video; anchors.fill: parent; fillMode: VideoOutput.PreserveAspectFit }
                    Glyph {
                        anchors.centerIn: parent
                        text: "󰐊"
                        size: 64
                        color: "white"
                        opacity: !player.playing && win.path ? 0.8 : 0
                        Behavior on opacity { NumberAnimation { duration: Tokens.durFast } }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { win.playPause(); keys.forceActiveFocus() } }
                }

                // transport
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.sp2
                    IconButton { glyph: player.playing ? "󰏤" : "󰐊"; onClicked: win.playPause() }
                    Label { text: win.clock(win.pos) + " / " + win.clock(win.duration); size: Tokens.fontSizeSmall; regular: true }
                    Item { Layout.fillWidth: true }
                    Label {
                        text: win.cutSet ? "cut " + win.clock(win.cutIn) + " – " + win.clock(win.cutEnd) + "  ·  " + win.span(win.cutEnd - win.cutIn) : "I / O or drag the edges to cut"
                        size: Tokens.fontSizeSmall; regular: true
                        color: win.cutSet ? Colors.primary : Colors.surfaceVariantFg
                    }
                    IconButton { visible: win.cutSet; glyph: "󰑓"; kind: "action"; small: true; onClicked: { win.cutIn = 0; win.cutOut = 0 } }
                    IconButton {
                        glyph: player.audioOutput.muted || player.audioOutput.volume === 0 ? "󰖁" : "󰕾"
                        kind: "action"
                        onClicked: Prefs.set("clips.muted", !player.audioOutput.muted)
                    }
                    Slider { minWidth: 90; Layout.preferredWidth: 90; value: player.audioOutput.volume; muted: player.audioOutput.muted; onMoved: v => Prefs.set("clips.volume", v) }
                }

                // timeline: the filmstrip, the cut in a frame with a handle at each end, the playhead
                Item {
                    id: timeline
                    Layout.fillWidth: true
                    Layout.preferredHeight: 64
                    readonly property real handleW: 12
                    function xOf(t) { return win.duration > 0 ? t / win.duration * width : 0 }
                    function tOf(x) { return win.duration > 0 ? Math.max(0, Math.min(win.duration, x / width * win.duration)) : 0 }

                    Rectangle {
                        anchors.fill: parent
                        radius: Tokens.rSm
                        color: Colors.surfaceContainerHigh
                        clip: true
                        Image { anchors.fill: parent; source: win.meta ? win.meta.strip : ""; fillMode: Image.Stretch; asynchronous: true; opacity: 0.9 }
                        Rectangle { x: 0; width: timeline.xOf(win.cutIn); height: parent.height; color: Tokens.alpha(Colors.surface, 0.72) }
                        Rectangle { x: timeline.xOf(win.cutEnd); width: parent.width - x; height: parent.height; color: Tokens.alpha(Colors.surface, 0.72) }
                    }
                    // scrubbing: click or drag anywhere
                    MouseArea {
                        anchors.fill: parent
                        property bool wasPlaying: false
                        onPressed: mouse => { wasPlaying = player.playing; player.pause(); win.seek(timeline.tOf(mouse.x)); keys.forceActiveFocus() }
                        onPositionChanged: mouse => { if (pressed) win.seek(timeline.tOf(mouse.x)) }
                        onReleased: if (wasPlaying) player.play()
                    }
                    Rectangle {
                        x: timeline.xOf(win.cutIn); width: timeline.xOf(win.cutEnd) - x; height: parent.height
                        radius: Tokens.rSm
                        color: "transparent"
                        border.width: 2
                        border.color: Colors.primary
                    }
                    Repeater {
                        model: ["in", "out"]
                        Rectangle {
                            required property string modelData
                            readonly property bool isIn: modelData === "in"
                            x: isIn ? timeline.xOf(win.cutIn) : timeline.xOf(win.cutEnd) - width
                            width: timeline.handleW; height: parent.height
                            radius: Tokens.rXxs
                            color: hma.containsMouse || hma.pressed ? Colors.primary : Tokens.alpha(Colors.primary, 0.85)
                            Rectangle { anchors.centerIn: parent; width: 2; height: 18; radius: 1; color: Colors.primaryFg }
                            MouseArea {
                                id: hma
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.SizeHorCursor
                                // where on the handle it was taken, so the edge does not jump to the pointer
                                property real grab: 0
                                onPressed: mouse => {
                                    player.pause()
                                    grab = mapToItem(timeline, mouse.x, 0).x - timeline.xOf(parent.isIn ? win.cutIn : win.cutEnd)
                                }
                                onPositionChanged: mouse => {
                                    if (!pressed) return
                                    const t = timeline.tOf(mapToItem(timeline, mouse.x, 0).x - grab)
                                    if (parent.isIn) win.setIn(t); else win.setOut(t)
                                    win.seek(parent.isIn ? win.cutIn : win.cutEnd)
                                }
                            }
                        }
                    }
                    // playhead
                    Rectangle {
                        x: timeline.xOf(win.pos) - 1
                        width: 2; height: parent.height + 8; y: -4
                        radius: 1
                        color: Colors.tertiary
                        visible: win.duration > 0
                    }
                }

                // export
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.sp2
                    Pill { text: "󰆓  Save cut"; enabled: !!win.path && !Clips.exporting; onClicked: win.exportCut(false) }
                    Pill { text: "󰙯  For Discord"; on: true; enabled: !!win.path && !Clips.exporting; onClicked: win.exportCut(true) }
                    Item { Layout.fillWidth: true }

                    // progress
                    RowLayout {
                        visible: Clips.exporting
                        spacing: Tokens.sp2
                        Label { text: Clips.exportKind === "discord" ? "Shrinking for Discord" : "Saving the cut"; size: Tokens.fontSizeSmall; regular: true; dim: true }
                        Rectangle {
                            Layout.preferredWidth: 160; Layout.preferredHeight: 6
                            radius: 3
                            color: Tokens.alpha(Colors.primary, Tokens.aHover)
                            Rectangle { width: parent.width * Clips.progress; height: parent.height; radius: 3; color: Colors.primary
                                Behavior on width { NumberAnimation { duration: Tokens.durFast } } }
                        }
                    }
                    Label { visible: !Clips.exporting && win.exportHere && Clips.exportError !== ""; text: Clips.exportError; size: Tokens.fontSizeSmall; color: Colors.error; elide: Text.ElideRight; Layout.maximumWidth: 420 }

                    // the result: drag it into Discord, or copy it
                    Rectangle {
                        id: result
                        readonly property string file: Clips.lastExport
                        readonly property var f: { Clips.files; return Clips.find(file) }
                        visible: !Clips.exporting && win.exportHere && file !== ""
                        implicitWidth: resultRow.implicitWidth + 20
                        implicitHeight: 34
                        radius: Tokens.rPill
                        color: dragArea.containsMouse ? Tokens.alpha(Colors.primary, Tokens.aActive) : Tokens.alpha(Colors.primary, Tokens.aHover)
                        Drag.active: dragArea.drag.active
                        Drag.dragType: Drag.Automatic
                        Drag.supportedActions: Qt.CopyAction
                        Drag.mimeData: ({ "text/uri-list": Clips.uri(file) + "\r\n" })
                        RowLayout {
                            id: resultRow
                            anchors.centerIn: parent
                            spacing: Tokens.sp2
                            Glyph { text: "󰆾"; size: Tokens.fontSizeIconSmall; color: Colors.primary }
                            Label { text: result.file.split("/").pop() + (result.f ? "  ·  " + win.mb(result.f.size) : ""); size: Tokens.fontSizeSmall; regular: true }
                            Label { text: "drag into Discord"; size: Tokens.fontSizeTiny; dim: true; regular: true }
                        }
                        MouseArea {
                            id: dragArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.OpenHandCursor
                            drag.target: dragProxy
                        }
                        Item { id: dragProxy }
                    }
                    IconButton { visible: result.visible; glyph: "󰆏"; kind: "action"; onClicked: { Clips.copy(result.file); Notify.send("Clip copied", "Paste it into Discord with Ctrl+V.", "camera-video-symbolic") } }
                    IconButton { visible: result.visible; glyph: "󰉋"; kind: "action"; onClicked: Clips.showInFolder(result.file) }
                }
            }
        }
    }
}
