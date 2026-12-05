import QtQuick
import QtTest

TestCase {
    id: testCase
    name: "TrayMenuKeyboard"
    when: windowShown
    visible: true

    QsMenuHandle { id: quit; text: "Quit" }
    QsMenuHandle { id: child; text: "Nested action" }
    QsMenuHandle { id: branch; text: "More"; items: [child] }
    QsMenuHandle { id: rootHandle; items: [quit, branch] }
    SignalSpy { id: quits; target: quit; signalName: "triggered" }
    SignalSpy { id: actions; target: child; signalName: "triggered" }
    SignalSpy { id: closes; target: testCase.menu; signalName: "dismissed" }
    Component {
        id: factory
        TrayMenu {
            trayItem: rootHandle
            keyboardNavigation: true
            Keys.onPressed: event => { event.accepted = handleKey(event.key); }
        }
    }
    property var menu: null
    function init() {
        menu = createTemporaryObject(factory, testCase);
        verify(menu);
        menu.forceActiveFocus();
        tryCompare(menu, "activeFocus", true);
        verify(waitForRendering(menu));
        quits.clear(); actions.clear(); closes.clear();
    }
    function test_rightWithoutSelection() {
        keyClick(Qt.Key_Right);
        compare([quits.count, actions.count, closes.count, menu.depth], [0, 0, 0, 1]);
    }
    function test_rightOnLeafThenEnter() {
        keyClick(Qt.Key_Down);
        keyClick(Qt.Key_Right);
        compare([quits.count, actions.count, closes.count, menu.depth], [0, 0, 0, 1]);
        keyClick(Qt.Key_Enter);
        compare([quits.count, actions.count, closes.count], [1, 0, 1]);
    }
    function test_rightOnSubmenu() {
        keyClick(Qt.Key_Down);
        keyClick(Qt.Key_Down);
        keyClick(Qt.Key_Right);
        compare(menu.depth, 2);
        compare([quits.count, actions.count, closes.count], [0, 0, 0]);
        verify(waitForRendering(menu.currentItem));
        keyClick(Qt.Key_Down);
        keyClick(Qt.Key_Return);
        compare([quits.count, actions.count, closes.count], [0, 1, 1]);
    }
}
