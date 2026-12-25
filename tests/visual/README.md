# Headless Visual Preview & Live PaperToy Feed Harness

`tests/visual/` renders real Qt Quick OpenGL RHI pixels under a private `Xvfb` display with Mesa software OpenGL (`LIBGL_ALWAYS_SOFTWARE=1`, `QSG_RHI_BACKEND=opengl`) and verifies the live `SITKFEED` shared-memory wallpaper pipeline end to end against a private headless `sway` compositor.

Neither script touches the host Wayland/X11 desktop, host D-Bus session, or user configuration.

## Files

- `StageHarness.qml`: Reusable `1280x720` Qt Quick visual stage driven by a `scene` property:
  - `shelf`: `LivingGlassShelf` top bar + open attached drawer with primary and secondary ink specimens.
  - `osd-instrument`: Five real `modules/osd/Instrument.qml` sliders covering normal volume (`68%`), muted volume (`42%` + `Mute`), sub-percent volume (`<1%`), normal brightness (`82%`), and low brightness (`6%`).
  - `launcher-glass`, `dashboard-glass`, `vfd-instruments`: Optional scenes for docked `LivingGlassPlate` geometries (`WallpaperTextureHub`) and `VfdWell` phosphor cavities.
  - Setting `showOverlay: false` hides foreground labels so background glass/bezel pixels can be sampled directly for uncontaminated WCAG 2.1 contrast measurements before capturing the labelled PNG.
- `render-previews.py`: Compiles current `.frag` shaders via `qsb`, renders the Living Glass & OSD gallery over both the dark conifer forest wallpaper (`/fabric/backgrounds/misty-conifer-forest-landscape.jpg`, or a procedural misty conifer fallback) and a bright sunlit daylight backdrop, verifies WCAG AA (`>= 4.5:1`) contrast across every scene, decodes every PNG in Python to verify non-blank pixel variance, and writes `contact-sheet.png` + `metrics.json`.
- `live-papertoy-feed-check.py`: Starts a private headless `sway` output (`HEADLESS-1`), launches `papertoy --feed-dir <tmp>/sitka-feed`, mounts Sitka's real C++ `Sitka.WallpaperFeed` + `LivingGlassShelf` under Mesa OpenGL, verifies `640x360` straight-alpha source-over compositing and top-down orientation, sends `SIGTERM` to `papertoy`, verifies clean fallback to the static wallpaper, and saves `live-feed-proof.png` + `live-feed-report.json`.

## Usage

Render the core gallery and 2x3 contact sheet:

```bash
python3 tests/visual/render-previews.py --out /tmp/opencode/sitka-visual-gallery
```

Include optional plate and VFD scenes (`launcher-glass`, `dashboard-glass`, `vfd-instruments`):

```bash
python3 tests/visual/render-previews.py --out /tmp/opencode/sitka-visual-gallery --extra-scenes all
```

Run the end-to-end live PaperToy -> `Sitka.WallpaperFeed` -> `LivingGlassShelf` integration check:

```bash
python3 tests/visual/live-papertoy-feed-check.py \
    --papertoy /home/fin/projects/papertoy/worktrees/sitka-feed/zig-out/bin/papertoy \
    --out /tmp/opencode/sitka-visual-gallery
```

## Extending `StageHarness.qml`

To add a new visual scene:

1. Add a branch for the new `scene` name in `StageHarness.qml` (and include its readiness check in `sceneReady`).
2. Add an entry to `build_specs()` in `render-previews.py` with the foreground `primaryInk` and `variantInk` hex colors to verify against WCAG AA (`4.5:1`).
