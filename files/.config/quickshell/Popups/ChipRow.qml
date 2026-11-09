import QtQuick
import QtQuick.Layouts
import qs.Theme
import qs.Widgets
import qs.Services

// One row of a chip's panel: a glyph, text with an optional second line, a
// note on the right and small action pills. The row runs its own command when
// it has one; an action marked `confirm` arms on the first click.
ListRow {
    id: root
    property var item: ({})
    clickable: !!item.run
    padY: 4
    onClicked: Chips.run(item)

    Glyph {
        text: root.item.glyph || ""
        visible: text !== ""
        size: Tokens.fontSizeIconSmall
        color: root.item.active ? Colors.primary : Colors.surfaceVariantFg
        Layout.preferredWidth: 18
        Layout.alignment: Qt.AlignTop
    }
    ColumnLayout {
        Layout.fillWidth: true
        Layout.maximumWidth: 300
        spacing: 0
        Label {
            text: root.item.text || ""
            size: Tokens.fontSizeSmall
            dim: !!root.item.dim
            regular: !!root.item.dim
            wrapMode: root.item.wrap ? Text.Wrap : Text.NoWrap
            Layout.fillWidth: true
        }
        Label {
            text: root.item.sub || ""
            visible: text !== ""
            size: Tokens.fontSizeMicro
            dim: true
            regular: true
            Layout.fillWidth: true
        }
    }
    Item { Layout.fillWidth: true }
    Label {
        text: root.item.right || ""
        visible: text !== ""
        size: Tokens.fontSizeTiny
        color: root.item.active ? Colors.primary : Colors.surfaceVariantFg
    }
    Repeater {
        model: root.item.actions || []
        Pill {
            id: action
            required property var modelData
            property bool armed: false
            text: armed ? "sure?" : modelData.text
            small: true
            minWidth: 0
            on: armed
            onClicked: {
                if (modelData.confirm && !armed) {
                    armed = true
                    disarm.restart()
                    return
                }
                armed = false
                Chips.run(modelData)
            }
            Timer { id: disarm; interval: 3000; onTriggered: action.armed = false }
        }
    }
}
