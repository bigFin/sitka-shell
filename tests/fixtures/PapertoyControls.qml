import QtQuick
import Quickshell.Io
import "modules/controlcenter" as Center
import "modules/bar/components" as Bar

Item {
    id: controls
    width: 500
    height: 700
    Bar.Papertoy { id: side }
    Loader { id: pane; anchors.fill: parent; active: false; sourceComponent: Center.BackgroundPane {} }

    function choice(item, name: string): var {
        if (!item) return null;
        if (item.Accessible.role === Accessible.RadioButton && item.Accessible.name === name) return item;
        for (const child of item.children) {
            const found = choice(child, name);
            if (found) return found;
        }
        return null;
    }

    IpcHandler {
        target: "controls"
        function open(value: bool): void { pane.active = value; }
        function choose(name: string): void { controls.choice(pane.item, name).Accessible.pressAction(); }
        function selected(name: string): bool { return controls.choice(pane.item, name)?.Accessible.checked === true; }
        function sidebar(): void { side.Accessible.pressAction(); }
        function sidebarName(): string { return side.Accessible.name; }
    }
}
