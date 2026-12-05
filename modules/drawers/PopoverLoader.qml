import QtQuick

// Panels' direct children define the drawer window's input region. A plain
// Loader can retain its last size after unloading, even though it paints nothing.
Loader {
    width: item?.implicitWidth ?? 0
    height: item?.implicitHeight ?? 0
}
