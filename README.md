# Sitka Shell

Sitka Shell is a Niri-first desktop shell built with
[Quickshell](https://github.com/quickshell/quickshell).

![Osaka Jade’s translucent top bar above a glowing blue jellyfish floating among misty conifers](docs/images/osaka-jade-desktop.webp)

The [Osaka Jade Transparent preset](config/presets/osaka-jade-transparent.json)
puts the bar at the top. Below, the launcher finds the demo app **Field Notes**
without covering the jellyfish.

![Sitka’s launcher showing Field Notes at the bottom of the Gemmarium desktop](docs/images/osaka-jade-launcher.webp)

Both shots pair Sitka with [RunePaper](#animated-wallpapers-with-runepaper).
The **Gemmarium Turbulent** wallpaper layers a slower, 48-step adaptation of
[Jaenam’s *Gemmarium*](https://x.com/Jaenam97/status/1994387530024718563)
([CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)) over
[*Misty conifer forest landscape* on Magnific](https://www.magnific.com/free-photo/misty-conifer-forest-landscape_427022712.htm).

Compare the Usage drawer in [Osaka Jade](docs/images/osaka-jade-usage.webp)
and [Rose Vellum](#themes-and-transparency). Both show sample readings over
the same forest without the shader.

## Features

- Left or top bar with workspaces, tray, coding-agent quotas, status, clock, and configurable entries
- Launcher with application, command, calculator, and wallpaper search
- Dashboard, control center, notifications, OSDs, session menu, and lock screen
- Niri window/workspace models with measured state and polling diagnostics
- Wallpaper browsing, audio visualization, and optional shader effects
- JSON configuration and a Home Manager module

## Status

Sitka Shell is an experimental personal shell rather than a polished desktop
distribution. Niri is the primary target. Some Hyprland paths remain, but they
are best-effort and are not kept at feature parity.

See [TODO.md](TODO.md) for the current maintenance roadmap.

## Install

### Nix

Run the current package directly:

```sh
nix run github:bigFin/sitka-shell
```

On non-NixOS systems, use the `arch` output so the application is wrapped with
`nixGL`:

```sh
nix run github:bigFin/sitka-shell#arch --impure
```

### Home Manager

Add the flake and import its module in your Home Manager configuration:

```nix
{
  inputs.sitka-shell.url = "github:bigFin/sitka-shell";

  # In the relevant Home Manager module:
  imports = [inputs.sitka-shell.homeManagerModules.default];

  programs.sitka = {
    enable = true;
    settings = {
      general.theme = "EverforestDark";
      bar.revealMode = "corner";
    };
  };
}
```

The module installs the shell, writes `~/.config/sitka/shell.json`, and can run
Sitka Shell as a user service. The service restarts when a rebuild changes the
package path; do not also launch `sitka-shell` from the compositor startup
configuration.

### Animated wallpapers with RunePaper

[RunePaper](https://github.com/bigFin/runepaper) is an optional Wayland app for
previewing and applying animated wallpapers. To try it with Sitka:

1. In Sitka’s **Control Center → Background**, set **Shader Background (Papertoy)**
   to **Off** so only RunePaper starts a wallpaper renderer.
2. Run `nix run github:bigFin/runepaper` in your Wayland session.
3. Select the bundled **Tidelines** shader and click **Apply wallpaper**.
   You can preview other shaders without changing your desktop.

For a permanent installation, see [RunePaper’s Home Manager setup](https://github.com/bigFin/runepaper#home-manager).

## Development

Clone the repository and enter the development shell:

```sh
git clone https://github.com/bigFin/sitka-shell.git
cd sitka-shell
nix develop
```

Run the current checkout instead of the packaged source:

```sh
qs -p .
```

Run the dependency-free regression tests (including required configuration files):

```sh
node --test tests/*.test.mjs
```

Build the package before submitting changes:

```sh
nix build .#sitka-shell
```

## Configuration

Runtime configuration belongs outside the repository:

```text
~/.config/sitka/shell.json
```

Start from the annotated example:

```sh
mkdir -p ~/.config/sitka
sed '/^[[:space:]]*\/\//d' config/shell.json.example > ~/.config/sitka/shell.json
```

Workspace labels support `"symbol"` (the default), `"number"`, `"name"`, and
`"both"` through `bar.workspaces.displayMode`. Names come from the active
window-manager backend and fall back to the workspace number when unavailable.

For the horizontal bar, set `bar.layout` to `"top"`. Enable readings independently
with `bar.telemetry.showCpu`, `bar.telemetry.showMemory`, or `bar.telemetry.showBattery`
(all default to `false`). A dash means no reading; `stale` marks a previous CPU
or RAM sample. Dots inside the battery show its charge; they use warning ink
at 20% or below while discharging on battery power. A plug at the terminal
means AC power is connected, even when the battery is full or charging is paused.
The label gives the percentage and, when available, watts flowing in
(`+`) or out (`−`). Without a usable rate or room for it, the label shows the
state instead, e.g. `73% drain` or `100% full`. It uses UPower updates,
not a bar timer, and disappears when no system battery is present. The clock
and workspace buttons take priority; hidden readings do not request samples.

Two optional keys use the space left after the readings. `bar.showQuickSettings`
adds a gear to the right of the date and time. The drawer opens directly below
it, and the legacy bottom-right hotspot is hidden while the gear fits.
The volume rail sits above five rows that share one details area: Wi-Fi,
Bluetooth, Output, Theme, and More.
An internal laptop display gets a brightness rail when Sitka can confirm that
its Linux backlight is readable and writable. The rail does not change external
displays or the wallpaper.
More holds the extra toggles, Pomodoro, and app dock.

`bar.showTrayOverflow` shows **Tray** only when apps have registered items.
Click an item for its default action (or menu for menu-only items), right-click
for its menu, or middle-click for its secondary action. Escape dismisses the
drawer and returns keyboard input to your app. Both keys default off.

`bar.telemetry.showCodexWeekly` and `bar.telemetry.showClaudeWeekly` each show
the percentage **left** in that provider’s weekly quota. Both default to `false`
and respect `services.agentUsage.showCodex` and `services.agentUsage.showClaude`
respectively (Claude also defaults off there). The dials share the dashboard’s
usage service. Dots and needle show the remaining balance; warning ink marks
10% left or less. A needle at the start means 0% left; a dash without a needle
means unavailable. When it fits, the caption includes the reported reset: a
local short date for Codex or Claude’s own reset text. Hover or use the
accessible name for the full detail when the caption shrinks. Reset details
yield before either dial, and Claude yields before Codex on narrow bars.

In **Control Center → Background**, choose **Off**, **On**, or **Auto** for
Papertoy. Auto runs the shader on confirmed AC power, including at full charge;
it stops on battery or when UPower is unavailable. On and Off ignore power.
Select a shader or set `services.papertoy.shaderPath`. Your choice defaults to
Off and is saved in `$XDG_STATE_HOME/sitka/papertoy/mode.txt` (state home
defaults to `~/.local/state`), without rewriting your declarative config.

To show the **Toy** shortcut, enable the `papertoy` item in `bar.entries`.
The two bars toggle the same wallpaper choice between explicit On and Off.
In Auto the top key reads **Auto** (sidebar: **A**); pressing it chooses the
opposite of what Auto currently requests. Hiding the key does not change the
mode. Game Mode, lock, screensaver and monitor sleep can override the renderer
temporarily without changing the saved choice.

With all drawers closed, the bar leaves keyboard focus in your app. To toggle
Papertoy from the keyboard, add this optional shortcut to the `binds` block
in your Niri config (choose an unused chord). It uses the packaged `sitka-ipc`
command and works even when the Toy button is hidden:

```kdl
Super+Shift+P repeat=false { spawn "sitka-ipc" "call" "papertoy" "toggle"; }
```

To hide the line around the screen, merge `"border": { "showStroke": false }`
into your `shell.json`. Set `showStroke` to `true` to restore it (the default).
Saving the file updates the running shell without a restart. This hides only
that line: the bar and HUD still curve into the edge, and their spacing and
input areas stay the same.

The repository intentionally ignores `config/shell.json` and
`config/shell.json.backup` so local preferences do not become source files.

Useful environment overrides:

| Variable | Purpose |
| --- | --- |
| `SITKA_CONFIG_DIR` | Override the configuration directory |
| `SITKA_WALLPAPERS_DIR` | Override the wallpaper directory |
| `SITKA_LIB_DIR` | Locate Sitka helper libraries |

### Themes and transparency

Built-in themes are `EverforestDark`, `EverforestLight`, `RosePine`, `HighTest`,
`Observatory`, `SunWorkstation`, `SunGraphite`, `LichenSlate`, `IrisInk`, and
the two transparent finishes, `OsakaJade` and `RoseVellum`. [Observatory](docs/observatory.md)
pairs warm instrument colors with an original static orbital-chart wallpaper.

**A light and dark pair:** [Rose Vellum Transparent](config/presets/rose-vellum-transparent.json)
uses warm paper, near-black ink, and dusty rose for selection. [Osaka Jade
Transparent](config/presets/osaka-jade-transparent.json) uses green-black glass.

![Rose Vellum’s translucent paper top bar and open Usage drawer, with segmented Codex and Claude sample balances over the same forest](docs/images/rose-vellum-usage.webp)

With either preset in place, open **Quick Settings**, select the current theme
name, and preview the other finish. **Keep for session** switches the palette
without changing your wallpaper, bar layout, or saved default; **Cancel**
restores the previous finish. To keep a choice across restarts, set
`general.theme` in your `shell.json`.

### Living Glass and VFD instruments (experimental)

![Sitka Control Center Effects pane previewing Jade Tint Living Glass and Noritake Cyan VFD over misty conifers](docs/images/living-glass-effects.webp)

In **Control Center → Effects**, try **Jade Tint** or **Deeper Jade** on the
top bar and attached Quick Settings drawer. Compare **Desktop** and **Bright**
before adjusting opacity, frost, refraction, and edge light under **Advanced**.
If the desktop image is unavailable, the preview labels its sample background.

With Osaka Jade or Rose Vellum and the top bar, open the launcher or Dashboard
to see the same material. The brief Dashboard peek keeps its original finish.
Glass also covers notifications, audio and tray popovers, and the outer case
of the volume and brightness controls.

**VFD Instruments** gives the clock, load readings, Dashboard meters and
on-screen controls a vacuum fluorescent display finish. Preview **Noritake
Cyan**, **Jade Phosphor** or **Amber Avionics**, then adjust phosphor glow,
anode mesh and unlit segments. VFD works with or without Living Glass.

![Side-by-side comparison of Noritake Cyan, Jade Phosphor, and Amber Avionics VFD instrument wells over misty conifers](docs/images/vfd-presets.webp)

**Apply** saves your choices in `$XDG_STATE_HOME/sitka/effects.json` (normally
`~/.local/state/sitka/effects.json`), leaving `shell.json` untouched. **Cancel**
or **Esc** discards edits. Both effects start off. To restore the original
appearance from a terminal, run:

```sh
sitka-ipc call effects disable
sitka-ipc call effects disableVfd
```

Living Glass samples Sitka’s wallpaper, not application windows. For animated
glass, use builds of RunePaper’s companion and PaperToy that both advertise
`--feed-dir` in their help. Pass `--feed-dir "$XDG_RUNTIME_DIR/sitka-feed"`
to the companion at startup and leave Sitka’s own PaperToy renderer off.
For transparent shaders, select the same still image in Sitka that you use
behind the animation. When the feed stops, glass falls back to that still.
Without a usable source or shader, Sitka keeps the standard surfaces.

### Sun workstation presets

The Sun workstation presets share opaque beveled drawers, ordered dither, and short
directional shadows. Choose a finish:

- [Sun Workstation](config/presets/sun-workstation.json) is the original light ceramic with violet selection.
- [Sun Graphite](config/presets/sun-graphite.json) pairs blue-grey charcoal and bone-grey text with an Everforest green (`#a7c080`) cursor and selection stripe.

Merge the chosen preset’s `general` and `appearance` keys into your `shell.json`;
leave your other settings in place. Set
`appearance.dithering.enabled` to `false` to keep the palette without the texture.
Dithering is off by default and affects only fills, never artwork or foregrounds.
Theme selection is declarative:

```json
{
  "general": {
    "theme": "EverforestDark"
  },
  "appearance": {
    "transparency": {
      "mode": "opaque",
      "enabled": false,
      "base": 0.58,
      "layers": 0.24,
      "scrim": 0.5
    }
  }
}
```

Transparency modes:

- `opaque`: disable shell surface alpha
- `normal`: use `enabled`, `base`, `layers`, and `scrim`
- `transparent`: force the lower-alpha rice-oriented defaults

Leave shader effects and the background visualizer disabled unless they are in
active use; both add continuous rendering or audio work.

## Running and IPC

Start a packaged shell:

```sh
sitka-shell
```

Niri startup example:

```kdl
spawn-at-startup "sitka-shell"
```

Inspect and call IPC targets with the stable package wrapper:

```sh
sitka-ipc show
sitka-ipc call drawers toggle launcher
sitka-ipc call lock lock
sitka-ipc call stateStats get
sitka-ipc call stateStats mark
sitka-ipc call stateStats delta
```

When running directly from a checkout, use Quickshell:

```sh
qs -p . ipc show
qs -p . ipc call drawers toggle launcher
```

## Runtime integrations

The Nix package supplies the shell's main runtime dependencies. Features also
expect the corresponding system services or tools to exist:

- NetworkManager for network state
- PipeWire, libcava, and aubio for audio visualization
- `brightnessctl` or `ddcutil` for brightness controls
- `grim` and `swappy` for screenshots
- `lm-sensors` and supported GPU tools for hardware metrics
- Material Symbols and a Nerd Font for icons and glyphs
- Codex CLI for Codex quota data; Claude Code plus `script`/`timeout` for Claude quota data

Sitka serves notifications when no other notification daemon is running or
registered for D-Bus activation at startup. If Hokum owns notifications, it
handles popups and history, and Sitka's DND toggle and `notifs clear` IPC command
control Hokum over session D-Bus without any configuration.

If no top bar is polling Codex, opening the dashboard's **Usage** tab requests
the enabled Codex quota immediately, then polls every minute. Otherwise the
tab shares the bar's reading and polling schedule. Claude, if enabled, is
requested when the tab opens and polled only while it is visible.
Provider visibility is configured under `services.agentUsage`. The primary
Codex weekly limit is enabled by default; Claude and additional Codex model
buckets are opt-in:

```json
{
  "services": {
    "agentUsage": {
      "showCodex": true,
      "showAdditionalCodexLimits": false,
      "showClaude": false
    }
  }
}
```

**Optional: Antigravity Gemini weekly.** To check the balance occasionally,
set `services.agentUsage.pollAntigravity` to `true` in this host's `shell.json`.
Sitka uses the signed-in local `agy -p "/usage" --output-format json` (verified
with CLI 1.5.18). This read-only command does not start a model turn. The bar
and Usage drawer share one check while either is visible. Attempts are spaced
about 15–20 minutes apart, including after failures; reopening the drawer does
not bypass the host's cooldown. A recent local status-line reading can satisfy
the check without running `agy`. If a poll fails, the last balance can be shown
for up to 45 minutes from observation, but never past its reported reset.
Hosts do not exchange quota or credentials. No status-line setup is needed
for polling.

For **passive-only** use, leave polling off. You can publish the weekly balance that an already-running interactive
CLI sends to its [status-line command](https://antigravity.google/docs/cli/statusline).
Nothing is configured automatically; the old `showAntigravity` setting is ignored.

1. If you have **no active custom status-line command**, merge this block into
   `~/.gemini/antigravity-cli/settings.json`. Use the installed absolute path
   from `command -v sitka-antigravity-statusline` (or the executable in the
   source tree's `scripts/`). `stack_with_default` keeps the built-in line;
   the helper itself prints nothing. If you already have an active custom
   command, **do not replace it or pipe its output**: leave setup pending until
   you can verify a wrapper passes its original stdin, stdout and exit status
   unchanged. The CLI offers one command, not a list of hooks.

   ```json
   { "statusLine": { "type": "command", "command": "/absolute/path/to/sitka-antigravity-statusline", "stack_with_default": true } }
   ```

2. Set `services.agentUsage.showAntigravityStatusLine` to `true` in Sitka's
   `shell.json`. Open **Usage**, or enable `bar.showQuota` in the top layout.
   `bar.quotaDisplay: "side-by-side"` shows a named track when there is room.
   **Unavailable** means no valid observation; **0% left** is a reported zero.
   A passive-only sample is omitted after two minutes or at reset, whichever comes
   first. It no longer contributes to the aggregate. The Refresh button does not run
   Antigravity; a newer interactive status-line event is needed.

The helper accepts at most 64 KiB on stdin. It writes only the remaining
fraction, reset time and local observation time to a mode-0600 file,
`$XDG_RUNTIME_DIR/sitka-antigravity-weekly.json`. It does not retain raw input,
credentials, account or session details. A missing/invalid weekly bucket clears
the sample. Multiple interactive sessions of the same OS user share the last
publication; this is not an account-specific history. To stop, remove/disable
the custom command, turn the Sitka setting off and delete the file if desired.

The dashboard profile image is read from `~/.face`. Wallpapers default to
`~/Pictures/Wallpapers`.

## Origins

Sitka Shell was originally derived from
[Caelestia Shell](https://github.com/caelestia-dots/shell) via
[Niri Caelestia Shell](https://github.com/jutraim/niri-caelestia-shell).
It remains licensed under the [GNU GPLv3](LICENSE). Thanks to the upstream
and Sitka Shell contributors and to the [Niri](https://github.com/YaLTeR/niri)
and Quickshell projects.
