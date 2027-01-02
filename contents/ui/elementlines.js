/*
 * The Weather Elements chosen for the header (one list for the Daily forecast, one for
 * the Weather graph) and for the hourly cards: up to MAX_LINES lines, each a list of
 * element ids — the element the line shows, then its fallbacks in order, each shown when
 * those before it have nothing to show. Stored as JSON, [["wind"], ["snow", "precip"]],
 * in headerElements, simpleHeaderElements and hourlyElements. Shared by the views
 * (main.qml) and their settings page.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
.pragma library

var MAX_LINES = 4;

// The header's elements, for the hour and the day in focus; and the hourly cards', each
// for the card's own hour (its precipitation and snowfall are the hour's, not the day's).
var header = ["feelsLike", "dewPoint", "humidity", "uv", "hiLo", "precipRate", "precipSum", "wind",
              "snowSum", "cloud", "pressure", "sun", "date", "moon", "moonTimes", "weather",
              "airQuality", "visibility", "pollen", "sunshine", "solar", "precipTiming", "vsYesterday"];
var hourly = ["wind", "windGust", "precip", "precipAmt", "snow", "feelsLike", "dewPoint", "humidity",
              "uv", "cloud", "pressure", "airQuality", "visibility", "pollen", "solar"];

// The lines stored in `json`, or `older` where it was never edited (empty): the lines of
// the settings before it, one per element ("none" for no element). Without ids not in
// `known`, an id twice on one line, and lines left empty.
function parse(json, older, known) {
    var lines = null;
    if (json) {
        try { lines = JSON.parse(json); } catch (e) { lines = null; }
    }
    if (!Array.isArray(lines)) lines = older;
    return lines.filter(Array.isArray).map(function (line) {
        // the ids of a rise and a set apart, from before the two were one element
        line = line.map(function (id) { return id === "sunrise" || id === "sunset" ? "sun" : id; });
        return line.filter(function (id, i) { return known.indexOf(id) >= 0 && line.indexOf(id) === i; });
    }).filter(function (line) { return line.length > 0; }).slice(0, MAX_LINES);
}

// The older settings' lines (main.xml): the header's four elements, and the hourly
// cards' two, each with its two fallbacks. `s` reads one by its name.
function olderHeader(s) {
    var lines = ["headerMetric1", "headerMetric2", "headerMetric3", "headerMetric4"].map(function (k) { return [s(k)]; });
    // never changed, they give way to the default lines
    return JSON.stringify(lines) === JSON.stringify(olderHeaderDefault) ? headerDefault : lines;
}
function olderSimpleHeader(s) {
    return ["simpleHeaderMetric1", "simpleHeaderMetric2", "simpleHeaderMetric3", "simpleHeaderMetric4"]
        .map(function (k) { return [s(k)]; });
}
function olderHourly(s) {
    var lines = ["hourlyMetric1", "hourlyMetric2"].map(function (k) {
        return [s(k), s(k + "Fallback"), s(k + "Fallback2")];
    });
    // never changed, they give way to the default lines, which have more on a line
    // than they had room for
    return JSON.stringify(lines) === JSON.stringify(olderHourlyDefault) ? hourlyDefault : lines;
}
// The Daily forecast's header and the hourly cards' lines until they are edited, each with
// the older settings' own defaults (main.xml).
var headerDefault = [["sun"], ["feelsLike"], ["precipTiming"]];
var olderHeaderDefault = [["sun"], ["feelsLike"], ["none"], ["none"]];
var hourlyDefault = [["wind"], ["snow", "precipAmt", "precip", "uv"]];
var olderHourlyDefault = [["wind", "none", "none"], ["precipAmt", "precip", "uv"]];
