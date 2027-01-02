.pragma library
// KlimeWeather's own reading icons, for the readings Meteocons has none for: the air
// quality (a gauge), as the Detailed view draws it (DetailedElement), but still; the
// sunshine and the solar radiation; and feels like, two concentric waves beside
// Meteocons' thermometer, which alone is the temperature's.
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

// Feels like: each style's own thermometer (MIT, see ../meteocons/ATTRIBUTION.md), nudged
// slightly left, with two concentric wave arcs beside its stem.
var _glassLine = "M51 83.1904C50.9954 81.1383 51.4971 79.1133 52.4648 77.2861C53.4327 75.4587 54.8395 73.8802 56.5683 72.6865C56.8385 72.4998 56.9999 72.1927 57 71.8643V38.7793C57 36.9906 57.7302 35.2687 59.04 33.9951C60.3507 32.7206 62.1346 32 64 32C65.8654 32 67.6492 32.7206 68.9599 33.9951C70.2697 35.2687 71 36.9906 71 38.7793V41.5469H65C64.4477 41.5469 64 41.9946 64 42.5469C64 43.0991 64.4477 43.5469 65 43.5469H71V49.3262H65C64.4477 49.3262 64 49.7739 64 50.3262C64.0001 50.8784 64.4478 51.3262 65 51.3262H71V57.1045H65C64.4479 57.1045 64.0002 57.5524 64 58.1045C64 58.6568 64.4477 59.1045 65 59.1045H71V71.8398C71 72.1684 71.1612 72.4764 71.4316 72.6631C73.1637 73.8589 74.572 75.4399 75.54 77.2715C76.508 79.1029 77.0083 81.1324 77 83.1885V83.1924C76.9999 90.2607 71.2102 96 64 96C56.7897 96 51 90.2607 51 83.1924V83.1904Z";
var _glassFlat = "M50.5 83.1914C50.4952 81.0566 51.0175 78.951 52.0234 77.0518C53.0294 75.1525 54.4901 73.514 56.2841 72.2754C56.4192 72.1821 56.4999 72.0284 56.5 71.8643V38.7793C56.5 36.8534 57.2864 35.0029 58.6914 33.6367C60.0969 32.27 62.0064 31.5 64 31.5C65.9935 31.5 67.903 32.27 69.3086 33.6367C70.7136 35.0029 71.5 36.8534 71.5 38.7793V42.0469H65C64.7239 42.0469 64.5 42.2708 64.5 42.5469C64.5 42.823 64.7238 43.0469 65 43.0469H71.5V49.8262H65C64.7238 49.8262 64.5 50.05 64.5 50.3262C64.5001 50.6022 64.7239 50.8262 65 50.8262H71.5V57.6045H65C64.724 57.6045 64.5002 57.8286 64.5 58.1045C64.5 58.3806 64.7238 58.6045 65 58.6045H71.5V71.8398C71.5 72.004 71.5807 72.1576 71.7158 72.251C73.5132 73.4919 74.9763 75.1344 75.9824 77.0381C76.9884 78.9416 77.5086 81.0518 77.5 83.1904V83.1924C77.4999 90.5431 71.4801 96.5 64 96.5C56.5199 96.5 50.5 90.5431 50.5 83.1924V83.1914Z";
function _feelsLike(mercury, glass, wave, waveW) {
    var paint = " stroke=\"" + wave + "\" stroke-width=\"" + waveW + "\" stroke-linecap=\"round\"";
    return _head + "<g transform=\"translate(-9 0)\">"
        + "<circle cx=\"64\" cy=\"83\" r=\"9\" fill=\"" + mercury + "\"/>"
        + "<rect x=\"61\" y=\"50\" width=\"6\" height=\"29\" rx=\"3\" fill=\"" + mercury + "\"/>"
        + "<path " + glass + " stroke-linecap=\"round\" stroke-linejoin=\"round\"/></g>"
        + "<path d=\"M70.5 44.5A18 18 0 0 1 70.5 67.5\"" + paint + "/>"
        + "<path d=\"M78.5 36A29.5 29.5 0 0 1 78.5 76\"" + paint + "/></svg>";
}

var monochrome = {
    "feels-like":  _feelsLike("currentColor", "d=\"" + _glassLine + "\" stroke=\"currentColor\" stroke-width=\"2\"", "currentColor", "+3.2"),
    "air-quality": _gauge("+5", "+5", false),
    "sunshine":    _sunshine("+5", false, false),
    "solar":       _solar("+4", false, false)
};
var line = {
    "feels-like":  _feelsLike("#DC2626", "d=\"" + _glassLine + "\" stroke=\"#BFDBFE\" stroke-width=\"+2\"", "feelsWave", "+3.2"),
    "air-quality": _gauge("+6", "+5", true),
    "sunshine":    _sunshine("+6", true, false),
    "solar":       _solar("+4", true, false)
};
var flat = {
    "feels-like":  _feelsLike("#DC2626", "d=\"" + _glassFlat + "\" fill=\"#DBEAFE\" fill-opacity=\"0.25\" stroke=\"#BFDBFE\"", "feelsWave", "4"),
    "air-quality": _gauge("7", "6", true),
    "sunshine":    _sunshine("7", true, true),
    "solar":       _solar("5", true, true)
};
