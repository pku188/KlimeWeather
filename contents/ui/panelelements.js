/*
 * The panel's elements (Appearance → Panel → Panel Elements): what the panel shows and
 * in which order, each { id, shown }, stored as JSON in panelElements. Shared by the
 * panel (main.qml) and the settings page, which also lists the ones not on the panel.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
.pragma library

// The readings: first in the order of the older panelSecondLine values (0–11), then
// the date, the moon's phase, its rise and set, then the air: its quality, visibility
// and pollen; when it next rains or snows, and the comparison with yesterday.
var readings = ["hiLo", "precipRate", "wind", "feelsLike", "humidity", "precipSum",
                "uv", "pressure", "sun", "dewPoint", "snowSum", "cloud", "date", "moon", "moonTimes",
                "sunshine", "solar", "airQuality", "visibility", "pollen",
                "precipTiming", "vsYesterday"];
// Every element: the weather icon, the temperature, the location's name, the
// condition's, and the readings.
var all = ["icon", "temp", "location", "condition"].concat(readings);

// The stored list, without unknown or repeated ids. Never edited (empty): the weather
// icon and the temperature.
function parse(json) {
    if (json) {
        var list;
        try { list = JSON.parse(json); } catch (e) { list = null; }
        if (Array.isArray(list)) {
            var seen = {}, out = [];
            for (var i = 0; i < list.length; ++i) {
                var el = list[i];
                if (!el || all.indexOf(el.id) < 0 || seen[el.id]) continue;
                seen[el.id] = true;
                out.push({ id: el.id, shown: el.shown !== false });
            }
            return out;
        }
    }
    return [{ id: "icon", shown: true }, { id: "temp", shown: true }];
}

// The list as stored.
function stringify(list) {
    return JSON.stringify(list.map(function (el) { return { id: el.id, shown: el.shown !== false }; }));
}
