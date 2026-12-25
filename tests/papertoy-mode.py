"""Run the real QML policy, IPC and native AC reader on a private bus."""
import asyncio
from contextlib import contextmanager, ExitStack
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile

from dbus_next import Message
from dbus_next.aio import MessageBus
from dbus_next.service import ServiceInterface, dbus_property
from dbus_next.constants import PropertyAccess

SOURCE = Path(__file__).resolve().parents[1]
UPOWER = 'org.freedesktop.UPower'


class Power(ServiceInterface):
    def __init__(self):
        super().__init__(UPOWER)
        self.battery = False

    @dbus_property(access=PropertyAccess.READ)
    def OnBattery(self) -> 'b':
        return self.battery

    def change(self, battery):
        self.battery = battery
        self.emit_properties_changed({'OnBattery': battery})


class DisplayBattery(ServiceInterface):
    def __init__(self):
        super().__init__('org.freedesktop.UPower.Device')
        self.state = 4  # FullyCharged

    @dbus_property(access=PropertyAccess.READ)
    def State(self) -> 'u':
        return self.state

    @dbus_property(access=PropertyAccess.READ)
    def Percentage(self) -> 'd':
        return 100.0


def stage(root):
    for part in ('services', 'config', 'utils', 'state', 'home', 'r', 'bin'):
        (root / part).mkdir(mode=0o700)
    services = ('Papertoy', 'ScreensaverService', 'GameMode')
    for service in services:
        shutil.copyfile(SOURCE / 'services' / f'{service}.qml', root / 'services' / f'{service}.qml')
    for rel in ('modules/controlcenter/BackgroundPane.qml', 'modules/bar/components/Papertoy.qml',
                'utils/scripts/keyboardActivation.js', 'utils/scripts/effectsDraft.mjs',
                'config/AppearanceConfig.qml', 'services/M3Palette.qml'):
        (root/rel).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(SOURCE/rel, root/rel)
    shutil.copytree(SOURCE/'components', root/'components')
    shutil.copyfile(SOURCE/'tests/fixtures/PapertoyControls.qml', root/'PapertoyControls.qml')
    files = {
        'services/qmldir': 'internal M3Palette M3Palette.qml\n' + ''.join(f'singleton {s} {s}.qml\n' for s in (*services, 'IdleInhibitor', 'Colours', 'Wallpapers', 'Effects')),
        'services/Effects.qml': 'pragma Singleton\nimport QtQuick\nimport Quickshell\nQtObject { property bool livingGlassEnabled: Quickshell.env("TEST_GLASS") === "1" }',
        'services/Colours.qml': 'pragma Singleton\nimport QtQuick\nQtObject { property M3Palette palette: M3Palette {}; readonly property var tPalette: palette; property bool light }',
        'services/Wallpapers.qml': 'pragma Singleton\nimport QtQuick\nQtObject { property var list: [] }',
        'components/filedialog/FileDialog.qml': 'import QtQuick\nItem { property string title; property string filterLabel; property var filters; signal accepted(string path) }',
        'services/IdleInhibitor.qml': 'pragma Singleton\nimport QtQuick\nQtObject { property bool enabled }',
        'config/qmldir': 'singleton Config Config.qml\nAppearanceConfig 1.0 AppearanceConfig.qml\n',
        'config/Config.qml': '''pragma Singleton
import QtQuick
QtObject {
    property AppearanceConfig appearance: AppearanceConfig {}
    property var services: ({papertoy:{shaderPath:"fixture.frag",args:[]}})
    property QtObject screensaver: QtObject {
        property bool autoLockEnabled: false; property int autoLockDelay: 0
        property int screensaverWhileLockedTimeout: 60
        property bool pausePapertoyOnDpms: true; property bool papertoyAsBackground: false
    }
}''',
        'utils/qmldir': 'singleton Paths Paths.qml\nsingleton Images Images.qml\n',
        'utils/Images.qml': 'pragma Singleton\nimport QtQuick\nQtObject { property var validImageExtensions: [] }',
        'utils/Paths.qml': '''pragma Singleton
import QtQuick
import Quickshell
QtObject { property string state: Quickshell.env("XDG_STATE_HOME"); property string config: Quickshell.env("XDG_CONFIG_HOME"); function shortenHome(path) { return path } }''',
        'shell.qml': '''import Quickshell
import Quickshell.Io
import QtQuick
import "services"
import "config"
ShellRoot {
    Component.onCompleted: Papertoy.ensureLoaded()
    PapertoyControls {}
    IpcHandler {
        target: "fixture"
        function unlock(): void { ScreensaverService.unlock() }
        function pauseDpms(value: bool): void { Config.screensaver.pausePapertoyOnDpms = value }
        function background(value: bool): void { Config.screensaver.papertoyAsBackground = value }
        function clearDefaultShader(): void { Config.services = {papertoy:{shaderPath:"",args:[]}} }
        function quit(): void { Qt.callLater(Qt.quit) }
    }
}''',
        # Hold the lock through a deliberately slow shutdown. Detect overlaps, not just total starts.
        'bin/papertoy': '#!' + sys.executable + '''
import fcntl, json, os, signal, sys, time
from pathlib import Path
state = Path(os.environ['XDG_STATE_HOME'])
if sys.argv[1:] == ['--help']:
    time.sleep(.2)
    print('--feed-dir <dir>')
    sys.exit(0)
lock = (state / 'lock').open('w')
trace = (state / 'trace').open('a', buffering=1)
try: fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError: print('OVERLAP', file=trace); sys.exit(1)
def stop(*_):
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    print('stopping', file=trace); time.sleep(.35); print('stop', file=trace); sys.exit(0)
signal.signal(signal.SIGTERM, stop); signal.alarm(60)
print(json.dumps(sys.argv[1:]), file=trace); signal.pause()
''',
    }
    for name, text in files.items():
        (root / name).write_text(text)
    (root / 'bin/papertoy').chmod(0o700)


@contextmanager
def child(command, env, log):
    proc = subprocess.Popen(command, env=env, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
    try:
        yield proc
    finally:
        if proc.poll() is None:
            os.killpg(proc.pid, signal.SIGTERM)
            try: proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                os.killpg(proc.pid, signal.SIGKILL); proc.wait()


async def exercise(root):
    stage(root)
    address = 'unix:path=' + str(root / 'r/bus')
    (root / 'bus.conf').write_text('<busconfig><type>session</type><listen>' + address + '</listen><policy context="default"><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>')
    env = {k: v for k, v in os.environ.items() if k not in ('DISPLAY', 'WAYLAND_DISPLAY', 'NIRI_SOCKET', 'QT_STYLE_OVERRIDE', 'QT_QPA_PLATFORMTHEME')}
    env.update(HOME=str(root/'home'), XDG_STATE_HOME=str(root/'state'), XDG_CONFIG_HOME=str(root/'home/config'), XDG_CACHE_HOME=str(root/'home/cache'), XDG_DATA_HOME=str(root/'home/data'), XDG_RUNTIME_DIR=str(root/'r'), DBUS_SYSTEM_BUS_ADDRESS=address, DBUS_SESSION_BUS_ADDRESS=address, QT_QPA_PLATFORM='offscreen', QT_QPA_PLATFORMTHEME='generic', PATH=str(root/'bin') + ':' + env['PATH'])
    qs = shutil.which('qs')
    async def ipc(target, *args, check=True):
        cmd = [qs, 'ipc', '-p', str(root), 'call', target, *args]
        r = await asyncio.to_thread(subprocess.run, cmd, env=env, capture_output=True, timeout=3, text=True, check=check)
        return r.stdout.strip() if not r.returncode else None
    def trace():
        f = root/'state/trace'
        return f.read_text().splitlines() if f.exists() else []
    def starts(): return [json.loads(line) for line in trace() if line.startswith('[')]
    async def state(mode, running, count, enabled=None):
        for _ in range(90):
            actual = (await ipc('papertoy', 'getMode', check=False), await ipc('papertoy', 'isRunning', check=False), len(starts()))
            if actual == (mode, str(running).lower(), count): break
            await asyncio.sleep(.03)
        else: raise AssertionError((actual, (mode, running, count), trace()))
        assert await ipc('papertoy', 'isEnabled') == str(running if enabled is None else enabled).lower()
        assert 'OVERLAP' not in trace()
    def toy(*args): return ipc('papertoy', *args)
    def saver(*args): return ipc('screensaver', *args)
    with ExitStack() as stack:
        stack.enter_context(child(['dbus-daemon', '--nofork', '--config-file=' + str(root/'bus.conf')], env, sys.stderr))
        for _ in range(100):
            if (root/'r/bus').is_socket(): break
            await asyncio.sleep(.02)
        bus = await MessageBus(bus_address=address).connect()
        stack.callback(bus.disconnect)
        power = Power()
        bus.export('/org/freedesktop/UPower', power)
        battery = DisplayBattery()
        bus.export('/org/freedesktop/UPower/devices/DisplayDevice', battery)
        reads = []
        def no_evidence(msg):
            if msg.interface == 'org.freedesktop.DBus.Properties' and msg.member == 'Get' and msg.body == [UPOWER, 'OnBattery']:
                reads.append(msg.serial)
                return Message.new_error(msg, 'org.freedesktop.DBus.Error.UnknownProperty', 'not ready')
        bus.add_message_handler(no_evidence)
        shell = [qs, '--no-color', '-p', str(root)]
        with (root/'shell.log').open('w+') as log:
            try:
                with child(shell, env, log) as first:
                    await state('off', False, 0)
                    await toy('toggle'); await state('on', True, 1)
                    await saver('dpmsOff'); await state('on', False, 1)
                    await saver('dpmsOn'); await state('on', True, 2)
                    await toy('setLayer', 'overlay'); await toy('disable'); await state('off', False, 2)
                    await asyncio.sleep(.15); await state('off', False, 2)
                    await toy('setLayer', 'top'); assert await toy('getLayer') == 'top'
                    assert await toy('setMode', 'typo') == 'false'
                    assert await toy('setMode', 'auto') == 'true'; await state('auto', False, 2)
                    await bus.request_name(UPOWER)
                    for _ in range(50):
                        if reads: break
                        await asyncio.sleep(.02)
                    assert reads; await state('auto', False, 2)  # Owner alone is not evidence of AC.
                    bus.remove_message_handler(no_evidence)
                    power.emit_properties_changed({}, ['OnBattery']); await state('auto', True, 3)
                    battery.state = 5  # PendingCharge; still on AC, percentage unchanged.
                    battery.emit_properties_changed({'State': battery.state}); await state('auto', True, 3)
                    power.change(True); await state('auto', False, 3)
                    power.change(False); await state('auto', True, 4)
                    await bus.release_name(UPOWER); await state('auto', False, 4)
                    await bus.request_name(UPOWER); await state('auto', True, 5)
                    await ipc('gameMode', 'enable'); await state('auto', False, 5)
                    await ipc('controls', 'open', 'true'); assert await ipc('controls', 'selected', 'Papertoy: Auto') == 'true'
                    assert await ipc('controls', 'sidebarName') == 'Papertoy wallpaper: auto'
                    await ipc('controls', 'choose', 'Papertoy: On'); await state('on', False, 5)
                    await ipc('controls', 'open', 'false'); await ipc('controls', 'open', 'true')
                    assert await ipc('controls', 'selected', 'Papertoy: On') == 'true'
                    await saver('enable'); await ipc('controls', 'sidebar'); await state('off', False, 5)
                    assert await ipc('controls', 'selected', 'Papertoy: Off') == 'true'
                    await ipc('gameMode', 'disable'); await state('off', True, 6)
                    assert await toy('getLayer') == 'overlay'
                    await toy('enable'); await saver('activityDetected'); await state('on', True, 6)
                    assert await toy('getLayer') == 'top'
                    await saver('lock'); await state('on', False, 6)
                    await toy('disable'); await saver('enable'); await state('off', True, 7)
                    await saver('activityDetected'); await state('off', False, 7)
                    await toy('setMode', 'auto'); power.change(True)
                    await ipc('fixture', 'unlock'); await state('auto', False, 7)
                    await toy('toggle'); await state('on', True, 8)
                    power.change(False); power.change(True); await state('on', True, 8)
                    await saver('dpmsOff'); await state('on', False, 8)
                    await toy('disable'); await saver('dpmsOn'); await state('off', False, 8)
                    await ipc('fixture', 'pauseDpms', 'false'); await toy('enable'); await state('on', True, 9)
                    await saver('dpmsOff'); await state('on', True, 9)
                    await saver('lock'); await state('on', False, 9); assert await saver('isLocked') == 'true'
                    await ipc('fixture', 'background', 'true'); await state('on', True, 10)
                    await saver('dpmsOn'); await ipc('fixture', 'unlock'); await state('on', True, 10)
                    before = len(trace()); shader = "Bob's next shader.frag"
                    await toy('setShaderPath', shader)
                    for _ in range(50):
                        if 'stopping' in trace()[before:]: break
                        await asyncio.sleep(.005)
                    else: raise AssertionError('did not reach in-flight shader replacement')
                    await toy('disable'); await state('off', False, 10)
                    await toy('setMode', 'auto'); power.change(False); await state('auto', True, 11)
                    assert starts() == [['fixture.frag']] * 10 + [[shader]], starts()
                    assert (root/'state/papertoy/mode.txt').read_text() == 'auto'
                    await ipc('gameMode', 'enable'); await state('auto', False, 11)
                    await ipc('fixture', 'quit'); assert await asyncio.to_thread(first.wait, 3) == 0
                env['TEST_GLASS'] = '1'
                with child(shell, env, log) as second:
                    assert first.pid != second.pid
                    await state('auto', True, 12); assert await toy('getShaderPath') == shader
                    feed_args = ['--feed-dir', str(root/'r/sitka-feed')]
                    assert starts()[-1] == [shader, *feed_args], starts()
                    await toy('setShaderPath', 'replacement.frag'); await state('auto', True, 13)
                    assert starts()[-1] == ['replacement.frag', *feed_args]
                    await toy('toggle'); await state('off', False, 13)
                    power.change(True); power.change(False); await state('off', False, 13)
                    await ipc('fixture', 'clearDefaultShader'); await toy('setShaderPath', '')
                    await toy('enable'); await state('on', False, 13, enabled=True)
                    await ipc('fixture', 'quit'); assert await asyncio.to_thread(second.wait, 3) == 0
                assert trace().count('stop') == len(starts()) == 13
                print('PASS: 13 serialized starts/stops; mode replay in fresh process; synthetic AC loss/recovery, IPC, lock, game, saver, DPMS and shader replacement.')
            finally:
                log.seek(0); output = log.read(); print(output)
            assert not any(word in output for word in ('ERROR', ' WARN', 'TypeError', 'ReferenceError')), output


if __name__ == '__main__':
    def interrupted(*_): raise KeyboardInterrupt
    signal.signal(signal.SIGTERM, interrupted)
    with tempfile.TemporaryDirectory(prefix='pt-', dir=os.environ.get('SITKA_TEST_TMP')) as directory:
        asyncio.run(exercise(Path(directory)))
