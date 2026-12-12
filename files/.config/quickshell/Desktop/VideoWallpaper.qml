import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Wayland
import qs.Services

// One screen's video wallpaper (setwall <video>): on the background layer over
// awww, which keeps the video's still underneath. Silent, looping, paused
// whenever Wallpapers.videoPaused.
PanelWindow {
    id: win
    required property var modelData
    screen: modelData
    visible: Wallpapers.video !== ""
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "qs-wallpaper"
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    function sync() {
        if (!Wallpapers.video) return
        if (Wallpapers.videoPaused) player.pause()
        else player.play()
    }
    Connections { target: Wallpapers; function onVideoPausedChanged() { win.sync() } }

    MediaPlayer {
        id: player
        source: win.visible ? "file://" + Wallpapers.video : ""
        loops: MediaPlayer.Infinite
        videoOutput: out
        onSourceChanged: win.sync()
    }
    VideoOutput { id: out; anchors.fill: parent; fillMode: VideoOutput.PreserveAspectCrop }
}
