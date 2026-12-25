pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Window
import QtQuick.Controls.impl as ControlsImpl

Singleton {
    id: root

    property string osName
    property string osPrettyName
    property string osId
    property list<string> osIdLike
    property string distroLogo
    readonly property bool isDefaultLogo: !distroLogo
    readonly property string osLogo: distroLogo || `file://${Quickshell.shellDir}/assets/logo.svg`

    property string uptime
    readonly property string user: Quickshell.env("USER")
    readonly property string wm: Quickshell.env("XDG_CURRENT_DESKTOP") || Quickshell.env("XDG_SESSION_DESKTOP")
    readonly property string shell: (Quickshell.env("SHELL") || "").split("/").pop()

    // image://icon returns a checkerboard on decode failure. Resolve and check
    // the actual file with a probe parented to a window that is never shown.
    Component {
        id: logoProbe
        Window {
            property alias iconName: icon.name
            readonly property string decodedPath: icon.status === Image.Ready ? icon.source.toString() : ""

            visible: false

            ControlsImpl.IconImage {
                id: icon
                asynchronous: false
                sourceSize: Qt.size(128, 128) // The lock screen also uses this file.
            }
        }
    }

    FileView {
        id: osRelease

        path: "/etc/os-release"
        onLoaded: {
            const lines = text().split("\n");

            const fd = key => lines.find(l => l.startsWith(`${key}=`))?.split("=")[1].replace(/"/g, "") ?? "";

            root.osName = fd("NAME");
            root.osPrettyName = fd("PRETTY_NAME");
            root.osId = fd("ID");
            root.osIdLike = fd("ID_LIKE").split(" ");

            // Prefer the distro's declared logo. Only try aliases for an exact ID,
            // never a parent's branding from ID_LIKE.
            const aliases = root.osId === "nixos" ? ["nix-snowflake", "distributor-logo-nixos"]
                          : root.osId === "arch" ? ["archlinux-logo", "distributor-logo-archlinux"] : [];
            let logo = "";
            for (const name of [fd("LOGO"), ...aliases]) {
                if (!name || !Quickshell.hasThemeIcon(name))
                    continue;
                const probe = logoProbe.createObject(root, { iconName: name });
                logo = probe.decodedPath;
                probe.destroy();
                if (logo)
                    break;
            }
            root.distroLogo = logo;
        }
    }

    Timer {
        running: true
        repeat: true
        interval: 15000
        onTriggered: fileUptime.reload()
    }

    FileView {
        id: fileUptime

        path: "/proc/uptime"
        onLoaded: {
            const up = parseInt(text().split(" ")[0]);
            if (isNaN(up))
                return;

            const days = Math.floor(up / 86400);
            const hours = Math.floor((up % 86400) / 3600);
            const minutes = Math.floor((up % 3600) / 60);

            let str = "";
            if (days > 0)
                str += `${days} day${days === 1 ? "" : "s"}`;
            if (hours > 0)
                str += `${str ? ", " : ""}${hours} hour${hours === 1 ? "" : "s"}`;
            if (minutes > 0 || !str)
                str += `${str ? ", " : ""}${minutes} minute${minutes === 1 ? "" : "s"}`;
            root.uptime = str;
        }
    }
}
