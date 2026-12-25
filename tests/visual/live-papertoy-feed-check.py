#!/usr/bin/env python3
"""End-to-end live PaperToy SITKFEED -> Sitka.WallpaperFeed -> LivingGlassShelf verification."""

import argparse, json, math, os, re, select, shutil, signal, struct, subprocess as sp, sys, tempfile, threading, time, zlib
from contextlib import ExitStack, contextmanager
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
DEFAULT_PAPERTOY = Path('/home/fin/projects/papertoy/worktrees/sitka-feed/zig-out/bin/papertoy')
DEFAULT_OUT = Path('/tmp/opencode/sitka-visual-gallery')
DEFAULT_FOREST = Path('/fabric/backgrounds/misty-conifer-forest-landscape.jpg')
FEED_CONTROL = struct.Struct('<QIIIIQQQQIIiI')

# Left 1/3: alpha=0 (transparent -> static underlay shows with zero black crush).
# Top-right: premultiplied 50% warm amber -> straight (255,128,0,128) in top rows.
# Bottom-right: opaque cobalt blue -> straight (0,64,255,255) in bottom rows.
LIVE_SHADER_GLSL = """void mainImage(out vec4 c, in vec2 p) {
    c = p.x < iResolution.x / 3.0 ? vec4(1.0, 0.0, 1.0, 0.0)
      : (p.y > iResolution.y * 0.5 ? vec4(0.5, 0.25, 0.0, 0.5) : vec4(0.0, 0.25, 1.0, 1.0));
}
"""


def version_key(path: Path) -> tuple:
    label = path.name.split('-', 1)[1] if '-' in path.name and len(path.name.split('-', 1)[0]) == 32 else path.name
    return ([int(n) for n in re.findall(r'\d+', label)], path.name)


def find_tool(env_var: str, binary: str, store_glob: str) -> Path:
    if env_var in os.environ and Path(os.environ[env_var]).is_file():
        return Path(os.environ[env_var]).resolve()
    if hit := shutil.which(binary):
        return Path(hit).resolve()
    if matches := sorted(Path('/nix/store').glob(store_glob), key=lambda p: version_key(p.parents[1])):
        return matches[-1]
    raise RuntimeError(f'Missing {binary} (checked ${env_var}, PATH, /nix/store/{store_glob})')


def wait_until(label: str, predicate, timeout: float = 10.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if val := predicate():
            return val
        time.sleep(0.05)
    raise RuntimeError(f'Timed out waiting for {label}')


def qt_core_lib(binary: Path) -> str:
    out = sp.run(['ldd', str(binary)], capture_output=True, text=True, check=True).stdout
    return next((l.split('=>', 1)[1].strip().split()[0] for l in out.splitlines() if 'libQt6Core.so' in l and '=>' in l), '')


def ensure_sitka_feed_qml(runner: Path, qml_root: Path, qtbase_root: Path) -> Path:
    want_core = qt_core_lib(runner)
    candidates = [Path(e) for v in ('SITKA_QML_DIR', 'QML_IMPORT_PATH', 'QML2_IMPORT_PATH', 'SITKA_LIB_DIR')
                  for e in os.environ.get(v, '').split(os.pathsep) if e]
    candidates.extend(sorted(Path('/tmp/opencode').glob('living-glass-mesa.*/build/qml'), reverse=True))
    cache_root = Path(os.environ.get('TMPDIR', '/tmp/opencode')) / 'sitka-feed-qml-cache'
    candidates.append(cache_root / 'build/qml')
    candidates.extend(p / 'lib/qt-6/qml' for p in sorted(Path('/nix/store').glob('*-sitka-qml-plugin'), reverse=True))

    for base in candidates:
        sitka_dir = base / 'Sitka'
        if not (sitka_dir / 'qmldir').is_file():
            continue
        sos = list(sitka_dir.glob('*.so')) + list(base.parent.glob('lib*.so'))
        plugin_so = next(sitka_dir.glob('*.so'), None)
        if not plugin_so or not any(b'WallpaperFeed' in so.read_bytes() for so in sos if so.is_file()):
            continue
        ldd = sp.run(['ldd', str(plugin_so)], capture_output=True, text=True, check=True).stdout
        if 'not found' not in ldd and want_core and want_core in ldd:
            return base.resolve()

    cmake = find_tool('CMAKE', 'cmake', '*-cmake-*/bin/cmake')
    ver_pat = m.group(1) if (m := re.search(r'-(\d+\.\d+\.\d+)$', qml_root.name)) else '6*'
    qtbase_dev = sorted(Path('/nix/store').glob(f'*-qtbase-{ver_pat}-dev'), key=version_key)[-1]
    qtdecl_dev = sorted(Path('/nix/store').glob(f'*-qtdeclarative-{ver_pat}-dev'), key=version_key)[-1]
    src_dir, bld_dir = cache_root / 'src', cache_root / 'build'
    src_dir.mkdir(parents=True, exist_ok=True)
    for fn in ('wallpaperfeed.hpp', 'wallpaperfeed.cpp'):
        shutil.copyfile(REPO / 'plugin/src/Sitka' / fn, src_dir / fn)
    (src_dir / 'CMakeLists.txt').write_text(
        'cmake_minimum_required(VERSION 3.22)\nproject(SitkaFeedHarness LANGUAGES CXX)\nset(CMAKE_CXX_STANDARD 20)\n'
        'find_package(Qt6 REQUIRED COMPONENTS Quick)\nqt_standard_project_setup(REQUIRES 6.5)\n'
        'set(QT_QML_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/qml")\n'
        'qt_add_qml_module(feed URI Sitka SOURCES wallpaperfeed.cpp wallpaperfeed.hpp)\n'
        'target_link_libraries(feed PRIVATE Qt6::Quick)\n'
    )
    sp.run([str(cmake), '-S', str(src_dir), '-B', str(bld_dir), f'-DCMAKE_PREFIX_PATH={qtbase_dev};{qtdecl_dev};{qtbase_root};{qml_root}'],
           check=True, capture_output=True, text=True)
    sp.run([str(cmake), '--build', str(bld_dir), '-j4'], check=True, capture_output=True, text=True)
    return (bld_dir / 'qml').resolve()


def discover_egl_vendor(override: Path | None) -> Path:
    if override and override.is_file(): return override.resolve()
    sys_mesa = Path('/run/opengl-driver/share/glvnd/egl_vendor.d/50_mesa.json')
    if sys_mesa.is_file(): return sys_mesa
    if hits := sorted(Path('/nix/store').glob('*-mesa-2*/share/glvnd/egl_vendor.d/50_mesa.json'), key=lambda p: version_key(p.parents[3])):
        return hits[-1]
    raise RuntimeError('Could not locate 50_mesa.json for headless software EGL')


def write_fonts_conf(dest: Path) -> Path:
    dirs = [str(hits[-1]) for pat in ('*-Iosevka-*', '*-nerd-fonts-caskaydia-cove-*', '*-dejavu-fonts-*')
            if (hits := [p for p in sorted(Path('/nix/store').glob(pat)) if p.is_dir() and not p.name.endswith('.drv')])]
    conf = dest / 'fonts.conf'
    conf.write_text(
        '<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd"><fontconfig>\n'
        '  <include ignore_missing="yes">/etc/fonts/conf.d</include>\n' + '\n'.join(f'  <dir>{d}</dir>' for d in dirs) + '\n'
        '  <cachedir prefix="xdg">fontconfig</cachedir>\n'
        '  <alias><family>Iosevka Term</family><prefer><family>Iosevka</family><family>CaskaydiaCove Nerd Font</family></prefer></alias>\n'
        '</fontconfig>\n'
    )
    return conf


def make_procedural_forest(path: Path, width: int = 640, height: int = 360) -> Path:
    def chunk(tag: bytes, payload: bytes) -> bytes:
        return struct.pack('>I', len(payload)) + tag + payload + struct.pack('>I', zlib.crc32(tag + payload) & 0xffffffff)

    raw = bytearray()
    for y in range(height):
        v = y / max(1, height - 1)
        raw.append(0)
        mist = math.exp(-((v - 0.42) / 0.12) ** 2) * 0.25
        for x in range(width):
            c = ((x * 13 + y * 29) % 15) - 7
            raw.extend((min(255, max(10, int(22 + 36 * (1 - v) + 52 * mist + c // 3))),
                        min(255, max(18, int(44 + 46 * (1 - v) + 60 * mist + c // 2))),
                        min(255, max(16, int(38 + 42 * (1 - v) + 58 * mist + c // 3)))))
    ihdr = struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)
    path.write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(bytes(raw), 6)) + chunk(b'IEND', b''))
    return path


def stop_group(proc: sp.Popen) -> None:
    for sig in (signal.SIGTERM, signal.SIGKILL):
        if proc.poll() is None:
            try:
                os.killpg(proc.pid, sig)
                proc.wait(timeout=2)
            except (ProcessLookupError, sp.TimeoutExpired):
                pass


@contextmanager
def managed_proc(argv: list[str], env: dict, log_path: Path):
    with log_path.open('wb') as log_f:
        proc = sp.Popen(argv, env=env, stdin=sp.DEVNULL, stdout=log_f, stderr=sp.STDOUT, start_new_session=True)
    try:
        yield proc
    finally:
        stop_group(proc)


@contextmanager
def private_xvfb(xvfb_bin: Path, root: Path):
    auth = root / 'Xauthority'
    fields = [b'', b'', b'MIT-MAGIC-COOKIE-1', os.urandom(16)]
    auth.write_bytes(b'\xff\xff' + b''.join(struct.pack('>H', len(x)) + x for x in fields))
    r_fd, w_fd = os.pipe()
    with (root / 'xvfb.log').open('wb') as log_f:
        proc = sp.Popen([str(xvfb_bin), '-displayfd', str(w_fd), '-screen', '0', '1960x900x24', '-noreset', '-nolisten', 'tcp', '-auth', str(auth)],
                        stdin=sp.DEVNULL, stdout=log_f, stderr=sp.STDOUT, pass_fds=(w_fd,), start_new_session=True)
    os.close(w_fd)
    try:
        with os.fdopen(r_fd, 'rb') as reader:
            if not select.select([reader], [], [], 10)[0]:
                raise RuntimeError('Xvfb timed out allocating DISPLAY')
            yield f':{reader.readline().strip().decode()}', str(auth)
    finally:
        stop_group(proc)


def peek_arena(shm_path: Path) -> dict | None:
    if not shm_path.is_file(): return None
    fd = os.open(shm_path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        raw = os.pread(fd, FEED_CONTROL.size, 0)
        if len(raw) < FEED_CONTROL.size: return None
        c = FEED_CONTROL.unpack(raw)
        if c[0] != 0x5349544B46454544 or (c[5] & 1) or c[7] == 0 or c[10] != 1: return None
        w, h, stride, side = c[2], c[3], c[4], c[9]
        base = 4096 + side * stride * h
        return {'width': w, 'height': h, 'gen': c[6], 'frame': c[7], 'pid': c[11],
                'leftRgba': tuple(os.pread(fd, 4, base + (h // 4) * stride + 32 * 4)),
                'topRightRgba': tuple(os.pread(fd, 4, base + (h // 4) * stride + (2 * w // 3) * 4)),
                'bottomRightRgba': tuple(os.pread(fd, 4, base + (3 * h // 4) * stride + (2 * w // 3) * 4))}
    finally:
        os.close(fd)


def write_qml_test(stage: Path, feed_dir: Path, forest_url: str, shader_url: str, control_url: str, proof_path: Path) -> Path:
    shutil.copyfile(REPO / 'components/effects/LivingGlassShelf.qml', stage / 'components/effects/LivingGlassShelf.qml')
    shutil.copyfile(REPO / 'utils/scripts/effectsDraft.mjs', stage / 'utils/scripts/effectsDraft.mjs')
    qml_file = stage / 'tests/qt/tst_livePapertoyFeed.qml'
    qml_file.parent.mkdir(parents=True, exist_ok=True)
    qml_file.write_text(f'''import QtQuick
import QtTest
import Sitka
import "../../components/effects"

TestCase {{
    id: tc
    name: "LivePapertoyFeed"; when: windowShown; visible: true; width: 640; height: 360
    readonly property string feedDir: {json.dumps(str(feed_dir))}
    readonly property url forestUrl: {json.dumps(forest_url)}
    readonly property url shaderUrl: {json.dumps(shader_url)}
    readonly property string controlUrl: {json.dumps(control_url)}
    readonly property string stageDir: {json.dumps(str(stage))}
    readonly property string proofPath: {json.dumps(str(proof_path))}
    property var proofPanels: []; property string metricsSummary: ""

    Item {{
        id: expectedComposite; width: 640; height: 360; visible: false
        Image {{ anchors.fill: parent; source: tc.forestUrl; fillMode: Image.PreserveAspectCrop; asynchronous: false; cache: false; sourceSize: Qt.size(640, 360) }}
        Rectangle {{ x: 213; y: 0; width: 427; height: 180; color: Qt.rgba(1.0, 0.5, 0.0, 0.5) }}
        Rectangle {{ x: 213; y: 180; width: 427; height: 180; color: Qt.rgba(0.0, 64 / 255, 1.0, 1.0) }}
    }}
    Item {{
        id: blackCrushComposite; width: 640; height: 360; visible: false
        Rectangle {{ anchors.fill: parent; color: "#000000" }}
        Rectangle {{ x: 213; y: 0; width: 427; height: 180; color: Qt.rgba(0.5, 0.25, 0.0, 1.0) }}
        Rectangle {{ x: 213; y: 180; width: 427; height: 180; color: Qt.rgba(0.0, 64 / 255, 1.0, 1.0) }}
    }}
    Item {{
        id: scene; anchors.fill: parent
        Image {{ anchors.fill: parent; source: tc.forestUrl; fillMode: Image.PreserveAspectCrop; asynchronous: false; cache: false; sourceSize: Qt.size(640, 360) }}
        ShaderEffectSource {{ anchors.fill: parent; visible: shelf.liveFeedReady; sourceItem: shelf.liveFeedReady ? feed : null; live: true; smooth: true }}
        LivingGlassShelf {{ id: shelf; anchors.fill: parent; viewSize: Qt.size(640, 360); barHeight: 36; drawerRect: Qt.rect(32, 36, 576, 292); preset: "jadeTint"; isDarkTheme: true; active: true; wallpaperSource: tc.forestUrl; shaderUrl: tc.shaderUrl }}
    }}
    WallpaperFeed {{ id: feed; visible: false; width: 640; height: 360; pollIntervalMs: 16; maxAgeMs: 2000; feedDir: tc.feedDir; outputName: "HEADLESS-1"; active: false }}
    Rectangle {{
        id: proofCanvas; visible: false; width: 1920; height: 500; color: "#0b1210"
        Text {{ x: 28; y: 18; text: "End-to-End Live PaperToy SITKFEED (640x360)  ->  Sitka.WallpaperFeed  ->  LivingGlassShelf"; font.family: "Iosevka Term"; font.pixelSize: 19; font.weight: Font.Bold; color: "#D6D5BC" }}
        Text {{ x: 28; y: 46; text: tc.metricsSummary; font.family: "Iosevka Term"; font.pixelSize: 12; color: "#8AB994" }}
        Row {{
            x: 24; y: 78; spacing: 18
            Repeater {{
                model: tc.proofPanels
                Rectangle {{
                    id: card; required property var modelData; width: 612; height: 396; radius: 6; color: "#131f1b"; border.width: 1; border.color: "#384630"
                    Image {{ x: 6; y: 6; width: 600; height: 338; source: card.modelData.url; fillMode: Image.PreserveAspectFit; asynchronous: false; cache: false }}
                    Text {{ x: 12; y: 352; text: card.modelData.title; font.family: "Iosevka Term"; font.pixelSize: 13; font.weight: Font.Bold; color: "#D6D5BC" }}
                    Text {{ x: 12; y: 372; text: card.modelData.detail; font.family: "Iosevka Term"; font.pixelSize: 11; color: "#C1C497" }}
                }}
            }}
        }}
    }}

    function maxDelta(a, b) {{ return 255 * Math.max(Math.abs(a.r - b.r), Math.abs(a.g - b.g), Math.abs(a.b - b.b)); }}
    function rgbStr(c) {{ return "(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + ")"; }}
    function saveItem(item, path) {{
        let done = false, ok = false;
        item.grabToImage(res => {{ ok = res.saveToFile(path); done = true; }});
        tryVerify(() => done && ok, 5000, "Failed saving " + path);
    }}
    function postSigterm() {{
        let done = false, status = 0;
        const xhr = new XMLHttpRequest();
        xhr.open("POST", tc.controlUrl + "/sigterm");
        xhr.onreadystatechange = function() {{ if (xhr.readyState === XMLHttpRequest.DONE) {{ status = xhr.status; done = true; }} }};
        xhr.send("");
        tryVerify(() => done, 6000); compare(status, 200);
    }}

    function test_endToEndPapertoyFeed() {{
        compare(scene.GraphicsInfo.api, GraphicsInfo.OpenGL);
        tryCompare(shelf, "staticWallpaperReady", true, 5000); tryCompare(shelf, "rendering", true, 5000); wait(40);
        const refPath = tc.stageDir + "/expected.png", crushPath = tc.stageDir + "/crush.png";
        saveItem(expectedComposite, refPath); saveItem(blackCrushComposite, crushPath);

        shelf.wallpaperSource = "file://" + refPath; tryCompare(shelf, "staticWallpaperReady", true, 4000); wait(40);
        const expectedGlass = grabImage(scene);
        shelf.wallpaperSource = "file://" + crushPath; tryCompare(shelf, "staticWallpaperReady", true, 4000); wait(40);
        const crushedGlass = grabImage(scene);
        shelf.wallpaperSource = tc.forestUrl; tryCompare(shelf, "staticWallpaperReady", true, 4000); wait(40);
        const staticBaseline = grabImage(scene);
        const p1 = tc.stageDir + "/phase1-static.png", p2 = tc.stageDir + "/phase2-live.png", p3 = tc.stageDir + "/phase3-fallback.png";
        staticBaseline.save(p1);

        feed.active = true;
        tryCompare(feed, "fresh", true, 6000);
        compare(feed.frameSize, Qt.size(640, 360));
        verify(feed.contentGeneration > 0);
        const liveGen = feed.contentGeneration;

        shelf.feedItem = feed;
        compare(shelf.liveFeedReady, true); compare(shelf.staticWallpaperReady, true);
        tryVerify(() => maxDelta(grabImage(scene).pixel(420, 108), expectedGlass.pixel(420, 108)) <= 4.0, 5000);
        wait(40);
        const liveImg = grabImage(scene);
        liveImg.save(p2);

        const leftTop = liveImg.pixel(110, 108), leftBot = liveImg.pixel(110, 252);
        const rightTop = liveImg.pixel(420, 108), rightBar = liveImg.pixel(420, 18), rightBot = liveImg.pixel(420, 252);
        const deltaLeft = Math.max(maxDelta(leftTop, staticBaseline.pixel(110, 108)), maxDelta(leftBot, staticBaseline.pixel(110, 252)));
        const deltaAmberRef = Math.max(maxDelta(rightTop, expectedGlass.pixel(420, 108)), maxDelta(rightBar, expectedGlass.pixel(420, 18)));
        const deltaAmberVsStatic = Math.max(maxDelta(rightTop, staticBaseline.pixel(420, 108)), maxDelta(rightBar, staticBaseline.pixel(420, 18)));
        const deltaBlueRef = maxDelta(rightBot, expectedGlass.pixel(420, 252));

        verify(deltaLeft <= 3.0, "Transparent alpha=0 zone diverged from static underlay: " + deltaLeft);
        verify(maxDelta(leftTop, crushedGlass.pixel(110, 108)) >= 8.0, "Transparent zone suffered black crush");
        verify(deltaAmberRef <= 4.5, "Translucent 50% amber zone diverged from source-over reference: " + deltaAmberRef);
        verify(maxDelta(rightTop, crushedGlass.pixel(420, 108)) >= 6.0, "Translucent 50% amber lost forest underlay contribution");
        verify(deltaAmberVsStatic >= 10.0, "Live amber shader missing from glass: " + deltaAmberVsStatic);
        verify(deltaBlueRef <= 4.5, "Opaque blue bottom zone diverged from reference: " + deltaBlueRef);
        verify(rightTop.r > rightTop.b && rightBot.b > rightBot.r + 0.12, "Orientation flipped: top=" + rgbStr(rightTop) + " bot=" + rgbStr(rightBot));

        postSigterm();
        tryCompare(feed, "fresh", false, 5000);
        compare(shelf.liveFeedReady, false); compare(shelf.staticWallpaperReady, true);
        tryVerify(() => maxDelta(grabImage(scene).pixel(420, 108), staticBaseline.pixel(420, 108)) <= 2.0
                     && maxDelta(grabImage(scene).pixel(420, 252), staticBaseline.pixel(420, 252)) <= 2.0, 5000);
        wait(30);
        const fallbackImg = grabImage(scene);
        fallbackImg.save(p3);
        const deltaFallback = Math.max(maxDelta(fallbackImg.pixel(110, 108), staticBaseline.pixel(110, 108)),
                                       maxDelta(fallbackImg.pixel(420, 108), staticBaseline.pixel(420, 108)),
                                       maxDelta(fallbackImg.pixel(420, 252), staticBaseline.pixel(420, 252)));
        verify(deltaFallback <= 2.0, "Post-SIGTERM fallback diverged from static baseline: " + deltaFallback);

        const rpt = {{
            freshBecameTrue: true, frameSize: [640, 360], contentGeneration: liveGen, freshAfterSigterm: feed.fresh,
            leftTransparentDeltaRgb8: Number(deltaLeft.toFixed(2)), topAmberRefDeltaRgb8: Number(deltaAmberRef.toFixed(2)),
            topAmberVsStaticDeltaRgb8: Number(deltaAmberVsStatic.toFixed(2)), bottomBlueRefDeltaRgb8: Number(deltaBlueRef.toFixed(2)),
            postSigtermFallbackDeltaRgb8: Number(deltaFallback.toFixed(2)),
            sampledGlassRgb: {{ leftTransparent: rgbStr(leftTop), topRightAmberBlend: rgbStr(rightTop),
                                bottomRightCobalt: rgbStr(rightBot), fallbackTopRight: rgbStr(fallbackImg.pixel(420, 108)) }}
        }};
        console.info("LIVE_FEED_REPORT " + JSON.stringify(rpt));
        tc.metricsSummary = "PASS  ·  frameSize=640x360  contentGen=" + liveGen + "  alpha=0 delta=" + rpt.leftTransparentDeltaRgb8
            + " RGB8  50%-amber source-over delta=" + rpt.topAmberRefDeltaRgb8 + " RGB8  bottom-blue delta=" + rpt.bottomBlueRefDeltaRgb8
            + " RGB8  post-SIGTERM fallback delta=" + rpt.postSigtermFallbackDeltaRgb8 + " RGB8";
        tc.proofPanels = [
            {{ url: "file://" + p1, title: "1. Static Forest Underlay Baseline", detail: "feed.active=false  ·  top-right glass " + rgbStr(staticBaseline.pixel(420, 108)) }},
            {{ url: "file://" + p2, title: "2. Live PaperToy SITKFEED + Forest Underlay", detail: "fresh=true 640x360  ·  left " + rgbStr(leftTop) + "  top-amber " + rgbStr(rightTop) + "  bot-blue " + rgbStr(rightBot) }},
            {{ url: "file://" + p3, title: "3. Post-SIGTERM Smooth Fallback", detail: "fresh=false  ·  restored static forest glass " + rgbStr(fallbackImg.pixel(420, 108)) + " (delta " + rpt.postSigtermFallbackDeltaRgb8 + ")" }}
        ];
        proofCanvas.visible = true; wait(60); saveItem(proofCanvas, tc.proofPath); proofCanvas.visible = false;
    }}
}}
''')
    return qml_file


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--papertoy', type=Path, default=DEFAULT_PAPERTOY)
    ap.add_argument('--out', type=Path, default=DEFAULT_OUT)
    ap.add_argument('--forest-backdrop', type=Path, default=DEFAULT_FOREST)
    ap.add_argument('--egl-vendor', type=Path, default=None)
    args = ap.parse_args()

    papertoy = args.papertoy.resolve(strict=True)
    out_dir = args.out.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    proof_path = out_dir / 'live-feed-proof.png'

    runner = find_tool('QMLTESTRUNNER', 'qmltestrunner', '*-qtdeclarative-6*/bin/qmltestrunner')
    qml_root = runner.parents[1]
    qtbase_root = Path(qt_core_lib(runner)).parents[1]
    qt_ver = re.search(r'-(\d+\.\d+\.\d+)$', qml_root.name)
    exact_qsb = sorted(Path('/nix/store').glob(f'*-qtshadertools-{qt_ver.group(1)}/bin/qsb')) if qt_ver else []
    qsb = exact_qsb[-1] if exact_qsb else find_tool('QSB', 'qsb', '*-qtshadertools-6*/bin/qsb')
    xvfb = find_tool('XVFB', 'Xvfb', '*-xorg-server-*/bin/Xvfb')
    sway = find_tool('SWAY', 'sway', '*-sway-unwrapped-*/bin/sway')
    swaymsg = sway.with_name('swaymsg') if sway.with_name('swaymsg').is_file() else find_tool('SWAYMSG', 'swaymsg', '*-sway-unwrapped-*/bin/swaymsg')
    egl_vendor = discover_egl_vendor(args.egl_vendor)
    sitka_qml_dir = ensure_sitka_feed_qml(runner, qml_root, qtbase_root)

    with tempfile.TemporaryDirectory(prefix='sitka-pt-live-', dir=Path('/tmp')) as tmp, ExitStack() as stack:
        root = Path(tmp)
        for sub in ('run', 'home', 'cfg', 'cache', 'state', 'sitka-feed', 'stage/components/effects', 'stage/utils/scripts'):
            (root / sub).mkdir(parents=True, mode=0o700, exist_ok=True)
        feed_dir, stage = root / 'sitka-feed', root / 'stage'
        fonts_conf = write_fonts_conf(stage)
        forest_url = (args.forest_backdrop.resolve().as_uri() if args.forest_backdrop.is_file()
                      else make_procedural_forest(stage / 'procedural-forest.png').as_uri())
        shelf_qsb = stage / 'living-glass-shelf.frag.qsb'
        sp.run([str(qsb), '--glsl', '100 es,120,150', '-o', str(shelf_qsb),
                str(REPO / 'plugin/src/Sitka/shaders/living-glass-shelf.frag')], check=True, capture_output=True, text=True)

        (root / 'sway.conf').write_text('xwayland disable\noutput HEADLESS-1 mode 1280x720 pos 0 0\n')
        wl_env = {'PATH': f'{sway.parent}:{os.environ.get("PATH", "")}', 'USER': os.environ.get('USER', 'fin'),
                  'HOME': str(root / 'home'), 'XDG_RUNTIME_DIR': str(root / 'run'), 'XDG_CONFIG_HOME': str(root / 'cfg'),
                  'XDG_CACHE_HOME': str(root / 'cache'), 'XDG_STATE_HOME': str(root / 'state'), 'LC_ALL': 'C.UTF-8',
                  'WLR_BACKENDS': 'headless', 'WLR_HEADLESS_OUTPUTS': '1', 'WLR_RENDERER': 'pixman',
                  'WLR_LIBINPUT_NO_DEVICES': '1', 'LIBGL_ALWAYS_SOFTWARE': '1'}
        sway_proc = stack.enter_context(managed_proc([str(sway), '-c', str(root / 'sway.conf')], wl_env, root / 'sway.log'))

        def find_sockets():
            if sway_proc.poll() is not None:
                raise RuntimeError(f'Headless sway exited early: {(root / "sway.log").read_text(errors="replace")}')
            ipc = [p for p in (root / 'run').glob('sway-ipc.*.sock') if p.is_socket()]
            wl = [p for p in (root / 'run').glob('wayland-*') if p.is_socket()]
            return (ipc[0], wl[0]) if ipc and wl else None

        ipc_sock, wl_sock = wait_until('headless Sway sockets', find_sockets)
        wl_env.update(SWAYSOCK=str(ipc_sock), WAYLAND_DISPLAY=wl_sock.name)
        outputs = json.loads(sp.run([str(swaymsg), '-r', '-t', 'get_outputs'], env=wl_env, capture_output=True, text=True, check=True).stdout)
        if not any(o.get('name') == 'HEADLESS-1' and o.get('active') for o in outputs):
            raise RuntimeError(f'Expected active HEADLESS-1 output, got {outputs}')

        (root / 'translucent-feed.glsl').write_text(LIVE_SHADER_GLSL)
        pt_proc = stack.enter_context(managed_proc(
            [str(papertoy), '--backend', 'wayland', '--no-audio', '--frame-rate', '15',
             '--feed-dir', str(feed_dir), '--output', 'HEADLESS-1', str(root / 'translucent-feed.glsl')],
            {**wl_env, '__EGL_VENDOR_LIBRARY_FILENAMES': str(egl_vendor)}, root / 'papertoy.log',
        ))
        arena_info = wait_until('PaperToy SITKFEED publication on HEADLESS-1', lambda: (
            (_ for _ in ()).throw(RuntimeError(f'PaperToy exited early:\n{(root / "papertoy.log").read_text(errors="replace")}'))
            if pt_proc.poll() is not None else peek_arena(feed_dir / 'HEADLESS-1/feed.shm')
        ), timeout=12.0)

        pt_exit = {'code': None}

        class ControlHandler(BaseHTTPRequestHandler):
            def log_message(self, *_args): pass
            def do_POST(self):
                if self.path == '/sigterm':
                    if pt_proc.poll() is None:
                        pt_proc.send_signal(signal.SIGTERM)
                        pt_exit['code'] = pt_proc.wait(timeout=4)
                    else:
                        pt_exit['code'] = pt_proc.returncode
                    self.send_response(200); self.end_headers(); self.wfile.write(b'ok')
                else:
                    self.send_response(404); self.end_headers()

        httpd = HTTPServer(('127.0.0.1', 0), ControlHandler)
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        stack.callback(httpd.shutdown)

        qml_test = write_qml_test(stage, feed_dir, forest_url, shelf_qsb.as_uri(), f'http://127.0.0.1:{httpd.server_address[1]}', proof_path)
        display, xauth = stack.enter_context(private_xvfb(xvfb, root))
        qt_env = {**os.environ, 'DISPLAY': display, 'XAUTHORITY': xauth, 'FONTCONFIG_FILE': str(fonts_conf), 'LC_ALL': 'C.UTF-8',
                  'QT_QPA_PLATFORM': 'xcb', 'QT_QPA_PLATFORMTHEME': 'generic', 'QT_QUICK_BACKEND': 'rhi', 'QSG_RHI_BACKEND': 'opengl',
                  'LIBGL_ALWAYS_SOFTWARE': '1', '__GLX_VENDOR_LIBRARY_NAME': 'mesa',
                  'QML_IMPORT_PATH': f'{sitka_qml_dir}:{stage}:{qml_root / "lib/qt-6/qml"}',
                  'QML2_IMPORT_PATH': f'{sitka_qml_dir}:{stage}:{qml_root / "lib/qt-6/qml"}',
                  'XDG_RUNTIME_DIR': str(root / 'run'), 'XDG_CACHE_HOME': str(root / 'cache'),
                  'XDG_CONFIG_HOME': str(root / 'cfg'), 'HOME': str(root / 'home')}
        qt_env.pop('WAYLAND_DISPLAY', None)
        if pdirs := [str(p / 'lib/qt-6/plugins') for p in (qtbase_root, qml_root) if (p / 'lib/qt-6/plugins').is_dir()]:
            qt_env['QT_PLUGIN_PATH'] = ':'.join(pdirs)
        if Path('/run/opengl-driver/lib/dri').is_dir():
            qt_env['LIBGL_DRIVERS_PATH'] = '/run/opengl-driver/lib/dri'
            qt_env['LD_LIBRARY_PATH'] = f'/run/opengl-driver/lib:{qt_env["LD_LIBRARY_PATH"]}' if qt_env.get('LD_LIBRARY_PATH') else '/run/opengl-driver/lib'

        res = sp.run([str(runner), '-import', str(sitka_qml_dir), '-import', str(stage), '-input', str(qml_test)],
                     env=qt_env, capture_output=True, text=True, timeout=60)
        combined = (res.stdout or '') + (res.stderr or '')
        if res.returncode != 0 or any(bad in combined for bad in ('QWARN', 'ReferenceError', 'TypeError')):
            sys.stderr.write(combined + '\n--- papertoy.log ---\n' + (root / 'papertoy.log').read_text(errors='replace'))
            raise SystemExit(f'FAIL: live PaperToy -> Sitka feed QML verification failed (status={res.returncode})')

    report = next((json.loads(l.split('LIVE_FEED_REPORT ', 1)[1]) for l in combined.splitlines() if 'LIVE_FEED_REPORT ' in l), None)
    if not report or pt_exit['code'] != 0:
        raise SystemExit(f'FAIL: missing report or non-zero SIGTERM exit ({pt_exit["code"]})')
    png_bytes = proof_path.read_bytes()
    pw, ph = struct.unpack('>II', png_bytes[16:24])
    (out_dir / 'live-feed-report.json').write_text(json.dumps({
        'arena': arena_info, 'papertoySigtermExit': pt_exit['code'], 'qtVerification': report,
        'proofPng': {'path': str(proof_path), 'width': pw, 'height': ph, 'bytes': len(png_bytes)},
    }, indent=2) + '\n')

    print('PASS: End-to-end live PaperToy -> Sitka.WallpaperFeed -> LivingGlassShelf verified!')
    print(f'  PaperToy arena (HEADLESS-1): {arena_info["width"]}x{arena_info["height"]} gen={arena_info["gen"]} '
          f'left={arena_info["leftRgba"]} topRight={arena_info["topRightRgba"]} bottomRight={arena_info["bottomRightRgba"]}')
    print(f'  Sitka.WallpaperFeed:         fresh=true -> {report["frameSize"][0]}x{report["frameSize"][1]} '
          f'contentGeneration={report["contentGeneration"]} -> SIGTERM exit={pt_exit["code"]} -> fresh={report["freshAfterSigterm"]}')
    print(f'  LivingGlassShelf OpenGL RGB: left(alpha=0)={report["sampledGlassRgb"]["leftTransparent"]} (delta {report["leftTransparentDeltaRgb8"]} RGB8), '
          f'top(50% amber+forest)={report["sampledGlassRgb"]["topRightAmberBlend"]} (ref delta {report["topAmberRefDeltaRgb8"]} RGB8), '
          f'bottom(opaque blue)={report["sampledGlassRgb"]["bottomRightCobalt"]} (ref delta {report["bottomBlueRefDeltaRgb8"]} RGB8)')
    print(f'  Post-SIGTERM fallback:       restored={report["sampledGlassRgb"]["fallbackTopRight"]} (delta {report["postSigtermFallbackDeltaRgb8"]} RGB8)')
    print(f'  Visual proof PNG:            {proof_path} ({pw}x{ph}, {len(png_bytes)} bytes)')


if __name__ == '__main__':
    main()
