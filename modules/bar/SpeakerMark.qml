import QtQuick
import QtQuick.Shapes

Shape {
    id: mark
    required property color ink
    required property bool silent
    implicitWidth: 18
    implicitHeight: 18
    preferredRendererType: Shape.CurveRenderer
    Accessible.ignored: true
    ShapePath {
        fillColor: mark.ink
        strokeWidth: -1
        PathSvg { path: "M1 6h4l5-4v14l-5-4H1z" }
    }
    ShapePath {
        fillColor: "transparent"
        strokeColor: mark.ink
        strokeWidth: 1.5
        capStyle: ShapePath.RoundCap
        PathSvg { path: mark.silent ? "M12 7l4 4m0-4-4 4" : "M12 6q3 3 0 6m2-9q6 6 0 12" }
    }
}