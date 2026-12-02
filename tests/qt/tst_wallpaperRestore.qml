import QtQuick
import QtTest
import Sitka

TestCase {
    name: "WallpaperRestore"

    Image {
        id: image
        width: 0
        height: 0
        sourceSize: Qt.size(1, 1)
    }

    CachingImageManager {
        id: manager
        item: image
        cacheDir: Qt.resolvedUrl(".")
    }

    function test_pathBeforeOutputGeometry() {
        manager.path = decodeURIComponent(Qt.resolvedUrl("wall.ppm").toString().slice("file://".length));
        // Wait for the hash callback to observe the unconfigured layer, not a fixed delay.
        tryCompare(image, "sourceSize", Qt.size(0, 0));
        compare(image.status, Image.Null);
        image.width = 40;
        image.height = 30;
        tryCompare(image, "status", Image.Ready);
    }
}
