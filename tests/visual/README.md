# Headless Visual Preview & Live PaperToy Feed Harness

`tests/visual/` renders real Qt Quick OpenGL RHI pixels under a private `Xvfb` display with Mesa software OpenGL (`LIBGL_ALWAYS_SOFTWARE=1`, `QSG_RHI_BACKEND=opengl`) and verifies the live `SITKFEED` shared-memory wallpaper pipeline end to end against a private headless `sway` compositor.

Neither script touches the host Wayland/X11 desktop, host D-Bus session, or user configuration.

## Files

- `StageHarness.qml`: Reusable `1280x720` Qt Quick visual stage driven by a `scene` property:
  - `shelf`: `LivingGlassShelf` top bar + open attached drawer with primary and secondary ink specimens.
  - `osd-instrument`: Five real `modules/osd/Instrument.qml` sliders covering normal volume (`68%`), muted volume (`42%` + `Mute`), sub-percent volume (`<1%`), normal brightness (`82%`), and low brightness (`6%`).
  - `launcher-glass`, `dashboard-glass`, `vfd-instruments`: Optional scenes for docked `LivingGlassPlate` geometries (`WallpaperTextureHub`) and `VfdWell` phosphor cavities.
  - `vfd-presets`: The same readout in three real `VfdWell` cavities for comparing Noritake Cyan, Jade Phosphor, and Amber Avionics.
  - `notifications-glass`: Normal and critical notification specimens using floating `LivingGlassPlate` surfaces. Osaka Jade (`jadeTint`) is on the left and Rose Vellum on the right. The dark critical specimen uses primary ink for small print because the shipped secondary ink fell below 4.5:1 under the critical tint. These are fixture cards, not live desktop notifications; no production defaults change.
  - `effects-pane`: The shipped Effects pane, using the fixture wallpaper and an in-memory draft. The test selects the effects, checks Bright and Desktop preview, cancels with Escape, then restores the active previews for the shot without applying either effect.
- `render-previews.py`: Stages QML from the built Sitka package and compiles the fixture shader overrides using its `qsb`. It verifies rendered dimensions, non-blank pixels, and WCAG AA contrast (`>= 4.5:1`) for the sampled foreground/background pairs. It writes PNGs, the six-shelf `contact-sheet.png`, `metrics.json`, and a standalone `index.html` that links every capture and shows its caption and metrics. The contact sheet repeats the six measured shelf scenes and has no separate AA result.
- `live-papertoy-feed-check.py`: Starts a private headless `sway` output (`HEADLESS-1`), launches `papertoy --feed-dir <tmp>/sitka-feed`, mounts Sitka's real C++ `Sitka.WallpaperFeed` + `LivingGlassShelf` under Mesa OpenGL, verifies `640x360` straight-alpha source-over compositing and top-down orientation, sends `SIGTERM` to `papertoy`, verifies clean fallback to the static wallpaper, and saves `live-feed-proof.png` + `live-feed-report.json`.

## Usage

Render the core gallery and 2x3 contact sheet:

```bash
python3 tests/visual/render-previews.py --out /tmp/opencode/sitka-visual-gallery
```

Include all six optional scenes:

```bash
python3 tests/visual/render-previews.py --out /tmp/opencode/sitka-visual-gallery-v2 --extra-scenes all
```

Open `/tmp/opencode/sitka-visual-gallery-v2/index.html` to review the shots. The renderer builds `.#sitka-shell` by default and uses the package's matching Quickshell, Sitka plugin, Qt test runner and `qsb`. To reuse a build, pass `--sitka-shell $(nix build --no-link --no-write-lock-file --print-out-paths .#sitka-shell)`. The test runner captures pixels under Xvfb; it does not launch the desktop shell.

The gallery defaults to `/fabric/backgrounds/misty-conifer-forest-landscape.jpg`, with a procedural fallback if it is missing. Add `--wallpaper /absolute/path/to/reference.png` to replace the forest in every forest shot, including the Effects pane's Desktop preview. An explicit override must exist and decode as an image. The generated bright-daylight backdrop stays unchanged as the contrast stress case. Keep screenshots of the supplied conifer file private unless redistribution rights are verified.

Run the end-to-end live PaperToy -> `Sitka.WallpaperFeed` -> `LivingGlassShelf` integration check:

```bash
python3 tests/visual/live-papertoy-feed-check.py \
    --papertoy /home/fin/projects/papertoy/worktrees/sitka-feed/zig-out/bin/papertoy \
    --out /tmp/opencode/sitka-visual-gallery
```

## Extending `StageHarness.qml`

To add a new visual scene:

1. Add a branch for the new `scene` name in `StageHarness.qml` (and include its readiness check in `sceneReady`).
2. Add an entry to `build_specs()` in `render-previews.py` with a caption. The original shelf, docked plates and OSD scenes probe predefined geometry on a frame with the foreground overlay hidden. The three newer scenes temporarily hide selected text items, compare the bare and labelled frames to locate actual glyph pixels, then test each nominal ink color against the underlying pixels. Add per-specimen targets in `specimenGroups()` for scenes with multiple inks or dynamic controls. These measurements are not a full accessibility audit.
