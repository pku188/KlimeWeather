/*
 * When it rains or snows: the forecast's hours with precipitation, one after another,
 * as spells with a start and an end. Behind the "Next rain or snow" element (main.qml
 * precipTiming). Pure functions over plain values — no widget state — so they can be
 * exercised on their own.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
.pragma library

var HOUR = 3600000;

// What falls in an hour, from its WMO code (main.qml precipAwareCode, the code its icon
// shows): "rain", "snow", "sleet", "freezing" (rain freezing as it lands) or "storm";
// "" for none.
function kindOf(code) {
    if (code >= 95) return "storm";
    if (code === 56 || code === 57 || code === 66 || code === 67) return "freezing";
    if (code === 68 || code === 69 || code === 83 || code === 84) return "sleet";
    if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "snow";
    if (code >= 51 && code <= 82) return "rain";
    return "";
}

// The unbroken runs among `hours`, in order: each { start, end, hours }. An hour is
// { start, end, kind }, its times in ms; the ones without a kind are dry.
function runs(hours) {
    var out = [], run = null;
    for (var i = 0; i < hours.length; ++i) {
        var h = hours[i];
        if (!h.kind) { run = null; continue; }
        if (!run || h.start !== run.end) out.push(run = { start: h.start, end: h.start, hours: [] });
        run.end = h.end;
        run.hours.push(h);
    }
    return out;
}

// The spell going on at `ms`, or else the next one: { start, end, kind }; null when there
// is none left. A dry hour between two runs doesn't end it: showers on and off all
// afternoon are one spell. Seen from that dry hour, though, the next is still to come.
// Its kind is what falls from `ms` on, so a day that starts as rain and ends as snow
// reads as snow once the rain is over.
function at(runs, ms) {
    var i = 0;
    while (i < runs.length && runs[i].end <= ms) ++i;
    if (i === runs.length) return null;
    var spell = { start: runs[i].start, end: runs[i].end, kind: "" }, counts = {};
    for (;; ++i) {
        spell.end = runs[i].end;
        runs[i].hours.forEach(function (h) {
            if (h.end > ms) counts[h.kind] = (counts[h.kind] || 0) + (h.end - h.start) / HOUR;
        });
        if (i + 1 === runs.length || runs[i + 1].start - spell.end > HOUR) break;
    }
    spell.kind = mainKind(counts);
    return spell;
}

// The kind most of a spell's hours have (the one to watch out for on a tie), or "mixed"
// where rain and snow both have a good share of them.
function mainKind(counts) {
    var rain = (counts.rain || 0) + (counts.storm || 0), snow = counts.snow || 0;
    var total = rain + snow + (counts.sleet || 0) + (counts.freezing || 0);
    if (rain > 0 && snow > 0 && Math.min(rain, snow) * 4 >= total) return "mixed";
    var best = "";
    ["freezing", "storm", "snow", "sleet", "rain"].forEach(function (k) {
        if ((counts[k] || 0) > (best ? counts[best] : 0)) best = k;
    });
    return best;
}
