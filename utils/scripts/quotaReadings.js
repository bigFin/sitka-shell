// Single-row geometry, shared by the fit decision and the painting delegate.
const logoSize = 16, readingWidth = 40, resetWidth = 32, cellGap = 10;
function cellWidth(reset) { return logoSize + 4 + readingWidth + (reset ? resetWidth : 0); }
function bankWidth(n, reset, gutter) {
    return 12 + gutter + n * cellWidth(reset) + Math.max(0, n - 1) * cellGap;
}

// Only the provider-declared Gemini week is eligible for the separate bar.
// Missing or ambiguous buckets leave its named slot unavailable, not reassigned.
const geminiTitle = "Antigravity · Gemini Models · weekly";
function geminiWeek(rows) {
    const matches = rows.filter(r => r.provider === "antigravity" && r.weekly && r.title === geminiTitle);
    return matches.length === 1 ? matches[0] : null;
}

// Keep missing default weeks as explicit rows, even when model limits exist.
function windows(settings, providers) {
    const rows = [];
    if (settings.showCodex) {
        rows.push({ title: qsTr("Codex weekly"), provider: "codex", weekly: true, quota: providers.find(q => q.id === "codex-codex") });
        for (const q of providers.filter(q => q.provider === "codex" && q.id !== "codex-codex")) {
            const weekly = q.windowDurationMins === 10080;
            rows.push({ title: weekly ? qsTr("Codex · %1 weekly").arg(q.name) : qsTr("Codex · %1").arg(q.name), provider: "codex", weekly, quota: q });
        }
    }
    if (settings.showClaude)
        rows.push({ title: qsTr("Claude weekly"), provider: "claude", weekly: true, quota: providers.find(q => q.provider === "claude") });
    if (settings.showAntigravity) {
        const buckets = providers.filter(q => q.provider === "antigravity");
        for (const q of buckets)
            rows.push({ title: q.name, provider: "antigravity", weekly: q.window === "weekly", quota: q });
        if (!buckets.length)
            rows.push({ title: qsTr("Antigravity"), provider: "antigravity", unresolved: true });
    }
    return rows;
}

function current(row, service, clock) {
    if (!Number.isFinite(row.quota?.usedPercent) || service[row.provider + "Error"]) return false;
    const stamp = service[row.provider + "UpdatedMs"];
    // Reuse the bar's wall clock. No provider lease or timer; allow an ordinary
    // in-flight refresh, but never carry a reading past two intervals or reset.
    const now = clock.date.getTime();
    // SystemClock has second precision; a just-arrived sample can be subsecond ahead.
    return stamp > 0 && stamp - now < 1000 && now < stamp + 2 * service.refreshIntervalMs
        && (!row.quota.resetsAt || now < row.quota.resetsAt);
}

// Format only the label. Check the observed value before subtracting: a tiny
// positive usage can be lost in 100 - used and must not read as completely full.
function percentLeft(used, locale = Qt.locale()) {
    const low = used > 99 && used < 100, high = used > 0 && used < 1;
    const integer = low ? 1 : high ? 99 : Math.round(100 - used);
    //: %1 is the localized integer and %2 the locale's percent sign.
    const percent = qsTr("%1%2").arg(integer.toLocaleString(locale, "f", 0)).arg(locale.percent);
    return low ? qsTr("<%1").arg(percent) : high ? qsTr(">%1").arg(percent) : percent;
}

function balance(used) {
    return qsTr("%1 left").arg(percentLeft(used));
}

// Floor whole days/hours, ceil partial minutes. A reported relative duration
// belongs to the observation, not to every subsequent rendering of that text.
function resetToken(q, observedMs, minuteMs) {
    if (!q) return "—";
    let end = q.resetsAt;
    if (!(end > 0)) {
        const m = /^resets? in (\d{1,3})\s*(minutes?|mins?|m|hours?|hrs?|h|days?|d)$/i.exec(String(q.resetText || "").trim());
        if (!m || !observedMs) return "—";
        end = observedMs + Number(m[1]) * ({m:60000,h:3600000,d:86400000}[m[2][0].toLowerCase()]);
    }
    const mins = (end-minuteMs)/60000;
    if (!(mins > 0)) return "—";
    if (mins >= 1440) return mins >= 144000 ? ">99d" : "+" + Math.floor(mins/1440) + "d";
    return mins >= 60 ? "+" + Math.floor(mins/60) + "h" : "+" + Math.ceil(mins) + "m";
}

function summary(windows, service, clock) {
    let lowest = null;
    const unknown = [];
    const checking = [];
    for (const row of windows) {
        if (!row.weekly && !row.unresolved) continue;
        if (!current(row, service, clock)) {
            const loading = service[row.provider + "Loading"];
            const error = service[row.provider + "Error"];
            if (loading && !error) checking.push(row.title);
            else unknown.push(row.title);
        } else if (!lowest || row.quota.usedPercent > lowest.quota.usedPercent) lowest = row;
    }
    const left = lowest ? 100 - lowest.quota.usedPercent : -1;
    const parts = [qsTr("Usage limits")];
    if (lowest) parts.push(qsTr("%1: %2").arg(lowest.title).arg(balance(lowest.quota.usedPercent)));
    if (unknown.length) parts.push(qsTr("%1 unavailable").arg(unknown.join(", ")));
    if (checking.length) parts.push(qsTr("Checking %1…").arg(checking.join(", ")));
    return { lowest, left, incomplete: !!lowest && (unknown.length > 0 || checking.length > 0), description: parts.join(" · ") };
}
