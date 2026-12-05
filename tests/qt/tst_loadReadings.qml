import QtQuick
import QtTest
import "."

TestCase {
    id: fixture
    name: "LoadReadings"
    when: windowShown
    visible: true
    width: 1000; height: 100
    Component { id: bar; TopBar { width: 900; height: 32; screen: ({name:"fixture"}); visibilities: ({launcher:false}) } }
    function test_gpuTrack() {
        const panel = createTemporaryObject(bar, fixture);
        const other = createTemporaryObject(bar, fixture, {y:40});
        compare(Config.bar.telemetry.showGpu, false);
        try {
            Config.bar.telemetry.showGpu = true;
            tryCompare(SystemUsage, "gpuRefs", 2);
            compare(SystemUsage.cpuRefs + SystemUsage.memoryRefs, 0);
            const meter = findChild(panel, "gpuReading");
            verify(meter); compare(meter.Accessible.role, Accessible.StaticText);
            compare(meter.Accessible.name, "GPU unavailable");
            const row = () => {
                const im = grabImage(panel), p = meter.mapToItem(panel, 0, meter.height - 1);
                let fill = 0, rail = 0;
                for (let x = 0; x < meter.width; x++) {
                    const pixel = im.pixel(Math.round(p.x)+x, Math.round(p.y));
                    if (Qt.colorEqual(pixel, Colours.palette.m3primary)) fill++;
                    if (Qt.colorEqual(pixel, Colours.palette.m3outline)) rail++;
                }
                return [fill, rail];
            };
            tryVerify(() => row().every(v => v === 0));
            SystemUsage.gpuState = ({available:true, stale:false});
            for (const fraction of [0, 0.001, 0.4242, 0.75, 1]) {
                SystemUsage.gpuPerc = fraction;
                const fill = fraction ? Math.max(1, Math.round(meter.width * fraction)) : 0;
                tryVerify(() => row()[0] === fill && row()[1] === Math.round(meter.width) - fill);
                if (fraction === 0.4242) compare(meter.Accessible.name, "GPU 42.42%");
            }
            SystemUsage.gpuState = ({available:true, stale:true});
            compare(meter.text, "GPU 100%*"); tryVerify(() => row().every(v => v === 0));
            panel.width = 238; tryCompare(SystemUsage, "gpuRefs", 1);
            other.visible = false; tryCompare(SystemUsage, "gpuRefs", 0);
        } finally {
            Config.bar.telemetry.showGpu = false; SystemUsage.gpuPerc = 0;
            SystemUsage.gpuState = ({available:false, stale:false});
        }
    }
}