import Quickshell
import Quickshell.Io
import QtQuick

ShellRoot {
    FloatingWindow {
        id: win
        title: Quickshell.env("SITKA_TEST_APP")
        color: "#14336a"
        property int clicks: 0
        property string keys: ""
        MouseArea {
            anchors.fill: parent
            onPressed: win.clicks++
            focus: true
            Keys.onPressed: event => { win.keys += event.text || `[${event.key}]`; }
        }
    }
    IpcHandler {
        target: "sink"
        function read(): string { return JSON.stringify({ clicks: win.clicks, keys: win.keys }); }
    }
}
