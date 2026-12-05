import QtQuick

// The drawer moves beneath a grabbed footer. Measure in window coordinates,
// not the moving MouseArea's local coordinates, and dispatch once per press.
MouseArea {
    id: root
    required property real threshold
    required property string description
    signal pulled(bool down)
    signal tapped()
    property real startY
    property bool didPull: false
    property bool deferUpwardPull: false
    property bool pendingUpwardPull: false

    onDeferUpwardPullChanged: if (!deferUpwardPull) pendingUpwardPull = false

    hoverEnabled: true
    preventStealing: true
    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
    Accessible.role: Accessible.Button
    Accessible.name: description
    Accessible.onPressAction: tapped()
    onPressed: event => {
        startY = mapToItem(null, event.x, event.y).y;
        didPull = false;
    }
    onPositionChanged: event => {
        if (!pressed || didPull) return;
        const dy = mapToItem(null, event.x, event.y).y - startY;
        if (Math.abs(dy) < Math.max(1, threshold)) return;
        didPull = true;
        if (dy < 0 && deferUpwardPull)
            pendingUpwardPull = true;
        else
            pulled(dy > 0);
    }
    onReleased: {
        if (!pendingUpwardPull) return;
        pendingUpwardPull = false;
        pulled(false);
    }
    onCanceled: pendingUpwardPull = false
    onClicked: if (!didPull) tapped()
}
