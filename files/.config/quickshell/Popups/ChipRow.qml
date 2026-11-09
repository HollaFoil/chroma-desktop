import QtQuick
import QtQuick.Layouts
import qs.Theme
import qs.Widgets
import qs.Services

// One row of a chip's panel: a glyph, text with an optional second line, a
// note on the right and its action pills. The row runs its own command when
// it has one.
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
        ChipAction { required property var modelData; action: modelData }
    }
}
