.pragma library
// KlimeWeather's own reading icon, for the reading Meteocons has none for: the air
// quality (a gauge), as the Detailed view draws it (DetailedElement), but still.
// Drawn on Meteocons' 128-unit box, with its art about as wide as theirs, so it sits
// among its reading icons (contents/icons/meteocons/readings) and is used as they are
// (main.qml readingIcon, readingIconFlat):
//   monochrome — every line in currentColor, which the widget swaps for the text colour;
//   line       — the neutral lines in currentColor, the colours as drawn;
//   flat       — as line, its colours filled in; drawn as it is (no weights).
// The monochrome and line strokes are written "+N": they grow with the weight the
// widget draws them at (contents/ui/iconweights.js, which reads them as N + the weight).
// Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later

var _head = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 128 128\" fill=\"none\">";

// The gauge: a ring three quarters round (radius 36 about the middle) and a needle
// pointing up and left. In colour the ring is four bands — green, yellow, orange, red —
// as an air quality index runs.
var _gaugeBands = [["M38.54 89.46A36 36 0 0 1 30.74 50.22", "#22C55E"],
                   ["M30.74 50.22A36 36 0 0 1 64 28", "#EAB308"],
                   ["M64 28A36 36 0 0 1 97.26 50.22", "#F97316"],
                   ["M97.26 50.22A36 36 0 0 1 89.46 89.46", "#EF4444"]];
function _gauge(ringWidth, needleWidth, colored) {
    var ring = colored
        ? _gaugeBands.map(function (b) {
              return "<path d=\"" + b[0] + "\" stroke=\"" + b[1] + "\" stroke-width=\"" + ringWidth + "\"/>";
          }).join("")
        : "<path d=\"M38.54 89.46A36 36 0 1 1 89.46 89.46\" stroke=\"currentColor\" stroke-width=\"" + ringWidth
          + "\" stroke-linecap=\"round\"/>";
    return _head + ring
        + "<path d=\"M67.4 68.9L50.2 44.3\" stroke=\"currentColor\" stroke-width=\"" + needleWidth
        + "\" stroke-linecap=\"round\"/>"
        + "<circle cx=\"64\" cy=\"64\" r=\"6\" fill=\"currentColor\"/></svg>";
}

// Sunshine duration: a bright sun with eight crisp rays on the 128-unit box.
var _sunRays = "M64 20v12M64 96v12M20 64h12M96 64h12M32.9 32.9l8.5 8.5M86.6 86.6l8.5 8.5M95.1 32.9l-8.5 8.5M41.4 86.6l-8.5 8.5";
function _sunshine(strokeW, colored, filled) {
    var col = colored ? "#F59E0B" : "currentColor";
    var disc = filled
        ? "<circle cx=\"64\" cy=\"64\" r=\"22\" fill=\"#FBBF24\" stroke=\"#F59E0B\" stroke-width=\"3\"/>"
        : "<circle cx=\"64\" cy=\"64\" r=\"21\" stroke=\"" + col + "\" stroke-width=\"" + strokeW + "\"/>";
    return _head + disc
        + "<path d=\"" + _sunRays + "\" stroke=\"" + col + "\" stroke-width=\"" + strokeW
        + "\" stroke-linecap=\"round\"/></svg>";
}

// Solar radiation: a warm sun beaming down onto a sleek angled solar panel grid.
var _solarRays = "M64 17v9M39 27l6 6M89 27l-6 6M29 51h9M90 51h9";
function _solar(strokeW, colored, filled) {
    var sunCol = colored ? "#F59E0B" : "currentColor";
    var sun = filled
        ? "<path d=\"M46 54a18 18 0 0 1 36 0\" fill=\"#FBBF24\" stroke=\"#F59E0B\" stroke-width=\"3\"/>"
        : "<path d=\"M46 54a18 18 0 0 1 36 0\" stroke=\"" + sunCol + "\" stroke-width=\"" + strokeW
          + "\" stroke-linecap=\"round\"/>";
    var panelFill = filled ? " fill=\"#3B82F6\" fill-opacity=\"0.28\"" : "";
    var panelStroke = colored ? "currentColor" : "currentColor";
    var grid = "<path d=\"M30 66h68l8 34H22l8-34z\"" + panelFill + " stroke=\"" + panelStroke + "\" stroke-width=\"" + strokeW
             + "\" stroke-linejoin=\"round\"/>"
             + "<path d=\"M26 83h76M48 66l-4 34M80 66l4 34\" stroke=\"" + panelStroke + "\" stroke-width=\"" + strokeW
             + "\" stroke-linecap=\"round\"/>";
    return _head + sun
        + "<path d=\"" + _solarRays + "\" stroke=\"" + sunCol + "\" stroke-width=\"" + strokeW
        + "\" stroke-linecap=\"round\"/>"
        + grid + "</svg>";
}

var monochrome = {
    "air-quality": _gauge("+5", "+5", false),
    "sunshine":    _sunshine("+5", false, false),
    "solar":       _solar("+4", false, false)
};
var line = {
    "air-quality": _gauge("+6", "+5", true),
    "sunshine":    _sunshine("+6", true, false),
    "solar":       _solar("+4", true, false)
};
var flat = {
    "air-quality": _gauge("7", "6", true),
    "sunshine":    _sunshine("7", true, true),
    "solar":       _solar("5", true, true)
};
