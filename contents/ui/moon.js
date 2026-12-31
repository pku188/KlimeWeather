/*
 * The moon for the Detailed view and the Weather Elements — its phase, when it rises and
 * sets, and the pass across the sky an hour falls in — computed here, as neither
 * provider sends it.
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
    // ecliptic longitude: from the perihelion's longitude of date (Meeus Ch. 25: it
    // moves 1.71946° a century, precession and its own advance), with aberration and
    // the leading nutation term, so it is apparent and of date as the moon's below is.
    // From the fixed J2000 perihelion the sun sat ~0.46° behind in 2026, and new and
    // full moons (_elongation) came ~55 minutes early.
    var om = RAD * (125.04452 - 1934.136261 * T);
    var l = m + c + RAD * 102.9372 + Math.PI
          + RAD * (1.71946 * T - 20.4898 / 3600 - (17.20 / 3600) * Math.sin(om));
    return { ra: _ra(l, 0, eps), dec: _dec(l, 0, eps), lon: l };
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
    return { ra: _ra(l, b, eps), dec: _dec(l, b, eps), km: km, dPsi: dPsi, eps: eps, lon: l };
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
var SYNODIC_DAYS = 29.530588853;

// The moon's elongation east of the sun along the ecliptic, as a fraction of the
// cycle: 0 at the new moon and 0.5 at the full moon, which is how those moments are
// defined. It grows steadily with time, as phase() doesn't near those two moments:
// the sun-moon-earth angle it is read from never quite reaches 0° or 180° (the moon
// passes above or below the line), so phase() jumps across 0.5 and 0 instead.
function _elongation(ms) {
    var d = _days(ms);
    var e = (_moon(d).lon - _sun(d).lon) / (2 * Math.PI);
    return e - Math.floor(e);
}
// The moment within three days of `guess` (UTC ms) that the elongation reaches
// `target` (0 new moon, 0.5 full moon), by bisection: the moon's uneven motion keeps
// it within about half a day of an estimate at the mean rate.
function _phaseMoment(guess, target) {
    var lo = guess - 3 * DAY_MS, hi = guess + 3 * DAY_MS;
    for (var i = 0; i < 26; ++i) {   // six days halved 26 times: to the second
        var mid = (lo + hi) / 2;
        if (((_elongation(mid) - target + 1.5) % 1) - 0.5 < 0) lo = mid; else hi = mid;
    }
    return (lo + hi) / 2;
}
// UTC ms of the first time after `ms` (dir +1), or the last at or before it (dir -1),
// that the moon reaches `target` (0 new moon, 0.5 full moon).
function _phaseFrom(ms, target, dir) {
    var ahead = target - _elongation(ms);
    ahead -= Math.floor(ahead);                       // the cycle's share still to go, 0–1
    var share = dir > 0 ? (ahead > 0 ? ahead : 1) : ahead - 1;
    var t = _phaseMoment(ms + share * SYNODIC_DAYS * DAY_MS, target);
    // an estimate just across the moment finds the other side's: one cycle on
    if (dir > 0 && t <= ms) t = _phaseMoment(t + SYNODIC_DAYS * DAY_MS, target);
    if (dir < 0 && t > ms)  t = _phaseMoment(t - SYNODIC_DAYS * DAY_MS, target);
    return t;
}

/*
 * Extended phase info for the Detailed view's Moon tooltip: illumination %,
 * lunar age in days since the last new moon, and the next full & new moon UTC
 * timestamps.
 */
function phaseDetails(ms) {
    var p = phase(ms);
    return {
        phase:      p.phase,
        lit:        p.lit,
        litPct:     Math.round(p.lit * 100),
        index:      p.index,
        ageDays:    (ms - _phaseFrom(ms, 0, -1)) / DAY_MS,
        nextFullMs: _phaseFrom(ms, 0.5, 1),
        nextNewMs:  _phaseFrom(ms, 0, 1)
    };
}

// The moon's crossings of the horizon on the UTC day `day` (days since 1970), in order:
// [{ ms, rise }]. Steps by 10 minutes to bracket each, then narrows by bisection and
// linear interpolation to sub-second precision. Kept per day, for one place at a time:
// the Weather Elements ask for the pass of every hour of the forecast, which would
// otherwise search the same days' sky over and over.
var _kept = { place: "", days: {}, count: 0 };
function _dayCrossings(day, lat, lon) {
    var place = lat + "|" + lon;
    if (_kept.place !== place || _kept.count >= 60) _kept = { place: place, days: {}, count: 0 };
    var out = _kept.days[day];
    if (out) return out;
    out = [];
    var from = day * DAY_MS, t0 = from, a0 = _aboveHorizon(t0, lat, lon);
    for (var k = 1; k <= 144; ++k) {
        var next = from + k * 600000, t1 = next, a1 = _aboveHorizon(t1, lat, lon), aNext = a1;
        if ((a0 < 0) !== (a1 < 0)) {
            var rise = a0 < 0;
            for (var j = 0; j < 6; ++j) {
                var tm = 0.5 * (t0 + t1), am = _aboveHorizon(tm, lat, lon);
                if ((a0 < 0) !== (am < 0)) { t1 = tm; a1 = am; }
                else { t0 = tm; a0 = am; }
            }
            out.push({ ms: t0 + (t1 - t0) * a0 / (a0 - a1), rise: rise });
        }
        t0 = next;
        a0 = aNext;
    }
    _kept.days[day] = out;
    _kept.count++;
    return out;
}
// The first crossing after `ms` (dir +1), or the last at or before it (dir -1), within
// a day and a half; null if there is none.
function _crossing(ms, dir, lat, lon) {
    var reach = 1.5 * DAY_MS, last = Math.floor((ms + dir * reach) / DAY_MS);
    for (var day = Math.floor(ms / DAY_MS); dir > 0 ? day <= last : day >= last; day += dir) {
        var list = _dayCrossings(day, lat, lon);
        for (var i = 0; i < list.length; ++i) {
            var c = list[dir > 0 ? i : list.length - 1 - i];
            if (dir > 0 ? c.ms > ms : c.ms <= ms) return Math.abs(c.ms - ms) <= reach ? c : null;
        }
    }
    return null;
}
/*
 * The moon's pass across the sky that `ms` (UTC) falls in, for the Detailed view's
 * arc and the Moonrise / moonset element: while it is up, the rise before and the set
 * after; while it is down, the next rise and the set after that. { up, riseMs, setMs },
 * a time NaN where none comes within a day and a half (near the poles the moon can stay
 * up, or down, for days).
 */
function pass(ms, lat, lon) {
    var next = _crossing(ms, 1, lat, lon);
    if (next ? !next.rise : _aboveHorizon(ms, lat, lon) >= 0) {
        var prev = _crossing(ms, -1, lat, lon);
        return { up: true, riseMs: prev ? prev.ms : NaN, setMs: next ? next.ms : NaN };
    }
    var set = next ? _crossing(next.ms, 1, lat, lon) : null;
    return { up: false, riseMs: next ? next.ms : NaN, setMs: set ? set.ms : NaN };
}
