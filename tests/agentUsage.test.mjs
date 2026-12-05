import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { stageTopBar } from './fixtures/topBar.mjs';

const qs = process.env.QUICKSHELL || process.env.PATH.split(':').map(dir => join(dir, 'quickshell')).find(existsSync);
for (const scenario of ['handshake and reuse', 'retry rejected handshake', 'late initialize requires a fresh CLI', 'CLI unavailable', 'weekly zero then only a model limit', 'shared bar and dashboard demand', 'failed read and disconnected CLI', 'silent CLI expires the dial and recovers']) {
    test(`Codex quota session: ${scenario}`, {
        skip: !qs && 'Quickshell is required for the service integration test',
    }, t => {
        const dir = mkdtempSync(join(tmpdir(), 'q-'));
        const rejectFirst = scenario === 'retry rejected handshake';
        const lateInitialize = scenario === 'late initialize requires a fresh CLI';
        const unavailable = scenario === 'CLI unavailable';
        const weekly = scenario === 'weekly zero then only a model limit';
        const shared = scenario === 'shared bar and dashboard demand';
        const failed = scenario === 'failed read and disconnected CLI';
        const stalled = scenario === 'silent CLI expires the dial and recovers';
        try {
            for (const sub of ['services', 'utils/scripts', 'config', 'bin', 'run'])
                mkdirSync(join(dir, sub), { recursive: true, mode: 0o700 });
            for (const file of ['services/AgentUsage.qml', 'utils/scripts/shellParse.js'])
                copyFileSync(new URL('../' + file, import.meta.url), join(dir, file));
            if (stalled) {
                mkdirSync(join(dir, 'bar'));
                stageTopBar(join(dir, 'bar'), { liveUsage: true });
            }
            writeFileSync(join(dir, 'services/qmldir'), 'singleton AgentUsage AgentUsage.qml\n');
            // Exercise the shipped service schema, including a legacy JSON setting.
            writeFileSync(join(dir, 'config/qmldir'), 'singleton Config Config.qml\nServiceConfig ServiceConfig.qml\n');
            copyFileSync(new URL('../config/ServiceConfig.qml', import.meta.url), join(dir, 'config/ServiceConfig.qml'));
            writeFileSync(join(dir, 'shell.json'), JSON.stringify({services: {agentUsage: {
                showCodex: !shared, showAdditionalCodexLimits: weekly, showClaude: shared, showAntigravity: true,
            }}}));
            writeFileSync(join(dir, 'config/Config.qml'), `pragma Singleton
import Quickshell
import Quickshell.Io
Singleton {
    property alias services: adapter.services
    FileView { path: Quickshell.shellDir + "/shell.json"; blockLoading: true
        JsonAdapter { id: adapter; property ServiceConfig services: ServiceConfig {} }
    }
}`);
            // Record attempted dispatch without staging the retired helper or a real CLI.
            for (const exe of ['python3', 'agy']) writeFileSync(join(dir, 'bin', exe),
                `#!${process.execPath}\nrequire('node:fs').appendFileSync(process.env.TRACE, ${JSON.stringify(exe + '\n')});`, {mode: 0o700});
            // Isolate both ends of the pipe: use the shipped QML Process, never real credentials or a CLI on the host.
            writeFileSync(join(dir, 'bin/codex'), `#!${unavailable ? join(dir, 'not-installed') : process.execPath}
const { appendFileSync, existsSync } = require('node:fs');
const { createInterface } = require('node:readline');
const launches = process.env.TRACE + '.pids', firstSession = !existsSync(launches);
appendFileSync(launches, process.pid + '\\n');
// Validate the shipped argv before answering RPC, just like the real CLI.
require('node:assert/strict').deepEqual(process.argv.slice(2), ['-s', 'read-only', '-a', 'never', 'app-server']);
let rejected = false, initialized = false, reads = 0, stalledId;
createInterface({ input: process.stdin }).on('line', line => {
    const { id, method } = JSON.parse(line);
    appendFileSync(process.env.TRACE, method + '\\n');
    if (method === 'initialized') return;
    const response = { id };
    if (method === 'initialize' && ${rejectFirst} && !rejected) {
        rejected = true; response.error = { message: 'try again' };
    } else if (method === 'initialize') {
        if (initialized) response.error = { message: 'Already initialized' };
        else {
            initialized = true; response.result = {};
            if (${lateInitialize} && firstSession) {
                setTimeout(() => console.log(JSON.stringify(response)), 650);
                return;
            }
        }
    } else if (method === 'account/rateLimits/read') {
        ++reads;
        if (${stalled} && reads === 2) { stalledId = id; return; }
        const week = { usedPercent: ${weekly} ? 0 : reads, windowDurationMins: 10080 };
        response.result = { rateLimits: { primary: week } };
        // The old response arrives while the recovery request is in flight.
        if (${stalled} && reads === 3) console.log(JSON.stringify({ id: stalledId,
            result: { rateLimits: { primary: { ...week, usedPercent: 99 } } } }));
        if (${failed} && reads === 2) response.error = { message: 'fixture read failed' };
        if (${failed} && reads === 3) process.exit(1);
        if (${weekly} && reads > 1) response.result.rateLimitsByLimitId = {
            spark: { secondary: { usedPercent: 85, windowDurationMins: 10080 } }
        };
    } else process.exit(2);
    setTimeout(() => console.log(JSON.stringify(response)), 60);
});`, { mode: 0o700 });
            // Record an attempted Claude command without resolving any real CLI.
            writeFileSync(join(dir, 'bin/timeout'), `#!${process.execPath}\nrequire('node:fs').appendFileSync(process.env.TRACE, 'claude\\n');\nconsole.log('Current week (all models)\\n33% left\\nResets Fri 9am');`, { mode: 0o700 });
            const fixture = shared ? 'agentUsageDemand' : stalled ? 'agentUsageStall' : lateInitialize ? 'agentUsageHandshakeTimeout' : null;
            writeFileSync(join(dir, 'shell.qml'), fixture ? readFileSync(new URL(`qt/${fixture}.qml`, import.meta.url)) : `import QtQuick
import Quickshell
import qs.services
ShellRoot {
    id: root
    property bool sawWeeklyZero: false
    property bool awaitingRetry: false
    Component.onCompleted: AgentUsage.addView()
    Timer {
        running: true; interval: 10; repeat: true
        onTriggered: {
            ${failed ? `if (root.awaitingRetry && !AgentUsage.codexLoading && AgentUsage.codexError === "Codex CLI unavailable") {
                console.log("QUOTA_OK"); Qt.quit(); return;
            }
            if (AgentUsage.codexError === "fixture read failed" && !root.awaitingRetry) {
                AgentUsage.refresh(); // A pending retry is not fresh data.
                if (AgentUsage.codexError !== "fixture read failed") { Qt.quit(); return; }
                root.awaitingRetry = true;
            } else if (!root.awaitingRetry && !AgentUsage.codexLoading && AgentUsage.codexWeeklyQuota) AgentUsage.refresh();
            return;` : ''}
            ${weekly ? `if (!AgentUsage.loading) {
                const quota = AgentUsage.codexWeeklyQuota;
                if (quota?.usedPercent === 0 && quota.resetsAt === null)
                    root.sawWeeklyZero = true;
                else if (root.sawWeeklyZero && quota === null && AgentUsage.providers[0]?.id === "codex-spark") {
                    console.log("QUOTA_OK"); Qt.quit(); return;
                }
            }` : ''}
            if (!AgentUsage.loading && (${unavailable ? 'AgentUsage.codexError.length > 0' : 'AgentUsage.providers[0]?.usedPercent === 2'})) {
                console.log("QUOTA_OK"); Qt.quit(); return;
            }
            if (!${unavailable}) AgentUsage.refresh(); // bursts must share the pending handshake/read
        }
    }
    Timer { running: true; interval: 2000; onTriggered: Qt.quit() }
}`);
            const trace = join(dir, 'calls');
            writeFileSync(trace, '');
            const result = spawnSync(qs, ['--no-color', '-p', dir], { timeout: 5000, encoding: 'utf8', env: {
                HOME: dir, PATH: join(dir, 'bin'), TRACE: trace, XDG_RUNTIME_DIR: join(dir, 'run'), LANG: 'C.UTF-8',
                QT_QPA_PLATFORM: 'offscreen', QT_QUICK_BACKEND: 'software', QT_QPA_PLATFORMTHEME: 'generic',
            } });
            const log = result.stdout + result.stderr;
            assert.equal(result.status, 0, log);
            const pids = unavailable ? [] : readFileSync(trace + '.pids', 'utf8').trim().split('\n');
            if (lateInitialize) {
                t.diagnostic(`Mock CLI PIDs: ${pids.join(', ')}; calls: ${readFileSync(trace, 'utf8').trim().split('\n').join(', ')}`);
                assert.match(log, /HANDSHAKE_EXPIRED/, log);
            }
            if (stalled) {
                for (const line of log.split('\n').filter(line => /qml: (VALID|PENDING|EXPIRED|RETRY|RECOVERED|WATCHDOG)/.test(line)))
                    t.diagnostic(line.trim());
            }
            assert.match(log, /QUOTA_OK/, log);
            assert.equal(pids.length, unavailable ? 0 : lateInitialize ? 2 : 1);
            assert.equal(new Set(pids).size, pids.length);
            if (stalled) {
                assert.doesNotMatch(log, /STALE_QUOTA/);
                assert.match(log, /PENDING Codex 99% left \/ 99 \/ Codex weekly: 99% left/);
                assert.match(log, /EXPIRED Codex — \/ -1 \/ Codex weekly usage unavailable/);
                assert.match(log, /RETRY -1/);
                assert.match(log, /RECOVERED Codex 97% left \/ 97 \/ Codex weekly: 97% left/);
            }
            assert.deepEqual(readFileSync(trace, 'utf8').trim().split('\n').filter(Boolean), unavailable ? [] : [
                ...(rejectFirst || lateInitialize ? ['initialize'] : []), 'initialize', 'initialized',
                'account/rateLimits/read', ...(shared ? ['claude'] : []), ...(lateInitialize ? [] : ['account/rateLimits/read']),
                ...(failed || stalled ? ['account/rateLimits/read'] : []),
                ...(shared ? ['claude'] : []),
            ]);
        } finally { rmSync(dir, { recursive: true, force: true }); }
    });
}
