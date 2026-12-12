import QtQuick
import QtQuick.Layouts
import qs.Theme
import qs.Widgets
import qs.Services

// Draw mode's card at the monitor's left edge, clear of a game's scoreboard
// and boost meter: tools, inks, sizes, history. Hovering a control names it
// and its keys, as bound now (Settings > Keybinds > While drawing).
Item {
    id: root
    required property var board
    property Item tipOwner: null
    property string tipLabel: ""
    property string tipKeys: ""

    implicitWidth: card.implicitWidth
    implicitHeight: card.implicitHeight

    function hint(item, on, label, keys) {
        if (on) { tipOwner = item; tipLabel = label; tipKeys = keys }
        else if (tipOwner === item) tipOwner = null
    }

    component Btn: Rectangle {
        id: btn
        property string glyph
        property string label
        property string keys
        property bool selected: false
        property bool danger: false
        signal activated()
        readonly property bool hovered: btnArea.containsMouse
        Layout.fillWidth: true
        implicitWidth: 40
        implicitHeight: 34
        radius: Tokens.rSm
        color: selected ? Tokens.alpha(Colors.primary, Tokens.aActive)
             : hovered && enabled ? Tokens.alpha(danger ? Colors.error : Colors.primary, Tokens.aHover)
             : "transparent"
        Behavior on color { ColorAnimation { duration: Tokens.durFast } }
        Glyph {
            anchors.centerIn: parent
            text: btn.glyph
            opacity: btn.enabled ? 1 : 0.4
            color: btn.selected ? Colors.primary
                 : btn.hovered && btn.enabled ? (btn.danger ? Colors.error : Colors.primary)
                 : Colors.surfaceVariantFg
        }
        MouseArea {
            id: btnArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: btn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (btn.enabled) btn.activated()
            onContainsMouseChanged: root.hint(btn, containsMouse, btn.label, btn.keys)
        }
    }

    // A round pick: an ink (filled with it) or a size (a dot that big).
    component Dot: Item {
        id: dot
        property color fill
        property real diameter: 14
        property bool selected: false
        property string label
        property string keys
        signal activated()
        implicitWidth: 22
        implicitHeight: 22
        Rectangle {
            anchors.centerIn: parent
            width: 22; height: 22; radius: 11
            color: "transparent"
            border.width: 2
            border.color: dot.selected ? Colors.surfaceFg : dotArea.containsMouse ? Tokens.alpha(Colors.surfaceFg, 0.35) : "transparent"
            Behavior on border.color { ColorAnimation { duration: Tokens.durFast } }
        }
        Rectangle {
            anchors.centerIn: parent
            width: dot.diameter; height: width; radius: width / 2
            color: dot.fill
            border.width: 1
            border.color: Draw.outlineFor(dot.fill)
        }
        MouseArea {
            id: dotArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: dot.activated()
            onContainsMouseChanged: root.hint(dot, containsMouse, dot.label, dot.keys)
        }
    }

    // swallows presses, hover and the wheel between the controls, so nothing is drawn under the card
    MouseArea {
        anchors.fill: card
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onWheel: wheel => wheel.accepted = true
    }

    Rectangle {
        id: card
        implicitWidth: column.implicitWidth + Tokens.sp2 * 2
        implicitHeight: column.implicitHeight + Tokens.sp3 * 2
        width: implicitWidth
        height: implicitHeight
        color: Tokens.alpha(Colors.surface, 0.9)
        topLeftRadius: Tokens.rCardA
        topRightRadius: Tokens.rCardB
        bottomRightRadius: Tokens.rCardA
        bottomLeftRadius: Tokens.rCardB
        Behavior on color { ColorAnimation { duration: Tokens.durSlow } }

        ColumnLayout {
            id: column
            anchors.centerIn: parent
            spacing: 2

            Repeater {
                model: Draw.tools
                Btn {
                    required property var modelData
                    glyph: modelData.glyph
                    label: modelData.name
                    keys: Draw.keysLabel(modelData.action)
                    selected: Draw.tool === modelData.id
                    onActivated: Draw.setTool(modelData.id)
                }
            }

            Divider { Layout.fillWidth: true; gap: Tokens.sp1 }

            GridLayout {
                Layout.alignment: Qt.AlignHCenter
                columns: 2
                rowSpacing: 2
                columnSpacing: 4
                Repeater {
                    model: Draw.inks
                    Dot {
                        required property var modelData
                        required property int index
                        fill: modelData.color
                        selected: Draw.ink === index
                        label: modelData.name
                        keys: Draw.keysLabel("draw.ink" + (index + 1))
                        onActivated: Draw.setInk(index)
                    }
                }
            }

            Divider { Layout.fillWidth: true; gap: Tokens.sp1 }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 0
                Repeater {
                    model: Draw.sizes
                    Dot {
                        required property var modelData
                        required property int index
                        implicitWidth: 18
                        fill: Draw.color
                        diameter: modelData + 2
                        selected: Draw.sizeIndex === index
                        label: ["Thin", "Medium", "Thick"][index] ?? "Size"
                        keys: "thinner " + Draw.keysLabel("draw.thinner") + "   thicker " + Draw.keysLabel("draw.thicker") + "   wheel"
                        onActivated: Draw.setSize(index)
                    }
                }
            }

            Divider { Layout.fillWidth: true; gap: Tokens.sp1 }

            Btn {
                glyph: "󰕌"
                label: "Undo"
                keys: Draw.keysLabel("draw.undo") + " / right click"
                enabled: root.board.canUndo
                onActivated: root.board.undo()
            }
            Btn {
                glyph: "󰑎"
                label: "Redo"
                keys: Draw.keysLabel("draw.redo")
                enabled: root.board.canRedo
                onActivated: root.board.redo()
            }
            Btn {
                glyph: "󰧧"
                label: "Clear"
                keys: Draw.keysLabel("draw.wipe")
                danger: true
                enabled: root.board.inkCount > 0
                onActivated: root.board.clear()
            }

            Divider { Layout.fillWidth: true; gap: Tokens.sp1 }

            Btn {
                glyph: "󰄬"
                label: "Done, ink stays"
                keys: Draw.keysLabel("draw.done") + " / " + Draw.keysLabel("util.draw")
                onActivated: Draw.stop()
            }
            // the game had captured the mouse, so draw mode holds the keyboard until it ends
            Glyph {
                Layout.alignment: Qt.AlignHCenter
                visible: Draw.grabbed
                text: "󰌌"
                size: Tokens.fontSizeIconSmall
                color: Colors.tertiary
                HoverHandler { onHoveredChanged: root.hint(parent, hovered, "Keyboard held: the game had the mouse", "") }
            }
        }
    }

    Rectangle {
        visible: root.tipOwner !== null
        x: card.width + Tokens.sp2
        y: root.tipOwner ? root.tipOwner.mapToItem(root, 0, root.tipOwner.height / 2).y - height / 2 : 0
        implicitWidth: tipRow.implicitWidth + Tokens.sp3 * 2
        implicitHeight: 28
        radius: Tokens.rXs
        color: Tokens.alpha(Colors.surface, 0.9)
        RowLayout {
            id: tipRow
            anchors.centerIn: parent
            spacing: Tokens.sp2
            Label { text: root.tipLabel; size: Tokens.fontSizeSmall }
            Label { text: root.tipKeys; size: Tokens.fontSizeSmall; dim: true; visible: text.length > 0 }
        }
    }
}
