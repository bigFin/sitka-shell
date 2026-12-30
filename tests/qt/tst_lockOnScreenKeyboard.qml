pragma ComponentBehavior: Bound

import QtQuick
import QtTest
import Quickshell.Wayland
import "modules/lock" as Lock
import "config"

Item {
    width: 2560
    height: 1920

    Component {
        id: fixture

        Item {
            property alias pam: pam
            property alias session: session
            property alias surface: surface

            WlSessionLock {
                id: session
            }

            Lock.Pam {
                id: pam

                lock: session
            }

            Lock.LockSurface {
                id: surface

                anchors.fill: parent
                lock: session
                pam: pam
                screen: QtObject {
                    property int width: surface.width || 1920
                    property int height: surface.height || 1080
                }
            }
        }
    }

    TestCase {
        id: tests

        name: "LockOnScreenKeyboard"
        when: windowShown

        property var ui
        property var keyboard
        property var input
        property var toggle

        function init() {
            ui = createTemporaryObject(fixture, parent, { width: 1920, height: 1080 });
            verify(ui);
            keyboard = findChild(ui, "lockKeyboard");
            input = findChild(ui, "lockPasswordInput");
            toggle = findChild(ui, "lockKeyboardToggle");
            verify(keyboard && input && toggle);
            tryCompare(keyboard.parent, "scale", 1);
            ui.surface.ensureInputFocus();
            tryCompare(input, "activeFocus", true);
        }

        function cleanup() {
            Config.lock.enableOnScreenKeyboard = true;
        }

        function openKeyboard() {
            verify(!keyboard.visible);
            tryVerify(() => !key(0, 0));
            click(toggle);
            tryCompare(keyboard, "visible", true);
            verify(input.activeFocus);
            tryVerify(() => key(0, 0)?.width > 0);
        }

        function key(row, col) {
            return findChild(keyboard, `lockKey-${row}-${col}`);
        }

        function click(item) {
            verify(item);
            mouseClick(item, item.width / 2, item.height / 2);
        }

        function test_pamPrintableAsciiAndPhysicalKeyboard() {
            const ascii = Array.from({length: 95}, (_, i) => String.fromCharCode(32 + i)).join("");
            verify(ui.pam.appendText("\u0000\u212aé\t🙂" + ascii + "\u007f"));
            compare(ui.pam.buffer, ascii);
            verify(!ui.pam.appendText("\u212aé\t🙂"));
            verify(!ui.pam.appendText(""));
            ui.pam.backspace();
            compare(ui.pam.buffer, ascii.slice(0, -1));
            keyClick(Qt.Key_Backspace, Qt.ControlModifier);
            compare(ui.pam.buffer, "");
            keyClick("A");
            keyClick(Qt.Key_7);
            keyClick(Qt.Key_Space);
            compare(ui.pam.buffer, "A7 ");
            keyClick(Qt.Key_Backspace);
            compare(ui.pam.buffer, "A7");
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Enter);
            compare(ui.pam.passwd.starts, 2);
        }

        function test_pointerShiftSymbolsEditingAndSubmit() {
            openKeyboard();
            click(key(1, 0)); // q
            click(key(0, 0)); // 1
            click(key(4, 2)); // Space
            click(key(3, 0)); // Shift
            compare(keyboard.shiftState, 1);
            compare(key(3, 0).label, "Shift");
            click(key(2, 0)); // A
            compare(keyboard.shiftState, 0);

            click(key(3, 0));
            click(key(3, 0)); // Caps Lock
            compare(keyboard.shiftState, 2);
            compare(key(3, 0).label, "Caps");
            click(key(3, 1)); // Z
            click(key(3, 2)); // X
            compare(keyboard.shiftState, 2);
            click(key(3, 0));
            compare(keyboard.shiftState, 0);
            click(key(3, 2)); // x

            click(key(4, 0));
            verify(keyboard.symbolsMode);
            tryVerify(() => key(2, 0).mapToItem(keyboard, 0, 0).y > keyboard.keyHeight);
            click(key(2, 0)); // backtick
            click(key(3, 0)); // backslash
            click(key(3, 5)); // double quote
            compare(ui.pam.buffer, 'q1 AZXx`\\"');
            click(key(0, 10)); // Backspace
            compare(ui.pam.buffer, 'q1 AZXx`\\');
            click(key(4, 4)); // Unlock
            click(key(2, 10)); // Enter key on symbols page
            compare(ui.pam.passwd.starts, 2);
            click(key(4, 1)); // Clear
            compare(ui.pam.buffer, "");
            click(key(4, 0)); // ABC
            verify(!keyboard.symbolsMode);
            tryVerify(() => key(4, 3).x > 0);
            click(key(4, 3)); // Hide
            verify(!keyboard.visible);
            verify(input.activeFocus);
        }

        function test_touch() {
            openKeyboard();
            const cap = key(1, 1);
            const x = cap.width / 2;
            const y = cap.height / 2;
            touchEvent(cap).press(0, cap, x, y).commit();
            touchEvent(cap).release(0, cap, x, y).commit();
            tryCompare(ui.pam, "buffer", "w");
        }

        function test_navigationAndPhysicalFallback() {
            openKeyboard();
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Enter);
            compare(ui.pam.passwd.starts, 2);
            keyClick(Qt.Key_Space);
            compare(ui.pam.buffer, " ");

            keyClick(Qt.Key_Right);
            verify(keyboard.hasSelection);
            verify(key(0, 1).selected);
            keyClick(Qt.Key_Down);
            verify(key(1, 1).selected);
            keyClick(Qt.Key_Left);
            verify(key(1, 0).selected);
            keyClick(Qt.Key_Up);
            verify(key(0, 0).selected);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Space);
            keyClick(Qt.Key_Enter);
            keyClick(Qt.Key_A); // Not consumed by OSK navigation.
            keyClick(Qt.Key_2);
            compare(ui.pam.buffer, " 111a2");
            compare(ui.pam.passwd.starts, 2);

            for (let i = 0; i < 12; i++)
                keyClick(Qt.Key_Right);
            verify(key(0, 10).selected);
            keyClick(Qt.Key_Down);
            compare(keyboard.selectedCol, 9);

            keyboard.symbolsMode = true;
            keyboard.selectedRow = 2;
            keyboard.selectedCol = 10;
            keyboard.symbolsMode = false;
            compare(keyboard.selectedCol, 9);

            keyClick(Qt.Key_Escape);
            verify(keyboard.visible);
            verify(!keyboard.hasSelection);
            keyClick(Qt.Key_Return);
            compare(ui.pam.passwd.starts, 3);
            keyClick(Qt.Key_Escape);
            verify(!keyboard.visible);
            verify(input.activeFocus);
        }

        function test_remoteCanOpenKeyboardWithoutPointer() {
            verify(!keyboard.visible);
            keyClick(Qt.Key_Down);
            verify(keyboard.visible);
            verify(key(0, 0).selected);
            keyClick(Qt.Key_Return);
            compare(ui.pam.buffer, "1");
            compare(ui.pam.passwd.starts, 0);
        }

        function test_disabledAndRecovery_data() {
            return [{tag: "active", active: true, state: ""}, {tag: "max", active: false, state: "max"}];
        }

        function test_disabledAndRecovery(data) {
            openKeyboard();
            ui.pam.buffer = "keep";
            ui.pam.passwd.active = data.active;
            ui.pam.state = data.state;
            verify(!key(0, 0).enabled);
            tryCompare(key(0, 0), "opacity", 0.45);
            click(key(0, 0));
            click(key(0, 10));
            click(key(4, 1));
            click(key(4, 4));
            keyClick(Qt.Key_Left);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_A);
            keyClick(Qt.Key_Backspace, Qt.ControlModifier);
            verify(!ui.pam.appendText("X"));
            ui.pam.backspace();
            ui.pam.backspace(true);
            ui.pam.submit();
            compare(ui.pam.buffer, "keep");
            compare(ui.pam.passwd.starts, 0);

            ui.pam.passwd.active = false;
            ui.pam.state = "fail";
            verify(key(0, 0).enabled);
            click(key(0, 0));
            compare(ui.pam.buffer, "keep1");
        }

        function populateKeyboardState() {
            keyboard.shiftState = 2;
            keyboard.symbolsMode = true;
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Right);
            verify(keyboard.hasSelection);
        }

        function verifyReset() {
            compare(keyboard.shiftState, 0);
            verify(!keyboard.symbolsMode);
            verify(!keyboard.hasSelection);
            compare(keyboard.selectedRow, 0);
            compare(keyboard.selectedCol, 0);
        }

        function test_resetOnCloseAndLockLifecycle() {
            openKeyboard();
            populateKeyboardState();
            keyboard.resetState();
            verifyReset();
            populateKeyboardState();
            click(toggle);
            verify(!keyboard.visible);
            verifyReset();

            openKeyboard();
            populateKeyboardState();
            ui.session.secure = false;
            verify(!keyboard.visible);
            verifyReset();
            openKeyboard();
            ui.session.secure = true;
            verify(!keyboard.visible);
            verifyReset();

            openKeyboard();
            populateKeyboardState();
            ui.session.unlock();
            verify(ui.surface.unlocking);
            verify(!keyboard.visible);
            verifyReset();
        }

        function test_configOptOut() {
            openKeyboard();
            populateKeyboardState();
            Config.lock.enableOnScreenKeyboard = false;
            verify(!keyboard.visible);
            verify(!toggle.visible);
            verifyReset();
            keyClick(Qt.Key_Down);
            verify(!keyboard.visible);
            keyClick(Qt.Key_A);
            compare(ui.pam.buffer, "a");
            keyClick(Qt.Key_Return);
            compare(ui.pam.passwd.starts, 1);
        }

        function test_layout_data() {
            return [
                {tag: "1080p", width: 1920, height: 1080},
                {tag: "1440p", width: 2560, height: 1440},
                {tag: "portrait", width: 1080, height: 1920}
            ];
        }

        function test_layout(data) {
            ui.width = data.width;
            ui.height = data.height;
            const content = keyboard.parent;
            const profile = findChild(ui, "lockProfilePicture");
            const message = findChild(ui, "lockPasswordMessage");
            tryCompare(content, "isPortrait", data.height > data.width);
            verify(profile.visible);
            openKeyboard();
            ui.pam.state = "fail";
            tryVerify(() => message.height > 0);
            verify(!profile.visible);
            const inputBottom = input.mapToItem(content, 0, input.height).y;
            const messageTop = message.mapToItem(content, 0, 0).y;
            const messageBottom = message.mapToItem(content, 0, message.height).y;
            verify(inputBottom <= messageTop, `input ends at ${inputBottom}, error starts at ${messageTop}`);
            verify(messageBottom < keyboard.y, `error ends at ${messageBottom}, OSK starts at ${keyboard.y}`);
            verify(keyboard.y + keyboard.height <= content.height);
            verify(Math.abs(keyboard.x + keyboard.width / 2 - content.width / 2) <= 1);
            if (content.isPortrait)
                compare(keyboard.width, content.width);
            verify(key(0, 0).height >= 44);
        }
    }
}
