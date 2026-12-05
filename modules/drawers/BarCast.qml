import QtQuick

// The contact rule is already on the bar. Cast only from its exposed runs.
Item {
    id: root
    required property point dockEdges
    implicitHeight: 6
    Accessible.ignored: true

    readonly property Gradient falloff: Gradient {
        GradientStop { position: 0; color: "#38000000" }
        GradientStop { position: 0.5; color: "#13000000" }
        GradientStop { position: 1; color: "transparent" }
    }
    Rectangle {
        width: Math.max(0, Math.min(root.width, root.dockEdges.x))
        height: root.height
        gradient: root.falloff
    }
    Rectangle {
        anchors.right: parent.right
        width: Math.max(0, Math.min(root.width, root.width - root.dockEdges.y))
        height: root.height
        gradient: root.falloff
    }
}
