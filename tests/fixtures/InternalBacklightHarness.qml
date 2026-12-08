import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    InternalBacklight {
        id: backlight
        property var fixtureScreens: []
        property var fixtureLevels: []
        onLevelChanged: if (available) fixtureLevels.push(level)
    }

    // Real Quickshell.screens is exercised too; the offscreen platform has
    // no eDP connector, so this instance must not perform any probe.
    NativeScreenBacklight {
        id: nativeBacklight
        active: true
        outputName: "eDP-1"
    }

    IpcHandler {
        target: "fixture"

        function open(output: string, screens: string): void {
            backlight.fixtureScreens = JSON.parse(screens.slice(1)).map(name => ({name}));
            backlight.outputName = output;
            backlight.active = true;
        }

        function close(): void { backlight.active = false; }
        function quit(): void { Qt.quit(); }
        function nativeAvailable(): bool { return nativeBacklight.available; }

        function state(): string {
            return JSON.stringify([backlight.available, backlight.level, backlight.writeFailed, backlight.fixtureLevels]);
        }

        function request(values: string): void {
            for (const value of JSON.parse(values.slice(1)))
                backlight.requestLevel(value);
        }

        function adjust(deltas: string): void {
            for (const delta of JSON.parse(deltas.slice(1)))
                backlight.adjustLevel(delta);
        }
    }
}
