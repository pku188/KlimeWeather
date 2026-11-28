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

var monochrome = {
    "air-quality": _gauge("+5", "+5", false)
};
var line = {
    "air-quality": _gauge("+6", "+5", true)
};
var flat = {
    "air-quality": _gauge("7", "6", true)
};
