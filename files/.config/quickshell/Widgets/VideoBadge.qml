import QtQuick
import qs.Theme

// The corner mark on a wallpaper preview that is a video.
Rectangle {
    width: 22; height: 22; radius: 11
    color: Tokens.alpha(Colors.surface, 0.8)
    Glyph { anchors.centerIn: parent; anchors.horizontalCenterOffset: 1; text: "󰐊"; size: 12 }
}
