#!/usr/bin/env python3
"""Verify the packaged Living Glass and VFD effects on two private Sway outputs.

Run with --package "$(nix build --no-link --print-out-paths .#sitka-shell)"
and --evidence pointing to a new directory. The shell uses Linux user/network
namespaces to block outgoing traffic. Keep evidence private.
"""

import argparse
from contextlib import ExitStack
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import signal
import statistics
import subprocess as sp
import sys
import tempfile


def load_fixture(path):
    spec = importlib.util.spec_from_file_location(path.stem, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


TESTS = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
dashboard = load_fixture(TESTS / 'dashboard-outputs.py')
live = load_fixture(TESTS / 'visual/live-papertoy-feed-check.py')
previews = load_fixture(TESTS / 'visual/render-previews.py')
OUTPUTS, WIDTH, HEIGHT, wait = dashboard.OUTPUTS, dashboard.WIDTH, dashboard.HEIGHT, dashboard.wait
PAPERTOY = dashboard.SOURCE.parent / 'papertoy/worktrees/sitka-feed/zig-out/bin/papertoy'
FOREST = Path('/fabric/backgrounds/misty-conifer-forest-landscape.jpg')
# PaperToy downscales each output's actual rendered frame into its own arena.
# Different source resolutions provide deterministic output IDs inside the same GLSL.
SHADER = '''void mainImage(out vec4 c, in vec2 p) {
    vec3 ink = iResolution.x < 400.0 ? vec3(1.0, 0.06, 0.0) : vec3(0.0, 0.12, 1.0);
    float opacity = smoothstep(0.50, 0.62, p.y / iResolution.y);
    c = vec4(ink * opacity, opacity);
}
'''
FEED_COLORS = [(255, 15, 0, 255), (0, 31, 255, 255)]


def digest(path):
    with path.open('rb') as file:
        return hashlib.file_digest(file, 'sha256').hexdigest()


def spread(a, b):
    return max(abs(x - y) for x, y in zip(a, b, strict=True))


class GlassDesktop(dashboard.Desktop):
    def __init__(self, root, evidence, args):
        super().__init__(root, evidence, reverse=False)
        self.args = args
        self.package = args.package.resolve(strict=True)
        self.papertoy = args.papertoy.resolve(strict=True)
        self.launcher = self.package / 'bin/sitka-shell'
        self.ipc_launcher = self.package / 'bin/sitka-ipc'
        self.payload = self.package / 'share/sitka-shell'
        self.feed_dir = root / 'run/sitka-feed'
        self.state_dir = root / 'state/sitka'
        self.receipt = {'phases': {}, 'package': str(self.package), 'papertoy': str(self.papertoy)}
        self.stage = 'setup'
        self.env = {key: value for key, value in self.env.items()
                    if key not in ('QML_IMPORT_PATH', 'QML2_IMPORT_PATH', 'SITKA_LIB_DIR',
                                   'SITKA_XKB_RULES_PATH', 'FONTCONFIG_FILE')}
        self.env.update(QT_QUICK_BACKEND='rhi', QSG_RHI_BACKEND='opengl', QT_QPA_PLATFORMTHEME='generic',
                        __EGL_VENDOR_LIBRARY_FILENAMES=str(live.discover_egl_vendor(args.egl_vendor)),
                        GALLIUM_DRIVER='llvmpipe', LP_NUM_THREADS='2', TZ='UTC',
                        SITKA_WALLPAPERS_DIR=str(root / 'walls'))
        # Do not inherit the user's display, DBus, Qt plugin or graphics settings.
        self.sway_bin = live.find_tool('SWAY', 'sway', '*-sway-unwrapped-*/bin/sway')
        self.swaymsg = live.find_tool('SWAYMSG', 'swaymsg', '*-sway-unwrapped-*/bin/swaymsg')
        self.grim = live.find_tool('GRIM', 'grim', '*-grim-*/bin/grim')

    def sway(self, *args):
        reply = json.loads(self.run(self.swaymsg, '-r', *args).stdout)
        assert all(row.get('success', True) for row in reply), (args, reply)
        return reply

    def active_outputs(self):
        return {row['name']: row['rect'] for row in self.sway('-t', 'get_outputs') if row['active']}

    def call(self, target, *args, check=True):
        try:
            result = self.run(self.ipc_launcher, '--pid', str(self.shell_proc.pid), 'call', target, *args, check=False)
        except sp.TimeoutExpired:
            if not check:
                return None
            raise
        if result.returncode or 'ERROR' in result.stderr:
            if check:
                raise AssertionError(f'{target} {args}: {result.stderr.strip()} (exit {result.returncode})')
            return None
        return result.stdout.strip()

    def start(self, stack):
        assert all(p.is_file() for p in (self.launcher, self.ipc_launcher, self.payload / 'shell.qml', self.papertoy))
        # PATH changes only inside the fixture. Sitka probes and starts the exact requested binary.
        bindir = self.root / 'bin'
        bindir.mkdir()
        (bindir / 'papertoy').symlink_to(self.papertoy)
        self.env['PATH'] = f'{bindir}:{self.env["PATH"]}'
        walls = self.root / 'walls'
        walls.mkdir()
        forest = walls / 'forest.jpg'
        forest.symlink_to(self.args.forest_backdrop.resolve(strict=True))
        (self.root / 'home/.face').symlink_to(forest)
        (self.state_dir / 'papertoy').mkdir(parents=True)
        (self.state_dir / 'wallpaper').mkdir()
        (self.state_dir / 'wallpaper/path.txt').write_text(str(forest))
        shader = self.root / 'output-color.glsl'
        shader.write_text(SHADER)
        (self.root / 'config/shell.json').write_text(json.dumps({
            'general': {'theme': 'EverforestDark', 'utilitiesCorner': True},
            'bar': {'layout': 'top', 'showQuickSettings': True},
            'screensaver': {'enabled': False},
            'services': {'papertoy': {'shaderPath': str(shader), 'args': [
                '--backend', 'wayland', '--no-audio', '--frame-rate', '12',
                '--output', 'id=HEADLESS-1,resolution=320x200,layer=bottom',
                '--output', 'id=HEADLESS-2,resolution=480x300,layer=bottom',
            ]}},
        }))

        # Minimal private bus; no standard service activation directories.
        address = f'unix:path={self.root}/run/bus'
        bus_config = self.root / 'bus.conf'
        bus_config.write_text(f'''<busconfig><type>session</type><listen>{address}</listen>
<policy context="default"><allow own="*"/><allow send_destination="*"/>
<allow receive_sender="*"/></policy></busconfig>''')
        self.env.update(DBUS_SESSION_BUS_ADDRESS=address, DBUS_SYSTEM_BUS_ADDRESS=address)
        bus = stack.enter_context(self.child('bus', 'dbus-daemon', '--nofork', f'--config-file={bus_config}'))
        wait('private bus socket', lambda: self.socket('bus', bus))

        config = self.root / 'sway.conf'
        config.write_text('xwayland disable\nfocus_follows_mouse no\n' + ''.join(
            f'output {name} mode {WIDTH}x{HEIGHT} pos {i*WIDTH} 0\nworkspace {i+1} output {name}\n'
            for i, name in enumerate(OUTPUTS)))
        compositor = stack.enter_context(self.child('sway', self.sway_bin, '-c', config))
        for env, pattern in [('SWAYSOCK', 'sway-ipc.*.sock'), ('WAYLAND_DISPLAY', 'wayland-*')]:
            self.env[env] = wait(pattern, lambda: self.socket(pattern, compositor))
        self.rects = self.active_outputs()
        assert self.rects == {name: dict(x=i*WIDTH, y=0, width=WIDTH, height=HEIGHT)
                              for i, name in enumerate(OUTPUTS)}, self.rects
        self.receipt['outputs'] = self.rects
        # Preserve our UID so D-Bus EXTERNAL authentication works across namespaces.
        self.shell_proc = stack.enter_context(self.child('shell', 'unshare', '--map-current-user', '--net', '--',
                                                        self.launcher, '--no-color'))
        stack.callback(self.stop_wallpaper)
        wait('packaged effects IPC socket', lambda: self.socket('quickshell/by-id/*/ipc.sock', self.shell_proc))
        wait('packaged effects IPC', lambda: self.call('effects', 'getPreset', check=False) == 'off', seconds=15)
        wait('packaged shell owns notifications on the private bus', self.private_bus_ready)
        wait('the private shell config and wallpaper', lambda: self.call('wallpaper', 'get') == str(forest))
        assert self.call('papertoy', 'getShaderPath') == str(shader)
        assert self.call('papertoy', 'getMode') == 'off'
        assert not self.feed_dir.exists()
        self.record_artifacts(forest, shader)

    def private_bus_ready(self):
        response = self.run('dbus-send', '--session', '--print-reply', '--reply-timeout=1000',
                            '--dest=org.freedesktop.DBus', '/org/freedesktop/DBus',
                            'org.freedesktop.DBus.GetConnectionUnixProcessID',
                            'string:org.freedesktop.Notifications', check=False)
        return response.returncode == 0 and response.stdout.split()[-2:] == ['uint32', str(self.shell_proc.pid)]

    def record_artifacts(self, forest, shader):
        proc = Path(f'/proc/{self.shell_proc.pid}')
        assert str(self.payload).encode() in (proc / 'cmdline').read_bytes().split(b'\0')
        assert (proc / 'ns/net').readlink() != Path('/proc/self/ns/net').readlink()
        engine = (proc / 'exe').resolve(strict=True)
        version = self.package / 'lib/version'
        if version.is_file():
            self.receipt['sitka_version'] = self.run(version).stdout.strip()
        plugins = {Path(line.split()[-1]) for line in (proc / 'maps').read_text().splitlines()
                   if '-sitka-qml-plugin' in line and '.so' in line}
        assert plugins, 'packaged Sitka native plugin did not load'
        files = [self.launcher, self.ipc_launcher, engine, self.papertoy, forest.resolve(), shader,
                 *[self.payload / rel for rel in ('shell.qml', 'services/Effects.qml', 'services/Papertoy.qml',
                                                  'modules/drawers/Drawers.qml', 'modules/bar/TopBar.qml')],
                 *sorted(plugins)]
        self.receipt['sha256'] = {str(p): digest(p) for p in files}

    def stop_wallpaper(self):
        if self.shell_proc.poll() is None:
            # Let the real publisher invalidate its arenas and exit under Qt ownership.
            if self.call('papertoy', 'disable', check=False) is not None:
                wait('PaperToy teardown', lambda: self.call('papertoy', 'isRunning', check=False) == 'false')

    def effects(self, glass, vfd):
        saved = self.state_dir / 'effects.json'

        def matches():
            current = json.loads(self.call('effects', 'getState'))['effects']
            if (current['livingGlass']['preset'], current.get('vfd', {}).get('preset', 'off')) != (glass, vfd):
                return None
            if (glass, vfd) != ('off', 'off') or saved.is_file():
                if not saved.is_file() or json.loads(saved.read_text())['effects'] != current:
                    return None
            return current

        current = wait(f'effects {glass} + {vfd}', matches)
        assert self.call('effects', 'getPreset') == glass
        assert self.call('effects', 'getVfdPreset') == vfd
        assert self.call('effects', 'isEnabled') == str(glass != 'off').lower()
        assert self.call('effects', 'isVfdEnabled') == str(vfd != 'off').lower()
        return current

    def switch(self, method, *args):
        assert self.call('effects', method, *args) == 'true', (method, args)

    def arena(self, output):
        try:
            return live.peek_arena(self.feed_dir / output / 'feed.shm')
        except FileNotFoundError:
            return None  # Unlinked between is_file() and open().

    def feeds(self, *, outputs=OUTPUTS, old=None, replacement=False):
        old = old or {}

        def ready():
            frames = {output: self.arena(output) for output in outputs}
            for output, frame in frames.items():
                if not frame or (frame['width'], frame['height']) != (640, 360):
                    return None
                proc = Path(f'/proc/{frame["pid"]}')
                try:
                    exe = (proc / 'exe').resolve(strict=True)
                    argv = (proc / 'cmdline').read_bytes().split(b'\0')
                    parent = next(line.split()[1] for line in (proc / 'status').read_text().splitlines()
                                  if line.startswith('PPid:'))
                except (FileNotFoundError, ProcessLookupError):
                    return None
                assert exe == self.papertoy and parent == str(self.shell_proc.pid), (exe, parent)
                assert argv[argv.index(b'--feed-dir') + 1] == os.fsencode(self.feed_dir), argv
                if previous := old.get(output):
                    same = frame['pid'] == previous['pid']
                    if (replacement and same) or (not replacement and (not same or frame['frame'] <= previous['frame'])):
                        return None
                assert all(spread(frame[key], FEED_COLORS[OUTPUTS.index(output)]) <= 2
                           for key in ('leftRgba', 'topRightRgba')), (output, frame)
                assert frame['bottomRightRgba'][3] == 0, (output, frame)
            return frames

        frames = wait(f'live PaperToy frames on {outputs}', ready, seconds=15)
        assert len({frame['pid'] for frame in frames.values()}) == 1, frames
        return frames

    def capture(self, phase, state, test, *, feeds=None, outputs=OUTPUTS, settled=False):
        self.stage = phase
        print(f'Checking {phase}', flush=True)
        last, data = {}, None

        def painted():
            nonlocal last, data
            # One screencopy request for the whole active span: compared bars are from the same capture.
            x = self.rects[outputs[0]]['x']
            stride = WIDTH * len(outputs)
            width_bytes = stride * 3
            pix = sp.run([self.grim, '-g', f'{x},0 {stride}x{HEIGHT}', '-t', 'ppm', '-'],
                         cwd=self.root, env=self.env, capture_output=True, timeout=5, check=True).stdout
            magic, dims, depth, data = pix.split(b'\n', 3)
            assert (magic, dims, depth, len(data)) == (b'P6', f'{stride} {HEIGHT}'.encode(), b'255', width_bytes*HEIGHT)

            def pixels(i, x0, y0, x1, y1):
                offsets = ((y*stride + i*WIDTH + x)*3 for y in range(y0, y1) for x in range(x0, x1))
                return [data[start:start+3] for start in offsets]

            previous = last
            last = {}
            for i, name in enumerate(outputs):
                bar = pixels(i, 490, 8, 550, 20)  # Empty middle of the 32 px top bar.
                clock = pixels(i, WIDTH - 95, 6, WIDTH - 46, 26)
                desk = pixels(i, 490, 120, 550, 145)
                last[name] = {
                    'bar': [statistics.median(channel) for channel in zip(*bar)],
                    'desktop': [statistics.median(channel) for channel in zip(*desk)],
                    'cyanInk': sum(g > 145 and b > 130 and g-r > 35 and b-r > 25 for r, g, b in clock),
                    'amberInk': sum(r > 145 and r-g > 25 and g-b > 35 for r, g, b in clock),
                }
            return test(last) and (not settled or previous == last)

        try:
            wait(f'{phase} painted on {outputs}', painted, seconds=10)
        finally:
            self.receipt['phases'][phase] = {'effects': state, 'samples': last, 'feeds': feeds}
            if data is not None:
                self.save_images(phase, outputs, data)
        print(f'PASS {phase}: {last}', flush=True)
        return last

    def save_images(self, phase, outputs, data):
        for i, name in enumerate(outputs):
            def row(y, w, _h):
                start = (y * (w * len(outputs)) + i * w) * 3
                return data[start:start + w*3]
            path = self.logs / f'{phase}-{name}.png'
            previews.encode_png_rgb(path, WIDTH, HEIGHT, row)

    def check_screen_bindings(self):
        # Read the whole log after teardown: bindings may reevaluate while an output is being destroyed.
        log = self.logs / 'shell.log'
        errors = [line for line in log.read_text(errors='replace').splitlines()
                  if re.search(r'TypeError: Cannot read property .* of (?:null|undefined)\b', line)]
        self.receipt['null_binding_errors'] = errors
        assert not errors, 'Null object reads in the packaged shell:\n' + '\n'.join(errors)


def all_outputs(samples, predicate):
    return all(predicate(output, sample) for output, sample in samples.items())


def painted_wallpaper(output, sample):
    return spread(sample['desktop'], FEED_COLORS[OUTPUTS.index(output)][:3]) <= 2


def exercise(d, stack):
    d.start(stack)
    standard = d.capture('01-standard', d.effects('off', 'off'), lambda pixels:
                         all_outputs(pixels, lambda _, p: max(p['desktop']) > 20
                                     and spread(p['bar'], p['desktop']) >= 8), settled=True)
    d.switch('setVfdPreset', 'noritakeCyan')
    d.switch('setPreset', 'jadeTint')
    d.call('papertoy', 'enable')
    first = d.feeds()
    first = d.feeds(old=first)

    def named_glass(pixels):
        a, b = (pixels[output]['bar'] for output in OUTPUTS)
        return a[0] - b[0] >= 8 and b[2] - a[2] >= 8 and all_outputs(pixels, painted_wallpaper)

    def cyan(pixels):
        return all_outputs(pixels, lambda _, p: p['cyanInk'] >= 8)

    jade = d.capture('02-jade-noritake', d.effects('jadeTint', 'noritakeCyan'),
                     lambda p: named_glass(p) and cyan(p), feeds=first)
    d.switch('setPreset', 'deeperJade')
    d.switch('setVfdPreset', 'amberAvionics')
    deeper = d.capture('03-deeper-amber', d.effects('deeperJade', 'amberAvionics'), lambda pixels:
                       named_glass(pixels) and all_outputs(pixels, lambda o, p:
                           p['amberInk'] >= 8 and spread(p['bar'], jade[o]['bar']) >= 5), feeds=d.feeds(old=first))
    assert d.call('effects', 'setPreset', 'noSuchPreset') == 'false'
    assert d.call('effects', 'setVfdPreset', 'noSuchPreset') == 'false'
    d.effects('deeperJade', 'amberAvionics')

    d.switch('disable')
    off = d.capture('04-glass-off', d.effects('off', 'amberAvionics'), lambda pixels:
                    all_outputs(pixels, lambda o, p: painted_wallpaper(o, p) and spread(p['bar'], standard[o]['bar']) <= 4
                                and p['amberInk'] >= 8 and spread(p['bar'], deeper[o]['bar']) >= 5))
    wait('both feed arenas invalid after glass disable', lambda: not any(d.arena(o) for o in OUTPUTS))
    assert d.call('papertoy', 'isRunning') == 'true', 'disabling glass stopped the wallpaper'

    d.switch('setPreset', 'jadeTint')
    d.switch('disableVfd')
    recovered = d.feeds(old=first, replacement=True)
    d.capture('05-vfd-off', d.effects('jadeTint', 'off'), lambda pixels:
              named_glass(pixels) and all_outputs(pixels, lambda o, p:
                  p['cyanInk'] < 8 and p['amberInk'] < 8 and spread(p['bar'], off[o]['bar']) >= 5), feeds=recovered)
    d.switch('setVfdPreset', 'noritakeCyan')
    d.capture('06-effects-restored', d.effects('jadeTint', 'noritakeCyan'), lambda p: named_glass(p) and cyan(p),
              feeds=d.feeds(old=recovered))

    d.call('papertoy', 'disable')
    wait('PaperToy stopped and no valid arenas remain', lambda: d.call('papertoy', 'isRunning') == 'false'
         and not any(d.arena(o) for o in OUTPUTS))
    d.capture('07-static-fallback', d.effects('jadeTint', 'noritakeCyan'), lambda pixels:
              cyan(pixels) and spread(*(pixels[o]['bar'] for o in OUTPUTS)) <= 4 and
              all_outputs(pixels, lambda o, p: spread(p['bar'], jade[o]['bar']) >= 5
                          and spread(p['bar'], standard[o]['bar']) >= 5))
    d.call('papertoy', 'enable')
    restored = d.feeds(old=recovered, replacement=True)
    d.capture('08-live-restored', d.effects('jadeTint', 'noritakeCyan'), lambda p: named_glass(p) and cyan(p), feeds=restored)

    removed, peer = OUTPUTS
    d.sway('output', removed, 'disable')
    wait(f'{removed} withdrawn', lambda: set(d.active_outputs()) == {peer})
    wait(f'{removed} no longer publishes a valid arena', lambda: not d.arena(removed))
    d.capture('09-peer-still-live', d.effects('jadeTint', 'noritakeCyan'), lambda pixels:
              cyan(pixels) and painted_wallpaper(peer, pixels[peer]) and spread(pixels[peer]['bar'], jade[peer]['bar']) <= 4,
              feeds=d.feeds(outputs=[peer], old=restored), outputs=[peer])
    d.sway('output', removed, 'enable')
    wait(f'{removed} back at the original geometry', lambda: d.active_outputs() == d.rects)
    restored = d.feeds()
    d.capture('10-output-restored', d.effects('jadeTint', 'noritakeCyan'), lambda p: named_glass(p) and cyan(p),
              feeds=d.feeds(old=restored))
    d.call('papertoy', 'disable')
    wait('clean renderer stop', lambda: d.call('papertoy', 'isRunning') == 'false' and not any(d.arena(o) for o in OUTPUTS))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--package', type=Path, required=True, help='built Sitka package containing bin/sitka-shell')
    parser.add_argument('--evidence', type=Path, required=True, help='new directory for PNGs, logs and report.json')
    parser.add_argument('--papertoy', type=Path, default=PAPERTOY)
    parser.add_argument('--forest-backdrop', type=Path, default=FOREST)
    parser.add_argument('--egl-vendor', type=Path)
    args = parser.parse_args()
    signal.signal(signal.SIGTERM, dashboard.terminate)
    signal.signal(signal.SIGINT, dashboard.terminate)
    evidence = args.evidence.resolve()
    evidence.mkdir(mode=0o700, parents=True, exist_ok=False)
    scratch_parent = '/tmp/opencode' if Path('/tmp/opencode').is_dir() else '/tmp'
    with tempfile.TemporaryDirectory(prefix='sitka-glass-', dir=scratch_parent) as tmp:
        d = GlassDesktop(Path(tmp), evidence, args)
        try:
            with ExitStack() as stack:
                exercise(d, stack)
            d.stage = 'screen-binding-log'
            d.check_screen_bindings()
            d.receipt['passed'] = True
        except BaseException:
            d.receipt.update(passed=False, last_capture=d.stage)
            raise
        finally:
            (evidence / 'report.json').write_text(json.dumps(d.receipt, indent=2) + '\n')
    print(f'PASS packaged glass + VFD on two outputs; evidence: {evidence}', flush=True)


if __name__ == '__main__':
    main()
