import QtQuick
import qs.Theme
import qs.Widgets
import qs.Services

// A small pill in a chip's panel that runs a command (Services/Chips.qml).
// Marked `confirm`, the first click arms it for three seconds and the second runs it.
Pill {
    id: root
    property var action: ({})
    property bool armed: false
    text: armed ? "sure?" : action.text || ""
    small: true
    minWidth: 0
    on: armed
    onClicked: {
        if (action.confirm && !armed) {
            armed = true
            disarm.restart()
            return
        }
        armed = false
        Chips.run(action)
    }
    Timer { id: disarm; interval: 3000; onTriggered: root.armed = false }
}
