import QtQuick
import QtQuick.Layouts
import qs.Theme
import qs.Widgets
import qs.Services

// Status chips from other programs (Services/Chips.qml): an icon, a short
// label and text, tinted by state. Click runs the chip's command.
RowLayout {
    id: root
    property var bar: null
    spacing: 0
    visible: Chips.chips.length > 0
    Repeater {
        model: Chips.chips
        Bubble {
            id: chip
            required property var modelData
            bar: root.bar
            corners: "mirror"
            padL: 12; padR: 12; marginL: 5
            spacing: 6
            readonly property color c: modelData.state === "alert" ? Colors.error
                : modelData.state === "paused" ? Colors.tertiary
                : modelData.state === "active" || hovered ? Colors.primary : Colors.surfaceVariantFg
            onClicked: Chips.press(modelData)
            Glyph { text: chip.modelData.icon || "󰀨"; size: Tokens.barIconSize; color: chip.c }
            Label { text: chip.modelData.label || ""; size: Tokens.fontSizeBar; color: chip.c; visible: text !== "" }
            Label { text: chip.modelData.text || ""; size: Tokens.fontSizeBar; color: chip.c; visible: text !== "" }
        }
    }
}
