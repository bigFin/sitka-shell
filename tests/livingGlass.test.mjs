import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { delimiter, join } from 'node:path';
import { pathToFileURL } from 'node:url';

const qt = process.env.QMLTESTRUNNER
    || (process.env.PATH || '').split(delimiter).map(p => join(p, 'qmltestrunner')).find(existsSync);
// Run the pixel assertions under a private Xvfb with Mesa, not Qt's software backend.
const renderPixels = process.env.SITKA_LIVING_GLASS_GL === '1';
const qmlPaths = [process.env.QML_IMPORT_PATH, process.env.QML2_IMPORT_PATH, process.env.SITKA_LIB_DIR]
    .filter(Boolean).flatMap(s => s.split(delimiter));
const hasSitkaPlugin = qmlPaths.some(p => existsSync(join(p, 'Sitka', 'qmldir')));
const skipReason = !qt
    ? 'run in nix develop for qmltestrunner'
    : (!hasSitkaPlugin ? 'Sitka QML plugin not found in QML_IMPORT_PATH' : false);

// Valid 1x1 solid-white RGBA PNG for static wallpaper tests.
const TINY_PNG = Buffer.from(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGP4DwQACfsD/fteaysAAAAASUVORK5CYII=',
    'base64'
);

const FEED_WRITER_PY = `
import fcntl, mmap, os, select, struct, sys, time
MAGIC, VERSION, HEADER, W, H = 0x5349544B46454544, 1, 4096, 64, 36
STRIDE, FMT = W * 4, '<QIIIIQQQQIIiI'
PAYLOAD = STRIDE * H
TOTAL = HEADER + 2 * PAYLOAD
assert struct.calcsize(FMT) == 72

feed_dir = sys.argv[1]
out_dir = os.path.join(feed_dir, 'DP-1')
os.makedirs(out_dir, mode=0o700, exist_ok=True)
os.chmod(feed_dir, 0o700); os.chmod(out_dir, 0o700)
shm_path = os.path.join(out_dir, 'feed.shm')
fd = os.open(shm_path, os.O_CREAT | os.O_RDWR, 0o600)
os.chmod(shm_path, 0o600); os.ftruncate(fd, TOTAL)
fcntl.lockf(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
mm = mmap.mmap(fd, TOTAL, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE)
seq, content_gen, frame_index, side, pid = 0, 1, 1, 0, os.getpid()

def publish(write_pixels=True):
    global seq
    seq += 1
    struct.pack_into('<Q', mm, 24, seq)
    if write_pixels:
        opaque = bytes([40, 180, 120, 255]) * W
        alpha_bands = bytes([240, 50, 190, 0]) * 20 + bytes([192, 80, 40, 128]) * 24 + bytes([12, 128, 48, 255]) * 20
        rgba = (opaque if content_gen == 1 else alpha_bands) * H
        mm[HEADER + side * PAYLOAD:HEADER + (side + 1) * PAYLOAD] = rgba
    stamp = time.clock_gettime_ns(time.CLOCK_MONOTONIC)
    struct.pack_into(FMT, mm, 0, MAGIC, VERSION, W, H, STRIDE, seq, content_gen, frame_index, stamp, side, 1, pid, 0)
    seq += 1
    struct.pack_into('<Q', mm, 24, seq)

publish(True)
sys.stdout.write('ready\\n'); sys.stdout.flush()
while True:
    if select.select([sys.stdin], [], [], 0.1)[0]:
        line = sys.stdin.readline()
        if not line: break
        if line.strip() == 'bump':
            content_gen += 1; frame_index += 1; side ^= 1
            publish(True)
            sys.stdout.write(f'bumped {content_gen}\\n'); sys.stdout.flush()
    else:
        publish(False)
`;

function waitForLine(stream, prefix, timeoutMs = 5000) {
    return new Promise((resolve, reject) => {
        let buf = '';
        const cleanup = () => { clearTimeout(timer); stream.off('data', onData); stream.off('close', onClose); };
        const timer = setTimeout(() => { cleanup(); reject(new Error(`timeout waiting for "${prefix}": ${buf}`)); }, timeoutMs);
        const onData = chunk => {
            buf += chunk.toString('utf8');
            const hit = buf.split('\n').find(l => l.startsWith(prefix));
            if (hit) { cleanup(); resolve(hit); }
        };
        const onClose = () => { cleanup(); reject(new Error(`closed before "${prefix}": ${buf}`)); };
        stream.on('data', onData);
        stream.on('close', onClose);
    });
}

function runAsync(cmd, args, opts) {
    return new Promise((resolve, reject) => {
        const child = spawn(cmd, args, opts);
        let stdout = '', stderr = '';
        child.stdout.on('data', d => { stdout += d.toString('utf8'); });
        child.stderr.on('data', d => { stderr += d.toString('utf8'); });
        child.on('error', reject);
        child.on('close', (status, signal) => resolve({ status, signal, stdout, stderr }));
    });
}

test('LivingGlassShelf and Sitka.WallpaperFeed lifecycle' + (renderPixels ? ' and OpenGL pixels' : ''), {
    skip: renderPixels ? false : skipReason,
}, async t => {
    assert.ok(qt && hasSitkaPlugin, String(skipReason));
    const dir = mkdtempSync(join(tmpdir(), 'sitka-living-glass-'));
    let writer = null, server = null;
    t.after(async () => {
        if (server) await new Promise(r => server.close(r));
        if (writer && writer.exitCode === null) writer.kill('SIGKILL');
        rmSync(dir, { recursive: true, force: true });
    });

    for (const sub of ['components/effects', 'utils/scripts', 'tests/qt'])
        mkdirSync(join(dir, sub), { recursive: true });
    const feedDir = join(dir, 'sitka-feed');
    mkdirSync(feedDir, { mode: 0o700 });

    const stage = (rel, srcUrl) => writeFileSync(join(dir, rel), readFileSync(new URL(srcUrl, import.meta.url)));
    stage('components/effects/LivingGlassShelf.qml', '../components/effects/LivingGlassShelf.qml');
    stage('utils/scripts/effectsDraft.mjs', '../utils/scripts/effectsDraft.mjs');
    stage('tests/qt/tst_livingGlass.qml', 'qt/tst_livingGlass.qml');

    const shaderPath = join(dir, 'shelf.frag.qsb');
    if (renderPixels) {
        assert.ok(process.env.DISPLAY, 'OpenGL pixel tests need a private Xvfb DISPLAY');
        const qsb = process.env.QSB || 'qsb';
        const src = new URL('../plugin/src/Sitka/shaders/living-glass-shelf.frag', import.meta.url);
        const result = await runAsync(qsb, ['--glsl', '100 es,120,150', '-o', shaderPath, src.pathname]);
        assert.equal(result.status, 0, result.stderr);
    }

    const pngPath = join(dir, 'wall.png');
    const writerPath = join(dir, 'feed_writer.py');
    writeFileSync(pngPath, TINY_PNG);
    writeFileSync(writerPath, FEED_WRITER_PY);

    function writePpm(name, bands) {
        const path = join(dir, `${name}.ppm`);
        const row = bands.flatMap(([width, ...rgb]) => Array.from({ length: width }, () => rgb).flat());
        writeFileSync(path, Buffer.concat([Buffer.from('P6\n64 36\n255\n'), Buffer.from(Array(36).fill(row).flat())]));
        return pathToFileURL(path).href;
    }
    const underlay = writePpm('underlay', [[64, 16, 40, 100]]);
    const blendReference = writePpm('source-over', [[20, 16, 40, 100], [24, 104, 60, 70], [20, 12, 128, 48]]);
    const black = writePpm('black', [[64, 0, 0, 0]]);
    const referenceUrls = (process.env.SITKA_LIVING_GLASS_REFERENCES ?? '').split(delimiter)
        .filter(Boolean).map(path => pathToFileURL(path).href);

    writer = spawn('python3', [writerPath, feedDir], { stdio: ['pipe', 'pipe', 'pipe'] });
    let writerErr = '';
    writer.stderr.on('data', d => { writerErr += d.toString('utf8'); });
    const writerExit = new Promise(resolve => writer.once('exit', resolve));
    await waitForLine(writer.stdout, 'ready');

    server = createServer(async (req, res) => {
        try {
            if (req.method === 'POST' && req.url === '/bump') {
                const ack = waitForLine(writer.stdout, 'bumped 2');
                writer.stdin.write('bump\n');
                await ack;
                res.writeHead(200).end('ok');
                return;
            }
            if (req.method === 'POST' && req.url === '/kill') {
                writer.kill('SIGKILL');
                await writerExit;
                res.writeHead(200).end('killed');
                return;
            }
            res.writeHead(404).end('not found');
        } catch (err) {
            res.writeHead(500).end(String(err));
        }
    });
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    const { port } = server.address();

    writeFileSync(
        join(dir, 'tests/qt/TestConfig.qml'),
        `import QtQuick\nQtObject {\n`
        + `    readonly property string feedDir: ${JSON.stringify(feedDir)}\n`
        + `    readonly property url wallpaperUrl: ${JSON.stringify(pathToFileURL(pngPath).href)}\n`
        + `    readonly property string controlUrl: ${JSON.stringify(`http://127.0.0.1:${port}`)}\n`
        + `    readonly property bool renderPixels: ${renderPixels}\n`
        + `    readonly property url shaderUrl: ${JSON.stringify(pathToFileURL(shaderPath).href)}\n`
        + `    readonly property url underlay: ${JSON.stringify(underlay)}\n`
        + `    readonly property url blendReference: ${JSON.stringify(blendReference)}\n`
        + `    readonly property url black: ${JSON.stringify(black)}\n`
        + `    readonly property var referenceUrls: ${JSON.stringify(referenceUrls)}\n`
        + `    readonly property string evidenceDir: ${JSON.stringify(process.env.SITKA_LIVING_GLASS_EVIDENCE ?? '')}\n`
        + `}\n`
    );

    const env = {
        ...process.env,
        QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic', QT_QUICK_BACKEND: 'software',
        XDG_RUNTIME_DIR: dir, XDG_CACHE_HOME: dir, XDG_CONFIG_HOME: dir,
        DBUS_SYSTEM_BUS_ADDRESS: `unix:path=${join(dir, 'no-bus')}`,
        DBUS_SESSION_BUS_ADDRESS: `unix:path=${join(dir, 'no-bus')}`,
    };
    delete env.WAYLAND_DISPLAY;
    if (renderPixels) {
        env.QT_QPA_PLATFORM = 'xcb';
        env.QT_QUICK_BACKEND = 'rhi';
        env.QSG_RHI_BACKEND = 'opengl';
        env.LIBGL_ALWAYS_SOFTWARE = '1';
    } else {
        delete env.DISPLAY;
    }

    const result = await runAsync(qt, ['-input', join(dir, 'tests/qt')], { env });
    const log = result.stdout + result.stderr;
    assert.equal(result.status, 0, `${log}\nwriter stderr:\n${writerErr}`);
    assert.doesNotMatch(log, /QWARN|ReferenceError|TypeError/, log);
    assert.match(log, /0 failed, 0 skipped/, log);
    for (const name of [
        'test_01_inactiveAndOff', 'test_02_missingWallpaperFallback',
        'test_03_validStaticWallpaper', 'test_04_vellumPixels', 'test_05_wallpaperFeedLifecycle',
    ]) {
        assert.ok(log.includes(`PASS   : qmltestrunner::LivingGlass::${name}()`), log);
    }
    t.diagnostic(log.match(/Totals: .*/)?.[0] ?? '');
    for (const line of log.split('\n').filter(s => s.includes('PIXEL_EVIDENCE '))) t.diagnostic(line);
});
