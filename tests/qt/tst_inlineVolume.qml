import QtQuick
import QtTest
import "."

TestCase {
    id: testCase
    name: "InlineVolume"
    when: windowShown
    visible: true
    width: 1280
    height: 64

    Component {
        id: bar
        TopBar { width: 1280; height: 32; screen: ({name:"fixture"}); visibilities: drawer }
    }
    QtObject {
        id: drawer
        property bool launcher
        property bool audio
        property int requests
        function setDrawer() { ++requests }
    }
    function test_track() {
        Config.bar.status.showAudio = true;
        try {
            const panel = createTemporaryObject(bar, testCase);
            const track = findChild(panel, "inlineVolume");
            verify(track && track.visible, "the idle bar exposes a volume slider");
            compare(track.Accessible.role, Accessible.Slider);
            compare(track.enabled, false);
            Audio.sink = {ready:true, audio:{}, description:"Desk speakers"};
            Audio.volume = 0.42;
            compare(track.enabled, true);
            compare(track.value, 0.42);
            mouseClick(track, track.width - 1, track.height / 2);
            tryCompare(Audio, "volume", 1);
            mousePress(track, track.width - 1, track.height / 2);
            mouseMove(track, 1, track.height / 2);
            mouseRelease(track, 1, track.height / 2);
            tryCompare(Audio, "volume", 0);
            compare(drawer.requests, 0);
            Audio.volume = 0.73;
            compare(track.value, 0.73);
            mouseWheel(track, track.width / 2, track.height / 2, 0, -120);
            tryCompare(Audio, "volume", 0.63);
        } finally {
            Config.bar.status.showAudio = false; Audio.sink = null;
        }
    }
}
