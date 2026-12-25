#!/usr/bin/env python3
"""Render headless OpenGL Living Glass & OSD visual previews and verify WCAG contrast."""

import argparse
from contextlib import contextmanager
from html import escape
import json
import math
import os
from pathlib import Path
import re
import select
import shutil
import signal
import struct
import subprocess as sp
import sys
import tempfile
import zlib

REPO = Path(__file__).resolve().parents[2]
DEFAULT_OUT = Path('/tmp/opencode/sitka-visual-gallery')
DEFAULT_FOREST = Path('/fabric/backgrounds/misty-conifer-forest-landscape.jpg')
OPTIONAL_SCENES = {'launcher-glass', 'dashboard-glass', 'vfd-instruments',
                   'vfd-presets', 'notifications-glass', 'effects-pane'}
CONTACT_SIZE = (1920, 860)


def version_key(path: Path) -> tuple:
    label = path.name.split('-', 1)[1] if '-' in path.name and len(path.name.split('-', 1)[0]) == 32 else path.name
    return ([int(n) for n in re.findall(r'\d+', label)], path.name)


def find_store_tool(env_var: str, binary: str, store_glob: str) -> Path:
    if env_var in os.environ and Path(os.environ[env_var]).is_file():
        return Path(os.environ[env_var]).resolve()
    if hit := shutil.which(binary):
        return Path(hit).resolve()
    hint_file = Path('/tmp/opencode/sitka-test-env.paths')
    if hint_file.is_file():
        for line in hint_file.read_text().splitlines():
            if (cand := Path(line.strip()) / 'bin' / binary).is_file():
                return cand.resolve()
    matches = sorted(Path('/nix/store').glob(store_glob), key=lambda p: version_key(p.parents[1]))
    if not matches:
        raise RuntimeError(f'Could not find {binary} via ${env_var}, PATH, or /nix/store/{store_glob}')
    return matches[-1]


def discover_runtime(package: Path | None) -> dict:
    if package is None:
        package = Path(sp.run(['nix', 'build', '--no-link', '--no-write-lock-file', '--print-out-paths',
                               '.#sitka-shell'], cwd=REPO, check=True, stdout=sp.PIPE, text=True).stdout.strip())
    package = package.resolve()

    def references(path, flag):
        return [Path(p) for p in sp.check_output(['nix-store', '-q', flag, str(path)], text=True).splitlines()]

    def unique(paths, description):
        if len(paths) != 1:
            raise RuntimeError(f'{package}: expected one {description}, found {paths}')
        return paths[0]

    refs = references(package, '--references')
    qs = unique([p / 'bin/qs' for p in refs if (p / 'lib/qt-6/qml/Quickshell/qmldir').is_file()], 'packaged qs')
    plugin = unique([p for p in refs if (p / 'lib/qt-6/qml/Sitka/qmldir').is_file()], 'Sitka QML plugin')
    qsb = unique([p / 'bin/qsb' for p in refs if (p / 'bin/qsb').is_file()], 'qsb')
    qt = references(qs.parents[1], '--requisites')
    runner = unique([p / 'bin/qmltestrunner' for p in qt if (p / 'bin/qmltestrunner').is_file()], 'matching qmltestrunner')
    plugins = [p / 'lib/qt-6/plugins' for p in refs if (p / 'lib/qt-6/plugins').is_dir()]
    return {'package': package, 'qs': qs, 'plugin': plugin, 'qsb': qsb, 'runner': runner,
            'qtPlugins': plugins, 'xvfb': find_store_tool('XVFB', 'Xvfb', '*-xorg-server-*/bin/Xvfb')}


def write_fonts_conf(dest: Path) -> Path:
    dirs = []
    for pat in ('*-material-symbols-*', '*-Iosevka-*', '*-rubik-*', '*-nerd-fonts-caskaydia-cove-*', '*-dejavu-fonts-*'):
        if hits := [p for p in sorted(Path('/nix/store').glob(pat)) if p.is_dir() and not p.name.endswith('.drv')]:
            dirs.append(str(hits[-1]))
    dir_xml = '\n'.join(f'  <dir>{d}</dir>' for d in dirs)
    existing = os.environ.get('FONTCONFIG_FILE', '')
    inc_xml = f'  <include ignore_missing="yes">{existing}</include>' if existing else ''
    conf = dest / 'fonts.conf'
    conf.write_text(
        '<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd"><fontconfig>\n'
        f'{inc_xml}\n  <include ignore_missing="yes">/etc/fonts/conf.d</include>\n{dir_xml}\n'
        '  <cachedir prefix="xdg">fontconfig</cachedir>\n'
        '  <alias><family>MaterialSymbolsSharp</family><prefer><family>Material Symbols Sharp</family></prefer></alias>\n'
        '  <alias><family>Iosevka Term</family><prefer><family>Iosevka</family><family>CaskaydiaCove Nerd Font</family></prefer></alias>\n'
        '</fontconfig>\n'
    )
    return conf


def encode_png_rgb(path: Path, width: int, height: int, row_fn) -> Path:
    def chunk(tag: bytes, payload: bytes) -> bytes:
        return struct.pack('>I', len(payload)) + tag + payload + struct.pack('>I', zlib.crc32(tag + payload) & 0xffffffff)

    raw = bytearray()
    for y in range(height):
        raw.append(0)
        raw.extend(row_fn(y, width, height))
    ihdr = struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)
    path.write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(bytes(raw), 6)) + chunk(b'IEND', b''))
    return path


def make_procedural_forest(path: Path, width: int = 640, height: int = 360) -> Path:
    def row(y: int, w: int, h: int) -> bytes:
        v = y / max(1, h - 1)
        buf = bytearray(w * 3)
        for x in range(w):
            u = x / max(1, w - 1)
            r1 = 0.34 + 0.06 * math.sin(u * 9.0) + 0.025 * math.sin(u * 37.0)
            r2 = 0.52 + 0.05 * math.cos(u * 13.0 + 1.2) + 0.03 * math.sin(u * 53.0)
            mist = math.exp(-((v - 0.44) / 0.11) ** 2) * 0.28
            if v < r1:
                rgb = (34 + int(42 * (1 - v) + 55 * mist), 50 + int(48 * (1 - v) + 65 * mist), 54 + int(52 * (1 - v) + 68 * mist))
            elif v < r2:
                rgb = (int(18 + 52 * mist), int(33 + 58 * mist), int(31 + 56 * mist))
            else:
                c = ((x * 17 + y * 31) % 19) - 9
                rgb = (max(6, 11 + c // 3), max(12, 24 + c // 2), max(11, 20 + c // 3))
            buf[3 * x:3 * x + 3] = bytes(min(255, ch) for ch in rgb)
        return bytes(buf)

    return encode_png_rgb(path, width, height, row)


def make_bright_daylight(path: Path, width: int = 640, height: int = 360) -> Path:
    def row(y: int, w: int, h: int) -> bytes:
        v = y / max(1, h - 1)
        buf = bytearray(w * 3)
        for x in range(w):
            u = x / max(1, w - 1)
            sun = math.exp(-(((u - 0.52) / 0.28) ** 2 + ((v - 0.18) / 0.24) ** 2))
            wv = 0.035 * math.sin(u * 14.0 + v * 6.0)
            rgb = (0.84 + 0.16 * sun + 0.08 * v + wv, 0.89 + 0.11 * sun + 0.06 * v + wv, 0.95 + 0.05 * sun + 0.03 * v + wv * 0.5)
            buf[3 * x:3 * x + 3] = bytes(max(0, min(255, int(round(ch * 255)))) for ch in rgb)
        return bytes(buf)

    return encode_png_rgb(path, width, height, row)


def inspect_png(path: Path) -> dict:
    data = path.read_bytes()
    if len(data) < 64 or data[:8] != b'\x89PNG\r\n\x1a\n':
        raise AssertionError(f'{path}: invalid PNG header')
    pos, width, height, depth, ctype, idat = 8, 0, 0, 0, 0, bytearray()
    while pos < len(data):
        ln = struct.unpack('>I', data[pos:pos + 4])[0]
        tag, chunk = data[pos + 4:pos + 8], data[pos + 8:pos + 8 + ln]
        pos += 12 + ln
        if tag == b'IHDR':
            width, height, depth, ctype, _, _, _ = struct.unpack('>IIBBBBB', chunk)
        elif tag == b'IDAT':
            idat.extend(chunk)
        elif tag == b'IEND':
            break
    if width <= 0 or height <= 0 or depth != 8 or ctype not in (2, 6):
        raise AssertionError(f'{path}: unsupported IHDR ({width}x{height}, depth={depth}, type={ctype})')
    bpp = 4 if ctype == 6 else 3
    stride = width * bpp
    raw = zlib.decompress(bytes(idat))
    if len(raw) != height * (1 + stride):
        raise AssertionError(f'{path}: scanline byte length mismatch')
    prev, samples, unique = bytearray(stride), [], set()
    sy, sx = max(1, height // 48), max(1, width // 64)
    for y in range(height):
        off = y * (1 + stride)
        flt, cur = raw[off], bytearray(raw[off + 1:off + 1 + stride])
        if flt == 1:
            for i in range(bpp, stride):
                cur[i] = (cur[i] + cur[i - bpp]) & 0xff
        elif flt == 2:
            for i in range(stride):
                cur[i] = (cur[i] + prev[i]) & 0xff
        elif flt == 3:
            for i in range(stride):
                cur[i] = (cur[i] + (((cur[i - bpp] if i >= bpp else 0) + prev[i]) >> 1)) & 0xff
        elif flt == 4:
            for i in range(stride):
                a, b, c = (cur[i - bpp] if i >= bpp else 0), prev[i], (prev[i - bpp] if i >= bpp else 0)
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                cur[i] = (cur[i] + (a if (pa <= pb and pa <= pc) else (b if pb <= pc else c))) & 0xff
        prev = cur
        if y % sy == 0:
            for x in range(0, width, sx):
                rgb = (cur[x * bpp], cur[x * bpp + 1], cur[x * bpp + 2])
                samples.append(sum(rgb) / 3.0)
                unique.add(rgb)
    mean = sum(samples) / len(samples)
    stddev = math.sqrt(sum((s - mean) ** 2 for s in samples) / len(samples))
    if len(unique) < 24 or stddev < 3.0:
        raise AssertionError(f'{path}: blank or uniform PNG (unique={len(unique)}, stddev={stddev:.2f})')
    return {'width': width, 'height': height, 'bytes': len(data), 'uniqueSampledColors': len(unique), 'lumaStddev': round(stddev, 2)}


@contextmanager
def private_xvfb(xvfb_bin: Path, root: Path, screen: str = '1960x1000x24'):
    auth = root / 'Xauthority'
    fields = [b'', b'', b'MIT-MAGIC-COOKIE-1', os.urandom(16)]
    auth.write_bytes(b'\xff\xff' + b''.join(struct.pack('>H', len(x)) + x for x in fields))
    r_fd, w_fd = os.pipe()
    with (root / 'xvfb.log').open('wb') as log_f:
        proc = sp.Popen([str(xvfb_bin), '-displayfd', str(w_fd), '-screen', '0', screen, '-noreset', '-nolisten', 'tcp', '-auth', str(auth)],
                        stdin=sp.DEVNULL, stdout=log_f, stderr=sp.STDOUT, pass_fds=(w_fd,), start_new_session=True)
    os.close(w_fd)
    try:
        with os.fdopen(r_fd, 'rb') as reader:
            if not select.select([reader], [], [], 10)[0]:
                raise RuntimeError('Xvfb timed out allocating display')
            disp = reader.readline().strip().decode()
        yield f':{disp}', str(auth)
    finally:
        for sig in (signal.SIGTERM, signal.SIGKILL):
            if proc.poll() is None:
                try:
                    os.killpg(proc.pid, sig)
                    proc.wait(timeout=2)
                except (ProcessLookupError, sp.TimeoutExpired):
                    pass


def stage_tree(stage: Path, package: Path, qsb: Path, include_pane: bool) -> dict:
    payload = package / 'share/sitka-shell'

    def write(rel: str, text: str) -> Path:
        dst = stage / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_text(text)
        return dst

    def copy(src_rel: str, dst_rel: str | None = None, source: Path = payload) -> None:
        dst = stage / (dst_rel or src_rel)
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source / src_rel, dst)

    copy('tests/visual/StageHarness.qml', source=REPO)
    for rel in ('effectsDraft.mjs', 'wallpaperUrl.mjs', 'keyboardActivation.js'):
        copy(f'utils/scripts/{rel}')
    copy('modules/osd/Instrument.qml')
    copy('modules/utilities/glassInk.mjs')
    (stage / 'qs').mkdir()
    (stage / 'qs/utils').symlink_to('../utils', target_is_directory=True)
    component_groups = {
        'effects': ['LivingGlassShelf', 'LivingGlassPlate', 'WallpaperTextureHub', 'VfdWell', 'DitherSurface', 'CornerPiece'],
        'controls': ['CustomMouseArea'],
        'containers': ['StyledFlickable'],
        '': ['Anim', 'CAnim', 'MaterialIcon', 'StyledText', 'StyledRect', 'StyledClippingRect', 'StateLayer'],
    }
    for group, names in component_groups.items():
        module = 'qs.components' + (f'.{group}' if group else '')
        directory = module.replace('.', '/')
        for name in names:
            copy(f'{directory.removeprefix("qs/")}/{name}.qml', f'{directory}/{name}.qml')
        write(f'{directory}/qmldir', f'module {module}\n' + ''.join(f'{name} 1.0 {name}.qml\n' for name in names))
    # Quickshell statically registers its Widgets module inside qs. The test
    # runner only needs a rectangular clip for the Effects pane's mouse ripple.
    write('qs/components/StyledClippingRect.qml', 'import QtQuick\nRectangle { clip: true; property bool dithered: false }\n')
    if include_pane:
        for name in ('EffectsPane', 'EffectsPaneButton', 'LivingGlassPreview', 'VfdEffectsSection'):
            copy(f'modules/controlcenter/{name}.qml')

    for pal in ('M3Palette', 'CeramicGlazePalette', 'OsakaJadePalette', 'RoseVellumPalette'):
        copy(f'services/{pal}.qml', f'qs/services/{pal}.qml')
    write('qs/services/Colours.qml', 'pragma Singleton\nimport QtQuick\nQtObject {\n'
          '    property bool jade: true; property bool light: false; readonly property bool roseVellumActive: light; readonly property bool instrumentTop: true\n'
          '    readonly property OsakaJadePalette jadePalette: OsakaJadePalette {}; readonly property RoseVellumPalette rosePalette: RoseVellumPalette {}\n'
          '    readonly property M3Palette palette: light ? rosePalette : jadePalette; readonly property M3Palette tPalette: palette\n'
          '    readonly property color interactionInk: light ? palette.m3primary : "#D5BB84"\n}\n')
    write('qs/services/Effects.qml', 'pragma Singleton\nimport QtQuick\nQtObject {\n'
          '    property string vfdPreset: "off"; property var vfdValues: ({})\n'
          '    readonly property bool vfdEnabled: vfdPreset !== "off"\n'
          '    property var appliedState: ({})\n'
          '    function apply(snapshot) { appliedState = snapshot; }\n}\n')
    write('qs/services/Wallpapers.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property string current }\n')
    cfg = ('pragma Singleton\nimport QtQuick\nQtObject {\n'
           '    readonly property QtObject osd: QtObject { property bool enabled: true; property bool enableBrightness: true; property bool enableMicrophone: false\n'
           '        readonly property QtObject sizes: QtObject { property int sliderWidth: 30; property int sliderHeight: 150 } }\n'
           '    readonly property var appearance: ({ padding: { small: 5, normal: 10, large: 15 }, spacing: { small: 7, normal: 12, large: 20 },\n'
           '        fillet: { small: 2, normal: 4, large: 6 }, rounding: { small: 4, normal: 8, large: 12, full: 999 },\n'
           '        enableFilletEffects: false, filletStyle: 0, dithering: { enabled: false, intensity: 0, pixelSize: 1 },\n'
           '        anim: { durations: { normal: 0 }, curves: { standard: [0.2, 0, 0, 1, 1, 1], standardDecel: [0, 0, 0, 1, 1, 1] } },\n'
           '        font: { size: { small: 10, smaller: 11, normal: 12, large: 16, larger: 18 },\n'
           '        family: { sans: "Rubik", mono: "Iosevka Term", material: "MaterialSymbolsSharp" } } })\n}\n')
    write('qs/services/Config.qml', cfg)
    write('config/Config.qml', cfg)
    write('config/qmldir', 'singleton Config 1.0 Config.qml\n')
    (stage / 'qs/config').symlink_to('../config', target_is_directory=True)
    write('qs/services/qmldir', 'module qs.services\nsingleton Colours 1.0 Colours.qml\nsingleton Effects 1.0 Effects.qml\n'
          'singleton Config 1.0 Config.qml\nsingleton Wallpapers 1.0 Wallpapers.qml\n'
          'OsakaJadePalette 1.0 OsakaJadePalette.qml\nRoseVellumPalette 1.0 RoseVellumPalette.qml\n')

    shaders = {}
    for key, frag in [('shelf', 'living-glass-shelf.frag'), ('plate', 'living-glass-plate.frag'), ('vfd', 'vfd-display.frag')]:
        fp = REPO / 'plugin/src/Sitka/shaders' / frag
        out_qsb = stage / f'{key}.frag.qsb'
        sp.run([str(qsb), '--glsl', '100 es,120,150', '-o', str(out_qsb), str(fp)], check=True)
        shaders[key] = out_qsb.as_uri()
    return shaders


def build_qml_driver(stage: Path, out_dir: Path, specs: list[dict], shaders: dict, width: int, height: int, show_badge: bool = True) -> None:
    dst = stage / 'tests/qt/tst_renderPreviews.qml'
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(f'''import QtQuick
import QtTest
import Sitka
import qs.services
import "../visual"

TestCase {{
    id: tc
    name: "VisualPreviews"; when: windowShown; visible: true; width: {width}; height: {height}
    readonly property var specs: {json.dumps(specs)}
    readonly property string outDir: {json.dumps(str(out_dir))}
    readonly property var imageUrls: {json.dumps({s['slug']: (out_dir / (s['slug'] + '.png')).as_uri() for s in specs})}
    property var sheetEntries: []

    StageHarness {{
        id: stage; anchors.fill: parent; showBadge: {json.dumps(show_badge)}
        shelfShaderUrl: {json.dumps(shaders["shelf"])}; plateShaderUrl: {json.dumps(shaders["plate"])}; vfdShaderUrl: {json.dumps(shaders["vfd"])}
    }}

    Rectangle {{
        id: sheetCanvas; visible: false; width: {CONTACT_SIZE[0]}; height: {CONTACT_SIZE[1]}; color: "#0b1210"
        Text {{
            x: 28; y: 18; text: "Sitka Living Glass  ·  Headless OpenGL Visual Gallery & WCAG Contrast Matrix"
            font.family: "Iosevka Term"; font.pixelSize: 20; font.weight: Font.Bold; color: "#D6D5BC"
        }}
        Grid {{
            x: 24; y: 58; columns: 3; columnSpacing: 18; rowSpacing: 18
            Repeater {{
                model: tc.sheetEntries
                Rectangle {{
                    id: tile; required property var modelData
                    width: 612; height: 382; radius: 6; color: "#131f1b"; border.width: 1; border.color: "#384630"; clip: true
                    Image {{ objectName: "contactImage"; x: 6; y: 6; width: 600; height: 338; source: tile.modelData.fileUrl; fillMode: Image.PreserveAspectFit; asynchronous: false; cache: false; smooth: true }}
                    Text {{
                        x: 12; y: 351; font.family: "Iosevka Term"; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#C1C497"
                        text: tile.modelData.label + "   |   primary min " + tile.modelData.primaryMin + ":1   ·   variant min " + tile.modelData.variantMin + ":1"
                    }}
                }}
            }}
        }}
    }}

    function lum(c) {{
        const lin = x => x <= 0.04045 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4);
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
    }}
    function cr(a, b) {{ const l1 = lum(a), l2 = lum(b); return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05); }}
    function findAll(item, predicate) {{
        if (!item) return [];
        const found = predicate(item) ? [item] : [];
        for (let i = 0; i < item.children.length; ++i) found.push(...findAll(item.children[i], predicate));
        return found;
    }}
    function findObj(item, name) {{
        return findAll(item, child => child.objectName === name)[0] || null;
    }}

    function prepareEffectsPane() {{
        const pane = stage.effectsPane;
        const glass = findObj(pane, "previewStage"), well = findObj(pane, "vfdPreviewWell");
        verify(glass && well);
        function choose(name) {{
            const button = findObj(pane, name);
            verify(button && button.visible && button.enabled, name);
            // Bring the target into view even at smaller custom capture sizes.
            pane.ensureVisible(button);
            mouseClick(button);
            tryCompare(button, "selected", true);
        }}
        choose("preset:jadeTint");
        choose("backdrop:bright");
        tryCompare(glass, "rendering", true);
        compare(glass.previewBackdrop, "bright");
        choose("backdrop:desktop");
        tryCompare(glass, "usingDesktopImage", true);
        choose("vfdPreset:amberAvionics");
        tryCompare(well, "rendering", true);
        compare(well.preset, "amberAvionics");
        keyClick(Qt.Key_Escape);
        tryCompare(pane, "dirty", false);
        tryCompare(glass, "rendering", false);
        tryCompare(well, "rendering", false);
        choose("preset:jadeTint");
        choose("vfdPreset:noritakeCyan");
        tryCompare(glass, "rendering", true);
        tryCompare(well, "rendering", true);
        compare(well.preset, "noritakeCyan");
        verify(pane.dirty);
        stage.forceActiveFocus();
        const scroll = findObj(pane, "effectsScroll"), apply = findObj(pane, "applyButton");
        scroll.contentY = 0;
        verify(apply.mapToItem(scroll, 0, apply.height).y <= scroll.height, "Effects pane footer is clipped");
    }}

    function specimenGroups(scene) {{
        if (scene === "effects-pane") {{
            const pane = stage.effectsPane, vfd = findObj(pane, "vfdPreviewStage");
            const byText = text => findAll(vfd, item => item.text === text)[0];
            const buttonLabel = name => findObj(findObj(pane, name), "buttonLabel");
            return [
                {{ label: "Living Glass preview", primary: [findObj(pane, "previewClock")], variant: [findObj(pane, "previewSettings")] }},
                {{ label: "VFD preview", primary: [byText("09:41")], variant: [byText("CPU 37%"), byText("VOL 62%")] }},
                {{ label: "Selected presets", primary: [buttonLabel("preset:jadeTint")], variant: [buttonLabel("vfdPreset:noritakeCyan")] }}
            ];
        }}
        const wells = scene === "vfd-presets";
        const labels = wells ? ["Noritake Cyan", "Jade Phosphor", "Amber Avionics"]
            : ["Osaka Jade normal", "Rose Vellum normal", "Osaka Jade critical", "Rose Vellum critical"];
        return labels.map((label, idx) => {{
            const item = findObj(stage, (wells ? "vfdComparison" : "notificationCard") + idx);
            verify(item && item.rendering, label + " shader is not rendering");
            return {{ label: label, primary: findAll(item, child => child.objectName === "primaryInk"),
                variant: findAll(item, child => child.objectName === "variantInk") }};
        }});
    }}

    function specimenContrast(groups) {{
        const texts = [];
        for (const group of groups) texts.push(...group.primary, ...group.variant);
        for (const text of texts) {{ verify(text && text.visible && text.opacity === 1); text.opacity = 0; }}
        wait(30);
        const bare = grabImage(stage);
        for (const text of texts) text.opacity = 1;
        wait(30);
        const labelled = grabImage(stage);
        function stats(items, label) {{
            let min = Infinity, sum = 0, count = 0;
            const inks = new Set();
            for (const item of items) {{
                const top = item.mapToItem(stage, 0, 0), bottom = item.mapToItem(stage, item.width, item.height);
                const fg = item.color;
                inks.add(String(fg));
                let glyphPixels = 0;
                for (let y = Math.max(0, Math.ceil(top.y)); y < Math.min(stage.height, bottom.y); ++y) {{
                    for (let x = Math.max(0, Math.ceil(top.x)); x < Math.min(stage.width, bottom.x); ++x) {{
                        const bg = bare.pixel(x, y), drawn = labelled.pixel(x, y);
                        // Locate the glyph using the two real frames, but use nominal ink
                        // for WCAG so antialiasing at the edge does not lower the ratio.
                        if (Math.max(Math.abs(bg.r - drawn.r), Math.abs(bg.g - drawn.g), Math.abs(bg.b - drawn.b)) < 0.05) continue;
                        const c = cr(bg, fg);
                        min = Math.min(min, c); sum += c; ++count; ++glyphPixels;
                    }}
                }}
                verify(glyphPixels >= 8, label + ": " + item.text + " has only " + glyphPixels
                    + " glyph pixels at " + top + "–" + bottom);
            }}
            verify(count > 0);
            return {{ min, sum, count, ink: [...inks].join(" / ") }};
        }}
        return groups.map(group => ({{ label: group.label, primary: stats(group.primary, group.label),
            variant: stats(group.variant, group.label) }}));
    }}

    function test_renderGallery() {{
        compare(stage.GraphicsInfo.api, GraphicsInfo.OpenGL);
        const tiles = [];
        for (let i = 0; i < specs.length; ++i) {{
            const s = specs[i];
            stage.showOverlay = false; stage.scene = s.scene; stage.preset = s.preset; stage.isDarkTheme = s.isDarkTheme;
            stage.vfdPreset = s.vfdPreset || "off"; stage.backdropUrl = s.backdropUrl; stage.backdropLabel = s.backdropLabel; stage.titleLabel = s.title;
            Wallpapers.current = s.backdropUrl;
            wait(40); tryCompare(stage, "sceneReady", true, 5000); wait(30);
            if (s.scene === "effects-pane") prepareEffectsPane();

            const bare = grabImage(stage), fgP = Qt.color(s.primaryInk), fgV = Qt.color(s.variantInk);
            let minP = Infinity, sumP = 0, minV = Infinity, sumV = 0, n = 0, nP = 0, nV = 0;
            let groups = [], pInk = s.primaryInk, vInk = s.variantInk;
            const acc = (px, pCol, vCol) => {{ const cp = cr(px, pCol), cv = cr(px, vCol); minP = Math.min(minP, cp); sumP += cp; minV = Math.min(minV, cv); sumV += cv; ++n; }};

            if (["effects-pane", "notifications-glass", "vfd-presets"].includes(s.scene)) {{
                groups = specimenContrast(specimenGroups(s.scene));
                for (const g of groups) {{
                    minP = Math.min(minP, g.primary.min); sumP += g.primary.sum; nP += g.primary.count;
                    minV = Math.min(minV, g.variant.min); sumV += g.variant.sum; nV += g.variant.count;
                }}
                pInk = [...new Set(groups.map(g => g.primary.ink))].join(" / ");
                vInk = [...new Set(groups.map(g => g.variant.ink))].join(" / ");
                n = nP + nV;
            }} else if (s.scene === "osd-instrument" || s.scene === "vfd-instruments") {{
                for (let idx = 0; idx < 5; ++idx) {{
                    const inst = findObj(stage, "stageInstrument" + idx); verify(inst !== null);
                    const pInk = inst.vfdInk ? inst.vfdInk.phosphorColor : inst.ink;
                    const vInk = idx === 1 ? (inst.vfdInk ? inst.vfdInk.accentColor : Qt.color(s.muteInk)) : fgV;
                    for (let ly = 50; ly <= 126; ly += 12) for (const lx of [3, 26]) {{
                        const pt = inst.mapToItem(stage, lx, ly); acc(bare.pixel(Math.round(pt.x), Math.round(pt.y)), pInk, vInk);
                    }}
                }}
            }} else if (s.scene === "launcher-glass") {{
                const r = stage.launcherRect;
                for (let y = r.y + 18; y <= r.y + r.height - 18; y += 20)
                    for (let x = r.x + 24; x <= r.x + r.width - 24; x += 24) acc(bare.pixel(Math.round(x), Math.round(y)), fgP, fgV);
            }} else {{
                for (const y of [12, 18, 24]) for (let x = 32; x <= stage.width - 32; x += 32) acc(bare.pixel(x, y), fgP, fgV);
                const d = stage.drawerRect;
                for (let y = d.y + 18; y <= d.y + d.height - 18; y += 24)
                    for (let x = d.x + 20; x <= d.x + d.width - 20; x += 24) acc(bare.pixel(Math.round(x), Math.round(y)), fgP, fgV);
            }}

            verify(n > 0 && minP >= 4.5 && minV >= 4.5, s.slug + " WCAG contrast failed: p=" + minP
                + " v=" + minV + " " + JSON.stringify(groups));
            stage.showOverlay = true; wait(30);
            const outPath = outDir + "/" + s.slug + ".png";
            grabImage(stage).save(outPath);

            const round = val => Number(val.toFixed(2));
            const m = {{ slug: s.slug, title: s.title, backdrop: s.backdropLabel, samples: n, primaryInk: pInk, variantInk: vInk,
                primarySamples: nP || n, variantSamples: nV || n,
                primaryMin: round(minP), primaryMean: round(sumP / (nP || n)),
                variantMin: round(minV), variantMean: round(sumV / (nV || n)), path: outPath,
                groups: groups.map(g => ({{ label: g.label,
                    primary: {{ ink: g.primary.ink, samples: g.primary.count, min: round(g.primary.min), mean: round(g.primary.sum / g.primary.count) }},
                    variant: {{ ink: g.variant.ink, samples: g.variant.count, min: round(g.variant.min), mean: round(g.variant.sum / g.variant.count) }} }})) }};
            console.info("CONTRAST_METRIC " + JSON.stringify(m));
            if (s.inSheet) tiles.push({{ label: s.sheetLabel, fileUrl: imageUrls[s.slug], primaryMin: m.primaryMin.toFixed(2), variantMin: m.variantMin.toFixed(2) }});
        }}
        tc.sheetEntries = tiles; sheetCanvas.visible = true; wait(60);
        const sheetImages = findAll(sheetCanvas, item => item.objectName === "contactImage");
        compare(sheetImages.length, tiles.length);
        for (const image of sheetImages) tryCompare(image, "status", Image.Ready);
        let sheetDone = false, sheetOk = false;
        sheetCanvas.grabToImage(res => {{ sheetOk = res.saveToFile(outDir + "/contact-sheet.png"); sheetDone = true; }});
        tryVerify(() => sheetDone && sheetOk, 5000);
        sheetCanvas.visible = false;
    }}
}}
''')


def build_specs(forest_url: str, forest_tag: str, bright_url: str, extra: set[str]) -> list[dict]:
    specs = []
    materials = [
        ('jadeTint', 'jadeTint', True, 'Osaka Jade · jadeTint', '#D6D5BC', '#C1C497', '#db9f9c'),
        ('deeperJade', 'deeperJade', True, 'Osaka Jade · deeperJade', '#D6D5BC', '#C1C497', '#db9f9c'),
        ('roseVellum', 'jadeTint', False, 'Rose Vellum · light glass', '#25211f', '#534640', '#862b29'),
    ]
    for b_key, b_label, b_url in [('forest', forest_tag, forest_url), ('bright', 'Bright Daylight', bright_url)]:
        for slug_p, preset, dark, title, p_ink, v_ink, m_ink in materials:
            specs.append({'slug': f'{slug_p}-{b_key}', 'scene': 'shelf', 'preset': preset, 'isDarkTheme': dark, 'title': title,
                          'sheetLabel': f'{slug_p} ({b_key})', 'backdropLabel': b_label, 'backdropUrl': b_url,
                          'primaryInk': p_ink, 'variantInk': v_ink, 'muteInk': m_ink, 'inSheet': True})
    for slug, dark, title, b_lbl, b_url, p_ink, v_ink, m_ink in [
        ('osd-instrument', True, 'OSD Instruments · Osaka Jade', forest_tag, forest_url, '#D6D5BC', '#C1C497', '#db9f9c'),
        ('osd-instrument-vellum', False, 'OSD Instruments · Rose Vellum', 'Bright Daylight', bright_url, '#25211f', '#534640', '#862b29'),
    ]:
        specs.append({'slug': slug, 'scene': 'osd-instrument', 'preset': 'off', 'isDarkTheme': dark, 'title': title,
                      'sheetLabel': '', 'backdropLabel': b_lbl, 'backdropUrl': b_url, 'primaryInk': p_ink, 'variantInk': v_ink, 'muteInk': m_ink, 'inSheet': False})
    for ex in sorted(extra):
        if ex in ('launcher-glass', 'dashboard-glass'):
            specs.append({'slug': ex, 'scene': ex, 'preset': 'jadeTint', 'isDarkTheme': True, 'title': f'{ex} · Osaka Jade',
                          'sheetLabel': '', 'backdropLabel': forest_tag, 'backdropUrl': forest_url, 'primaryInk': '#D6D5BC', 'variantInk': '#C1C497', 'muteInk': '#db9f9c', 'inSheet': False})
        elif ex == 'vfd-instruments':
            specs.append({'slug': ex, 'scene': ex, 'preset': 'off', 'isDarkTheme': True, 'vfdPreset': 'noritakeCyan', 'title': 'OSD VFD Instruments · noritakeCyan',
                          'sheetLabel': '', 'backdropLabel': forest_tag, 'backdropUrl': forest_url, 'primaryInk': '#61f2d6', 'variantInk': '#adfff0', 'muteInk': '#adfff0', 'inSheet': False})
        else:
            title, caption = {
                'vfd-presets': ('VFD phosphor presets', 'Noritake Cyan, Jade Phosphor, and Amber Avionics display the same native readouts in three real smoked-glass VFD wells.'),
                'notifications-glass': ('Notification glass', 'Normal and critical cards compare Osaka Jade (left) and Rose Vellum (right) with default glass settings and the shipped urgency tint and border. The dark critical specimen uses primary ink for small print: secondary ink fell below AA.'),
                'effects-pane': ('Effects · live preview', 'The real Effects pane shows a Jade Tint wallpaper preview and a Noritake Cyan instrument preview. Both selections are unapplied.'),
            }[ex]
            specs.append({'slug': ex, 'scene': ex, 'preset': 'jadeTint', 'isDarkTheme': True, 'title': title,
                          'caption': caption, 'backdropLabel': forest_tag, 'backdropUrl': forest_url,
                          'primaryInk': '#D6D5BC', 'variantInk': '#C1C497', 'inSheet': False})
    default_captions = {
        'shelf': 'Living Glass top bar and attached drawer with two foreground ink specimens.',
        'osd-instrument': 'Native OSD readouts for normal and muted volume, sub-percent volume, and two brightness levels.',
        'launcher-glass': 'A bottom-docked glass launcher plate with a chamfered upper-right corner.',
        'dashboard-glass': 'A top-docked glass dashboard plate with shoulders at the bar seam.',
        'vfd-instruments': 'Noritake Cyan VFD wells behind five real OSD instruments.',
    }
    for spec in specs:
        if 'caption' not in spec:
            spec['caption'] = default_captions[spec['scene']]
    return specs


def write_index(out_dir: Path, metrics: list[dict], png_checks: dict) -> None:
    figures = []
    for m in [*metrics, {'slug': 'contact-sheet', 'title': 'Living Glass contrast matrix',
                         'caption': 'The six shelf captures and their minimum contrast ratios, arranged in a 2×3 grid.'}]:
        name = m['slug'] + '.png'
        chk = png_checks[name]
        line = f'{chk["width"]} × {chk["height"]} · {chk["uniqueSampledColors"]:,} sampled colors'
        details = ''
        if 'primaryMin' in m:
            line += (f' · {m["backdrop"]} · AA min: primary {m["primaryMin"]:.2f}:1, variant {m["variantMin"]:.2f}:1'
                     f' · Mean: {m["primaryMean"]:.2f}:1, {m["variantMean"]:.2f}:1')
            if m['groups']:
                rows = ''.join(f'<li>{escape(g["label"])}: {g["primary"]["min"]:.2f}:1 primary, '
                               f'{g["variant"]["min"]:.2f}:1 variant</li>' for g in m['groups'])
                details = f'<details><summary>Minimum contrast by specimen</summary><ul>{rows}</ul></details>'
        title, caption = escape(m['title']), escape(m['caption'])
        figures.append(f'''<figure>
<a href="{name}"><img src="{name}" width="{chk['width']}" height="{chk['height']}" loading="lazy" alt="{title}"></a>
<figcaption><h2>{title}</h2><p>{caption}</p><p class="metric">{escape(line)}</p>{details}</figcaption>
</figure>''')
    (out_dir / 'index.html').write_text('''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Sitka Shell · Visual Gallery</title><style>
:root { color-scheme: dark; background: #101815; color: #e2e3d4; font: 1rem/1.5 system-ui, sans-serif; }
body { max-width: 96rem; margin: 0 auto; padding: clamp(1rem, 3vw, 3rem); }
header { margin-bottom: 2rem; } a { color: #b7e3bf; } a:focus-visible, summary:focus-visible { outline: 2px solid #b7e3bf; }
main { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 33rem), 1fr)); gap: 1.25rem; }
figure { margin: 0; min-width: 0; border: 1px solid #485c4f; border-radius: .7rem; background: #19251f; }
figure a { display: block; } img { display: block; width: 100%; height: auto; border-radius: .65rem .65rem 0 0; }
figcaption { padding: 1rem 1.2rem; } h2, p { margin: 0 0 .5rem; } h2 { font-size: 1.25rem; }
.metric, details { font-size: .9rem; color: #c6d1bf; } summary { cursor: pointer; }
</style></head><body><header><h1>Sitka Shell · Visual Gallery</h1>
<p>Living Glass and VFD instruments rendered in Qt Quick under Xvfb and Mesa OpenGL.</p>
<p>AA checks cover the sampled foreground and background pairs (4.5:1 minimum). <a href="metrics.json">Full metrics and render provenance</a>.</p>
</header><main>
''' + '\n'.join(figures) + '\n</main></body></html>\n', encoding='utf-8')


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out', type=Path, default=DEFAULT_OUT)
    ap.add_argument('--forest-backdrop', type=Path, default=DEFAULT_FOREST)
    ap.add_argument('--wallpaper', type=Path, help='Use an explicit image instead of the default conifer wallpaper')
    ap.add_argument('--sitka-shell', type=Path, help='Use this Nix build output instead of building .#sitka-shell')
    ap.add_argument('--width', type=int, default=1280)
    ap.add_argument('--height', type=int, default=720)
    ap.add_argument('--extra-scenes', default='', help=f'Comma-separated optional scenes: {", ".join(sorted(OPTIONAL_SCENES))}, or all')
    ap.add_argument('--no-badge', action='store_true', help='Omit the corner gallery identification badge from rendered PNGs')
    args = ap.parse_args()
    if args.wallpaper is not None and not args.wallpaper.is_file():
        ap.error(f'wallpaper is not a file: {args.wallpaper}')
    extra = {s.strip() for s in args.extra_scenes.split(',') if s.strip()}
    if unknown := extra - OPTIONAL_SCENES - {'all'}:
        ap.error(f'unknown optional scenes: {", ".join(sorted(unknown))}')
    if 'all' in extra:
        extra = OPTIONAL_SCENES

    out_dir = args.out.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    runtime = discover_runtime(args.sitka_shell)
    qml_dirs = [p.parents[1] / 'lib/qt-6/qml' for p in (runtime['runner'], runtime['qs'])]
    qml_dirs.append(runtime['plugin'] / 'lib/qt-6/qml')

    with (tempfile.TemporaryDirectory(prefix='sitka-visual-stage-', dir='/tmp/opencode' if Path('/tmp/opencode').is_dir() else None) as tmp,
          tempfile.TemporaryDirectory(prefix='.render-', dir=out_dir) as captures):
        stage = Path(tmp)
        rendered = Path(captures)
        fonts_conf = write_fonts_conf(stage)
        shaders = stage_tree(stage, runtime['package'], runtime['qsb'], 'effects-pane' in extra)
        forest = args.wallpaper or args.forest_backdrop
        if forest.is_file():
            forest_url = forest.resolve().as_uri()
            forest_tag = 'Conifer Forest' if forest == DEFAULT_FOREST else forest.stem
        else:
            forest_url, forest_tag = make_procedural_forest(stage / 'procedural-forest.png').as_uri(), 'Conifer Forest (procedural)'
        bright_url = make_bright_daylight(stage / 'bright-daylight.png').as_uri()
        specs = build_specs(forest_url, forest_tag, bright_url, extra)
        build_qml_driver(stage, rendered, specs, shaders, args.width, args.height, show_badge=not args.no_badge)

        with private_xvfb(runtime['xvfb'], stage) as (display, xauth):
            imports = ':'.join(map(str, [stage, *qml_dirs]))
            env = {**os.environ, 'DISPLAY': display, 'XAUTHORITY': xauth, 'FONTCONFIG_FILE': str(fonts_conf), 'LC_ALL': 'C.UTF-8',
                   'QT_QPA_PLATFORM': 'xcb', 'QT_QPA_PLATFORMTHEME': 'generic', 'QT_QUICK_CONTROLS_STYLE': 'Basic',
                   'QT_QUICK_BACKEND': 'rhi', 'QSG_RHI_BACKEND': 'opengl', 'LIBGL_ALWAYS_SOFTWARE': '1', '__GLX_VENDOR_LIBRARY_NAME': 'mesa',
                   'QML_IMPORT_PATH': imports, 'QML2_IMPORT_PATH': imports, 'NIXPKGS_QT6_QML_IMPORT_PATH': imports,
                   'QT_SCALE_FACTOR': '1', 'QT_PLUGIN_PATH': ':'.join(map(str, runtime['qtPlugins'])),
                   'XDG_RUNTIME_DIR': str(stage), 'XDG_CACHE_HOME': str(stage / 'cache'), 'XDG_CONFIG_HOME': str(stage / 'cfg'), 'HOME': str(stage / 'home')}
            env.pop('WAYLAND_DISPLAY', None)
            env.pop('DBUS_SESSION_BUS_ADDRESS', None)
            if Path('/run/opengl-driver/lib/dri').is_dir():
                env['LIBGL_DRIVERS_PATH'] = '/run/opengl-driver/lib/dri'
                env['LD_LIBRARY_PATH'] = f'/run/opengl-driver/lib:{env["LD_LIBRARY_PATH"]}' if env.get('LD_LIBRARY_PATH') else '/run/opengl-driver/lib'
            qs_version = sp.check_output([str(runtime['qs']), '--version'], env=env, text=True, timeout=10).strip()
            res = sp.run([str(runtime['runner']), '-import', str(stage), '-input', str(stage / 'tests/qt/tst_renderPreviews.qml')], env=env, capture_output=True, text=True, timeout=90)
            combined = (res.stdout or '') + (res.stderr or '')
            if res.returncode != 0 or any(bad in combined for bad in ('QWARN', 'ReferenceError', 'TypeError')):
                sys.stderr.write(combined)
                raise SystemExit(f'FAIL: qmltestrunner failed (status={res.returncode})')

        metrics = [json.loads(l.split('CONTRAST_METRIC ', 1)[1]) for l in combined.splitlines() if 'CONTRAST_METRIC ' in l]
        if [m['slug'] for m in metrics] != [s['slug'] for s in specs]:
            raise AssertionError('Contrast reports do not match the requested scenes')
        expected = {f'{s["slug"]}.png': (args.width, args.height) for s in specs}
        expected['contact-sheet.png'] = CONTACT_SIZE
        png_checks = {name: inspect_png(rendered / name) for name in expected}
        for name, size in expected.items():
            check = png_checks[name]
            if (check['width'], check['height']) != size:
                raise AssertionError(f'{name}: expected {size}, got {check["width"]}×{check["height"]}')
        for name in expected:
            (rendered / name).replace(out_dir / name)
        for m, spec in zip(metrics, specs):
            m['caption'] = spec['caption']
            m['path'] = str(out_dir / f'{m["slug"]}.png')
    provenance = {key: str(value) for key, value in runtime.items() if key != 'qtPlugins'}
    provenance['qsVersion'] = qs_version
    provenance['wallpaper'] = str(forest.resolve()) if forest.is_file() else 'procedural forest'
    (out_dir / 'metrics.json').write_text(json.dumps({'renderer': 'Xvfb + Mesa OpenGL RHI', 'outDir': str(out_dir),
                                                     'runtime': provenance, 'metrics': metrics, 'pngChecks': png_checks}, indent=2) + '\n')
    write_index(out_dir, metrics, png_checks)

    print(f'Rendered {len(expected)} verified non-blank OpenGL PNGs to {out_dir}:')
    for m in metrics:
        chk = png_checks[f'{m["slug"]}.png']
        print(f'  {m["slug"]:<24} {chk["width"]}x{chk["height"]}  primary({m["primaryInk"]}) min={m["primaryMin"]:>5.2f}:1 mean={m["primaryMean"]:>5.2f}:1  '
              f'variant({m["variantInk"]}) min={m["variantMin"]:>5.2f}:1 mean={m["variantMean"]:>5.2f}:1  [stddev={chk["lumaStddev"]:.1f}]')
    cs = png_checks['contact-sheet.png']
    print(f'  {"contact-sheet":<24} {cs["width"]}x{cs["height"]}  2x3 labelled comparison sheet  [stddev={cs["lumaStddev"]:.1f}]')


if __name__ == '__main__':
    main()
