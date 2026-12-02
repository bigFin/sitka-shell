//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QSG_RENDER_LOOP=threaded
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import "modules"
import "modules/drawers"
import "modules/background"
import "modules/areapicker"
import "modules/lock"

import Quickshell
import QtQuick
import qs.services

ShellRoot {
    Scope {
        Component.onCompleted: {
            StateStats.ensureLoaded();
            GameMode.ensureLoaded();
            Papertoy.ensureLoaded(); // Replay mode even when neither bar shows Toy.
        }
    }

    Background {}
    Drawers {}
    AreaPicker {}
    Lock {}

    Shortcuts {}
}
