import QtQuick
import QtQuick.Layouts
import qs.Theme
import qs.Widgets
import qs.Services

// The panel a bar chip opens (Services/Chips.qml describes its shape): a
// header and a status line, then the program's pickers and rows.
ColumnLayout {
    id: root
    readonly property var chip: Chips.find(Popups.extra)
    readonly property var panel: chip && chip.panel ? chip.panel : ({ sections: [] })
    spacing: Tokens.sp1

    SectionHeader {
        Layout.fillWidth: true
        glyph: root.panel.glyph || (root.chip ? root.chip.icon : "")
        title: root.panel.title || (root.chip ? root.chip.label : "")
    }
    StatusLine { Layout.fillWidth: true; text: root.panel.note || "" }

    Repeater {
        model: root.panel.sections
        ColumnLayout {
            id: section
            required property var modelData
            required property int index
            readonly property var options: modelData.pick || []
            readonly property var rows: modelData.rows || []
            readonly property var actions: modelData.actions || []
            Layout.fillWidth: true
            spacing: 2

            Divider { Layout.fillWidth: true; visible: section.rows.length > 0 && section.index > 0 }
            RowLayout {
                visible: section.rows.length > 0 && (section.modelData.title || section.actions.length > 0)
                Layout.fillWidth: true
                Layout.rightMargin: Tokens.sp2
                Label {
                    text: section.modelData.title || ""
                    size: Tokens.fontSizeTiny
                    dim: true
                    leftPadding: Tokens.sp2
                    Layout.fillWidth: true
                }
                Repeater {
                    model: section.actions
                    ChipAction { required property var modelData; action: modelData }
                }
            }
            RowLayout {
                visible: section.options.length > 0
                Layout.fillWidth: true
                Label { text: section.modelData.title || ""; size: Tokens.fontSizeSmall; Layout.preferredWidth: 52; leftPadding: Tokens.sp2 }
                Segmented {
                    model: section.options.map(o => o.text)
                    current: section.options.findIndex(o => o.on)
                    onPicked: i => Chips.run(section.options[i])
                }
                Item { Layout.fillWidth: true }
            }
            Repeater {
                model: section.rows
                ChipRow { required property var modelData; item: modelData; Layout.fillWidth: true }
            }
        }
    }
}
