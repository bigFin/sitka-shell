# Dashboard keyboard controls

When the dashboard is opened explicitly (for example, with its configured
shortcut), focus moves to its wrapper. While that wrapper owns focus, press
**Space** or **Enter** to expand/collapse it. Holding a key does not repeatedly
toggle it. **Escape** closes and collapses the dashboard, including when an
unhandled Escape comes from a child control.

Use **Tab** to reach controls and the tab buttons' normal arrow/Space behavior
to select Dashboard, Media, Performance, Niri, or Usage. A focused tab receives
a stronger highlight. Enter/Space in a child control does not toggle the
whole dashboard. Mouse click, hover, and wheel selection remain available.

The quota meter and `sitka-ipc call drawers toggle quota` go directly to the
same expanded Usage tab. The IPC name remains available even when the meter
does not fit. These explicit requests stay open on pointer leave. Repeat the
request on Usage to close it (a pinned view is promoted first). Page Up/Down
scroll through the provider reports; Refresh requests a new reading.

Hover previews and brief dashboard flashes caused by window-focus changes are
passive: they do not request compositor keyboard focus. An explicit shortcut or
header click acquires it; a shortcut promotes an existing preview instead of
closing it. A dashboard opened by shortcut stays open on pointer leave; on the
top layout, click outside or use Escape to dismiss it. A top-bar grip or header
click instead opens a pointer session: leaving the header, grip and dashboard
retracts it unless you select the middle dot in the lower-right controls,
**Keep dashboard open**. Pinning releases the keyboard to the app without
closing the dashboard. The pin returns on the same output after a reconnect
within the current shell session, without taking keyboard focus. Toggle the
pin dot to resume pointer dismissal, or click the grip to close the pinned
panel. A passive focus flash is never a pin.

Only one monitor owns drawer keyboard input at a time. Explicitly opening a
drawer on another monitor releases the old monitor's keyboard ownership without
closing its visible content. Hover alone cannot reclaim that ownership.

The compact dashboard uses an em dash for unavailable readings and labels stale
last-good data instead of presenting it as current. Actual zero remains zero.
Audio reports muted/unavailable separately. Set `dashboard.showUtc` to `true`
to add UTC beside the local clock; it defaults to `false`.

Media position updates and procedural/image decorations pause when their pane is
inactive, then resume without unloading the persistent pane. This does not stop
all media/audio services or establish whole-shell CPU/GPU savings.

## Compositor regression check

With Python 3, `sway` and `swaymsg` (tested on Sway 1.12 / wlroots 0.20.2),
`grim`, and `wtype` on `PATH`, run:

```sh
nix develop -c python3 tests/dashboard-outputs.py --evidence /tmp/sitka-dashboard-outputs
```

Choose a new evidence directory each time. The test starts its own headless
Sway, app windows, and Sitka drawers with a private home and Wayland socket.
It supplies Niri-shaped focus events to Sitka on that test compositor; Sway
itself delivers the keys and clicks. The test runs both left/right output
orders and checks which output actually paints the passive peek, whether the
app keeps its keyboard, and whether Space/Return, pin, Escape, outside clicks,
and the dashboard X reach the intended surface. It checks cross-output focus
handoff, saved bar and dashboard pin state across output disable/enable, map
sizes after each cycle, and placement after a virtual power off/on.

This does not replace testing native Niri with two physical outputs, USB-C or
HDMI unplug/replug, or hardware DPMS. For that check, change the active app on
each output and verify the passive peek does not interrupt typing. Open a
drawer on each output in turn and verify input follows the latest request.
Pin a dashboard, disconnect and reconnect its output, and check that the pin
returns to that output without taking keyboard focus.
