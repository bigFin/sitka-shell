import QtQuick

// Panels' direct children define the drawer window's input region. A plain
// Loader can retain its last size after unloading, even though it paints nothing.
Loader {
    width: item?.implicitWidth ?? 0
    height: item?.implicitHeight ?? 0
    readonly property point surfaceOrigin: Qt.point((parent?.x ?? 0) + x, (parent?.y ?? 0) + y)
    readonly property bool glassRendering: Boolean(item?.glassRendering)
}
