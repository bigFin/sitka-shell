import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const source = path => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
const wrapper = source('modules/dashboard/Wrapper.qml');
const draw = source('modules/drawers/Drawers.qml');
const logic = vm.createContext({});
vm.runInContext(source('utils/scripts/drawerState.js').replace(/^\.pragma library\s*/, ''), logic);
const enabled = { dashboard: true, launcher: true };

function harness() {
    const pins = new Set();
    const screens = new Map();
    const acquire = owner => logic.claimKeyboard(screens, owner);
    function attach(name, top = true) {
        const v = { dashboard: false, changingDrawer: false, keyboardDrawer: '' };
        Object.defineProperty(v, 'keyboardOwner', { get: () => logic.keyboardOwner(v, enabled) });
        v.setDrawer = (...args) => logic.setDrawer(v, enabled, ...args, acquire);
        const q = { visibilities: v, screen: { name }, pinned: false, expanded: false, pointerOpened: false,
            hideFlash() {},
            Config: { bar: { layout: top ? 'top' : 'sidebar' }, dashboard: { enabled: true } },
            Visibilities: { dashboardPins: pins, load: () => screens.set(name, v), getBarPinned: () => null, getBarOpen: () => null },
        };
        q.scope = { modelData: q.screen, screenName: name };
        q.root = q;
        q.panels = { dashboard: q };
        const ctx = vm.createContext(q);
        for (const match of wrapper.matchAll(/^    function (\w+)\(([^)]*)\): void \{([\s\S]*?)^    \}/gm)) {
            if (['togglePin', 'restorePin', 'clearPin', 'setPointerOpen'].includes(match[1]))
                vm.runInContext(`function ${match[1]}(${match[2].replace(/: bool/g, '')}) {${match[3]}}`, ctx);
        }
        const completion = draw.match(/Component.onCompleted: \{\s*\/\/ Reloaded visibility([\s\S]*?)\n                \}/);
        vm.runInContext(`(function(){/* Reloaded visibility */${completion[1].replace(/^.*\n/, '')}\n}).call(visibilities)`.replace(/keyboardDrawer = "";/, 'visibilities.keyboardDrawer = "";').replace(/changingDrawer = false;/, 'visibilities.changingDrawer = false;'), ctx);
        return q;
    }
    return { attach, detach: name => screens.delete(name) };
}

test('a pinned dashboard returns expanded only on its own reattached output, without stealing keyboard focus', () => {
    const h = harness();
    const a = h.attach('A'), b = h.attach('B');
    a.visibilities.setDrawer('dashboard', true, 'explicit');
    a.expanded = true;
    a.togglePin();
    assert.equal(a.pinned, true);
    assert.equal(a.visibilities.keyboardOwner, '');
    h.detach('A');
    b.visibilities.setDrawer('launcher', true, 'explicit');
    assert.equal(b.visibilities.dashboard, false);
    const returned = h.attach('A');
    assert.equal(returned.visibilities.dashboard, true);
    assert.equal(returned.expanded, true);
    assert.equal(returned.pinned, true);
    assert.equal(returned.visibilities.keyboardOwner, '');
    assert.equal(b.visibilities.keyboardOwner, 'launcher');
    returned.togglePin();
    h.detach('A');
    assert.equal(h.attach('A').visibilities.dashboard, false);
});

test('top dashboard keeps a named pin in the maximize slot, enabled only while expanded', () => {
    const footer = source('modules/dashboard/Content.qml');
    const controls = source('components/widgets/WindowDecorations.qml');
    assert.match(footer, /outlined: Config\.bar\.layout === "top"\s+maximizeReplacement: outlined \? dashboardPin : null/);
    assert.match(footer, /enabled: root\.expanded\s+label:.*Keep dashboard open/);
    assert.match(footer, /Accessible\.name: label/);
    assert.match(footer, /focusPolicy: Qt\.StrongFocus/);
    assert.match(footer, /checkable: true\s+checked: root\.pinned/);
    assert.match(footer, /onClicked: root\.pinRequested\(\)/);
    assert.match(controls, /sourceComponent: root\.maximizeReplacement \?\? maximizeButton/);
});

test('dismissing the top dashboard clears its pin without changing another output', () => {
    const footer = source('modules/dashboard/Content.qml');
    const controls = source('components/widgets/WindowDecorations.qml');
    assert.match(footer, /closeReplacement: outlined \? dashboardDismiss : null/);
    assert.match(controls, /sourceComponent: root\.closeReplacement \?\? closeButton/);
    assert.match(footer, /label:.*Hide dashboard.*\s+glyph: "close"\s+onClicked: root\.dismissRequested\(\)/);
    assert.match(wrapper, /onDismissRequested: root\.setPointerOpen\(false\)/);
    const h = harness();
    const a = h.attach('A'), b = h.attach('B');
    a.setPointerOpen(true);
    a.togglePin();
    b.visibilities.setDrawer('launcher', true, 'explicit');
    a.setPointerOpen(false);
    assert.equal(a.visibilities.dashboard, false);
    assert.equal(a.expanded, false);
    assert.equal(a.pinned, false);
    assert.equal(b.visibilities.keyboardOwner, 'launcher');
    h.detach('A');
    assert.equal(h.attach('A').visibilities.dashboard, false);
});
