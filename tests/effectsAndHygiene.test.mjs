import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, dirname, join } from 'node:path';

const qs = (process.env.PATH || '').split(delimiter).map(dir => join(dir, 'qs')).find(existsSync);
const runtime = { skip: !qs && 'run with Quickshell (qs) on PATH' };

function fixture(t) {
    const dir = mkdtempSync(join(tmpdir(), 'sitka-hygiene-'));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    const write = (file, text) => {
        const path = join(dir, file);
        mkdirSync(dirname(path), { recursive: true });
        writeFileSync(path, text);
    };
    const stage = file => write(file, readFileSync(new URL(`../${file}`, import.meta.url)));
    mkdirSync(join(dir, 'run'), { mode: 0o700 });
    const env = {
        PATH: process.env.PATH, LANG: 'C.UTF-8', HOME: dir,
        XDG_CONFIG_HOME: dir, XDG_DATA_HOME: dir, XDG_DATA_DIRS: dir,
        XDG_CACHE_HOME: dir, XDG_RUNTIME_DIR: join(dir, 'run'),
        XDG_STATE_HOME: join(dir, 'state with spaces'),
        QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic', QT_QUICK_BACKEND: 'software',
        DBUS_SESSION_BUS_ADDRESS: `unix:path=${dir}/no-bus`, DBUS_SYSTEM_BUS_ADDRESS: `unix:path=${dir}/no-bus`,
    };
    function run(body) {
        write('shell.qml', `import QtQuick\nimport Quickshell\n${body}`);
        const result = spawnSync(qs, ['--no-color', '-p', dir], { env, encoding: 'utf8', timeout: 6000 });
        const log = result.stdout + result.stderr;
        assert.ok(!result.error, `${result.error}\n${log}`);
        assert.equal(result.status, 0, log);
        assert.match(log, /HYGIENE_OK/, log);
        return log;
    }
    return { dir, env, write, stage, run };
}

test('both wallpaper textures fit the oriented cap without stretching', runtime, t => {
    const { run, stage, write } = fixture(t);
    for (const component of ['WallpaperTextureHub', 'LivingGlassShelf'])
        stage(`components/effects/${component}.qml`);
    stage('utils/scripts/effectsDraft.mjs');
    write('components/effects/wall.ppm', 'P3\n1 1\n255\n12 34 56\n');
    run(`import "components/effects"
ShellRoot {
    WallpaperTextureHub {
        id: hub
        active: true; allowSoftwareRenderer: true; wallpaperSource: "wall.ppm"
    }
    LivingGlassShelf {
        id: shelf
        active: true; allowSoftwareRenderer: true; wallpaperSource: "wall.ppm"
        preset: "jadeTint"; shaderUrl: ""
    }
    Timer {
        interval: 20; running: true; repeat: true
        onTriggered: {
            if (!hub.staticWallpaperReady || !shelf.staticWallpaperReady) return;
            stop();
            // Rebind the same instances across output rotations, as the shell does.
            for (const [w, h, cappedW, cappedH] of [[1440, 3440, 804, 1920], [3440, 1440, 1920, 804],
                    [2160, 3840, 1080, 1920], [3840, 2160, 1920, 1080], [800, 600, 800, 600],
                    [1600, 1600, 1080, 1080], [0, 0, 1, 1]]) {
                for (const effect of [hub, shelf]) {
                    effect.viewSize = Qt.size(w, h);
                    const texture = effect.staticTexture;
                    if (!texture) { console.error("static texture not created"); Qt.exit(1); return; }
                    for (const size of [texture.textureSize, texture.sourceItem.sourceSize]) {
                        if (size.width !== cappedW || size.height !== cappedH) {
                            console.error(w + "x" + h + ": expected " + cappedW + "x" + cappedH + ", got " + size);
                            Qt.exit(1); return;
                        }
                    }
                }
            }
            console.log("HYGIENE_OK"); Qt.quit();
        }
    }
}`);
});

test('app icons use only usable names or an empty source', runtime, t => {
    const { run, stage, write } = fixture(t);
    stage('utils/Icons.qml');
    write('applications/sitka-hygiene.desktop', '[Desktop Entry]\nType=Application\nName=Sitka Hygiene\nExec=true\nIcon=sitka-hygiene-icon\n');
    write('applications/sitka-no-icon.desktop', '[Desktop Entry]\nType=Application\nName=Sitka No Icon\nExec=true\n');
    run(`import qs.utils
ShellRoot {
    Timer {
        interval: 20; running: true; repeat: true
        onTriggered: {
            if (!DesktopEntries.heuristicLookup("sitka-hygiene") || !DesktopEntries.heuristicLookup("sitka-no-icon")) return;
            stop();
            const fallback = Quickshell.iconPath("image-missing");
            for (const [args, expected] of [
                [[], ""], [[undefined, undefined], ""], [["", ""], ""], [["undefined", "undefined"], ""],
                [["sitka-unregistered"], ""], [["sitka-unregistered", "image-missing"], fallback],
                [["sitka-no-icon", "image-missing"], fallback], [["", "image-missing"], fallback],
                [[undefined, "image-missing"], fallback],
                [["sitka-hygiene"], Quickshell.iconPath("sitka-hygiene-icon", "sitka-hygiene")],
                [["sitka-hygiene", "undefined"], Quickshell.iconPath("sitka-hygiene-icon", "sitka-hygiene")],
                [["sitka-hygiene", "image-missing"], Quickshell.iconPath("sitka-hygiene-icon", "image-missing")]
            ]) {
                const actual = Icons.getAppIcon(...args);
                if (actual !== expected) {
                    console.error(JSON.stringify(args) + ": expected " + expected + ", got " + actual);
                    Qt.exit(1); return;
                }
            }
            console.log("HYGIENE_OK"); Qt.quit();
        }
    }
}`);
});

test('wallpaper state survives first save, replacement and clearing across restarts', runtime, t => {
    const { dir, env, run, stage, write } = fixture(t);
    stage('services/Wallpapers.qml');
    stage('utils/Paths.qml');
    // Stub only the search model and unrelated configuration; the service uses real Quickshell I/O.
    write('utils/Searcher.qml', 'import QtQuick\nItem { property var list; property bool useFuzzy; property var extraOpts }');
    write('config/Config.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var launcher: ({ useFuzzy: { wallpapers: false } }) }');
    write('Sitka/qmldir', 'module Sitka\nFileSystemModel 1.0 FileSystemModel.qml');
    write('Sitka/FileSystemModel.qml', 'import QtQuick\nQtObject {\n enum Filter { Images }\n property bool recursive; property string path; property int filter; property var entries: []\n}');
    env.QML_IMPORT_PATH = dir;
    env.SITKA_WALLPAPERS_DIR = dir;
    const path = join(env.XDG_STATE_HOME, 'sitka', 'wallpaper', 'path.txt');
    const first = join(dir, "first's wallpaper $1.png");
    const second = join(dir, 'second wallpaper.png');

    function session(expected, next) {
        const log = run(`import Quickshell.Io
import qs.services
ShellRoot {
    Timer { interval: 2500; running: true; onTriggered: { console.error("Timed out checking wallpaper state"); Qt.exit(1); } }
    FileView { id: observed; path: Wallpapers.currentNamePath; printErrors: false; blockAllReads: true }
    Timer {
        interval: 20; running: true; repeat: true
        onTriggered: {
            if (Wallpapers.current !== ${JSON.stringify(expected)}) return;
            ${next === undefined ? '' : `Wallpapers.setWallpaper(${JSON.stringify(next)});`}
            if (Wallpapers.current !== ${JSON.stringify(next ?? expected)}) {
                console.error("wallpaper did not update immediately"); Qt.exit(1); return;
            }
            stop();
            ${next === undefined ? 'console.log("HYGIENE_OK"); Qt.quit();' : 'checkFile.start();'}
        }
    }
    Timer {
        id: checkFile
        interval: 20; repeat: true
        onTriggered: {
            observed.reload();
            if (observed.loaded && observed.text() === ${JSON.stringify(next ?? '')}) {
                stop(); console.log("HYGIENE_OK"); Qt.quit();
            }
        }
    }
}`);
        if (next !== undefined) assert.equal(readFileSync(path, 'utf8'), next);
        return log;
    }

    const startup = session('');
    assert.equal(existsSync(dirname(path)), false);
    const firstSave = session('', first);
    assert.doesNotMatch(startup, /Read of .*path\.txt.*failed/i);
    assert.doesNotMatch(firstSave, /Could not (load|save) wallpaper state/i);
    session(first, second);
    session(second, '');
    session('');
});
