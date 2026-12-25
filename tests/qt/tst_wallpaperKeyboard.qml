import QtQuick
import QtTest
import "doubles"

TestCase {
    id: testCase
    name: "WallpaperKeyboard"
    when: windowShown
    visible: true
    width: 500
    height: 380

    Item { id: before; activeFocusOnTab: true }
    BackgroundPane { id: pane }
    Item { id: after; activeFocusOnTab: true }

    readonly property string wallpaperPrefix: `${Config.launcher.actionPrefix}wallpaper `
    readonly property var wallpaperPaths: ["forest wallpaper", "coast wallpaper", "desert wallpaper"]

    QtObject {
        id: launcherState
        property bool launcher: false
        property bool session: false
        readonly property string keyboardOwner: launcher ? "launcher" : ""
    }

    // LauncherSearch runs the shipped TextField and key handlers. The isolated
    // runner supplies a list stand-in instead of the Quickshell ContentList.
    LauncherSearch {
        id: launcherSearch
        y: 210
        visible: launcherState.launcher
        visibilities: launcherState

        property QtObject listStandIn
        Component.onCompleted: listStandIn = data.find(item => item.showWallpapers !== undefined)

        Binding {
            target: launcherSearch.listStandIn
            property: "showWallpapers"
            value: launcherSearch.field.text.startsWith(testCase.wallpaperPrefix)
        }
        Binding {
            target: launcherSearch.listStandIn
            property: "currentList"
            value: launcherSearch.listStandIn?.showWallpapers ? carousel : appList
        }
    }

    ListView {
        id: appList
        visible: false
        model: 2
        currentIndex: 0
        delegate: Item { width: 80; height: 80 }
    }

    PathView {
        id: carousel
        y: 110
        width: 360
        height: 80
        visible: launcherSearch.visible && (launcherSearch.listStandIn?.showWallpapers ?? false)

        readonly property string filterQuery: launcherSearch.field.text.slice(testCase.wallpaperPrefix.length)
        property string previewPath
        readonly property string displayedWallpaper: previewPath || Wallpapers.last

        model: testCase.wallpaperPaths.map(path => ({path}))
        delegate: Item { required property var modelData; width: 80; height: 80 }
        preferredHighlightBegin: 0.5
        preferredHighlightEnd: 0.5
        highlightRangeMode: PathView.StrictlyEnforceRange
        snapMode: PathView.SnapToItem
        path: Path {
            startX: 0; startY: carousel.height / 2
            PathLine { x: carousel.width; y: carousel.height / 2 }
        }

        onCurrentItemChanged: {
            if (launcherState.launcher && currentItem)
                previewPath = currentItem.modelData.path;
        }
        function stopPreview() { previewPath = ""; }
    }

    function init() {
        Wallpapers.calls = 0;
        Wallpapers.last = "";
        carousel.currentIndex = 0;
        carousel.stopPreview();
    }

    function cleanup() {
        launcherState.launcher = false;
    }

    function openWallpaperLauncher() {
        Wallpapers.last = wallpaperPaths[0];
        launcherState.launcher = true;
        launcherSearch.field.text = wallpaperPrefix;
        tryVerify(() => launcherSearch.field.activeFocus);
        tryCompare(carousel, "count", wallpaperPaths.length);
        compare(carousel.displayedWallpaper, wallpaperPaths[0]);
    }

    function compareCenteredWallpaper(index) {
        tryVerify(() => carousel.currentItem?.modelData.path === wallpaperPaths[index], 1000, "arrow selects the expected wallpaper");
        tryVerify(() => Math.abs(carousel.currentItem.x + carousel.currentItem.width / 2 - carousel.width / 2) < 1, 1000, "selection centers on the carousel");
        compare(carousel.displayedWallpaper, wallpaperPaths[index]);
    }

    function test_launcherBrowseAndApply_data() {
        return [{tag: "return", key: Qt.Key_Return}, {tag: "enter", key: Qt.Key_Enter}];
    }

    function test_launcherBrowseAndApply(data) {
        openWallpaperLauncher();
        const end = wallpaperPrefix.length;
        launcherSearch.field.cursorPosition = end;
        keyClick(Qt.Key_Right);
        compareCenteredWallpaper(1);
        keyClick(Qt.Key_Left);
        compareCenteredWallpaper(0);
        keyClick(Qt.Key_Left);
        compareCenteredWallpaper(2);
        compare(launcherSearch.field.cursorPosition, end);
        compare(Wallpapers.last, wallpaperPaths[0]);
        compare(Wallpapers.calls, 0);

        keyClick(data.key);
        compare(Wallpapers.last, wallpaperPaths[2]);
        compare(Wallpapers.calls, 1);
        compare(launcherState.launcher, false);
        compare(carousel.previewPath, "");
        compare(carousel.displayedWallpaper, wallpaperPaths[2]);
    }

    function test_launcherEscapeRestores() {
        openWallpaperLauncher();
        keyClick(Qt.Key_Right);
        compareCenteredWallpaper(1);
        keyClick(Qt.Key_Escape);
        compare(launcherState.launcher, false);
        compare(launcherSearch.field.text, "");
        compare(carousel.previewPath, "");
        compare(carousel.displayedWallpaper, wallpaperPaths[0]);
        compare(Wallpapers.calls, 0);
    }

    function test_launcherFilteredCursorEditing() {
        openWallpaperLauncher();
        const field = launcherSearch.field;
        field.text += "wallpaper";
        const cursor = wallpaperPrefix.length + 2;
        field.cursorPosition = cursor;
        keyClick(Qt.Key_Left);
        compare(field.cursorPosition, cursor - 1);
        compare(carousel.currentIndex, 0);
        keyClick(Qt.Key_Right);
        compare(field.cursorPosition, cursor);
        compare(carousel.currentIndex, 0);
        compare(Wallpapers.calls, 0);

        field.text = wallpaperPrefix;
        keyClick(Qt.Key_Right);
        compareCenteredWallpaper(1);
    }

    function test_launcherAppCursorEditing() {
        launcherState.launcher = true;
        const field = launcherSearch.field;
        tryVerify(() => field.activeFocus);
        field.text = "editor";
        field.cursorPosition = 3;
        keyClick(Qt.Key_Left);
        compare(field.cursorPosition, 2);
        compare(appList.currentIndex, 0);
        keyClick(Qt.Key_Right);
        compare(field.cursorPosition, 3);
        compare(appList.currentIndex, 0);
    }

    function focusedTile(entry) {
        const item = testCase.Window.window.activeFocusItem;
        compare(item.Accessible.role, Accessible.Button);
        verify(item.Accessible.name.includes(entry.relativePath), "focus names the wallpaper");
        const top = item.mapToItem(pane, 0, 0).y;
        verify(top >= 0 && top + item.height <= pane.height, "focused tile is visible without scrolling by hand");
        tryVerify(() => {
            const image = grabImage(pane);
            const x = Math.floor(item.mapToItem(pane, item.width / 2, 0).x);
            return image.pixel(x, top + 3).toString() === "#000000" && image.pixel(x, top + 5).toString() === "#ffffff";
        }, 1000, "a two-tone focus ring is painted over the thumbnail");
        return item;
    }

    function test_traverseAndSelect() {
        testCase.Window.window.width = width;
        testCase.Window.window.height = height;
        const first = pane.defaultWallpapersModel.entries[0];
        const second = Wallpapers.list[0];
        before.forceActiveFocus();
        keyClick(Qt.Key_Tab);
        const modeFocus = () => testCase.Window.window.activeFocusItem;
        compare(modeFocus().Accessible.name, "Papertoy: Off");
        const off = modeFocus();
        verify(modeFocus().Accessible.checked);
        keyClick(Qt.Key_Tab);
        compare(modeFocus().Accessible.name, "Papertoy: On");
        compare(Papertoy.mode, "off"); // traversal is not a choice
        keyClick(Qt.Key_Return);
        compare(Papertoy.mode, "on");
        keyClick(Qt.Key_Tab);
        compare(modeFocus().Accessible.name, "Papertoy: Auto");
        keyClick(Qt.Key_Space);
        compare(Papertoy.mode, "auto");
        verify(modeFocus().Accessible.checked);
        const auto = modeFocus();
        mouseClick(off);
        compare(Papertoy.mode, "off");
        auto.Accessible.pressAction();
        compare(Papertoy.mode, "auto");
        auto.forceActiveFocus();
        keyClick(Qt.Key_Tab);
        const defaultTile = focusedTile(first);
        compare(Wallpapers.calls, 0);
        keyClick(Qt.Key_Return);
        compare(Wallpapers.last, first.path);
        compare(Wallpapers.calls, 1);
        keyClick(Qt.Key_Tab);
        const userTile = focusedTile(second);
        compare(Wallpapers.calls, 1);
        keyClick(Qt.Key_Space);
        compare(Wallpapers.last, second.path);
        compare(Wallpapers.calls, 2);
        keyClick(Qt.Key_Tab);
        verify(after.activeFocus);
        keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
        verify(userTile.activeFocus);
        keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
        verify(defaultTile.activeFocus);
        defaultTile.Accessible.pressAction();
        compare(Wallpapers.last, first.path);
        compare(Wallpapers.calls, 3);
        for (let i = 0; i < 3; i++) keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
        keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
        verify(before.activeFocus);
        for (let i = 0; i < 3; i++) keyClick(Qt.Key_Tab);
        keyClick(Qt.Key_Tab);
        keyClick(Qt.Key_Tab);
        keyClick(Qt.Key_Enter);
        compare(Wallpapers.last, second.path);
        compare(Wallpapers.calls, 4);
        keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
        mouseClick(defaultTile);
        compare(Wallpapers.last, first.path);
        compare(Wallpapers.calls, 5);
    }
}
