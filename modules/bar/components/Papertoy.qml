import qs.components
import qs.services as Services
import "../../../config"
import Quickshell
import QtQuick

StyledRect {
    id: root

    implicitWidth: implicitHeight
    implicitHeight: icon.implicitHeight + Config.appearance.padding.small * 2

    radius: Config.appearance.rounding.full
    color: Qt.alpha(Services.Colours.palette.m3primaryContainer, Services.Papertoy.wallpaperRequested ? 1 : 0)
    Accessible.role: Accessible.Button
    Accessible.name: qsTr("Papertoy wallpaper: %1").arg(Services.Papertoy.mode)
    Accessible.onPressAction: Services.Papertoy.toggle()

    StateLayer {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            Services.Papertoy.toggle();
        }
    }

    StyledText {
        id: icon

        anchors.centerIn: parent

        animate: true
        text: Services.Papertoy.mode === "auto" ? qsTr("A") : Services.Papertoy.wallpaperRequested ? "󰫕" : "󰫖"
        color: Services.Papertoy.wallpaperRequested ? Services.Colours.palette.m3onPrimaryContainer : Services.Colours.palette.m3secondary
        font.bold: true
        font.pointSize: Config.appearance.font.size.large
    }
}
