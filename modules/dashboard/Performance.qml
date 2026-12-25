import qs.components
import qs.components.effects
import qs.components.misc
import qs.services
import "../../config"
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: root

    property bool active: true
    property bool _systemUsageRefHeld: false
    readonly property var systemUsageDomains: ["cpu", "memory", "storage", "gpu", "sensors"]

    readonly property int padding: Config.appearance.padding.large

    function displayTemp(temp: real): string {
        return `${Math.ceil(Config.services.useFahrenheit ? temp * 1.8 + 32 : temp)}°${Config.services.useFahrenheit ? "F" : "C"}`;
    }

    spacing: Config.appearance.spacing.large * 3

    Component.onCompleted: updateSystemUsageRef()
    Component.onDestruction: releaseSystemUsageRef()
    onActiveChanged: updateSystemUsageRef()

    function updateSystemUsageRef(): void {
        if (active && !_systemUsageRefHeld) {
            SystemUsage.addRef(systemUsageDomains);
            _systemUsageRefHeld = true;
        } else if (!active && _systemUsageRefHeld) {
            releaseSystemUsageRef();
        }
    }

    function releaseSystemUsageRef(): void {
        if (!_systemUsageRefHeld)
            return;
        SystemUsage.removeRef(systemUsageDomains);
        _systemUsageRefHeld = false;
    }

    Resource {
        Layout.alignment: Qt.AlignVCenter
        Layout.topMargin: root.padding
        Layout.bottomMargin: root.padding
        Layout.leftMargin: root.padding * 2
        animateReadings: root.active

        value1: Math.min(1, SystemUsage.gpuTemp / 90)
        value2: SystemUsage.gpuPerc
        fg1: Colours.jade ? Colours.palette.m3secondary : Colours.palette.m3primary
        fg2: Colours.jade ? Colours.palette.m3primary : Colours.palette.m3secondary

        label1: root.displayTemp(SystemUsage.gpuTemp)
        label2: `${Math.round(SystemUsage.gpuPerc * 100)}%`

        sublabel1: qsTr("GPU temp")
        sublabel2: qsTr("Usage")
    }

    Resource {
        Layout.alignment: Qt.AlignVCenter
        Layout.topMargin: root.padding
        Layout.bottomMargin: root.padding

        primary: true
        animateReadings: root.active

        value1: Math.min(1, SystemUsage.cpuTemp / 90)
        value2: SystemUsage.cpuPerc
        fg1: Colours.jade ? Colours.palette.m3secondary : Colours.palette.m3primary
        fg2: Colours.jade ? Colours.palette.m3primary : Colours.palette.m3secondary

        label1: root.displayTemp(SystemUsage.cpuTemp)
        label2: `${Math.round(SystemUsage.cpuPerc * 100)}%`

        sublabel1: qsTr("CPU temp")
        sublabel2: qsTr("Usage")
    }

    Resource {
        Layout.alignment: Qt.AlignVCenter
        Layout.topMargin: root.padding
        Layout.bottomMargin: root.padding
        Layout.rightMargin: root.padding * 3
        animateReadings: root.active

        value1: SystemUsage.memPerc
        value2: SystemUsage.storagePerc

        label1: {
            const fmt = SystemUsage.formatKib(SystemUsage.memUsed);
            return `${+fmt.value.toFixed(1)}${fmt.unit}`;
        }
        label2: {
            const fmt = SystemUsage.formatKib(SystemUsage.storageUsed);
            return `${Math.floor(fmt.value)}${fmt.unit}`;
        }

        sublabel1: qsTr("Memory")
        sublabel2: qsTr("Storage")
    }

    component Resource: Item {
        id: res

        required property real value1
        required property real value2
        required property string sublabel1
        required property string sublabel2
        required property string label1
        required property string label2
        required property bool animateReadings

        property bool primary
        readonly property real primaryMult: primary ? 1.2 : 1

        readonly property real thickness: Config.dashboard.sizes.resourceProgessThickness * primaryMult

        property color fg1: Colours.palette.m3primary
        property color fg2: Colours.palette.m3secondary
        property color bg1: Colours.palette.m3primaryContainer
        property color bg2: Colours.palette.m3secondaryContainer
        readonly property bool vfdActive: Effects.vfdEnabled && animateReadings && visible
        readonly property var vfdInk: primaryWell.item

        implicitWidth: Config.dashboard.sizes.resourceSize * primaryMult
        implicitHeight: Config.dashboard.sizes.resourceSize * primaryMult

        onValue1Changed: canvas.requestPaint()
        onValue2Changed: canvas.requestPaint()
        onFg1Changed: canvas.requestPaint()
        onFg2Changed: canvas.requestPaint()
        onBg1Changed: canvas.requestPaint()
        onBg2Changed: canvas.requestPaint()
        onVfdInkChanged: canvas.requestPaint()
        Connections {
            target: res.vfdInk
            function onUniformsChanged(): void { canvas.requestPaint(); }
        }

        Loader {
            id: primaryWell
            anchors.fill: parent
            active: res.vfdActive
            sourceComponent: VfdWell { radius: Math.min(width, height) / 2; activity: Math.max(res.value1, res.value2) }
        }

        Loader {
            id: secondaryWell
            anchors.fill: secondaryReadout
            anchors.margins: -4
            active: res.vfdActive
            sourceComponent: VfdWell { radius: 4; activity: res.value2 }
        }

        Column {
            anchors.centerIn: parent

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter

                text: res.label1
                color: res.vfdInk?.phosphorColor ?? Colours.palette.m3onSurface
                font.family: res.vfdInk ? Config.appearance.font.family.mono : Config.appearance.font.family.sans
                font.pointSize: Config.appearance.font.size.extraLarge * res.primaryMult
            }

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter

                text: res.sublabel1
                color: res.vfdInk?.dimColor ?? Colours.palette.m3onSurfaceVariant
                font.pointSize: Config.appearance.font.size.smaller * res.primaryMult
            }
        }

        Column {
            id: secondaryReadout
            anchors.horizontalCenter: parent.right
            anchors.top: parent.verticalCenter
            anchors.horizontalCenterOffset: -res.thickness / 2
            anchors.topMargin: res.thickness / 2 + Config.appearance.spacing.small

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter

                text: res.label2
                color: secondaryWell.item?.accentColor ?? Colours.palette.m3onSurface
                font.family: secondaryWell.item ? Config.appearance.font.family.mono : Config.appearance.font.family.sans
                font.pointSize: Config.appearance.font.size.smaller * res.primaryMult
            }

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter

                text: res.sublabel2
                color: secondaryWell.item?.dimColor ?? Colours.palette.m3onSurfaceVariant
                font.pointSize: Config.appearance.font.size.small * res.primaryMult
            }
        }

        Canvas {
            id: canvas

            readonly property real centerX: width / 2
            readonly property real centerY: height / 2

            readonly property real arc1Start: degToRad(45)
            readonly property real arc1End: degToRad(220)
            readonly property real arc2Start: degToRad(230)
            readonly property real arc2End: degToRad(360)

            function degToRad(deg: int): real {
                return deg * Math.PI / 180;
            }

            anchors.fill: parent

            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();

                ctx.lineWidth = res.thickness;
                ctx.lineCap = Config.appearance.rounding.scale === 0 ? "square" : "round";

                const radius = (Math.min(width, height) - ctx.lineWidth) / 2;
                const cx = centerX;
                const cy = centerY;
                const a1s = arc1Start;
                const a1e = arc1End;
                const a2s = arc2Start;
                const a2e = arc2End;

                ctx.beginPath();
                ctx.arc(cx, cy, radius, a1s, a1e, false);
                ctx.strokeStyle = res.vfdInk?.ghostColor ?? res.bg1;
                ctx.stroke();

                ctx.beginPath();
                ctx.arc(cx, cy, radius, a1s, (a1e - a1s) * res.value1 + a1s, false);
                ctx.strokeStyle = res.vfdInk?.phosphorColor ?? res.fg1;
                ctx.stroke();

                ctx.beginPath();
                ctx.arc(cx, cy, radius, a2s, a2e, false);
                ctx.strokeStyle = res.vfdInk?.ghostColor ?? res.bg2;
                ctx.stroke();

                ctx.beginPath();
                ctx.arc(cx, cy, radius, a2s, (a2e - a2s) * res.value2 + a2s, false);
                ctx.strokeStyle = res.vfdInk?.accentColor ?? res.fg2;
                ctx.stroke();
            }
        }

        Behavior on value1 {
            enabled: res.animateReadings
            Anim {}
        }

        Behavior on value2 {
            enabled: res.animateReadings
            Anim {}
        }

        Behavior on fg1 {
            CAnim {}
        }

        Behavior on fg2 {
            CAnim {}
        }

        Behavior on bg1 {
            CAnim {}
        }

        Behavior on bg2 {
            CAnim {}
        }
    }
}
