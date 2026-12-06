import qs.services
import QtQuick
import QtQuick.Shapes

// A stamped pocket with one clipped corner. Only its lower lip catches the light.
Shape {
    id: deck
    readonly property real cut: Math.min(14, width / 2, height / 2)
    property color faceInk: (Colours.jade || Colours.roseVellumActive) ? Colours.palette.m3surfaceContainerLow : "#191620"
    property color lipInk: Colours.instrumentLip
    Accessible.ignored: true
    ShapePath {
        strokeWidth: -1
        fillColor: deck.faceInk
        startX: 0; startY: 0
        PathLine { x: deck.width; y: 0 }
        PathLine { x: deck.width; y: deck.height - deck.cut }
        PathLine { x: deck.width - deck.cut; y: deck.height }
        PathLine { x: 0; y: deck.height }
        PathLine { x: 0; y: 0 }
    }
    ShapePath {
        strokeWidth: -1
        fillColor: deck.lipInk
        startX: 0; startY: deck.height - 1
        PathLine { x: deck.width - deck.cut; y: deck.height - 1 }
        PathLine { x: deck.width; y: deck.height - deck.cut - 1 }
        PathLine { x: deck.width; y: deck.height - deck.cut }
        PathLine { x: deck.width - deck.cut; y: deck.height }
        PathLine { x: 0; y: deck.height }
        PathLine { x: 0; y: deck.height - 1 }
    }
}
