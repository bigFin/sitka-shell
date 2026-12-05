import QtQuick
import QtTest
import "."

TestCase {
    id: testCase
    name: "TrayAccess"
    when: windowShown
    visible: true
    width: 900
    height: 32

    QtObject {
        id: drawers
        property bool launcher: false
        property bool trayOverflow: false
        readonly property string keyboardOwner: trayOverflow ? "trayOverflow" : ""
        function setDrawer(name, open, intent) {
            testCase.compare(name, "trayOverflow");
            testCase.compare(intent, "explicit");
            trayOverflow = open;
        }
    }
    Component { id: bar; TopBar { width: 900; height: 32; screen: ({name:"fixture"}); visibilities: drawers } }
    Component { id: notifier; TestNotifier {} }

    function test_listRoutes() {
        const panel = createTemporaryObject(bar, testCase);
        const apps = ["Hex", "Hokum", "Network", "Bluetooth"].map(title => createTemporaryObject(notifier, testCase, {title}));
        const chevron = findChild(panel, "trayKey");
        try {
            Config.bar.showTrayOverflow = true;
            panel.toggleTrayList(false);
            verify(!panel.trayAvailable && !drawers.trayOverflow);
            SystemTray.items.values = apps;
            compare(panel.hiddenTrayItems.length, 0);
            verify(!drawers.trayOverflow);
            panel.toggleTrayList(false);
            verify(drawers.trayOverflow);
            compare(panel.trayListItems, apps);

            for (let w = 420; w > 150 && !chevron.visible; w -= 10) panel.width = w;
            verify(chevron.visible && panel.hiddenTrayItems.length < apps.length);
            compare(panel.trayListItems, apps);
            chevron.Accessible.pressAction();
            verify(chevron.selected && drawers.trayOverflow);
            compare(panel.trayListItems, panel.hiddenTrayItems);
            panel.toggleTrayList(false);
            verify(!chevron.selected && drawers.trayOverflow);
            compare(panel.trayListItems, apps);
            panel.toggleTrayList(false);
            verify(!drawers.trayOverflow);

            panel.width = 150;
            verify(!chevron.visible && panel.trayAvailable);
            panel.toggleTrayList(false);
            verify(drawers.trayOverflow);
            compare(panel.trayListItems, apps);
            panel.toggleTrayList(false);
            Config.bar.showTrayOverflow = false;
            panel.toggleTrayList(false);
            verify(!panel.trayAvailable && !drawers.trayOverflow);
        } finally {
            Config.bar.showTrayOverflow = false;
            SystemTray.items.values = [];
        }
    }
}
