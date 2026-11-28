/*
 * The moon for the Detailed view — its phase, when it rises and sets, and the pass
 * across the sky an hour falls in — computed here, as neither provider sends it.
 * Uses the truncated ELP-2000/82 series from Jean Meeus's "Astronomical Algorithms"
 * (Chapter 47), IAU Greenwich sidereal time, leading lunar-node nutation, and
 * distance-dependent horizontal parallax and semidiameter: accurate to well under
 * half a minute at mid and high latitudes.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
.pragma library

var RAD = Math.PI / 180;
var DAY_MS = 86400000;
var REFRACTION = RAD * (34 / 60);   // standard atmospheric refraction at the horizon
var EARTH_KM = 6378.137;
var MOON_KM = 1737.4;
// Approximate ΔT = TT − UT1 (seconds) for the current era; shifts lunar motion by ~0.04 min.
var DELTA_T_DAYS = 69.2 / 86400;

// Top 20 longitude (1e-6 deg) & distance (m) periodic terms — Meeus Table 47.A:
// [D, M, M', F, sigma_l, sigma_r]
var LR_TERMS = [
    [0,  0,  1,  0,  6288774, -20905355],
    [2,  0, -1,  0,  1274027,  -3699111],
    [2,  0,  0,  0,   658314,  -2955968],
    [0,  0,  2,  0,   213618,   -569925],
    [0,  1,  0,  0,  -185116,     48888],
    [0,  0,  0,  2,  -114332,     -3149],
    [2,  0, -2,  0,    58793,    246158],
    [2, -1, -1,  0,    57066,   -152138],
    [2,  0,  1,  0,    53322,   -170733],
    [2, -1,  0,  0,    45758,   -204586],
    [0,  1, -1,  0,   -40923,   -129620],
    [1,  0,  0,  0,   -34720,    108743],
    [0,  1,  1,  0,   -30383,    104755],
    [2,  0,  0, -2,    15327,     10321],
    [0,  0,  1,  2,   -12528,         0],
    [0,  0,  1, -2,    10980,     79661],
    [4,  0, -1,  0,    10675,    -34782],
    [0,  0,  3,  0,    10034,    -23210],
    [4,  0, -2,  0,     8548,    -21636],
    [2,  1, -1,  0,    -7888,     24208]
];

// Top 12 latitude (1e-6 deg) periodic terms — Meeus Table 47.B:
// [D, M, M', F, sigma_b]
var B_TERMS = [
    [0,  0,  0,  1,  5128122],
    [0,  0,  1,  1,   280602],
    [0,  0,  1, -1,   277693],
    [2,  0,  0, -1,   173237],
    [2,  0, -1,  1,    55413],
    [2,  0, -1, -1,    46271],
    [2,  0,  0,  1,    32573],
    [0,  0,  2,  1,    17198],
    [2,  0,  1, -1,     9266],
    [0,  0,  2, -1,     8822],
    [2, -1,  0, -1,     8216],
    [2,  0, -2, -1,     4324]
];

// Days since J2000.0 (UT1)
function _days(ms) { return ms / DAY_MS - 10957.5; }
function _ra(l, b, eps) {
    return Math.atan2(Math.sin(l) * Math.cos(eps) - Math.tan(b) * Math.sin(eps), Math.cos(l));
}
function _dec(l, b, eps) {
    return Math.asin(Math.sin(b) * Math.cos(eps) + Math.cos(b) * Math.sin(eps) * Math.sin(l));
}

function _sun(d) {
    var T = (d + DELTA_T_DAYS) / 36525;
    var eps = RAD * (23.4392911 - 0.013004167 * T);
    var m = RAD * (357.5291 + 0.98560028 * d);   // mean anomaly
    var c = RAD * (1.9148 * Math.sin(m) + 0.02 * Math.sin(2 * m) + 0.0003 * Math.sin(3 * m));
    var l = m + c + RAD * 102.9372 + Math.PI;     // ecliptic longitude
    return { ra: _ra(l, 0, eps), dec: _dec(l, 0, eps) };
}

function _moon(d) {
    var T = (d + DELTA_T_DAYS) / 36525, T2 = T * T;
    // Fundamental arguments in degrees (Meeus Ch. 47)
    var Lp = (218.3164477 + 481267.88123421 * T - 0.0015786 * T2) % 360;
    var D  = (297.8501921 + 445267.1114034  * T - 0.0018819 * T2) % 360;
    var M  = (357.5291092 +  35999.0502909  * T - 0.0001536 * T2) % 360;
    var Mp = (134.9633964 + 477198.8675055  * T + 0.0087414 * T2) % 360;
    var F  = ( 93.2720950 + 483202.0175233  * T - 0.0036539 * T2) % 360;
    var E = 1 - 0.002516 * T;

    var sl = 0, sr = 0, sb = 0, i, term, arg, ef;
    for (i = 0; i < LR_TERMS.length; ++i) {
        term = LR_TERMS[i];
        arg = RAD * (term[0] * D + term[1] * M + term[2] * Mp + term[3] * F);
        ef = term[1] === 0 ? 1 : E;
        sl += term[4] * ef * Math.sin(arg);
        sr += term[5] * ef * Math.cos(arg);
    }
    for (i = 0; i < B_TERMS.length; ++i) {
        term = B_TERMS[i];
        arg = RAD * (term[0] * D + term[1] * M + term[2] * Mp + term[3] * F);
        ef = term[1] === 0 ? 1 : E;
        sb += term[4] * ef * Math.sin(arg);
    }

    // Leading lunar-node nutation & true obliquity
    var om = RAD * (125.04452 - 1934.136261 * T);
    var dPsi = (-17.20 / 3600) * Math.sin(om);
    var dEps = (9.20 / 3600) * Math.cos(om);
    var eps = RAD * (23.4392911 - 0.013004167 * T + dEps);

    var l = RAD * (Lp + sl * 1e-6 + dPsi);
    var b = RAD * (sb * 1e-6);
    var km = 385000.56 + sr * 1e-3;
    return { ra: _ra(l, b, eps), dec: _dec(l, b, eps), km: km, dPsi: dPsi, eps: eps };
}

// Signed height (radians) of the moon's upper limb above the apparent horizon at `ms` (UTC).
// At rise/set the geocentric centre sits at +parallax − refraction − semidiameter.
function _aboveHorizon(ms, lat, lon) {
    var d = _days(ms), c = _moon(d), phi = RAD * lat;
    var Tu = d / 36525;
    var gmst = 280.46061837 + 360.98564736629 * d + 0.000387933 * Tu * Tu;
    var gast = RAD * (gmst + c.dPsi * Math.cos(c.eps));
    var h = gast + RAD * lon - c.ra;   // local hour angle
    var alt = Math.asin(Math.sin(phi) * Math.sin(c.dec) + Math.cos(phi) * Math.cos(c.dec) * Math.cos(h));
    var horizon = Math.asin(EARTH_KM / c.km) - REFRACTION - Math.asin(MOON_KM / c.km);
    return alt - horizon;
}

/*
 * The phase at `ms` (UTC): `phase` 0 new, 0.25 first quarter, 0.5 full, 0.75 last
 * quarter; `lit` the fraction of the disc in sunlight; `index` one of PHASES.
 */
function phase(ms) {
    var d = _days(ms), s = _sun(d), m = _moon(d), sunKm = 149598000;
    var cosElong = Math.sin(s.dec) * Math.sin(m.dec)
                 + Math.cos(s.dec) * Math.cos(m.dec) * Math.cos(s.ra - m.ra);
    var elong = Math.acos(Math.max(-1, Math.min(1, cosElong)));
    var inc = Math.atan2(sunKm * Math.sin(elong), m.km - sunKm * Math.cos(elong));
    var side = Math.atan2(Math.cos(s.dec) * Math.sin(s.ra - m.ra),
                          Math.sin(s.dec) * Math.cos(m.dec) - Math.cos(s.dec) * Math.sin(m.dec) * Math.cos(s.ra - m.ra));
    var p = 0.5 + 0.5 * inc * (side < 0 ? -1 : 1) / Math.PI;
    // eight phases, each the eighth of the cycle around its own moment
    return { phase: p, lit: (1 + Math.cos(inc)) / 2, index: Math.floor(p * 8 + 0.5) % 8 };
}
// The phases' Meteocons icons, in order from the new moon.
var PHASES = ["moon-new", "moon-waxing-crescent", "moon-first-quarter", "moon-waxing-gibbous",
              "moon-full", "moon-waning-gibbous", "moon-last-quarter", "moon-waning-crescent"];

// The first time from `fromMs` on (dir +1) or back (dir -1) that the moon crosses the
// horizon, within a day and a half; NaN if it doesn't. Steps by 10 minutes to bracket
// the crossing, then narrows by bisection + linear interpolation to sub-second precision.
function _crossing(fromMs, dir, lat, lon) {
    var step = 600000 * dir, t0 = fromMs, a0 = _aboveHorizon(t0, lat, lon);
    for (var k = 0; k < 216; ++k) {
        var t1 = t0 + step, a1 = _aboveHorizon(t1, lat, lon);
        if ((a0 < 0) !== (a1 < 0)) {
            for (var j = 0; j < 6; ++j) {
                var tm = 0.5 * (t0 + t1), am = _aboveHorizon(tm, lat, lon);
                if ((a0 < 0) !== (am < 0)) { t1 = tm; a1 = am; }
                else { t0 = tm; a0 = am; }
            }
            return t0 + (t1 - t0) * a0 / (a0 - a1);
        }
        t0 = t1;
        a0 = a1;
    }
    return NaN;
}
/*
 * The moon's pass across the sky that `ms` (UTC) falls in, for the Detailed view's
 * arc: while it is up, the rise before and the set after; while it is down, the next
 * rise and the set after that. { up, riseMs, setMs }, a time NaN where none comes
 * within a day and a half (near the poles the moon can stay up, or down, for days).
 */
function pass(ms, lat, lon) {
    if (_aboveHorizon(ms, lat, lon) >= 0)
        return { up: true, riseMs: _crossing(ms, -1, lat, lon), setMs: _crossing(ms, 1, lat, lon) };
    var rise = _crossing(ms, 1, lat, lon);
    return { up: false, riseMs: rise, setMs: isNaN(rise) ? NaN : _crossing(rise + 60000, 1, lat, lon) };
}
