// Drawer projection. Keep the weekly summary inputs, provider settings and poller independent.
function scope(row) {
    const q = row.quota;
    if (row.provider === "claude") return qsTr("Claude");
    if (row.provider === "antigravity") return qsTr("Antigravity · Gemini");
    return q && q.id !== "codex-codex" ? qsTr("Codex · %1").arg(q.name) : qsTr("Codex");
}

function period(row) {
    if (row.weekly) return qsTr("Weekly");
    const q = row.quota;
    if (row.fiveHour) return qsTr("5-hour");
    if (q?.windowDurationMins > 0) return qsTr("%1-minute").arg(q.windowDurationMins);
    return qsTr("Window not reported");
}

function reportRows(ordinary, settings, service) {
    // A model's existing longest window can itself be 300 minutes. Use the
    // validated sample below once, not both projections of the same reply.
    const rows = ordinary.filter(r => !(r.provider === "codex" && r.quota?.windowDurationMins === 300));
    if (settings.showCodex) for (const q of service.codexFiveHourQuotas) {
        if (q.id === "codex-codex" || settings.showAdditionalCodexLimits)
            rows.push({provider: "codex", fiveHour: true, quota: q});
    }
    if (settings.showClaude && service.claudeFiveHourQuota)
        rows.push({provider: "claude", fiveHour: true, quota: service.claudeFiveHourQuota});
    return rows;
}

function groups(ordinary, settings, service) {
    const groups = [];
    for (const row of reportRows(ordinary, settings, service)) {
        const name = scope(row);
        let group = groups.find(g => g.name === name);
        if (!group) { group = {name, provider: row.provider, rows: []}; groups.push(group); }
        group.rows.push(row);
    }
    const rank = row => row.fiveHour ? 0 : row.weekly ? 1 : 2;
    const order = ["codex", "claude", "antigravity"];
    for (const group of groups) group.rows.sort((a,b) => rank(a) - rank(b));
    return groups.sort((a,b) => order.indexOf(a.provider) - order.indexOf(b.provider));
}
