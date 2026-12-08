pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import QtQuick
import qs.modules
import qs.modules.drawers
import qs.services

ShellRoot {
    id: root
    Drawers {}
    Shortcuts {}

    function controls(item: Item, points: var): void {
        const label = item.label || item.description || "";
        if (label && item.visible && item.enabled && item.width > 0 && item.height > 0) {
            const p = item.mapToItem(null, item.width / 2, item.height / 2);
            points[label] = [Math.round(p.x), Math.round(p.y)];
        }
        for (const child of item.children)
            controls(child, points);
    }

    function named(item: Item, name: string): Item {
        if (!item || item.objectName === name) return item;
        for (const child of item.children) {
            const found = named(child, name);
            if (found) return found;
        }
        return null;
    }

    IpcHandler {
        target: "fixture"

        function read(): string {
            const data = { screens: [...Visibilities.screens.keys()], bars: Visibilities.bars.size,
                pins: [...Visibilities.dashboardPins], savedBarPins: Visibilities.barPinnedByScreen,
                savedBarOpen: Visibilities.barOpenByScreen,
                focused: WMService.focusedMonitorName, outputs: {} };
            for (const panel of DrawerStats.dashboards.keys()) {
                if (!panel || !panel.screen) continue;
                const points = {};
                const surface = panel.Window.window;
                if (surface) root.controls(surface.contentItem, points);
                const pos = panel.mapToItem(null, 0, 0);
                const key = root.named(surface?.contentItem ?? null, "settingsKey");
                const settings = root.named(surface?.contentItem ?? null, "quickSettingsDrawer");
                const brightness = root.named(settings, "quickSettingsBrightness");
                const k = key?.mapToItem(null, key.width / 2, key.height / 2);
                const s = settings?.mapToItem(null, settings.width, 0);
                data.outputs[panel.screen.name] = {
                    flash: panel.isvisible, open: panel.visibilities.dashboard, expanded: panel.expanded,
                    pinned: panel.pinned, owner: panel.visibilities.keyboardOwner, height: panel.height,
                    settled: panel.expanded && Math.abs(panel.height - panel.children.find(child => child.item?.expanded)?.item.implicitHeight) < 1,
                    x: pos.x, y: pos.y, width: panel.width, points,
                    barPinned: panel.visibilities.barPinned, barOpen: panel.visibilities.bar,
                    settingsOpen: panel.visibilities.utilities, settingsHeight: settings?.height ?? 0,
                    settingsBrightnessVisible: brightness?.visible ?? false,
                    settingsEntry: key?.visible && k ? [Math.round(k.x), Math.round(k.y)] : [],
                    settingsEntryWidth: key?.visible ? key.width : 0,
                    settingsEntryHeight: key?.visible ? key.height : 0,
                    settingsRight: s?.x ?? 0, settingsTop: s?.y ?? 0,
                    settingsEntryRight: k ? k.x + key.width / 2 : 0
                };
            }
            return JSON.stringify(data);
        }

        function setBar(output: string, pinned: bool, open: bool): void {
            const v = Visibilities.getForScreen(output);
            v.barPinned = pinned;
            v.bar = open;
        }

        function event(json: string): void { Niri.handleNiriEvent(JSON.parse(json)); }
    }
}
