pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    property string outputName
    property bool active
    readonly property bool available: backlight.output !== "" && backlight.sample !== null
    readonly property real level: available ? backlight.sample.actual / backlight.sample.maximum : NaN
    readonly property bool writeFailed: backlight.output !== "" && backlight.failed

    function requestLevel(value: real): void {
        if (!available || !Number.isFinite(value))
            return;
        backlight.pending = Math.max(0.05, Math.min(1, value));
        // Start one window, not a debounce that can starve a continuous drag.
        if (!settle.running)
            settle.start();
    }

    function adjustLevel(delta: real): void {
        if (!available || !Number.isFinite(delta))
            return;
        const base = !isNaN(backlight.pending) ? backlight.pending : !isNaN(backlight.inFlight) ? backlight.inFlight : level;
        requestLevel(base + delta);
    }

    QtObject {
        id: backlight

        readonly property string output: {
            if (!root.active || !internal(root.outputName))
                return "";
            const panels = Quickshell.screens.filter(screen => internal(screen.name));
            return panels.length === 1 && panels[0].name === root.outputName ? root.outputName : "";
        }

        property var sample: null
        property bool failed: false
        property real pending: NaN
        property real inFlight: NaN
        property int generation: 0
        property int operationGeneration: -1
        property bool timedOut: false

        // Use only the kernel's backlight class (not LEDs or brightnessctl's
        // default device). Resolve and pin the device directory before opening
        // its attributes. Arguments are data, never part of the shell program.
        // Direct sysfs access only: a logind-only machine stays unavailable.
        readonly property string probe: `
            shopt -s nullglob dotglob
            valid_uint() { [[ $1 =~ ^(0|[1-9][0-9]{0,9})$ ]] && (( $1 <= 2147483647 )); }
            read_actual() {
                IFS= read -r actual < actual_brightness && valid_uint "$actual" && (( actual <= maximum ));
            }
            usable() {
                local name=\${1##*/}
                cd -P -- "$1" || return 1
                if [[ $PWD =~ /card[0-9]+-([^/]+)(/|$) ]]; then
                    [[ \${BASH_REMATCH[1]} == "$2" ]] || return 1
                else
                    # Only known laptop drivers may lack a DRM connector in
                    # their path: ACPI Video, Intel/AMD panels, NVIDIA's EC
                    # and Apple panel backlight. No generic or DDC fallback.
                    [[ $name =~ ^(acpi_video[0-9]+|intel_backlight|amdgpu_bl[0-9]+|nvidia_wmi_ec_backlight|apple_backlight)$ ]] || return 1
                fi
                [[ -f brightness && -w brightness && -f max_brightness && -f actual_brightness ]] || return 1
                IFS= read -r maximum < max_brightness && valid_uint "$maximum" && (( maximum > 0 )) && read_actual
            }

            selected=
            for entry in "$1"/*; do
                if ( usable "$entry" "$2" ); then
                    [[ -z $selected ]] || exit 1
                    selected=$entry
                fi
            done
            [[ -n $selected ]] && usable "$selected" "$2" || exit 1
            identity=$(stat -Lc '%d:%i' -- .) || exit 1

            result=read
            if [[ -n $3 ]]; then
                # Recheck discovery immediately before each write; never apply
                # a queued request to a different device or brightness range.
                [[ $PWD == "$3" && $identity == "$4" && $maximum == "$5" ]] || exit 1
                valid_uint "$6" && (( $6 >= (maximum + 19) / 20 && $6 <= maximum )) || exit 1
                if printf '%s\\n' "$6" > brightness; then result=ok; else result=rejected; fi
                read_actual || exit 1
            fi
            printf '%s\\n%s %s %s %s\\n' "$PWD" "$identity" "$maximum" "$actual" "$result"
        `

        function internal(name: string): bool {
            return /^(?:eDP|LVDS|DSI)-[0-9]+$/.test(name);
        }

        onOutputChanged: {
            ++generation;
            sample = null;
            failed = false;
            pending = NaN;
            inFlight = NaN;
            settle.stop();
            if (operationGeneration !== -1)
                operation.running = false;
        }

        function pump(): void {
            if (output === "" || operationGeneration !== -1 || operation.running || settle.running)
                return;

            inFlight = sample !== null ? pending : NaN;
            const args = ["bash", "--noprofile", "--norc", "-c", probe, "sitka-backlight", "/sys/class/backlight", output];
            if (!isNaN(inFlight)) {
                const maximum = sample.maximum;
                const target = Math.max(Math.ceil(maximum / 20), Math.round(inFlight * maximum));
                args.push(sample.path, sample.identity, String(maximum), String(target));
            }
            pending = NaN;
            timedOut = false;
            operationGeneration = generation;
            deadline.restart();
            operation.exec(args);
        }

        function finish(success: bool, text: string): void {
            if (operationGeneration === -1)
                return;
            const current = operationGeneration === generation && output !== "";
            const writing = !isNaN(inFlight);
            inFlight = NaN;
            operationGeneration = -1;
            deadline.stop();
            // Close or an output change invalidated this operation. The next
            // active poll performs a fresh probe, never replays the old write.
            if (!current)
                return;

            const match = success && !timedOut && /^(\/[^\r\n]+)\n([0-9]+:[0-9]+) ([0-9]+) ([0-9]+) (read|ok|rejected)\n$/.exec(text);
            const maximum = match ? Number(match[3]) : 0;
            const actual = match ? Number(match[4]) : NaN;
            if (!match || maximum <= 0 || maximum > 2147483647 || actual > maximum || (match[5] !== "read") !== writing) {
                if (writing || (!isNaN(pending) && sample !== null))
                    failed = true;
                pending = NaN;
                settle.stop();
                sample = null;
                return;
            }

            if (writing) {
                failed = match[5] === "rejected";
                if (failed) {
                    pending = NaN;
                    settle.stop();
                }
            } else if (sample !== null && (sample.path !== match[1] || sample.identity !== match[2] || sample.maximum !== maximum)) {
                // Don't send a request made for the previous sample to a replacement.
                pending = NaN;
                settle.stop();
            }
            sample = {
                path: match[1],
                identity: match[2],
                maximum,
                actual
            };

            if (!isNaN(pending) && !settle.running)
                settle.start();
        }
    }

    Timer {
        running: backlight.output !== ""
        interval: 600
        repeat: true
        triggeredOnStart: true
        onTriggered: backlight.pump()
    }

    Timer {
        id: settle
        interval: 120
        onTriggered: backlight.pump()
    }

    Timer {
        id: deadline
        interval: 1500
        onTriggered: {
            backlight.timedOut = true;
            // Keep the operation slot occupied until the process is reaped.
            if (operation.processId > 0)
                operation.signal(9);
            else if (operation.running)
                operation.running = false;
            else
                backlight.finish(false, "");
        }
    }

    Process {
        id: operation
        environment: ({
                BASH_ENV: ""
            })
        stdout: StdioCollector {
            id: collector
        }
        onExited: (code, status) => backlight.finish(code === 0 && status === 0, collector.text)
        // Quickshell does not emit exited if the executable failed to start.
        onRunningChanged: if (!running)
            backlight.finish(false, "")
    }
}
