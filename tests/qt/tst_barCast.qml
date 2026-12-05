import QtQuick
import QtTest

TestCase {
    id: testCase
    name: "BarCast"
    when: windowShown
    visible: true
    width: 80; height: 12
    Rectangle {
        id: backing
        anchors.fill: parent
        color: "white"
        BarCast { id: cast; width: parent.width; dockEdges: Qt.point(width, width) }
    }
    function tone(x, y) { return grabImage(backing).red(x, y); }
    function test_exteriorOnly() {
        verify(tone(40, 0) < tone(40, 2));
        verify(tone(40, 2) < tone(40, 4));
        compare(tone(40, 6), 255);
        cast.dockEdges = Qt.point(16, 64);
        tryCompare(cast, "dockEdges", Qt.point(16, 64));
        tryVerify(() => tone(16, 0) === 255);
        compare(tone(63, 0), 255);
        verify(tone(15, 0) < 255 && tone(64, 0) < 255);
        cast.dockEdges = Qt.point(cast.width, cast.width);
        tryVerify(() => tone(16, 0) < 255);
    }
}
