import QtQuick
import QtTest
import "."

TestCase {
    id: testCase
    name: "OsdInstrument"
    when: windowShown
    visible: true
    width: 360
    height: 320

    QtObject { id: fixtureScreen }
    QtObject {
        id: visibility
        property bool osd
        property bool session
    }
    QtObject {
        id: monitor
        property real brightness: 0.67
        property int writes
        function setBrightness(value) {
            ++writes;
            brightness = Math.round(Math.max(0, Math.min(1, value)) * 100) / 100;
        }
    }
    Component { id: wrapper; Wrapper { x: 25; y: 30; screen: fixtureScreen; visibilities: visibility } }
    Component { id: interactions; Interactions { screen: fixtureScreen; visibilities: visibility; hovered: false } }

    function init() {
        Config.osd.enabled = true;
        Config.osd.enableBrightness = true;
        Config.osd.enableMicrophone = false;
        Config.osd.sizes.sliderWidth = 30;
        Config.osd.sizes.sliderHeight = 150;
        Audio.sink = {ready: true, audio: {}};
        Audio.volume = 0.42;
        Audio.sourceVolume = 0.36;
        Audio.muted = false;
        Audio.sourceMuted = false;
        Audio.acceptWrites = true;
        Audio.writes = 0;
        monitor.brightness = 0.67;
        monitor.writes = 0;
        Brightness.monitor = monitor;
        visibility.osd = true;
        visibility.session = false;
        Colours.jade = true;
    }

    function verifyCaptureReadout(item, expected) {
        compare(findChild(item, "osdReadout").text, expected);
    }

    function test_liveReadingsAndFinishes() {
        const panel = createTemporaryObject(wrapper, testCase);
        const speaker = findChild(panel, "osdVolume");
        tryVerify(() => findChild(panel, "osdBrightness"));
        const light = findChild(panel, "osdBrightness");
        compare(panel.width, 60);
        tryCompare(panel, "height", 342);
        compare(speaker.orientation, Qt.Vertical);
        compare(light.mapToItem(panel, 0, 0).y - speaker.mapToItem(panel, 0, 0).y, 162);
        compare(speaker.width, 30);
        compare(speaker.height, 150);
        compare(speaker.Accessible.role, Accessible.Slider);
        compare(speaker.Accessible.name, "Volume");
        compare(light.Accessible.name, "Brightness");
        verifyCaptureReadout(speaker, "42%");
        verifyCaptureReadout(light, "67%");
        const low = findChild(speaker, "osdFill0");
        const edge = findChild(speaker, "osdFill4");
        const next = findChild(speaker, "osdFill5");
        const high = findChild(speaker, "osdFill9");
        compare(low.height, low.parent.height);
        verify(edge.height > 0 && edge.height < edge.parent.height);
        compare(next.height, 0);
        compare(low.color, "#8ab994");
        compare(speaker.accent, "#d5bb84");

        Audio.muted = true;
        verifyCaptureReadout(speaker, "42%");
        compare(low.height, 0);
        compare(findChild(speaker, "osdMute").visible, true);
        compare(speaker.glyph, "volume_off");
        compare(speaker.Accessible.description, "Muted, 42%");
        Audio.muted = false;
        compare(findChild(speaker, "osdMute").visible, false);
        Audio.volume = 0;
        verifyCaptureReadout(speaker, "0%");
        compare(speaker.glyph, "volume_mute");
        compare(low.height, 0);
        Audio.volume = 0.006;
        verifyCaptureReadout(speaker, "<1%");
        compare(speaker.Accessible.description, "Less than 1 percent");
        compare(low.height, 1);
        Audio.volume = 1.267;
        verifyCaptureReadout(speaker, "127%");
        compare(high.height, high.parent.height);
        Audio.sink = null;
        verifyCaptureReadout(speaker, "—");
        compare(speaker.enabled, false);
        compare(high.height, 0);
        Audio.sink = {ready: true, audio: {}};
        Audio.volume = 0.75;
        verifyCaptureReadout(speaker, "75%");

        Brightness.monitor = null;
        verifyCaptureReadout(light, "—");
        compare(light.enabled, false);
        Brightness.monitor = monitor;
        monitor.brightness = 1;
        verifyCaptureReadout(light, "100%");
        compare(light.enabled, true);
        Colours.jade = false;
        compare(low.color, "#63474d");
        compare(speaker.accent, "#a56576");
        compare(low.parent.color, "#a79689");
        compare(panel.width, 60);
    }

    function test_pointerWheelAndBackendReadback() {
        const panel = createTemporaryObject(wrapper, testCase);
        const speaker = findChild(panel, "osdVolume");
        tryVerify(() => findChild(panel, "osdBrightness"));
        const light = findChild(panel, "osdBrightness");
        const scale = findChild(speaker, "osdScale");
        mouseWheel(speaker, 15, 70, 0, 60);
        compare(Audio.writes, 0);
        mouseWheel(speaker, 15, 70, 0, 60);
        tryCompare(Audio, "volume", 0.52);
        compare(Audio.writes, 1);
        mouseWheel(speaker, 15, 70, 120, 0);
        compare(Audio.writes, 1);
        mouseWheel(light, 15, 70, 0, -120);
        tryCompare(monitor, "brightness", 0.57);
        compare(monitor.writes, 1);
        const lightScale = findChild(light, "osdScale");
        mouseClick(light, 15, lightScale.y + lightScale.height / 2);
        tryCompare(monitor, "brightness", 0.5);
        verifyCaptureReadout(light, "50%");

        mouseClick(speaker, 15, scale.y);
        tryCompare(Audio, "volume", 1);
        mousePress(speaker, 15, scale.y + 2);
        mouseMove(speaker, 15, scale.y + scale.height + 1);
        mouseRelease(speaker, 15, scale.y + scale.height + 1);
        tryCompare(Audio, "volume", 0);
        Audio.muted = true;
        mouseWheel(speaker, 15, 70, 0, 120);
        tryCompare(Audio, "muted", false);
        verifyCaptureReadout(speaker, "10%");

        Audio.acceptWrites = false;
        mouseClick(speaker, 15, scale.y);
        verifyCaptureReadout(speaker, "10%");
        Audio.volume = 0.32;
        verifyCaptureReadout(speaker, "32%");
        compare(speaker.value, 0.32);
        Audio.sink = null;
        const writes = Audio.writes;
        mouseClick(speaker, 15, scale.y);
        mouseWheel(speaker, 15, 70, 0, -120);
        compare(Audio.writes, writes);
    }

    function test_configAndTransientRecovery() {
        Config.osd.sizes.sliderWidth = 24;
        Config.osd.sizes.sliderHeight = 80;
        Config.osd.enableMicrophone = true;
        const panel = createTemporaryObject(wrapper, testCase);
        const trigger = createTemporaryObject(interactions, testCase);
        tryVerify(() => findChild(panel, "osdMicrophone") && findChild(panel, "osdBrightness"));
        compare(panel.width, 54);
        tryCompare(panel, "height", 294);
        const mic = findChild(panel, "osdMicrophone");
        Audio.sourceMuted = true;
        verifyCaptureReadout(mic, "36%");
        compare(mic.glyph, "mic_off");
        mouseWheel(mic, 12, 40, 0, 120);
        compare(Audio.sourceMuted, false);
        verifyCaptureReadout(mic, "46%");
        visibility.session = true;
        tryCompare(panel, "height", 202);
        Config.osd.enableBrightness = false;
        tryVerify(() => findChild(panel, "osdMicrophone") && !findChild(panel, "osdBrightness"));
        tryCompare(panel, "height", 202);

        Config.osd.enabled = false;
        tryCompare(panel, "width", 0);
        Config.osd.enabled = true;
        tryCompare(panel, "width", 54);
        Audio.volume = 0.77;
        tryCompare(visibility, "osd", false);
        tryCompare(panel, "width", 0);
        trigger.hovered = true;
        monitor.brightness = 0.25;
        tryCompare(visibility, "osd", true);
        wait(Config.osd.hideDelay * 2);
        compare(visibility.osd, true);
        trigger.hovered = false;
        Audio.muted = true;
        tryCompare(visibility, "osd", false);
    }
}
