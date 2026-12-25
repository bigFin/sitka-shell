pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../config"
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property Brightness.Monitor monitor
    required property var visibilities

    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left

    implicitWidth: layout.implicitWidth + Config.appearance.padding.large * 2
    implicitHeight: layout.implicitHeight + Config.appearance.padding.large * 2

    ColumnLayout {
        id: layout

        anchors.centerIn: parent
        spacing: Config.appearance.spacing.normal

        Instrument {
            objectName: "osdVolume"
            label: qsTr("Volume")
            available: !!(Audio.sink?.ready && Audio.sink?.audio)
            muted: Audio.muted
            glyph: muted ? "volume_off" : reading > 0 ? "volume_up" : "volume_mute"
            reading: Audio.volume
            onMoved: Audio.setVolume(value)
            onStepped: direction => {
                if (direction > 0)
                    Audio.incrementVolume();
                else
                    Audio.decrementVolume();
            }
        }

        WrappedLoader {
            shouldBeActive: Config.osd.enableMicrophone && (!Config.osd.enableBrightness || !root.visibilities.session)

            sourceComponent: Instrument {
                objectName: "osdMicrophone"
                label: qsTr("Microphone")
                available: !!(Audio.source?.ready && Audio.source?.audio)
                muted: Audio.sourceMuted
                glyph: muted ? "mic_off" : "mic"
                reading: Audio.sourceVolume
                onMoved: Audio.setSourceVolume(value)
                onStepped: direction => {
                    if (direction > 0)
                        Audio.incrementSourceVolume();
                    else
                        Audio.decrementSourceVolume();
                }
            }
        }

        WrappedLoader {
            shouldBeActive: Config.osd.enableBrightness

            sourceComponent: Instrument {
                objectName: "osdBrightness"
                label: qsTr("Brightness")
                available: !!root.monitor
                glyph: "light_mode"
                reading: root.monitor?.brightness ?? 0
                onMoved: root.monitor?.setBrightness(value)
                onStepped: direction => root.monitor?.setBrightness(reading + direction * 0.1)
            }
        }
    }

    component WrappedLoader: Loader {
        required property bool shouldBeActive

        Layout.preferredWidth: shouldBeActive ? Config.osd.sizes.sliderWidth : 0
        Layout.preferredHeight: shouldBeActive ? Config.osd.sizes.sliderHeight : 0
        opacity: shouldBeActive ? 1 : 0
        active: opacity > 0
        asynchronous: true
        visible: active

        Behavior on Layout.preferredHeight {
            Anim {
                easing.bezierCurve: Config.appearance.anim.curves.emphasized
            }
        }

        Behavior on opacity {
            Anim {}
        }
    }
}
