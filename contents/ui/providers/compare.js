/*
 * The graph's second forecast (GraphReadingButton's checkbox) set beside the one in use.
 * Copyright 2027  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 *
 * The two come from different sources, so they need not match hour for hour: MET Norway
 * starts at the current hour and goes over to 6-hour blocks, Open-Meteo starts at
 * midnight and is hourly all the way. And where they do match, they can be one and the
 * same: Open-Meteo's best match is often a national model itself for the first days, and
 * whatever a chosen model lacks is filled in from best match (OpenMeteo.qml). Two lines on
 * top of each other would then say the forecast is certain when it was only asked twice,
 * so those hours are marked (`same`), and the graph draws no second line there.
 *
 * Kept as pure functions over explicit inputs, like grid.js.
 */
.pragma library
.import "grid.js" as Grid

// How many hours running two forecasts must give exactly the same value to be taken for the
// same data. Zeros don't count: every model has the UV index at 0 all night.
var SAME_HOURS = 6;

/*
 * `hours` (a provider's hourly samples) as copies that carry `same`: the names of those
 * `keys` whose value is the same data as in `main`, the samples of the forecast in use.
 * Both as the providers give them: in whole Beaufort any two forecasts agree for hours.
 * `shiftMs` is what the clock `main` is told on is ahead of this one's.
 */
function markSame(hours, main, shiftMs, keys) {
    var out = hours.map(function (s) { return Object.assign({ same: [] }, s); });
    var at = {};
    main.forEach(function (s) { at[Grid.wallMs(s.time)] = s; });
    keys.forEach(function (key) {
        var run = [], weight = 0, others = [], any = false;
        function close() {
            if (weight >= SAME_HOURS) {
                // a few hours apart between two such runs are only the seam of two models
                // one of them blends
                if (any && others.length < SAME_HOURS) run = others.concat(run);
                run.forEach(function (s) { s.same.push(key); });
                others = [];
                any = true;
            } else {
                others = others.concat(run);
            }
            run = [];
            weight = 0;
        }
        out.forEach(function (s) {
            var m = at[Grid.wallMs(s.time) + shiftMs];
            if (m && m[key] === s[key]) {   // (a NaN equals nothing)
                run.push(s);
                if (s[key] !== 0) ++weight;
            } else {
                close();
                others.push(s);
            }
        });
        close();
    });
    return out;
}

/*
 * Every hour of a forecast, its blocks spread over theirs (grid.js), from its first to its
 * last: { ms, s }, the time on the other one's clock and the sample.
 */
function everyHour(hours, daily, shiftMs) {
    return Grid.build(hours, daily, daily.length, 0).map(function (s) {
        return { ms: Grid.wallMs(s.time) + shiftMs, s: s };
    });
}

/*
 * What the second forecast says for each of `samples` (the graph's hours): `values`, NaN
 * where it says nothing, and `same`, true where that is because it is the same data.
 * `second` is from everyHour, `key` names the value and `value(s, hour)` reads it from a
 * sample of the second's, beside the graph's own for that hour. An hour between two of the
 * second's (a zone half an hour off) is read off the line between them.
 */
function along(samples, second, key, value) {
    var out = { values: [], same: [] }, j = 0;
    for (var i = 0; i < samples.length; ++i) {
        var t = Grid.wallMs(samples[i].time), v = NaN;
        while (j + 1 < second.length && second[j + 1].ms <= t) ++j;
        var a = second[j], b = second[j + 1];
        if (a && a.ms === t) v = value(a.s, samples[i]);
        else if (a && b && a.ms < t && b.ms - a.ms <= 3600000)
            v = value(a.s, samples[i]) + (value(b.s, samples[i]) - value(a.s, samples[i])) * (t - a.ms) / (b.ms - a.ms);
        var same = !isNaN(v) && a.s.same.indexOf(key) >= 0;
        out.values.push(same ? NaN : v);
        out.same.push(same);
    }
    return out;
}

/*
 * The second forecast's high and low for each of `days`, { hi, lo, same }, over the same
 * hours as the day's own: a provider that starts at the current hour knows only the rest
 * of today. What is missing before that is taken from the forecast in use (`main`, its
 * hourly samples), as it has been and gone; and of hours the other doesn't have, none is
 * used. NaN for a day it doesn't reach the end of, or that is the same data in part: its
 * high may then be the other one's. `daily` is the second's own, used wherever it covers the
 * same hours (it knows the highs inside MET Norway's blocks); null on another clock.
 */
function alongDays(days, main, second, daily) {
    var HOUR = 3600000;
    return days.map(function (d) {
        var from = Grid.wallMs(d.date + "T00:00"), to = from + 24 * HOUR;
        function inDay(ms) { return ms >= from && ms < to; }
        var mine = main.filter(function (s) { return inDay(Grid.wallMs(s.time)); });
        var its = second.filter(function (h) { return inDay(h.ms); });
        var none = { hi: NaN, lo: NaN, same: false };
        if (!mine.length || !its.length) return none;
        none.same = its.some(function (h) { return h.s.same.indexOf("temp") >= 0; });
        if (none.same) return none;
        var last = mine[mine.length - 1];
        var start = Grid.wallMs(mine[0].time), end = Grid.wallMs(last.time) + (last.spanHours || 1) * HOUR;
        if (its[its.length - 1].ms + HOUR < end - 3 * HOUR) return none;
        var own = (daily || []).filter(function (o) { return o.date === d.date; })[0];
        var temps = own && its[0].ms >= start && !isNaN(own.hi) && !isNaN(own.lo) ? [own.hi, own.lo]
            : its.filter(function (h) { return h.ms >= start; }).map(function (h) { return h.s.temp; });
        mine.forEach(function (s) { if (Grid.wallMs(s.time) < its[0].ms) temps.push(s.temp); });
        temps = temps.filter(function (t) { return !isNaN(t); });
        return !temps.length ? none
             : { hi: Math.max.apply(null, temps), lo: Math.min.apply(null, temps), same: false };
    });
}
