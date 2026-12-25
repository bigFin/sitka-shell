#!/usr/bin/env python3
"""Exercise Sitka's actual layer surfaces and clients on private headless Sway."""

import argparse
from contextlib import ExitStack, contextmanager
import json
import os
from pathlib import Path
import re
import shutil
import signal
import socket
import struct
import subprocess as sp
import tempfile
import time


SOURCE = Path(__file__).resolve().parents[1]
FIXTURES = SOURCE / 'tests/fixtures'
OUTPUTS = ['HEADLESS-1', 'HEADLESS-2']
WIDTH, HEIGHT = 1280, 800


def wait(label, check, seconds=8):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if value := check():
            return value
        time.sleep(.06)
    raise AssertionError(f'timed out waiting for {label}')


class Pointer:
    """Keep a real wlroots virtual pointer on this otherwise empty seat."""
    def __init__(self, conn, wayland):
        self.conn = conn
        conn.settimeout(3)
        conn.connect(wayland)
        self.send(1, 1, 2)  # wl_display.get_registry
        self.send(1, 0, 3)  # wl_display.sync
        with conn.makefile('rb') as wire:
            globals_ = {}
            while True:
                obj, header = struct.unpack('=II', wire.read(8))
                payload = wire.read((header >> 16) - 8)
                if obj == 3:
                    break
                if obj == 2 and header & 0xffff == 0:
                    name, size = struct.unpack_from('=II', payload)
                    globals_[payload[8:8+size-1]] = name
        for interface, new_id in ((b'wl_seat', 4), (b'zwlr_virtual_pointer_manager_v1', 5)):
            size = len(interface) + 1
            payload = struct.pack('=II', globals_[interface], size) + interface + b'\0' * (4 - len(interface) % 4)
            self.packet(2, 0, payload + struct.pack('=II', 1, new_id))
        self.send(5, 0, 4, 6)  # create_virtual_pointer(seat, new_id)

    def packet(self, obj, opcode, payload):
        self.conn.sendall(struct.pack('=II', obj, (8 + len(payload)) << 16 | opcode) + payload)

    def send(self, obj, opcode, *args):
        self.packet(obj, opcode, struct.pack(f'={len(args)}I', *args))


class Desktop:
    def __init__(self, root, logs, reverse):
        self.root, self.logs = root, logs
        self.order = OUTPUTS[::-1] if reverse else OUTPUTS
        self.env = {k: os.environ[k] for k in ('PATH', 'USER', 'QML_IMPORT_PATH', 'QML2_IMPORT_PATH',
                    'SITKA_LIB_DIR', 'SITKA_XKB_RULES_PATH', 'FONTCONFIG_FILE') if k in os.environ}
        self.env.update(WLR_BACKENDS='headless', WLR_HEADLESS_OUTPUTS='2', WLR_RENDERER='pixman',
                        WLR_LIBINPUT_NO_DEVICES='1', QT_QPA_PLATFORM='wayland',
                        QT_QUICK_BACKEND='software', LIBGL_ALWAYS_SOFTWARE='1', NO_COLOR='1', LC_ALL='C.UTF-8',
                        DBUS_SYSTEM_BUS_ADDRESS=f'unix:path={root}/no-system-bus',
                        DBUS_SESSION_BUS_ADDRESS=f'unix:path={root}/no-session-bus',
                        PIPEWIRE_RUNTIME_DIR=str(root / 'run'), SITKA_CONFIG_DIR=str(root / 'config'))
        for key, part in [('HOME', 'home'), ('XDG_RUNTIME_DIR', 'run'), ('XDG_CONFIG_HOME', 'config'),
                          ('XDG_CACHE_HOME', 'cache'), ('XDG_DATA_HOME', 'data'),
                          ('XDG_STATE_HOME', 'state'), ('TMPDIR', 'tmp')]:
            (root / part).mkdir(mode=0o700)
            self.env[key] = str(root / part)
        self.apps = {}

    @contextmanager
    def child(self, name, *args, **extra):
        with (self.logs / f'{name}.log').open('wb') as log:
            proc = sp.Popen(args, cwd=self.root, env={**self.env, **extra}, stdin=sp.DEVNULL,
                            stdout=log, stderr=sp.STDOUT, start_new_session=True)
            try:
                yield proc
            finally:
                try:
                    os.killpg(proc.pid, signal.SIGTERM)
                    proc.wait(timeout=2)
                except ProcessLookupError:
                    pass
                except sp.TimeoutExpired:
                    os.killpg(proc.pid, signal.SIGKILL)
                    proc.wait(timeout=2)

    def run(self, *args, check=True):
        return sp.run(args, cwd=self.root, env=self.env, capture_output=True, text=True,
                      check=check, timeout=5)

    def sway(self, *args):
        reply = json.loads(self.run('swaymsg', '-r', *args).stdout)
        if isinstance(reply, list):
            assert all(row.get('success', True) for row in reply), (args, reply)
        return reply

    def socket(self, pattern, proc):
        assert proc.poll() is None, f'compositor stopped; see {self.logs}'
        return next((str(p) for p in (self.root / 'run').glob(pattern) if p.is_socket()), None)

    def start(self, stack, *, show_quick_settings=True):
        config = self.root / 'sway.conf'
        config.write_text('xwayland disable\nfocus_follows_mouse no\ndefault_border none\n' + ''.join(
            f'output {name} mode {WIDTH}x{HEIGHT} pos {i*WIDTH} 0\nworkspace {i+1} output {name}\n'
            for i, name in enumerate(self.order)))
        compositor = stack.enter_context(self.child('sway', 'sway', '-c', config))
        for env, pattern in [('SWAYSOCK', 'sway-ipc.*.sock'), ('WAYLAND_DISPLAY', 'wayland-*')]:
            self.env[env] = wait(pattern, lambda: self.socket(pattern, compositor))
        actual = {o['name']: o['rect']['x'] for o in self.sway('-t', 'get_outputs') if o['active']}
        assert actual == {name: i*WIDTH for i, name in enumerate(self.order)}, actual
        pointer = stack.enter_context(socket.socket(socket.AF_UNIX, socket.SOCK_STREAM))
        Pointer(pointer, self.env['WAYLAND_DISPLAY'])

        sink = self.root / 'sink'
        sink.mkdir()
        for i, output in enumerate(self.order):
            self.sway('workspace', str(i+1))
            path = sink / f'{output}.qml'
            shutil.copyfile(FIXTURES / 'DashboardInputSink.qml', path)
            self.apps[output] = path
            stack.enter_context(self.child(output, 'qs', '-p', path, SITKA_TEST_APP=output))
            wait(f'tiled application on {output}', lambda: self.has_app(output))

        source = self.root / 'shell'
        source.mkdir()
        for part in ('modules', 'assets', 'config', 'components', 'services', 'utils', 'scripts'):
            shutil.copytree(SOURCE / part, source / part)
        shutil.copyfile(FIXTURES / 'DashboardOutput.qml', source / 'shell.qml')
        (self.root / 'config/shell.json').write_text(json.dumps({
            'general': {'utilitiesCorner': True},
            'bar': {'layout': 'top', 'showQuickSettings': show_quick_settings},
            'screensaver': {'enabled': False},
            'background': {'enabled': False},
        }))
        # Do not try to connect to a real Niri session. Send synthetic Niri
        # JSON at the parser boundary after moving actual Sway focus.
        self.env['NIRI_SOCKET'] = str(self.root / 'fixture-only')
        self.shell = source / 'shell.qml'
        stack.enter_context(self.child('shell', 'qs', '-p', self.shell, WAYLAND_DEBUG='client'))
        wait('two dashboard wrappers', lambda: set(self.state().get('outputs', {})) == set(OUTPUTS))

    def has_app(self, output):
        def visit(node, monitor=None):
            monitor = node['name'] if node['type'] == 'output' else monitor
            return (node['name'] == output and node.get('app_id') is not None and monitor == output
                    or any(visit(n, monitor) for n in node.get('nodes', [])))
        return visit(self.sway('-t', 'get_tree'))

    def focus(self, output):
        self.sway('focus', 'output', output)
        i = OUTPUTS.index(output) + 1
        for event in [
            {'WorkspacesChanged': {'workspaces': [dict(id=n, idx=1, output=name, is_active=True,
                 is_focused=n == i, active_window_id=100+n) for n, name in enumerate(OUTPUTS, 1)]}},
            {'WindowsChanged': {'windows': [dict(id=100+n, title=name, app_id='input-sink', workspace_id=n,
                 is_focused=n == i) for n, name in enumerate(OUTPUTS, 1)]}},
            {'WindowFocusChanged': {'id': 100+i}},
        ]:
            self.ipc(self.shell, 'fixture', 'event', json.dumps(event))
        wait(f'WM model focused on {output}', lambda: self.state().get('focused') == output)

    def ipc(self, path, *args, check=True):
        return self.run('qs', 'ipc', '-p', path, 'call', *args, check=check)

    def state(self):
        res = self.ipc(self.shell, 'fixture', 'read', check=False)
        if res.returncode != 0 or not res.stdout.strip():
            (self.logs / 'observer.log').write_text(repr((res.returncode, res.stdout, res.stderr)))
            return {}
        try:
            return json.loads(res.stdout)
        except ValueError as error:
            raise AssertionError(repr((res.stdout, res.stderr))) from error

    def sink(self, output):
        return json.loads(self.ipc(self.apps[output], 'sink', 'read').stdout)

    def panel(self, output, **want):
        state = self.state().get('outputs', {}).get(output, {})
        return state if all(state.get(k) == v for k, v in want.items()) else None

    def move(self, output, point):
        x, y = point
        self.sway('seat', 'seat0', 'cursor', 'set', str(self.order.index(output)*WIDTH+x), str(y))

    def click(self, output, point):
        self.move(output, point)
        self.sway('seat', 'seat0', 'cursor', 'press', 'button1')
        self.sway('seat', 'seat0', 'cursor', 'release', 'button1')

    def key(self, key):
        self.run('wtype', '-s', '125', '-k', key, '-s', '100')

    def peek_pixels(self):
        # Capture both outputs in the same request during the short passive peek.
        # Only read the 23 scanlines below the bar, not two full desktop frames.
        stride = WIDTH * len(self.order)
        result = sp.run(['grim', '-g', f'0,40 {stride}x23', '-t', 'ppm', '-'], cwd=self.root, env=self.env,
                        capture_output=True, timeout=5, check=True)
        magic, dims, depth, data = result.stdout.split(b'\n', 3)
        assert (magic, dims, depth, len(data)) == (b'P6', f'{stride} 23'.encode(), b'255', stride*23*3)
        pixels = {}
        for i, output in enumerate(self.order):
            x = i * WIDTH + WIDTH // 2
            pixels[output] = b''.join(data[(y*stride+x-48)*3:(y*stride+x+48)*3] for y in range(23))
        return pixels

    def point(self, output, label, min_height):
        def settled():
            p = self.panel(output)
            if p and p['height'] >= min_height and label in p['points']:
                return p['points'][label]
        return wait(f'{label!r} on {output}', settled)

    def ready(self, output):
        return wait('expanded panel has completed its animation', lambda: self.panel(output, settled=True))

    def toggle(self):
        self.ipc(self.shell, 'drawers', 'toggle', 'dashboard')

    def layers_ready(self):
        trace = (self.logs / 'shell.log').read_text(errors='replace')
        names = dict(re.findall(r'(wl_output[#@]\d+)\.name\("([^"]+)"\)', trace))
        drawers = re.findall(r'get_layer_surface\([^,]+, (wl_surface[#@]\d+), (wl_output[#@]\d+), \d+, "sitka-drawers"\)', trace)
        return (sorted(names.get(o, o) for _, o in drawers) == sorted(OUTPUTS)
                and all(f'{surface}.enter({output})' in trace for surface, output in drawers))


def open_and_expand(d, output, key):
    d.toggle()
    wait(f'compact dashboard on {output}', lambda: d.panel(output, open=True, expanded=False, owner='dashboard'))
    d.key(key)
    wait(f'{key} expands on {output}', lambda: d.panel(output, open=True, expanded=True))


def quick_settings(d, output, peer):
    d.focus(output)
    ready = wait('visible settings entry', lambda: (p := d.panel(output)) and p['settingsEntry'] and p)
    assert ready['settingsEntryWidth'] == 28, ready
    assert 0 < WIDTH - ready['settingsEntryRight'] <= 16, ready
    clicks = d.sink(output)['clicks']
    d.click(output, (WIDTH-5, HEIGHT-5))
    wait('bottom-right click reaches the app', lambda: d.sink(output)['clicks'] == clicks + 1)
    d.click(output, ready['settingsEntry'])
    state = wait('settings under its invoking bar', lambda: (
        (p := d.panel(output, settingsOpen=True, owner='utilities')) and p['settingsHeight'] > 100 and p))
    assert 0 < state['settingsTop'] <= 60, state
    assert state['settingsEntryHeight'] == state['settingsTop'], state
    assert abs(state['settingsRight'] - state['settingsEntryRight']) <= 1, state
    assert not state['settingsBrightnessVisible'], state
    assert d.panel(peer, settingsOpen=False, owner=''), d.state()
    d.key('Escape')
    wait('Escape releases settings focus', lambda: d.panel(output, settingsOpen=False, owner=''))
    keys = d.sink(output)['keys']
    d.key('q')
    wait('app receives key after settings', lambda: d.sink(output)['keys'] == keys + 'q')
    d.click(output, ready['settingsEntry'])
    state = wait('settings reopens', lambda: (p := d.panel(output, settingsOpen=True)) and p['settingsHeight'] > 100 and p)
    d.move(output, (int(state['settingsRight'])-35, int(state['settingsTop'])+45))
    clicks = d.sink(output)['clicks']
    d.click(output, (WIDTH//2, HEIGHT-30))
    wait('outside click reaches the app', lambda: d.sink(output)['clicks'] == clicks + 1)
    wait('pointer exit dismisses settings', lambda: d.panel(output, settingsOpen=False, owner=''))
    print(f'PASS {output}: settings attaches to its key, Escape releases input, corner and outside clicks reach app', flush=True)


def handoff(d, a, b):
    d.focus(a)
    open_and_expand(d, a, 'space')
    d.focus(b)
    open_and_expand(d, b, 'Return')
    assert d.panel(a, open=True, expanded=True, owner=''), d.state()
    keys = d.sink(b)['keys']
    clicks = d.sink(b)['clicks']
    d.click(b, (WIDTH//2, HEIGHT-40))
    wait(f'outside press dismisses only {b}', lambda: d.panel(b, open=False, owner=''))
    assert d.sink(b)['clicks'] == clicks and d.panel(a, open=True), d.state()
    d.key('d')
    wait(f'outside dismissal restores keyboard to {b}', lambda: d.sink(b)['keys'] == keys+'d')
    d.focus(a)
    d.toggle()  # Promote still-visible A without collapsing its content.
    wait(f'promoted dashboard on {a}', lambda: d.panel(a, open=True, expanded=True, owner='dashboard'))
    d.key('Escape')
    wait(f'Escape dismisses promoted {a}', lambda: d.panel(a, open=False, expanded=False, owner=''))
    print(f'PASS {a} → {b} → {a}: exclusive focus handoff, outside dismissal and promotion', flush=True)


def reconnect(d, a, b):
    d.focus(a)
    open_and_expand(d, a, 'space')
    d.ready(a)
    d.click(a, d.point(a, 'Keep dashboard open', 46))
    wait(f'pin on {a} before reconnect', lambda: d.panel(a, pinned=True, owner=''))
    d.focus(b)

    for opened in (True, False):
        d.ipc(d.shell, 'fixture', 'setBar', a, 'true', str(opened).lower())
        assert d.panel(a, barPinned=True, barOpen=opened), d.state()
        assert d.state()['savedBarOpen'].get(a) is opened, d.state()
        d.sway('output', a, 'disable')
        def detached():
            state = d.state()
            return (state.get('screens') == [b] and state['bars'] == 2
                    and set(state['outputs']) == {b})
        wait(f'{a} removed and all its screen/bar entries released', detached)
        d.sway('output', a, 'enable')
        wait(f'{a} restores named pin and bar state', lambda: d.panel(a, pinned=True, expanded=True,
                                                                      owner='', barPinned=True, barOpen=opened))
        state = d.state()
        assert set(state['screens']) == {a, b} and state['bars'] == 4, state
        assert d.panel(b, pinned=False, barPinned=False, barOpen=False), state
        keys = d.sink(b)['keys']
        d.key('e')
        wait(f'{b} retains app input through {a} reconnect', lambda: d.sink(b)['keys'] == keys+'e')
    print(f'PASS {a}: same-output pin/bar restoration and bounded maps after two disable/enable cycles', flush=True)

    before = d.ready(a)
    for power in ('off', 'on'):
        d.sway('output', a, 'power', power)
        wait(f'{a} power {power}', lambda: any(o['name'] == a and o['power'] == (power == 'on')
                                               for o in d.sway('-t', 'get_outputs')))
        state = d.state()
        assert set(state['screens']) == {a, b} and state['bars'] == 4, state
        assert d.panel(a, pinned=True, owner='', **{k: before[k] for k in ('x', 'y', 'width', 'height')}), state
    d.click(a, d.point(a, 'Hide dashboard', 46))
    wait(f'{a} receives dismiss click after power/reconnect', lambda: d.panel(a, pinned=False, open=False, owner=''))
    print(f'PASS {a}: headless power off/on retains placement and pointer input works after resume', flush=True)


def exercise(d, stack):
    d.start(stack)
    wait('drawers mapped to their named Wayland outputs', d.layers_ready)
    a, b = d.order
    # Start on the peer so the first focus check is also a real focus change.
    d.focus(b)
    wait('initial peer peek has settled', lambda: d.panel(b, flash=False, height=0))
    for own, peer in [(a, b), (b, a)]:
        wait('both drawers are fully retracted', lambda: all(d.panel(o, height=0) for o in OUTPUTS))
        bare = d.peek_pixels()
        d.focus(own)
        def peeking():
            outputs = d.state().get('outputs', {})
            if not outputs.get(own, {}).get('flash'):
                return False
            assert not outputs[peer]['flash'], outputs
            assert all(outputs[o]['owner'] == '' and not outputs[o]['open'] for o in OUTPUTS), outputs
            return True
        wait(f'passive peek on {own}', peeking)
        def painted():
            pixels = d.peek_pixels()
            assert pixels[peer] == bare[peer], f'peer {peer} changed in the compact plate area'
            return pixels[own] != bare[own]
        wait(f'only {own} paints the peek', painted, seconds=.4)
        keys = d.sink(own)['keys']
        d.key('a')
        wait('app receives key during passive peek', lambda: d.sink(own)['keys'] == keys + 'a')
        open_and_expand(d, own, 'space')
        assert d.panel(peer, open=False, expanded=False), d.state()
        # Determine actual control geometry after the animation. The test does not trigger any QML action directly.
        d.ready(own)
        d.click(own, d.point(own, 'Keep dashboard open', 46))
        wait(f'pin click on {own}', lambda: d.panel(own, pinned=True, expanded=True, owner=''))
        d.key('b')
        wait('app receives key after pin releases focus', lambda: d.sink(own)['keys'] == keys + 'ab')
        clicks = d.sink(own)['clicks']
        d.click(own, (WIDTH//2, HEIGHT-40))
        wait('app receives outside click while pinned', lambda: d.sink(own)['clicks'] == clicks+1)
        assert d.panel(own, pinned=True, expanded=True), d.state()
        d.click(own, d.point(own, 'Hide dashboard', 46))
        wait(f'dismiss click on {own}', lambda: d.panel(own, pinned=False, open=False, expanded=False, owner=''))
        open_and_expand(d, own, 'Return')
        d.key('Escape')
        wait('Escape dismisses', lambda: d.panel(own, open=False, expanded=False, owner=''))
        d.key('c')
        wait('app receives key after Escape', lambda: d.sink(own)['keys'] == keys + 'abc')
        print(f'PASS {own}: peek, Space/Return, pin and click-through, X and Escape', flush=True)
    handoff(d, a, b)
    reconnect(d, a, b)
    quick_settings(d, a, b)
    quick_settings(d, b, a)


def corner_settings(d, output, peer, width):
    d.focus(output)
    wait('no visible top-bar settings entry', lambda: not d.panel(output)['settingsEntry'])
    point = (width - 8, HEIGHT - 8)
    d.move(output, (width // 2, HEIGHT - 70))
    d.move(output, point)
    # The legacy target becomes clickable after its hover delay.
    def open_corner():
        d.click(output, point)
        return d.panel(output, settingsOpen=True)
    wait('legacy corner opens settings', open_corner)
    state = wait('bottom-right settings placement', lambda:
                 (p := d.panel(output, settingsOpen=True)) and p['settingsHeight'] > 100 and p)
    assert not state['settingsEntry'], state
    assert abs(state['settingsTop'] + state['settingsHeight'] - HEIGHT) <= 16, state
    assert abs(state['settingsRight'] - width) <= 16, state
    assert d.panel(peer, settingsOpen=False), d.state()
    d.key('Escape')
    wait('legacy corner drawer dismisses on Escape', lambda: d.panel(output, settingsOpen=False))
    print(f'PASS {output}: legacy corner still opens and dismisses bottom-right settings', flush=True)


def legacy_settings(d, stack):
    d.start(stack, show_quick_settings=False)
    for output, peer in (d.order, d.order[::-1]):
        corner_settings(d, output, peer, WIDTH)


def crowded_settings(d, stack):
    d.start(stack)
    output, peer = d.order
    d.sway(f'output {output} mode --custom 180x{HEIGHT}')
    wait('shortened output keeps peer’s settings key', lambda: d.panel(peer)['settingsEntry'])
    corner_settings(d, output, peer, 180)
    d.sway(f'output {output} mode --custom {WIDTH}x{HEIGHT}')
    quick_settings(d, output, peer)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--evidence', type=Path, required=True, help='new directory for compositor and client logs')
    args = parser.parse_args()
    logs = args.evidence.resolve()
    logs.mkdir(parents=True, exist_ok=False)
    for tool in ('qs', 'sway', 'swaymsg', 'grim', 'wtype'):
        if not shutil.which(tool):
            parser.error(f'{tool} not on PATH')
    for order, check in [('normal', exercise), ('reversed', exercise),
                         ('legacy', legacy_settings), ('crowded', crowded_settings)]:
        out = logs / order
        out.mkdir()
        print(f'{order}: {out}', flush=True)
        with tempfile.TemporaryDirectory(prefix='sitka-wayland-') as tmp, ExitStack() as stack:
            desktop = Desktop(Path(tmp), out, order == 'reversed')
            try:
                check(desktop, stack)
            except AssertionError:
                if hasattr(desktop, 'shell'):
                    print('Last observer snapshot:', json.dumps(desktop.state()), flush=True)
                raise


def terminate(sig, _frame):
    raise SystemExit(128 + sig)


if __name__ == '__main__':
    signal.signal(signal.SIGTERM, terminate)
    main()
