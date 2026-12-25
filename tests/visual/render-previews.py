#!/usr/bin/env python3
"""Render headless OpenGL Living Glass & OSD visual previews and verify WCAG contrast."""

import argparse
from contextlib import contextmanager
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


def discover_qt():
    runner = find_store_tool('QMLTESTRUNNER', 'qmltestrunner', '*-qtdeclarative-6*/bin/qmltestrunner')
    qml_root = runner.parents[1]
    ldd = sp.run(['ldd', str(runner)], capture_output=True, text=True, check=True).stdout
    qtbase_root = next((Path(l.split('=>', 1)[1].strip().split()[0]).parents[1]
                        for l in ldd.splitlines() if 'libQt6Core.so' in l and '=>' in l), None)
    ver = m.group(1) if (m := re.search(r'-(\d+\.\d+\.\d+)$', qml_root.name)) else '6'
    if 'QSB' in os.environ and Path(os.environ['QSB']).is_file():
        qsb = Path(os.environ['QSB']).resolve()
    elif hit := shutil.which('qsb'):
        qsb = Path(hit).resolve()
    else:
        exact = sorted(Path('/nix/store').glob(f'*-qtshadertools-{ver}/bin/qsb'))
        qsb = exact[-1] if exact else find_store_tool('QSB', 'qsb', '*-qtshadertools-6*/bin/qsb')
    return runner, qml_root, qtbase_root, qsb, find_store_tool('XVFB', 'Xvfb', '*-xorg-server-*/bin/Xvfb')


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


def stage_tree(stage: Path, qsb: Path) -> dict:
    def write(rel: str, text: str) -> Path:
        dst = stage / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_text(text)
        return dst

    def copy(src_rel: str, dst_rel: str | None = None) -> None:
        dst = stage / (dst_rel or src_rel)
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(REPO / src_rel, dst)

    for s, d in [('tests/visual/StageHarness.qml', None), ('utils/scripts/effectsDraft.mjs', None),
                 ('utils/scripts/effectsDraft.mjs', 'qs/utils/scripts/effectsDraft.mjs'),
                 ('components/controls/CustomMouseArea.qml', 'qs/components/controls/CustomMouseArea.qml'),
                 ('modules/osd/Instrument.qml', None)]:
        copy(s, d)
    write('qs/components/controls/qmldir', 'module qs.components.controls\nCustomMouseArea 1.0 CustomMouseArea.qml\n')

    stubs = {
        'LivingGlassShelf': None,
        'LivingGlassPlate': 'import QtQuick\nItem { property bool active; property var textureHub; property size viewSize; property point surfaceOrigin; property string dockEdge; property real topRightChamfer; property real shoulderWidth; property string preset; property var values; property bool isDarkTheme; property url shaderUrl; readonly property bool rendering: true }\n',
        'WallpaperTextureHub': 'import QtQuick\nItem { property bool active; property size viewSize; property url wallpaperSource; property var feedItem }\n',
        'VfdWell': 'import QtQuick\nItem { property real activity; property real radius; readonly property color phosphorColor: "#61f2d6"; readonly property color accentColor: "#adfff0"; readonly property color wellColor: "#091111"; readonly property color ghostColor: "#18332f"; readonly property color dimColor: "#4dc0ab" }\n',
    }
    for name, stub in stubs.items():
        src = REPO / f'components/effects/{name}.qml'
        if src.is_file():
            txt = src.read_text()
            if name == 'VfdWell':
                txt = txt.replace('"qrc:/sitka/shaders/vfd-display.frag.qsb"', 'Effects.vfdShaderUrl || "qrc:/sitka/shaders/vfd-display.frag.qsb"')
            write(f'qs/components/effects/{name}.qml', txt)
        elif stub:
            write(f'qs/components/effects/{name}.qml', stub)
    write('qs/components/effects/qmldir', 'module qs.components.effects\n' + '\n'.join(f'{n} 1.0 {n}.qml' for n in stubs) + '\n')

    for pal in ('M3Palette', 'CeramicGlazePalette', 'OsakaJadePalette', 'RoseVellumPalette'):
        copy(f'services/{pal}.qml', f'qs/services/{pal}.qml')
    write('qs/services/Colours.qml', 'pragma Singleton\nimport QtQuick\nQtObject {\n'
          '    property bool jade: true; property bool light: false; readonly property bool roseVellumActive: light; readonly property bool instrumentTop: true\n'
          '    readonly property OsakaJadePalette jadePalette: OsakaJadePalette {}; readonly property RoseVellumPalette rosePalette: RoseVellumPalette {}\n'
          '    readonly property M3Palette palette: light ? rosePalette : jadePalette\n'
          '    readonly property color interactionInk: light ? palette.m3primary : "#D5BB84"\n}\n')
    write('qs/services/Effects.qml', 'pragma Singleton\nimport QtQuick\nQtObject {\n'
          '    property string vfdPreset: "off"; property var vfdValues: ({}); property url vfdShaderUrl: ""\n'
          '    readonly property bool vfdEnabled: vfdPreset !== "off"\n}\n')
    cfg = ('pragma Singleton\nimport QtQuick\nQtObject {\n'
           '    readonly property QtObject osd: QtObject { property bool enabled: true; property bool enableBrightness: true; property bool enableMicrophone: false\n'
           '        readonly property QtObject sizes: QtObject { property int sliderWidth: 30; property int sliderHeight: 150 } }\n'
           '    readonly property var appearance: ({ padding: { small: 5, normal: 10, large: 15 }, spacing: { small: 7, normal: 12, large: 20 },\n'
           '        fillet: { small: 2, normal: 4, large: 6 }, font: { size: { small: 11, smaller: 12, normal: 13, large: 18 },\n'
           '        family: { sans: "Iosevka Term", mono: "Iosevka Term", material: "MaterialSymbolsSharp" } } })\n}\n')
    write('qs/services/Config.qml', cfg)
    write('config/Config.qml', cfg)
    write('config/qmldir', 'singleton Config 1.0 Config.qml\n')
    write('qs/services/qmldir', 'module qs.services\nsingleton Colours 1.0 Colours.qml\nsingleton Effects 1.0 Effects.qml\nsingleton Config 1.0 Config.qml\n')

    shaders = {}
    for key, frag in [('shelf', 'living-glass-shelf.frag'), ('plate', 'living-glass-plate.frag'), ('vfd', 'vfd-display.frag')]:
        fp = REPO / 'plugin/src/Sitka/shaders' / frag
        if fp.is_file():
            out_qsb = stage / f'{key}.frag.qsb'
            sp.run([str(qsb), '--glsl', '100 es,120,150', '-o', str(out_qsb), str(fp)], check=True, capture_output=True, text=True)
            shaders[key] = out_qsb.as_uri()
        else:
            shaders[key] = ''
    return shaders


def build_qml_driver(stage: Path, out_dir: Path, specs: list[dict], shaders: dict, width: int, height: int) -> None:
    dst = stage / 'tests/qt/tst_renderPreviews.qml'
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(f'''import QtQuick
import QtTest
import "../visual"

TestCase {{
    id: tc
    name: "VisualPreviews"; when: windowShown; visible: true; width: {width}; height: {height}
    readonly property var specs: {json.dumps(specs)}
    readonly property string outDir: {json.dumps(str(out_dir))}
    property var sheetEntries: []

    StageHarness {{
        id: stage; anchors.fill: parent
        shelfShaderUrl: {json.dumps(shaders["shelf"])}; plateShaderUrl: {json.dumps(shaders["plate"])}; vfdShaderUrl: {json.dumps(shaders["vfd"])}
    }}

    Rectangle {{
        id: sheetCanvas; visible: false; width: 1920; height: 860; color: "#0b1210"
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
                    Image {{ x: 6; y: 6; width: 600; height: 338; source: tile.modelData.fileUrl; fillMode: Image.PreserveAspectFit; asynchronous: false; cache: false; smooth: true }}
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
    function findObj(item, name) {{
        if (!item) return null;
        if (item.objectName === name) return item;
        for (let i = 0; i < item.children.length; ++i) {{ const h = findObj(item.children[i], name); if (h) return h; }}
        return null;
    }}

    function test_renderGallery() {{
        compare(stage.GraphicsInfo.api, GraphicsInfo.OpenGL);
        const tiles = [];
        for (let i = 0; i < specs.length; ++i) {{
            const s = specs[i];
            stage.showOverlay = false; stage.scene = s.scene; stage.preset = s.preset; stage.isDarkTheme = s.isDarkTheme;
            stage.vfdPreset = s.vfdPreset || "off"; stage.backdropUrl = s.backdropUrl; stage.backdropLabel = s.backdropLabel; stage.titleLabel = s.title;
            wait(40); tryCompare(stage, "sceneReady", true, 5000); wait(30);

            const bare = grabImage(stage), fgP = Qt.color(s.primaryInk), fgV = Qt.color(s.variantInk);
            let minP = Infinity, sumP = 0, minV = Infinity, sumV = 0, n = 0;
            const acc = (px, pCol, vCol) => {{ const cp = cr(px, pCol), cv = cr(px, vCol); minP = Math.min(minP, cp); sumP += cp; minV = Math.min(minV, cv); sumV += cv; ++n; }};

            if (s.scene === "osd-instrument" || s.scene === "vfd-instruments") {{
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

            verify(n > 0 && minP >= 4.5 && minV >= 4.5, s.slug + " WCAG contrast failed: p=" + minP + " v=" + minV);
            stage.showOverlay = true; wait(30);
            const outPath = outDir + "/" + s.slug + ".png";
            grabImage(stage).save(outPath);

            const m = {{ slug: s.slug, title: s.title, backdrop: s.backdropLabel, samples: n, primaryInk: s.primaryInk, variantInk: s.variantInk,
                primaryMin: Number(minP.toFixed(2)), primaryMean: Number((sumP / n).toFixed(2)),
                variantMin: Number(minV.toFixed(2)), variantMean: Number((sumV / n).toFixed(2)), path: outPath }};
            console.info("CONTRAST_METRIC " + JSON.stringify(m));
            if (s.inSheet) tiles.push({{ label: s.sheetLabel, fileUrl: "file://" + outPath, primaryMin: m.primaryMin.toFixed(2), variantMin: m.variantMin.toFixed(2) }});
        }}
        tc.sheetEntries = tiles; sheetCanvas.visible = true; wait(60);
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
    return specs


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out', type=Path, default=DEFAULT_OUT)
    ap.add_argument('--forest-backdrop', type=Path, default=DEFAULT_FOREST)
    ap.add_argument('--width', type=int, default=1280)
    ap.add_argument('--height', type=int, default=720)
    ap.add_argument('--extra-scenes', default='', help='Comma-separated optional scenes (launcher-glass,dashboard-glass,vfd-instruments or all)')
    args = ap.parse_args()

    out_dir = args.out.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    runner, qml_root, qtbase_root, qsb, xvfb = discover_qt()
    extra = {s.strip() for s in args.extra_scenes.split(',') if s.strip()}
    if 'all' in extra:
        extra = {'launcher-glass', 'dashboard-glass', 'vfd-instruments'}

    with tempfile.TemporaryDirectory(prefix='sitka-visual-stage-') as tmp:
        stage = Path(tmp)
        fonts_conf = write_fonts_conf(stage)
        shaders = stage_tree(stage, qsb)
        forest_url, forest_tag = ((args.forest_backdrop.resolve().as_uri(), 'Conifer Forest') if args.forest_backdrop.is_file()
                                  else (make_procedural_forest(stage / 'procedural-forest.png').as_uri(), 'Conifer Forest (procedural)'))
        bright_url = make_bright_daylight(stage / 'bright-daylight.png').as_uri()
        specs = build_specs(forest_url, forest_tag, bright_url, extra)
        build_qml_driver(stage, out_dir, specs, shaders, args.width, args.height)

        with private_xvfb(xvfb, stage) as (display, xauth):
            env = {**os.environ, 'DISPLAY': display, 'XAUTHORITY': xauth, 'FONTCONFIG_FILE': str(fonts_conf), 'LC_ALL': 'C.UTF-8',
                   'QT_QPA_PLATFORM': 'xcb', 'QT_QPA_PLATFORMTHEME': 'generic', 'QT_QUICK_CONTROLS_STYLE': 'Basic',
                   'QT_QUICK_BACKEND': 'rhi', 'QSG_RHI_BACKEND': 'opengl', 'LIBGL_ALWAYS_SOFTWARE': '1', '__GLX_VENDOR_LIBRARY_NAME': 'mesa',
                   'QML_IMPORT_PATH': f'{stage}:{qml_root / "lib/qt-6/qml"}', 'QML2_IMPORT_PATH': f'{stage}:{qml_root / "lib/qt-6/qml"}',
                   'XDG_RUNTIME_DIR': str(stage), 'XDG_CACHE_HOME': str(stage / 'cache'), 'XDG_CONFIG_HOME': str(stage / 'cfg'), 'HOME': str(stage / 'home')}
            env.pop('WAYLAND_DISPLAY', None)
            if pdirs := [str(p / 'lib/qt-6/plugins') for p in (qtbase_root, qml_root) if p and (p / 'lib/qt-6/plugins').is_dir()]:
                env['QT_PLUGIN_PATH'] = ':'.join(pdirs)
            if Path('/run/opengl-driver/lib/dri').is_dir():
                env['LIBGL_DRIVERS_PATH'] = '/run/opengl-driver/lib/dri'
                env['LD_LIBRARY_PATH'] = f'/run/opengl-driver/lib:{env["LD_LIBRARY_PATH"]}' if env.get('LD_LIBRARY_PATH') else '/run/opengl-driver/lib'
            res = sp.run([str(runner), '-import', str(stage), '-input', str(stage / 'tests/qt/tst_renderPreviews.qml')], env=env, capture_output=True, text=True, timeout=90)
            combined = (res.stdout or '') + (res.stderr or '')
            if res.returncode != 0 or any(bad in combined for bad in ('QWARN', 'ReferenceError', 'TypeError')):
                sys.stderr.write(combined)
                raise SystemExit(f'FAIL: qmltestrunner failed (status={res.returncode})')

    metrics = [json.loads(l.split('CONTRAST_METRIC ', 1)[1]) for l in combined.splitlines() if 'CONTRAST_METRIC ' in l]
    expected = [out_dir / f'{s["slug"]}.png' for s in specs] + [out_dir / 'contact-sheet.png']
    png_checks = {p.name: inspect_png(p) for p in expected}
    (out_dir / 'metrics.json').write_text(json.dumps({'renderer': 'Xvfb + Mesa OpenGL RHI', 'outDir': str(out_dir), 'metrics': metrics, 'pngChecks': png_checks}, indent=2) + '\n')

    print(f'Rendered {len(expected)} verified non-blank OpenGL PNGs to {out_dir}:')
    for m in metrics:
        chk = png_checks[f'{m["slug"]}.png']
        print(f'  {m["slug"]:<24} {chk["width"]}x{chk["height"]}  primary({m["primaryInk"]}) min={m["primaryMin"]:>5.2f}:1 mean={m["primaryMean"]:>5.2f}:1  '
              f'variant({m["variantInk"]}) min={m["variantMin"]:>5.2f}:1 mean={m["variantMean"]:>5.2f}:1  [stddev={chk["lumaStddev"]:.1f}]')
    cs = png_checks['contact-sheet.png']
    print(f'  {"contact-sheet":<24} {cs["width"]}x{cs["height"]}  2x3 labelled comparison sheet  [stddev={cs["lumaStddev"]:.1f}]')


if __name__ == '__main__':
    main()
