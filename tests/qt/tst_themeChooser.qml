import QtQuick
import QtTest
import "doubles"

TestCase {
    id: testCase
    name: "ShellThemeChooser"
    when: windowShown
    visible: true
    width: 320; height: 300
    Component { id: page; ThemeChooser { anchors.fill: parent } }
    function init() { Colours.previewOwner = null; Colours.themeOverride = ""; }
    function test_previewDoesNotOverwriteSession() {
        const chooser = createTemporaryObject(page, testCase);
        verify(chooser);
        keyClick(Qt.Key_Down);
        compare(Colours.themeName, "SunWorkstation");
        keyClick(Qt.Key_Return);
        compare(Colours.themeName, "OsakaJade"); compare(Colours.themeOverride, "");
        keyClick(Qt.Key_Escape);
        compare(Colours.themeName, "SunWorkstation"); compare(Colours.themeOverride, "");
        keyClick(Qt.Key_Space);
        compare(Colours.themeName, "OsakaJade");
        keyClick(Qt.Key_Tab); keyClick(Qt.Key_Tab); keyClick(Qt.Key_Space);
        compare(Colours.previewOwner, null); compare(Colours.themeOverride, "OsakaJade");
    }
    function test_lastCurrentFitsAfterReflow() {
        const saved = Colours.knownThemes;
        try {
            Colours.knownThemes = ["SunWorkstation", ...Array.from({length: 15}, (_, i) => "Sample" + i)];
            Colours.themeOverride = "Sample14";
            const chooser = createTemporaryObject(page, testCase);
            function currentVisible() {
                const row = chooser.focusedPreset;
                if (!row?.activeFocus || row.modelData !== "Sample14") return false;
                const viewport = row.parent.parent.parent;
                const y = row.mapToItem(viewport, 0, 0).y;
                return y >= 0 && y + row.height <= viewport.height + 1;
            }
            tryVerify(currentVisible);
            testCase.height = 205;
            tryVerify(currentVisible);
        } finally { testCase.height = 300; Colours.knownThemes = saved; }
    }
    function test_vellumPreviewFromJade() {
        Colours.themeOverride = "OsakaJade";
        const chooser = createTemporaryObject(page, testCase);
        keyClick(Qt.Key_Down); keyClick(Qt.Key_Return);
        compare(Colours.themeName, "RoseVellum");
        compare(Colours.themeOverride, "OsakaJade");
        keyClick(Qt.Key_Escape);
        compare(Colours.themeName, "OsakaJade");
    }
    function test_discardOnDestruction() {
        const chooser = page.createObject(testCase);
        keyClick(Qt.Key_Down); keyClick(Qt.Key_Return);
        compare(Colours.themeName, "OsakaJade");
        chooser.destroy();
        tryCompare(Colours, "previewOwner", null); compare(Colours.themeName, "SunWorkstation");
    }
}
