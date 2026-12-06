import qs.components.effects
import qs.services
import QtQuick
import QtQuick.Shapes

Item {
    id: plate
    required property color face
    required property real bridge
    required property real relief
    readonly property real cut: Math.min(12, width / 2, height / 2)
    readonly property bool hollowCast: Colours.jade || Colours.roseVellumActive
    Accessible.ignored: true

    Shape {
        anchors.fill: parent
        ShapePath {
            strokeWidth: -1
            fillColor: Qt.alpha(Colours.palette.m3shadow, 0.42)
            startX: -2; startY: -3
            PathLine { x: plate.width - plate.cut + 2; y: -3 }
            PathLine { x: plate.width + 2; y: plate.cut - 3 }
            PathLine { x: plate.width + 2; y: plate.height + plate.bridge }
            PathLine { x: -2; y: plate.height + plate.bridge }
            PathLine { x: -2; y: -3 }
            // An opaque plate hides the cast beneath it. Hollow that footprint
            // for glass and vellum so the case transmits the same light as the bar.
            PathMove { x: 0; y: 0 }
            PathLine { x: plate.hollowCast ? plate.width - plate.cut : 0; y: 0 }
            PathLine { x: plate.hollowCast ? plate.width : 0; y: plate.hollowCast ? plate.cut : 0 }
            PathLine { x: plate.hollowCast ? plate.width : 0; y: plate.hollowCast ? plate.height + plate.bridge : 0 }
            PathLine { x: 0; y: plate.hollowCast ? plate.height + plate.bridge : 0 }
            PathLine { x: 0; y: 0 }
        }
        ShapePath {
            strokeWidth: -1
            fillColor: grain.rendering ? "transparent" : plate.face
            startX: 0; startY: 0
            PathLine { x: plate.width - plate.cut; y: 0 }
            PathLine { x: plate.width; y: plate.cut }
            PathLine { x: plate.width; y: plate.height + plate.bridge }
            PathLine { x: 0; y: plate.height + plate.bridge }
            PathLine { x: 0; y: 0 }
        }
    }

    // Replace only the face fill. The cast and the lip are separate ink.
    DitherSurface {
        id: grain
        caseTexture: true
        width: plate.width
        height: plate.height + plate.bridge
        color: plate.face
        relief: plate.relief
        // Meet the inside edge of the one-pixel lip: the shader's AA fringe
        // must not paint over the contact shadow on the open side of the cut.
        cornerSizes: Qt.vector4d(0, plate.cut + 1, 0, 0)
        cornerStyles: Qt.vector4d(-1, 1, -1, -1)
    }

    Shape {
        anchors.fill: parent
        ShapePath {
            strokeWidth: -1
            fillColor: Colours.instrumentLip
            startX: 0; startY: 0
            PathLine { x: plate.width - plate.cut; y: 0 }
            PathLine { x: plate.width; y: plate.cut }
            PathLine { x: plate.width; y: plate.cut + 1 }
            PathLine { x: plate.width - plate.cut; y: 1 }
            PathLine { x: 0; y: 1 }
            PathLine { x: 0; y: 0 }
        }
    }
}
