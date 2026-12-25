# Sitka Shell Roadmap

## Current priorities

- Make screen ownership and drawer placement reliable on multi-monitor setups.
- Verify dashboard focus and placement after physical monitor reconnects
  and display sleep on Niri.
- Add Intel GPU utilization if an unprivileged source appears. Temperature
  is already reported through hwmon; whole-GPU load still needs
  `intel_gpu_top` or perf counters, so `usage` stays null by design.

## Later

- Revisit dashboard window controls and content overflow (see the TODO in
  `modules/dashboard/ActiveWindow.qml`).
- Make media/session decoration image cycling configurable.
- Continue simplifying old compatibility properties as configurations migrate.

## Done

- Opt-in Living Glass (shell-wide shelf, plates, and `SITKFEED` live wallpaper support) and VFD instruments (Noritake Cyan, Jade Phosphor, Amber Avionics) in Control Center -> Effects.
- Workspace bar runs on the Niri window/workspace models (`WorkspaceModel`,
  `WindowStore`, `WMService` throughout `modules/bar`).
- Area-picker client matching uses the compositor-neutral `WMService`
  API on Niri (`modules/areapicker/Picker.qml`); Hypr path kept as-is.
- Multi-monitor screen teardown guards, unambiguous drawer IPC routing, bounded notification history, and C++ plugin lifetime/ASan hardening.
- Launcher and session menu dismiss with Escape and arrow-key navigation (including Left/Right wallpaper carousel browsing).
- Dashboard keyboard dismissal and focus handoff are documented in
  [Dashboard keyboard behavior](docs/dashboard-keyboard.md).

## Project boundaries

- Configuration stays declarative through `shell.json` or Home Manager.
- Personal configuration, crash dumps, logs, and generated build output do not
  belong in the repository.
- Hyprland compatibility is welcome when it fits the shared service layer, but
  Niri remains the primary target.
