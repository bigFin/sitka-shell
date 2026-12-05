import QtQuick
import QtTest

TestCase {
    id: scene
    name: "DashboardPull"
    when: windowShown
    visible: true
    width: 220; height: 260
    property var actions: []

    PullHandle {
        id: handle
        x: 10; y: 60; width: 120; height: 100
        threshold: 40
        description: "Dashboard"
        onPulled: down => scene.actions.push(down ? "down" : "up")
        onTapped: scene.actions.push("tap")
    }

    function init() {
        actions = [];
        handle.y = 60;
        handle.visible = true;
        handle.deferUpwardPull = false;
    }

    function test_footerRelease() {
        handle.deferUpwardPull = true;
        mousePress(scene, 30, 125);
        compare(actions.join(), "");
        mouseMove(scene, 30, 95); // Below threshold.
        compare(actions.join(), "");
        mouseMove(scene, 30, 80);
        compare(actions.join(), "");
        mouseMove(scene, 30, 120); // Returning inside does not unarm or tap.
        mouseRelease(scene, 30, 120);
        compare(actions.join(), "up");
        mousePress(scene, 30, 125);
        mouseMove(scene, 30, 95);
        mouseRelease(scene, 30, 95);
        compare(actions.join(), "up,tap"); // Below threshold remains a tap.
        mousePress(scene, 30, 85);
        mouseMove(scene, 30, 135);
        compare(actions.join(), "up,tap,down"); // Down still fires during motion.
        mouseRelease(scene, 30, 135);
        compare(actions.join(), "up,tap,down");
    }

    function test_cancelArmedFooter() {
        handle.deferUpwardPull = true;
        mousePress(scene, 30, 125);
        mouseMove(scene, 30, 80);
        handle.visible = false; // Lose the real MouseArea grab.
        tryCompare(handle, "pressed", false);
        mouseRelease(scene, 30, 80);
        handle.visible = true;
        mouseClick(scene, 30, 125);
        compare(actions.join(), "tap");
    }

    function test_cancelOnFooterCollapse() {
        handle.deferUpwardPull = true;
        mousePress(scene, 30, 125);
        mouseMove(scene, 30, 80);
        // e.g. Escape and a new explicit open before the original release.
        handle.deferUpwardPull = false;
        handle.deferUpwardPull = true;
        mouseRelease(scene, 30, 80);
        compare(actions.join(), "");
    }

    function test_oneActionPerGesture() {
        mousePress(scene, 30, 85);
        mouseMove(scene, 30, 113);
        mouseRelease(scene, 30, 113);
        compare(actions.join(), "tap");
        mousePress(scene, 30, 85);
        // The footer moves during reveal. Moving the item itself isn't a pull.
        handle.y += 55;
        mouseMove(scene, 30, 86);
        compare(actions.join(), "tap");
        mouseMove(scene, 30, 133);
        mouseMove(scene, 30, 165);
        mouseRelease(scene, 30, 165);
        compare(actions.join(), "tap,down");
        mousePress(scene, 30, 175);
        mouseMove(scene, 30, 128);
        mouseRelease(scene, 30, 128);
        compare(actions.join(), "tap,down,up");
    }
}
