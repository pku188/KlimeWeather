/*
 * Simple (graph) representation — a compact header plus a graph over ONE
 * continuous forward timeline (from now): a smooth temperature curve with an
 * area fill, a precipitation-chance band, per-point value labels, hour icons and
 * a time axis. A sliding window (`hourPos`) pans the icons/time/markers while the
 * curve RESHAPES in fixed columns; the timeline flows across midnight with
 * correctly-dated new-day markers. The zoom (`graphZoom`: 12 / 24 / 48 hours) only
 * sets the window width and how sparsely it is labelled. Free drag/scroll slides;
 * tapping a day pill cross-fades the curve to that day (`dayMorphT`). Ported from
 * the MorphCurve design (quadratic ease-in-out tween).
 * Copyright 2026  pku188, bvlthvzvr — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "wheel.js" as Wheel

Item {
    id: simple

    property var weatherRoot

    // Animated icons are built only once the popup has been opened and the curve
    // has risen into shape: until then the static icons show, which look the same
    // at rest, so neither the first frame nor the reveal waits on building them.
    // Stays true — built icons are kept and just hold still while the popup is closed.
    property bool iconsLive: false
    Timer {
        id: iconsLiveTimer
        interval: simple.revealDuration + 50
        onTriggered: if (simple.onScreen && simple.visible) simple.iconsLive = true
    }

    // `hourPos` is the left-edge position (in sample-index units) of the sliding
    // window over the continuous timeline; the columns stay fixed and the curve
    // RESHAPES in place as the window slides — see loSamples/hiSamples below.
    property real hourPos: 0
    // A day-pill click morphs the curve IN PLACE from the current shape to the
    // target day's shape (dayMorphT 0→1, columns held fixed) while the window
    // scrolls there. 1 = settled → curve follows the window.
    property real dayMorphT: 1
    property var morphFromT: []
    property var morphFromG: []   // the gusts, with the wind (gustValues)
    property var morphFromP: []
    property var morphFromS: []
    property var morphFromA: []
    property var morphToT: []
    property var morphToG: []
    property var morphFromSecond: []   // the second forecast's line (secondCurve, secondSeen)
    property var morphToSecond: []
    property var morphFromSeen: []
    property var morphToSeen: []
    property bool readingMorph: false   // the morph is to another reading (onReadingChanged)
    property var morphFromEdges: null   // …and the hours past its edges, as _edgesAt's
    property var morphScale: [0, 1]     // …and the scale it is drawn on, as tRange's
    property var morphToP: []
    property var morphToS: []
    property var morphToA: []
    // 0/1 per column: does that column's hour carry a real chance of precipitation?
    // Snapshotted with the rest so the % label's visibility can morph too.
    property var morphFromC: []
    property var morphToC: []
    // global sample index of column 0 in the from / to snapshots (for the 48-hour
    // readout plan, which is keyed on the hour)
    property int morphFromBase: 0
    property int morphToBase: 0
    property bool dragging: false
    // The highlighted day. Normally the day at the start of the window (leadDay), but
    // a day picked from the pills wins (chosenDay): at 48 hours the window cannot pan
    // far enough for the LAST day to start it, so tracking the window alone would keep
    // the day before highlighted, with its totals and sun times in the header. Any
    // scroll of the graph itself hands the selection back to the window.
    property int chosenDay: -1
    readonly property int selectedDay: (chosenDay >= 0 && chosenDay < dayCount) ? chosenDay : leadDay
    // The date picked: chosenDay counts from the forecast's first day, which moves on
    // with the first forecast fetched after midnight (onDailyDataChanged below).
    property string _chosenDate: ""
    onChosenDayChanged: {
        var d = weatherRoot && chosenDay >= 0 ? weatherRoot.dailyData[chosenDay] : null;
        _chosenDate = d ? d.date : "";
    }
    readonly property int leadDay: {
        if (!weatherRoot || !weatherRoot.dailyData || !samples.length) return 0;
        // the day at the START of the window (where you actually are) — using the
        // window centre rounds onto tomorrow once the 13h window crosses midnight,
        // so at 5 PM today it would wrongly highlight tomorrow's tab
        var c = Math.max(0, Math.min(samples.length - 1, Math.round(hourPos)));
        var date = samples[c].date;
        for (var d = 0; d < dayCount; ++d)
            if (weatherRoot.dailyData[d] && weatherRoot.dailyData[d].date === date) return d;
        return 0;
    }
    // The focused hour's sample (the one at the START of the window — where you
    // actually are). Drives instantaneous header metrics (humidity) so they sync
    // to the scrolled hour, the way the daily-total metrics sync to selectedDay.
    // Sample under the pointer while it is over the graph (the plot, the icon row
    // and the time axis — not the header above them). The card layout's header
    // metrics follow the hovered CARD; this gives the graph the same behaviour,
    // scrubbing by pointer instead of by scroll position. null when not hovering,
    // so the readouts fall back to focusedSample below.
    // Resolution is per HOUR regardless of zoom: samples are hourly even in the
    // day view where only every second hour carries a label, so the hours between
    // labels scrub too.
    // Worked out from where the pointer is (hoverX: an x in the graph area, NaN off
    // it), not set when it moves: the graph also slides under a pointer that holds
    // still (a wheel notch, a touchpad scroll, a flick's glide), and the hour under it
    // changes then too.
    property real hoverX: NaN
    readonly property int hoveredIndex: isNaN(hoverX) ? -1 : sampleIndexAtX(hoverX)
    readonly property var hoveredSample: (hoveredIndex >= 0 && hoveredIndex < samples.length) ? samples[hoveredIndex] : null
    function sampleIndexAtX(px) {
        if (!samples.length || plotW <= 0) return -1;
        // inverse of hourX(): x = edgeInset + (g - hourPos + 0.5) * colW
        var g = Math.round((px - edgeInset) / colW - 0.5 + hourPos);
        // the room past the edge hours (edgeInset) reads as those hours
        var first = Math.round(hourPos);
        g = Math.max(first, Math.min(first + pointsVisible - 1, g));
        if (g < 0 || g >= samples.length) return -1;
        return g;
    }
    function sampleAtX(px) {
        var g = sampleIndexAtX(px);
        return g >= 0 ? samples[g] : null;
    }

    // With a day picked that the window can't start at (the last ones at 48 hours), that
    // day's first hour instead, so the hour and the day-based elements speak of the same
    // day — as the card layout's active card does.
    // While the window pans to a picked day (posAnim, see goToDay), the hour it lands
    // on, from the start, as the hour labels do (labelBase): following the window there
    // walked the hour-based elements through every hour it passed (the Date element's
    // icon through the times of day), where the day-based ones change once.
    readonly property var focusedSample: {
        if (!samples.length) return null;
        var c = Math.max(0, Math.min(samples.length - 1, Math.round(posAnim.running ? posAnim.to : hourPos)));
        if (chosenDay >= 0 && chosenDay < dayCount && weatherRoot
                && weatherRoot.dayIndexForDate(samples[c].date) !== selectedDay)
            c = dayFirstSampleIndex(selectedDay);
        return samples[c];
    }

    readonly property int pad: Math.round(Kirigami.Units.gridUnit * 0.85)
    readonly property string precipColor: "#42a5f5"
    // The snow amounts' labels, here and in the day overview: pale icy blue, a deep blue on
    // a light theme, or the text colour with the precipitation's colour off.
    readonly property color snowLabelColor: !colorPrecip ? Kirigami.Theme.textColor
                                          : weatherRoot && weatherRoot.lightTheme ? "#0277bd" : "#d8ecff"
    readonly property string sunGold: "#ffa840"          // warm amber of the sunset glyph + its time label
    readonly property string sunRiseColor: "#f8c01c"     // sunrise gold, nudged slightly toward yellow from the glyph's #f8af18 — sunrise time label + bloom share it

    // ── Sun bloom: a soft radial glow that rises off the temp line where it
    // crosses a sunrise or sunset, clipped to the area ABOVE the curve so it
    // never spills below. Two-tone — sunrise is the gold of its icon (#f8af18,
    // #fbbf24 hot core), sunset orange.
    // Ported from a Claude-design SVG (radialGradient + clip + blurred streak)
    // to Canvas 2D: the radial is an ellipse via ctx.scale, the streak is a
    // stack of wide low-alpha strokes (Canvas has no feGaussianBlur). Colours
    // are RGB triples; alphas come from the *Alpha tunables below so "soft" can
    // be dialled in one place. core = on the line, mid = the body, streak = the
    // glow laid along the line itself.
    readonly property var sunGlow: ({
        "rise": { core: [252, 208,  46], mid: [248, 192,  28], streak: [248, 192,  28] },
        "set":  { core: [255, 205, 120], mid: [255, 145,  62], streak: [255, 154,  68] }
    })
    readonly property real sunGlowCoreA:   0.62   // brightest (on the line) — softened from the design's .97
    // With the day markers' colours off (Appearance → Graph), the bloom goes neutral to
    // match them: the theme's text colour, much fainter, so it reads as a soft light
    // on the line rather than a coloured patch on the theme. On a light theme the text
    // colour is dark, a shadow rather than a light, so it is fainter still there.
    readonly property bool  sunGlowColored: weatherRoot ? weatherRoot.dayMarkerIconColored : true
    readonly property color sunGlowNeutral: Kirigami.Theme.textColor
    readonly property real  sunGlowNeutralA: sunGlowNeutral.hslLightness > 0.5 ? 0.22 : 0.08
    readonly property real sunGlowFeather: 3.5    // radial falloff exponent: alpha = coreA·exp(−feather·r²). Higher = softer, more feathered rim; lower = a fuller, more defined glow
    readonly property real sunGlowStreakA: 0.45   // peak alpha of the line streak
    // Horizontal radius of the radial bloom, in curve columns (feathering keeps a
    // soft edge instead of wedging on a slope). Tuned per zoom: the same width in
    // columns reads as a far bigger smear once a screen holds 49 hours instead of
    // 13, so the wider views take proportionally less.
    readonly property real sunGlowHalfCols: (zoom === 0 ? 1.4 : zoom === 1 ? 1.0 : 0.7) * densityScale
    readonly property real sunGlowRiseIcons: 1.2  // vertical reach upward, in sun-glyph heights (≤1 keeps the glow no taller than the icon)
    // Half-width of the warm streak ALONG the line, in columns. 0 = off, and off is
    // the default: the streak is a wide stroke CENTRED on the curve, so half of it
    // always fell BELOW the line, which read as a smudge under the curve rather
    // than a glow on it. Raise it (2.2 was the old width) to bring it back.
    readonly property real sunStreakHalfCols: 0 * densityScale

    // ── Temperature → colour gradient: cold blue → cool teal → mild green →
    // warm amber → hot orange-red. The line and band are tinted per hour by how
    // hot it is.
    readonly property var tempRamp: [
        [0.0,  [86, 148, 213]],   // cold blue
        [0.35, [104, 188, 191]],  // cool teal
        [0.55, [134, 192, 143]],  // mild green
        [0.78, [232, 176, 74]],   // warm amber
        [1.0,  [226, 104, 63]]    // hot orange-red
    ]
    readonly property real bandAlpha: 0.38   // opacity of the gradient band fill

    // graph colouring toggle (config graphColorMode): 0 = both, 1 = temp only,
    // 2 = precip only, 3 = none. When a series is "off" it falls back to a flat
    // neutral (theme-grey) instead of its colour.
    readonly property int  colorMode:   weatherRoot ? weatherRoot.graphColorMode : 0
    // 4 colours the precipitation and the temperature LINE but leaves the
    // temperature wash neutral, so the curve reads warm over a quiet background.
    readonly property bool colorTempLine: colorMode === 0 || colorMode === 1 || colorMode === 4
    readonly property bool colorTempBand: colorMode === 0 || colorMode === 1
    readonly property bool colorPrecip:   colorMode === 0 || colorMode === 2 || colorMode === 4
    // Which halves of a precipitation readout print (config precipLabelMode, a bit
    // pair): 1 = the chance %, 2 = the snow / rain amount. Hiding one does not change
    // which hours qualify or how the 24- and 48-hour spells are thinned; it can only let
    // neighbours merge, where they now print the same thing (see readoutPlan: not
    // hourly forecast hours at 12 hours).
    readonly property bool showPrecipPct: !weatherRoot || (weatherRoot.precipLabelMode & 1) !== 0
    readonly property bool showPrecipAmt: !weatherRoot || (weatherRoot.precipLabelMode & 2) !== 0
    // The precipitation as a whole, its curve and its labels, here and in the overview
    // (GraphReadingButton's checkbox). Switched off, the curve sinks to the floor and the
    // labels fade where they stand: `precipShare` is how much of its height it draws, and
    // only what is drawn goes by it (drawnPrecipY). The labels' places are worked out
    // from the whole height, and their rows keep their room, so nothing else moves.
    readonly property bool showPrecip: !weatherRoot || weatherRoot.graphPrecipitation
    property real precipShare: showPrecip ? 1 : 0
    Behavior on precipShare {
        enabled: simple.visible
        NumberAnimation { duration: 350; easing.type: Easing.InOutQuad }
    }

    // ── Graph data & geometry ─────────────────────────────────────────────
    // Zoom (toolbar + / −): 0 = 12 hours, 1 = 24 hours, 2 = 48 hours,
    // 3 = multi-day High/Low overview across all graphDays.
    readonly property int zoom: weatherRoot ? weatherRoot.graphZoom : 1
    readonly property bool dailyOverview: zoom === 3
    property bool _wasDailyOverview: zoom === 3
    property bool _dailyBuilt: false
    property int dailyHoveredDay: -1
    // The curves rise into shape again (revealAnim) only when a zoom change crosses
    // between the hourly graph and the overview, a different chart; between 12, 24
    // and 48 hours they redraw at once.
    onZoomChanged: {
        // Whether the NEW zoom is the overview, from zoom itself: this handler runs
        // before the dailyOverview binding has caught up with the new zoom, and its
        // old value put every decision here one switch late (the reveal played on
        // leaving the overview and on the switch after it, never on entering it, and
        // the hours opened from the overview at 48 hours stayed off the picked day).
        // pointsVisible can lag the same way; where the window's width changes,
        // onPointsVisibleChanged places it again once that has caught up.
        var overviewNow = zoom === 3;
        var crossedOverview = (overviewNow !== _wasDailyOverview);
        _wasDailyOverview = overviewNow;
        posAnim.stop(); cancelDayMorph();
        hoverX = NaN;
        dailyHoveredDay = -1;
        if (dailyOverviewLoader.item) dailyOverviewLoader.item.hoveredDay = -1;
        if (!overviewNow && chosenDay >= 0) {
            var max = Math.max(0, (samples ? samples.length : 0) - pointsVisible);
            hourPos = Math.max(0, Math.min(max, dayFirstSampleIndex(chosenDay)));
        }
        if (crossedOverview && visible && onScreen) playReveal();
    }
    // Representative hourly sample for day `idx` when inspecting a day in the
    // multi-day overview: current hour for today, midday (or first hour) for later days.
    function dayRepSample(idx) {
        if (!samples.length) return null;
        if (idx <= 0) return (weatherRoot && weatherRoot.currentHourSample) ? weatherRoot.currentHourSample : samples[0];
        if (!weatherRoot || !weatherRoot.dailyData || !weatherRoot.dailyData[idx]) return samples[0];
        var date = weatherRoot.dailyData[idx].date, first = -1;
        for (var i = 0; i < samples.length; ++i) {
            if (samples[i].date !== date) continue;
            if (first < 0) first = i;
            if (String(samples[i].time).substring(11, 13) === "12") return samples[i];
        }
        return first >= 0 ? samples[first] : samples[0];
    }
    function openDayFromOverview(idx) {
        chosenDay = clampPos(idx);
        dailyHoveredDay = -1;
        if (weatherRoot) weatherRoot.setGraphZoom(1);
    }
    // The graph is ONE continuous forward timeline (from now) for both detail
    // levels — so it flows across midnight: after tonight's 10 PM comes 12 AM with
    // a correctly-dated "new day" marker, no seam, no overlap, no missing hours.
    // The detail level only changes timeline DENSITY + window width.
    // Hourly = every hour. Every-2h = even-hour points only, folding the skipped
    // odd hour's MAX precip into each 2h cell so an odd-hour spike isn't lost.
    // Rough "how wet is this condition" rank for a WMO code, so a 2h cell can show
    // the wetter of its two hours' ICONS (rain often lands on the odd hour we skip,
    // which otherwise leaves a high chance next to a dry cloud icon).
    // The curve is ALWAYS hourly. It used to be decimated to every second hour in
    // the default mode, which threw away half the data the provider had already
    // sent — the axis showed a 2-hour scale, so the curve was drawn at a 2-hour
    // scale too. Those are separate concerns: the axis is about how many labels
    // fit, the curve about how much shape it can show. `hourlyGrid` also flattens
    // met.no's 6-hour blocks onto the same 1-hour spacing, which the sun-marker
    // x-mapping requires.
    readonly property var samples: weatherRoot ? weatherRoot.hourlyGrid(simple.dayCount) : []
    readonly property int dayCount: weatherRoot ? weatherRoot.graphDays : 0

    // Sliding window width, in POINTS. Every zoom is inclusive at both ends, so a
    // span of N hours needs N+1 points: 25 covers a full day (20:00 through 20:00
    // the next day, the last label a whole 24 h after the first), 13 covers 12 h and
    // 49 covers 48 h. A 24-point window ended one label short — 20:00 to 18:00 — which
    // read as the day being clipped rather than framed. The data reaches one hour past
    // the last day (see grid.js), so even the 48-hour window from the second day's
    // midnight closes on a real point.
    readonly property int pointsVisible: zoom === 0 ? 13 : zoom === 1 ? 25 : 49
    // Draw a time label / icon every Nth sample: every hour at 12 hours, every second
    // at 24 and every fourth at 48, so each zoom shows about the same number of labels.
    // Keyed on the GLOBAL sample index, so a label belongs to a fixed hour and doesn't
    // flip parity as the strip scrolls past.
    readonly property int labelStride: zoom === 0 ? 1 : zoom === 1 ? 2 : 4
    function isLabelled(g) { return g >= 0 && (g % labelStride) === 0; }
    // Several constants below (scroll velocity, sun-bloom width) are expressed in
    // CURVE COLUMNS, and were tuned when one screen was ~12 columns. Now that the
    // curve is hourly a screen can be 24, which would silently halve a wheel notch
    // and shrink the sun bloom to half its width — same numbers, twice the columns.
    // Scaling by the density keeps them fixed in TIME and in screen fraction, which
    // is what they were really describing.
    readonly property real densityScale: pointsVisible / 12
    // Hours moved per mouse-wheel notch, configurable per zoom level (Appearance →
    // Graph). The defaults are a quarter of each zoom's visible window, which is
    // what the previous fixed step worked out to.
    readonly property int scrollHours: zoom === 0 ? (weatherRoot ? weatherRoot.graphScrollHoursDetail : 3)
                                     : zoom === 1 ? (weatherRoot ? weatherRoot.graphScrollHoursDay    : 6)
                                     :              (weatherRoot ? weatherRoot.graphScrollHoursWide   : 12)
    // How long that notch takes to arrive, also per zoom (Appearance → Graph).
    // It needs its own setting because the step alone doesn't decide how the scroll
    // FEELS: one notch covers a quarter of the window at 12 hours and can cover half
    // of it at 48, so a duration that reads as a gentle glide in the narrow view
    // reads as a lurch in the wide one.
    readonly property int slideMs: zoom === 0 ? (weatherRoot ? weatherRoot.graphSlideMsDetail : 350)
                                 : zoom === 1 ? (weatherRoot ? weatherRoot.graphSlideMsDay    : 450)
                                 :              (weatherRoot ? weatherRoot.graphSlideMsWide   : 800)
    readonly property int maxHourPos: Math.max(0, (samples ? samples.length : 0) - pointsVisible)
    // A zoom change alters the window width, which can leave the window running past
    // the end of the data. Keep its start, clamped to the new range — or, when a day
    // was picked, re-open that day at the new width (so zooming in from 48 hours with
    // the last day picked shows that day, not the one before it).
    // (The limit is worked out here rather than read from maxHourPos: this handler can
    // run before that binding has caught up with the new width.)
    onPointsVisibleChanged: {
        posAnim.stop(); cancelDayMorph();
        var max = Math.max(0, (samples ? samples.length : 0) - pointsVisible);
        var want = chosenDay >= 0 ? dayFirstSampleIndex(chosenDay) : Math.round(hourPos);
        hourPos = Math.max(0, Math.min(max, want));
    }
    // Hours that have passed drop off the front of the samples: a scrolled window moves
    // back by as many, so a graph left on the desktop stays on the hours it shows. They
    // are counted from the first sample's time, kept here from the last change.
    property real _samplesT0: NaN
    // Fewer hours — fewer forecast days, or a shorter forecast — can leave the window
    // past their end, where it showed no graph at all until a day was picked. It
    // goes back to the last hours there are, and a picked day that is gone with them
    // no longer counts. (Worked out from the samples, as above, which maxHourPos may
    // not have caught up with yet.)
    onSamplesChanged: {
        var t0 = samples && samples.length ? wallMs(samples[0].time) : NaN;
        var gone = (t0 - _samplesT0) / sampleStepMs;
        if (!isNaN(t0)) _samplesT0 = t0;
        var pos = posAnim.running ? posAnim.to : flickAnim.running ? flickAnim.to : hourPos;
        if (gone > 0 && pos > 0) {
            posAnim.stop(); cancelDayMorph();
            hourPos = Math.max(0, pos - gone);
        }
        if (chosenDay >= dayCount) chosenDay = -1;
        var max = Math.max(0, (samples ? samples.length : 0) - pointsVisible);
        if (hourPos <= max && !(posAnim.running && posAnim.to > max)) return;
        posAnim.stop(); cancelDayMorph();
        hourPos = max;
    }
    function windowAt(w) {
        var o = [], n = samples.length;
        for (var i = 0; i < pointsVisible; ++i) {
            var idx = w + i;
            if (idx >= 0 && idx < n) o.push(samples[idx]);
        }
        return o;
    }
    // Sliding filmstrip (icons / time / markers PAN with the scroll, unlike the
    // curve which reshapes in fixed columns). A small FIXED pool of delegates
    // recycles: delegate `index` shows global sample `windowBase + index - 1`
    // (one off-left for buffer), positioned continuously by hourX(g). `windowBase`
    // is the INTEGER hour, so a delegate's *content* only changes once per hour
    // while its *x* slides every frame — smooth, and never rebuilt.
    readonly property int  windowBase: Math.floor(hourPos)
    readonly property int  poolSize:   pointsVisible + 3
    function hourX(g) { return edgeInset + (g - hourPos + 0.5) * colW; }
    // Room kept free at each end of the graph, so the first and last hour's icon,
    // clock label and temperature are never cut by the edge. They are centred on
    // their column, and half a column of room was too little where columns are
    // narrow: at 48 hours, ~9 px for a 34 px icon. The curve and the rain band run on
    // into it toward the hour past the edge (curEdges — flat at the forecast's own
    // ends, where there is no such hour), while the labels and markers of the hours
    // out there fade away (windowFade). Only what is missing is added: nothing at 12
    // hours in a popup of the usual width, ~10 px a side at 48.
    TextMetrics {
        id: hourLabelMetrics
        font.family: Kirigami.Theme.defaultFont.family
        font.pixelSize: weatherRoot ? weatherRoot.simpleHourFontSize : 11
        // two digits either way: "22:00", or "10 PM"
        text: new Date(2000, 0, 1, 22, 0).toLocaleTimeString(Qt.locale(),
                  weatherRoot && weatherRoot.use24Hour ? "H:mm" : "h AP")
    }
    TextMetrics {
        id: tempLabelMetrics
        font.family: Kirigami.Theme.defaultFont.family
        font.bold: true
        font.pixelSize: weatherRoot ? weatherRoot.simpleGraphTempFontSize : 13
        text: weatherRoot ? weatherRoot.graphReadingWidest(simple.reading) : "-10°"
    }
    readonly property real edgeInset: {
        var half = Math.max(weatherRoot ? weatherRoot.simpleHourlyIconSize : 24,
                            hourLabelMetrics.width, tempLabelMetrics.width) / 2 + dayMarkerEdge;
        // The edge column's centre sits edgeInset + colW / 2 in, and colW narrows as
        // edgeInset grows: solved for the inset that puts that centre `half` in.
        var n = pointsVisible;
        return Math.max(0, Math.min(plotW / 4, (half - plotW / (2 * n)) * n / (n - 1)));
    }
    // the width the window's columns share, and one column of it
    readonly property real innerW: Math.max(1, plotW - 2 * edgeInset)
    readonly property real colW:   innerW / pointsVisible
    // How much of what belongs to (fractional) hour `gf` shows: all of it inside the
    // window, fading out over `fadeHours` past either end. At rest the window ends on
    // whole hours, so the labels and markers of hours outside it are gone — the room
    // at the edges is for the curve, not for them — while a scroll still slides them
    // in and out smoothly.
    function windowFade(gf, fadeHours) {
        var out = Math.max(hourPos - gf, gf - (hourPos + pointsVisible - 1), 0);
        return Math.max(0, 1 - out / fadeHours);
    }
    // a sample STARTS a new day when its date differs from the previous sample's.
    // Works for both hourly (midnight IS a sample) and every-2h (when "now" is odd, no
    // sample lands exactly on hour 0, so an hour-0 test would MISS the rollover and the
    // new-day divider would vanish). The first sample, the hour it is now, has none
    // before it: it starts a day only when it is a midnight — from 0:00 to 0:59 the
    // timeline opens on the day's first hour, which gets its marker like any other
    // midnight (held inside the left edge, as a picked day's is). Any other hour
    // there is the middle of a day, and a marker on it would say otherwise.
    function isDayStart(g) {
        if (g === 0) return samples.length > 0 && String(samples[0].time).substring(11, 13) === "00";
        return g > 0 && g < samples.length && samples[g].date !== samples[g - 1].date;
    }
    // Global sample indices of the midnights inside the window (plus a marker's
    // width either side of the pool: a marker is ready before it slides in, and one
    // its line is carrying off the plot is still partly on screen after the line
    // itself has gone — see dayMarkerX). Three or four at 48 hours, one or two at
    // 12 — which is why the new-day markers get their own small model instead of a
    // slot per hour like the filmstrip pools: each marker carries a dash run, and
    // holding 52 of those to draw 3 was the single most expensive thing in
    // building the graph.
    //
    // The LENGTH only changes when a midnight enters or leaves (twice per day of
    // scrolling), and a Repeater over a JS array recreates its delegates only when
    // the length changes — so scrolling reuses the same few items.
    // The filmstrip's icons and clock labels only appear on LABELLED hours — every
    // hour at 12, every 2nd at 24, every 4th at 48 (see isLabelled) — so they get a
    // pool of that many rather than one slot per hour. Before this, 48 hours built
    // 52 icon slots to draw 13 of them.
    //
    // Indexing is stride-aligned (`filmBase` is a multiple of labelStride) so the
    // COUNT never changes as the window slides, only each delegate's hour. An int
    // model that holds its value keeps the same delegates alive across a scroll;
    // a count that ticked up and down would rebuild them all every hour.
    readonly property int filmBase:  Math.floor((windowBase - 1) / labelStride) * labelStride
    readonly property int filmCount: Math.floor(poolSize / labelStride) + 3
    function filmG(i) { return filmBase + i * labelStride; }

    // Global sample indices of every midnight across the forecast (at most dayCount,
    // i.e. 3–10 items — like sunMarkerModel). Keeping this static across scrolls
    // avoids destroying and recreating dayMarkerRep's delegates (and their nested
    // ~40-dash Repeaters) whenever a midnight enters or leaves the visible window.
    readonly property var allDayStarts: {
        var out = [];
        for (var g = 0; g < samples.length; ++g)
            if (isDayStart(g)) out.push(g);
        return out;
    }
    // the two window frames the position sits between + the blend. Keyed on the
    // INTEGER hour so they only re-allocate when the window actually shifts (once
    // per hour), not every drag frame — only the scalar curFrac changes per frame,
    // which is what drives the smooth in-column reshape.
    readonly property int  hourFloor: Math.floor(hourPos)
    readonly property int  hourCeil:  Math.ceil(hourPos)
    readonly property real curFrac:   hourPos - hourFloor
    readonly property var  loSamples: windowAt(hourFloor)
    readonly property var  hiSamples: windowAt(hourCeil)
    // Which of the two frames the readouts follow: the next one from halfway across,
    // and in a morph (a day pill, a wheel notch or a fling) the target from halfway
    // through. As flags, which change a few times per hour crossed or per morph, the
    // readouts' bindings (some 250 of them) don't run on every frame of a scroll or a
    // morph, as they did comparing curFrac and dayMorphT themselves.
    readonly property bool morphing:      dayMorphT < 1
    readonly property bool nearCeil:      curFrac >= 0.5
    readonly property bool morphPastHalf: dayMorphT >= 0.5

    // interpolate two equal-length column arrays (drives the day-tab morph)
    function lerpArr(a, b, t) {
        var o = [], n = Math.max(a.length, b.length);
        for (var i = 0; i < n; ++i) {
            var av = i < a.length ? a[i] : 0, bv = i < b.length ? b[i] : av;
            o.push(av + (bv - av) * t);
        }
        return o;
    }

    // ── What the curve shows ──────────────────────────────────────────────
    // The temperature, or another reading picked beside the range buttons
    // (GraphReadingButton). Everything that draws, labels and places the curve works on
    // these numbers, in the unit they are printed in; its names say "temp", the reading
    // it was made for and shows by default.
    readonly property string reading: weatherRoot ? weatherRoot.graphReadingShown : "temp"
    // Each hour's value, NaN where the forecast has none; and for the curve, such gaps
    // bridged from the hours either side (those hours get no label).
    readonly property var hourValues: {
        // read here, not only in the functions, so the binding follows them
        var _deps = weatherRoot ? [weatherRoot.pressureUnitApi, weatherRoot.pressureSurface] : [];
        return _hourValues(samples, reading);
    }
    readonly property var curveValues: _bridged(hourValues)
    // The gusts, with the wind: each hour's, no lower than its wind, and the wind itself
    // where the forecast has none. Empty with any other reading.
    readonly property var gustValues: _gustsOver(samples, curveValues, reading)
    // labels print whole numbers, or this many steps to one (UV and m/s: tenths)
    readonly property int valueSteps: weatherRoot ? weatherRoot.graphReadingSteps(reading) : 1
    function printed(v) { return Math.round(v * valueSteps); }

    function _hourValues(hours, rd) {
        var out = [];
        for (var i = 0; hours && i < hours.length; ++i)
            out.push(rd === "temp" ? hours[i].temp : weatherRoot.graphReadingValue(rd, hours[i]));
        return out;
    }
    function _bridged(vals) {
        var out = vals.slice(), n = vals.length, last = -1;
        for (var i = 0; i < n; ++i) {
            if (isNaN(vals[i])) continue;
            for (var k = last + 1; k < i; ++k)
                out[k] = last < 0 ? vals[i] : vals[last] + (vals[i] - vals[last]) * (k - last) / (i - last);
            last = i;
        }
        for (var e = last + 1; e < n && last >= 0; ++e) out[e] = vals[last];
        return out;
    }
    function _gustsOver(hours, winds, rd) {
        var out = [];
        if (rd !== "wind") return out;
        for (var i = 0; i < winds.length; ++i) {
            var g = hours[i] ? hours[i].gust : NaN;
            out.push(g > winds[i] ? g : winds[i]);
        }
        return out;
    }
    // the values of the window starting at hour `w`, as windowAt's samples
    function valuesAt(vals, w) {
        var o = [], n = vals.length;
        for (var i = 0; i < pointsVisible; ++i) {
            var idx = w + i;
            if (idx >= 0 && idx < n) o.push(vals[idx]);
        }
        return o;
    }
    readonly property var loVals: valuesAt(curveValues, hourFloor)
    readonly property var hiVals: valuesAt(curveValues, hourCeil)

    // Curve values: the sliding-window reshape between loVals/hiVals (above).
    readonly property var curTemps: {
        // a day-tab click morphs the held from→to columns in place
        if (dayMorphT < 1) return lerpArr(morphFromT, morphToT, dayMorphT);
        var a = loVals, b = hiVals, f = curFrac, out = [];
        var n = Math.max(a.length, b.length);
        for (var i = 0; i < n; ++i) {
            var av = i < a.length ? a[i] : (i < b.length ? b[i] : 0);
            var bv = i < b.length ? b[i] : av;
            out.push(av + (bv - av) * f);
        }
        return out;
    }
    // …and the gusts', as the curve's; empty but with the wind
    readonly property var loGusts: valuesAt(gustValues, hourFloor)
    readonly property var hiGusts: valuesAt(gustValues, hourCeil)
    readonly property var curGusts: {
        if (!gustValues.length) return [];
        return dayMorphT < 1 ? lerpArr(morphFromG, morphToG, dayMorphT) : lerpArr(loGusts, hiGusts, curFrac);
    }
    // the gusts as their labels print them: on the way to the wind from another reading the
    // new ones at once, as the curve's labels do (lblTemps)
    readonly property var lblGusts: readingMorph && dayMorphT < 1 ? morphToG : curGusts

    // ── The second forecast ───────────────────────────────────────────────
    // The one the source button would switch to (main.qml "The graph's second forecast"),
    // a faint dotted line behind the curve, of the same reading; in the overview behind the
    // highs and the lows. It fades in once it is here and out when it is switched off
    // (`secondShare`), the scale making room for it meanwhile (_withSecond).
    readonly property bool secondOn: weatherRoot ? weatherRoot.graphSecondSource && weatherRoot.second !== null : false
    property real secondShare: secondOn ? 1 : 0
    Behavior on secondShare {
        enabled: simple.visible
        NumberAnimation { duration: 350; easing.type: Easing.InOutQuad }
    }
    // nothing is worked out for it while it is off
    readonly property bool secondNeeded: secondOn || secondShare > 0
    readonly property var secondHours: secondNeeded && weatherRoot ? weatherRoot.secondHours() : []
    readonly property var second: secondNeeded && weatherRoot ? weatherRoot.secondAlong(samples, secondHours, reading) : null
    // Each hour's value and how much of the line shows there, 1 or 0: none where the second
    // forecast says nothing, or is the same data (compare.js). The line fades out over the
    // hour before, so its end moves evenly as the graph slides.
    readonly property var secondCurve: _secondOver(second, curveValues)
    readonly property var secondSeen: _seenIn(second)
    function _secondOver(sec, curve) {
        if (!sec) return [];
        // Where the two are the same data it lies on the curve, so it fades out into it and
        // comes back out of it; with nothing to show at all too: from there it parts into
        // the next reading's.
        var vals = sec.values.map(function (v, i) { return sec.same[i] ? curve[i] : v; });
        return vals.every(isNaN) ? curve : _bridged(vals);
    }
    function _seenIn(sec) {
        return sec ? sec.values.map(function (v) { return isNaN(v) ? 0 : 1; }) : [];
    }
    readonly property var loSecond: valuesAt(secondCurve, hourFloor)
    readonly property var hiSecond: valuesAt(secondCurve, hourCeil)
    readonly property var loSeen: valuesAt(secondSeen, hourFloor)
    readonly property var hiSeen: valuesAt(secondSeen, hourCeil)
    readonly property var curSecond: {
        if (!secondCurve.length) return [];
        if (dayMorphT < 1)
            return morphFromSecond.length ? lerpArr(morphFromSecond, morphToSecond, dayMorphT)
                                          : valuesAt(secondCurve, morphToBase);
        return lerpArr(loSecond, hiSecond, curFrac);
    }
    readonly property var curSeen: {
        if (!secondSeen.length) return [];
        if (dayMorphT < 1)
            return morphFromSeen.length ? lerpArr(morphFromSeen, morphToSeen, dayMorphT)
                                        : valuesAt(secondSeen, morphToBase);
        return lerpArr(loSeen, hiSeen, curFrac);
    }
    // [lowest, highest] of the curve, widened to take in the second line's values as far as
    // it shows: `vals` and `seen` from index `from` on, `count` of them
    function _withSecond(lo, hi, vals, seen, from, count, share) {
        var l = lo, h = hi;
        for (var i = from; share > 0 && i < from + count && i < vals.length; ++i) {
            var much = seen[i] * share;
            if (!(much > 0)) continue;
            if (vals[i] < lo) l = Math.min(l, lo + (vals[i] - lo) * much);
            if (vals[i] > hi) h = Math.max(h, hi + (vals[i] - hi) * much);
        }
        return [l, h];
    }
    // Draws it through xs/ys; `seen` is how much of it shows at each of `cols`, the x of
    // the columns. Dotted: the edge of the gusts is a faint line too, and dashes beside a
    // number read as its minus. It leaves out the `labels` ([x, y, width, height]), the
    // curve's numbers, which it would often run through, being close above the curve.
    function strokeSecond(ctx, xs, ys, cols, seen, labels) {
        var col = Kirigami.Theme.textColor, n = Math.min(cols.length, seen.length);
        var most = Math.max.apply(null, seen), least = Math.min.apply(null, seen);
        if (!(most > 0) || secondShare <= 0) return;
        var style = rgba(col, secondAlpha * secondShare);
        if (least < 1 && n > 1) {
            style = ctx.createLinearGradient(cols[0], 0, cols[n - 1], 0);
            for (var i = 0; i < n; ++i)
                style.addColorStop(i / (n - 1), rgba(col, secondAlpha * secondShare * seen[i]));
        }
        ctx.save();
        // the plot without the labels, which run the other way round
        ctx.beginPath();
        ctx.rect(0, 0, plotW, plotH);
        labels.forEach(function (r) {
            var l = r[0] - 4, t = r[1] + 1, right = r[0] + r[2] + 3, b = r[1] + r[3] - 1;
            ctx.moveTo(l, t);
            ctx.lineTo(l, b);
            ctx.lineTo(right, b);
            ctx.lineTo(right, t);
            ctx.closePath();
        });
        ctx.clip();
        ctx.beginPath();
        ctx.moveTo(xs[0], ys[0]);
        smooth(ctx, xs, ys);
        ctx.setLineDash([0.01, 2.3]);   // in line widths: round caps make the dots
        ctx.lineCap = "round";
        ctx.lineWidth = 2;
        ctx.strokeStyle = style;
        ctx.stroke();
        ctx.restore();
        ctx.setLineDash([]);
    }
    readonly property real secondAlpha: 0.6
    // What the line under the condition says of it: whose it is, and its value for the hour
    // (or the overview's day) the header shows.
    readonly property string secondText: {
        if (!weatherRoot || !weatherRoot.graphSecondSource || !weatherRoot.otherSource) return "";
        var name = weatherRoot.otherSource.name;
        if (weatherRoot.secondFailed)
            return i18nc("@label the Weather graph's second forecast, which couldn't be loaded", "%1: unavailable", name);
        var at = secondAtShown;
        return !at ? name   // (still on its way)
             : at.text !== "" ? i18nc("@label the Weather graph's second forecast, then what it says for the hour shown", "%1: %2", name, at.text)
             : at.same ? i18nc("@label the Weather graph's second forecast, where it is the very data of the first (the same weather model)", "%1: same data", name)
                       : i18nc("@label the Weather graph's second forecast, for an hour it has no value for", "%1: no data", name);
    }
    // …and how far that is from the forecast in use, " (+2°)", to follow it where there is
    // room (curveCaption); "" for none
    readonly property string secondDelta: secondAtShown && secondAtShown.delta ? " (" + secondAtShown.delta + ")" : ""
    // The second forecast's `v` less `mine`, in the reading's printed steps so it always
    // agrees with the numbers shown: "+2°", "−3", "−0.4". "" when both round to the same
    // value or there is none to compare with.
    function _secondDelta(v, mine) {
        if (isNaN(mine)) return "";
        var d = printed(v) - printed(mine);
        if (d === 0) return "";
        return (d > 0 ? "+" : "\u2212") + weatherRoot.graphReadingStr(reading, Math.abs(d) / valueSteps);
    }
    // its value there, "" for none, and whether that is because it is the same data; null
    // while it isn't here
    readonly property var secondAtShown: {
        if (!secondOn || !second) return null;
        if (dailyOverview) {
            var d = secondDays[dailyHoveredDay >= 0 ? dailyHoveredDay : selectedDay];
            return !d ? null : { same: d.same, text: isNaN(d.hi) ? "" : weatherRoot.tempStr(d.hi) + " / " + weatherRoot.tempStr(d.lo) };
        }
        var i = samples.indexOf(hoveredSample || focusedSample), v = i < 0 ? NaN : second.values[i];
        if (i < 0) return null;
        if (isNaN(v)) return { same: second.same[i], text: "" };
        var val = weatherRoot.graphReadingStr(reading, printed(v) / valueSteps);
        // The hour's own value in the forecast in use; but for the hour it is now the current
        // temperature, which the header prints right above this and which is often a degree
        // from that of the full hour.
        var now = reading === "temp" && weatherRoot.isCurrentSample(samples[i]) ? weatherRoot.temperature : NaN;
        return { same: second.same[i], text: val, delta: _secondDelta(v, isNaN(now) ? hourValues[i] : now) };
    }
    // the overview's: each day's high and low (compare.js alongDays)
    readonly property var secondDays: secondNeeded && dailyOverview && weatherRoot && weatherRoot.dailyData
        ? weatherRoot.secondAlongDays(weatherRoot.dailyData.slice(0, dayCount), secondHours) : []

    // The hour just outside the window on either side — its temperature and its rain
    // wash — blended between the two window frames as the columns are, or through the
    // day morph: the curves run on toward them past the plot's edges instead of flat
    // (curvePoints). Where the forecast has no hour there (its very first and last
    // hours), the edge column's own value, so the curve runs out flat as before.
    function _edgesAt(w, vals, gusts, sec) {
        var n = samples ? samples.length : 0;
        function at(idx, orIdx) {
            if (idx >= 0 && idx < n) return idx;
            return (orIdx >= 0 && orIdx < n) ? orIdx : -1;
        }
        var l = at(w - 1, w), r = at(w + pointsVisible, Math.min(n - 1, w + pointsVisible - 1));
        function wash(i) { return i >= 0 && weatherRoot ? weatherRoot.precipWashPct(samples[i]) : 0; }
        function val(of, i) { return i >= 0 && i < of.length ? of[i] : 0; }
        return { tL: val(vals, l), tR: val(vals, r), pL: wash(l), pR: wash(r),
                 gL: val(gusts, l), gR: val(gusts, r), sL: val(sec, l), sR: val(sec, r) };
    }
    readonly property var curEdges: {
        // read here, not only in _edgesAt, so the binding follows them
        var _deps = [samples, pointsVisible, weatherRoot, curveValues, gustValues, secondCurve];
        var morphing = dayMorphT < 1;
        var a = morphing && readingMorph ? morphFromEdges
                                         : _edgesAt(morphing ? morphFromBase : hourFloor, curveValues, gustValues, secondCurve);
        var b = _edgesAt(morphing ? morphToBase : hourCeil, curveValues, gustValues, secondCurve);
        var f = morphing ? dayMorphT : curFrac;
        // (a second line that came in during the morph is at its end already, see curSecond)
        var s = morphing && !morphFromSecond.length ? b : a;
        return { tL: a.tL + (b.tL - a.tL) * f, tR: a.tR + (b.tR - a.tR) * f,
                 pL: a.pL + (b.pL - a.pL) * f, pR: a.pR + (b.pR - a.pR) * f,
                 gL: a.gL + (b.gL - a.gL) * f, gR: a.gR + (b.gR - a.gR) * f,
                 sL: s.sL + (b.sL - s.sL) * f, sR: s.sR + (b.sR - s.sR) * f };
    }
    // The points a curve is drawn through: the columns `xs`/`ys` and, either side, the
    // hour outside the window at its own column's place past the edge (`yl`, `yr`).
    // Those two are pinned to the plot's edges once the room kept there (edgeInset)
    // puts them inside it, so the curve still reaches both edges.
    function curvePoints(xs, ys, yl, yr) {
        var n = xs.length;
        return { xs: [Math.min(0, xAt(-1))].concat(xs, [Math.max(plotW, xAt(n))]),
                 ys: [yl].concat(ys, [yr]) };
    }

    // Rain WASH per column on the 0-100 chance scale — what the precip band is drawn
    // from, and the silhouette the readouts and markers ride above. Where an hour has
    // a real chance this IS that chance, unchanged; where it has none (met.no outside
    // the Nordics) the amount stands in, so the band still shows the rain. The printed
    // % must not come from here blindly — see curChanceOn.
    readonly property var curPrecip: {
        if (dayMorphT < 1) return lerpArr(morphFromP, morphToP, dayMorphT);
        var a = loSamples, b = hiSamples, f = curFrac, out = [];
        var n = Math.max(a.length, b.length);
        for (var i = 0; i < n; ++i) {
            var av = (i < a.length && weatherRoot) ? weatherRoot.precipWashPct(a[i]) : 0;
            var bv = (i < b.length && weatherRoot) ? weatherRoot.precipWashPct(b[i]) : 0;
            out.push(av + (bv - av) * f);
        }
        return out;
    }
    // 0/1 per column: whether the hour NEAREST the slot has a real chance. Gates the
    // printed % — curPrecip alone can't, because for an hour without a chance it holds
    // an amount-derived stand-in, and printing that would claim a probability the
    // provider never gave (the old code printed it as a flat "0%"). Nearest-hour, the
    // same rule the other readouts use to decide visibility.
    readonly property var curChanceOn: {
        if (morphing) return !morphPastHalf ? morphFromC : morphToC;
        var arr = !nearCeil ? loSamples : hiSamples, out = [];
        for (var i = 0; i < arr.length; ++i)
            out.push(weatherRoot && weatherRoot.hasPrecipChance(arr[i]) ? 1 : 0);
        return out;
    }
    // Per-point "snowiness" 0..1 (blended through the morph) graded by the
    // forecast snowfall AMOUNT, so the precip band tints toward white in
    // proportion to how heavy the snow is (not a binary rain/snow flag).
    // The band is the dominant element on screen, so ANY real snow must read
    // clearly white — not just a blizzard. snowiness() rises fast from the first
    // flake (≈70% white by snowWhiteCm) and saturates by ~4×, so light all-day
    // snow no longer looks like rain-blue; heaviness still modulates within white.
    readonly property real snowWhiteCm: 0.5   // cm/hr that already reads ~70% white
    function snowiness(cm) {
        if (!(cm > 0)) return 0;
        return Math.min(1, 1 - Math.exp(-cm / (snowWhiteCm * 0.83)));
    }
    function snowCm(s) { return (s && !isNaN(s.snow)) ? Math.max(0, s.snow) : 0; }
    // curSnow carries the raw cm/hour per column (blended through the morph): the
    // band tint derives its 0..1 "snowiness" from it, and the snow labels read it.
    readonly property var curSnow: {
        if (dayMorphT < 1) return lerpArr(morphFromS, morphToS, dayMorphT);
        var a = loSamples, b = hiSamples, f = curFrac, out = [];
        var n = Math.max(a.length, b.length);
        for (var i = 0; i < n; ++i) {
            var av = i < a.length ? snowCm(a[i]) : 0;
            var bv = i < b.length ? snowCm(b[i]) : 0;
            out.push(av + (bv - av) * f);
        }
        return out;
    }
    function precipMm(s) { return (s && !isNaN(s.precipAmt)) ? Math.max(0, s.precipAmt) : 0; }
    // curPrecipAmt carries the raw mm/hour per column (blended through the morph),
    // so the amount readout above each chance label morphs in place like the others.
    readonly property var curPrecipAmt: {
        if (dayMorphT < 1) return lerpArr(morphFromA, morphToA, dayMorphT);
        var a = loSamples, b = hiSamples, f = curFrac, out = [];
        var n = Math.max(a.length, b.length);
        for (var i = 0; i < n; ++i) {
            var av = i < a.length ? precipMm(a[i]) : 0;
            var bv = i < b.length ? precipMm(b[i]) : 0;
            out.push(av + (bv - av) * f);
        }
        return out;
    }
    // ── Delayed value-label morph (temp numbers) ──────────────────────────
    // On a flick / wheel-notch the temp VALUE labels trail the curve: the number is
    // held for lblMorphDelay ms, then ticks to the new value, finishing a beat after
    // the curve settles. The label POSITION still rides the LIVE curve (curTempY), so
    // labels never detach — only the shown number lags. Inline (not a helper fn) so the
    // binding captures lblMorphT / lblMorphActive as dependencies (see the Repeater-
    // model gotcha: deps read only inside a called fn aren't tracked).
    property real lblMorphT: 1
    readonly property bool lblMorphActive: lblMorphAnim.running
    readonly property var lblTemps: {
        if (lblMorphActive) return lerpArr(morphFromT, morphToT, lblMorphT);
        // a new reading's own numbers at once: on the way from another reading's curve
        // they would count through values that are neither's
        if (readingMorph && dayMorphT < 1) return morphToT;
        return curTemps;
    }
    // ── which hours get a temperature label ──────────────────────────────
    // Fixed positions, never recomputed from the values. An earlier version
    // collapsed runs of equal temperature into one centred label; the centre of a
    // run depends on the values, so every scroll and day-morph re-derived it and
    // the labels visibly drifted before settling. Position now depends only on the
    // HOUR, so a label either is or isn't there — nothing to animate into place.
    //
    // Base rule: the same hours the time axis labels, so the two rows line up.
    // isLabelled() is keyed on the GLOBAL sample index, exactly as the axis pool
    // is, and curve column i holds global sample (windowBase + i) — so at rest the
    // temperature sits directly above its own clock label.
    //
    // Plus the day's extremes: with a 2-hourly rule the actual high or low can fall
    // on an unlabelled hour and never be shown. Each is added back at EVERY hour it
    // occurs — but only if that value isn't already printed by a regular label
    // somewhere in the day, since then it is on screen anyway and the extras would
    // just be duplicates. High and low are judged independently.
    //
    // Both the extremes and their coverage are computed over the WHOLE series, per
    // calendar day, so the answer doesn't change as you scroll.
    readonly property var tempExtremes: {
        var out = ({});
        if (!samples || !samples.length) return out;
        var i, s, v, e;
        for (i = 0; i < samples.length; ++i) {
            s = samples[i];
            if (isNaN(hourValues[i])) continue;
            v = printed(hourValues[i]);
            e = out[s.date];
            if (!e) out[s.date] = { hi: v, lo: v, hiCovered: false, loCovered: false };
            else { if (v > e.hi) e.hi = v; if (v < e.lo) e.lo = v; }
        }
        // second pass, once the extremes are known: is either already printed?
        for (i = 0; i < samples.length; ++i) {
            if (!isLabelled(i)) continue;
            s = samples[i];
            if (isNaN(hourValues[i])) continue;
            e = out[s.date];
            if (!e) continue;
            v = printed(hourValues[i]);
            if (v === e.hi) e.hiCovered = true;
            if (v === e.lo) e.loCovered = true;
        }
        return out;
    }
    // Which hour a column is treated as holding, FOR LABEL PLACEMENT ONLY.
    //
    // windowBase is floor(hourPos), so it steps through every intermediate hour of
    // a pan. With the 2-hourly rule that flips which columns are labelled on each
    // one, and the labels blinked on and off several times per notch. Detail zoom
    // never showed it because stride 1 labels every column, so nothing can flip.
    //
    // Resolving against the pan's DESTINATION instead means the labelled columns are
    // chosen once, when the scroll starts, and then hold still while their values
    // morph — which is precisely what makes Detail zoom read as smooth. A drag holds
    // the parity it began with, for the same reason.
    property int dragLabelBase: 0
    readonly property int labelBase: {
        if (posAnim.running)   return Math.round(posAnim.to);
        if (flickAnim.running) return Math.round(flickAnim.to);
        if (dragging)          return dragLabelBase;
        return windowBase;
    }

    // Whether each sample gets a temperature label: the axis hours plus the day's
    // uncovered extremes (see tempExtremes). Worked out once per data/zoom change over
    // the whole series, never per scroll, so a label's presence stays fixed to its hour.
    //
    // At 48 hours a column is only about as wide as a label, so two extra rules keep
    // labels from printing over each other there (at 12 and 24 hours they have room,
    // and nothing changes):
    //  • a run of consecutive hours at the same extreme gets ONE label, in its middle,
    //    instead of one per hour;
    //  • an extreme outranks an axis-hour label in the column next to it — the high or
    //    low is the reading worth keeping.
    readonly property var tempLabelMap: {
        var n = samples ? samples.length : 0, on = [], ext = [], i, j, k, s, e, v;
        for (i = 0; i < n; ++i) {
            s = samples[i];
            v = printed(hourValues[i]);   // NaN where the forecast has none
            on.push(isLabelled(i) && !isNaN(v));
            e = isNaN(v) ? null : tempExtremes[s.date];
            // (not the pressure's, unless every hour has a label anyway: it runs one way for
            // a day at a time, so they fall beside the day's first or last label, and its
            // four digits are too wide to stand there)
            ext.push(!!e && (reading !== "pressure" || labelStride === 1) && ((!e.hiCovered && v === e.hi) || (!e.loCovered && v === e.lo)));
        }
        if (labelStride >= 4) {
            for (i = 0; i < n; i = j + 1) {
                j = i;
                if (!ext[i]) continue;
                v = printed(hourValues[i]);
                while (j + 1 < n && ext[j + 1] && samples[j + 1].date === samples[i].date
                       && printed(hourValues[j + 1]) === v) ++j;
                var mid = Math.floor((i + j) / 2);
                for (k = i; k <= j; ++k) ext[k] = (k === mid);
            }
            for (i = 0; i < n; ++i) {
                if (!ext[i]) continue;
                if (i > 0 && !ext[i - 1]) on[i - 1] = false;
                if (i + 1 < n && !ext[i + 1]) on[i + 1] = false;
            }
        }
        for (i = 0; i < n; ++i) on[i] = on[i] || ext[i];
        return on;
    }
    // The hours whose gust is printed, over the gusts' edge: each day's strongest, where
    // it prints more than its wind. By hour; none with another reading.
    readonly property var gustPeaks: {
        var out = ({}), best = ({}), g = gustValues;
        for (var i = 0; i < g.length && i < samples.length; ++i) {
            var d = samples[i].date;
            if (best[d] === undefined || g[i] > g[best[d]]) best[d] = i;
        }
        for (var k in best)
            if (Math.round(g[best[k]]) > Math.round(curveValues[best[k]])) out[best[k]] = true;
        return out;
    }
    readonly property bool gustPeaksAny: Object.keys(gustPeaks).length > 0
    function showTempLabel(g) {
        return g >= 0 && g < tempLabelMap.length && tempLabelMap[g];
    }

    // ── which hours get a precipitation readout ──────────────────────────
    // An hour qualifies when it has snow, a measurable amount, or a published chance
    // of at least pctLabelMin (_readoutWanted) — the same test at every zoom and for
    // every provider.
    //
    // Consecutive hours that would print the very same readout are one reading, not
    // several, so a run of them is one candidate, at its middle. That is what a 6-hour
    // block looks like once it is spread over the hourly grid — the same split amount
    // on every hour — and what a flat stretch of one chance looks like. Not at 12
    // hours, where the columns are wide enough to give every hour its own: there only
    // the hours spread from the provider's blocks (spanHours over 1, MET Norway's
    // 6-hour blocks after the first two days or so) still merge, a block's hours with
    // each other and with a neighbouring block's; an hourly forecast's hours never.
    //
    // The candidates are then placed by where their labels land: the plot's columns at
    // this zoom and popup width, each label's own width, and its height (below).
    // Wettest first (the amount, then the chance, then the earlier hour), each one
    // whose label would come within readoutGap of a label already placed (readoutGapV
    // up or down) is left out. So every zoom keeps as many readings as it can show
    // legibly — at 12 hours mostly every hour, at 48 one every few hours through a
    // long spell, always the peak — and two readings at different heights, a shower
    // low on the curve beside a downpour high on it, can stand close.
    //
    // Worked out once per forecast, zoom, popup width and readout setting — never per
    // scroll — so a label belongs to its hour. Its height is where readoutTopFor puts
    // it: on the rain curve, which stays put at any scroll, or, where the rain runs
    // too close under the temperature curve, over the temperature label, which moves
    // with the window: the temperature scale is the window's (tRange). So two labels
    // close enough across are tested up and down in the windows that show them both,
    // and both kept where they clear in one; in a window where they don't, the later
    // one is left out there (_updateReadoutClashes), as a readout over a temperature
    // label is. The rain curve alone used to be read for both places, and two snow
    // labels lifted over their temperature labels side by side, which the plan had a
    // row apart on the rain curve, overlapped in a narrow popup.
    function _readoutWanted(s) {
        if (!s || !weatherRoot || !showPrecip) return false;
        if (snowShows(snowCm(s), precipMm(s))) return true;
        if (weatherRoot.hasPrecipAmt(precipMm(s))) return true;
        return weatherRoot.hasPrecipChance(s) && s.precip >= pctLabelMin;
    }
    // Does the hour's readout give its snow rather than its amount (mm)? main.qml's
    // snowLabelled: from snowLabelFloor, the snowfall the icons show snow from, and a
    // trace under it that is most of the hour. Every snow-or-amount choice below asks
    // this, so what is planned, dodged and drawn agree.
    function snowShows(cm, mm) {
        return !!weatherRoot && weatherRoot.snowLabelled(cm, mm);
    }
    // What an hour's readout prints: `slot` the snow or rain amount, `pct` the chance
    // ("" for a half that doesn't print). Only the halves the readout setting lets
    // through count.
    function _readoutTexts(s) {
        var sn = snowCm(s), amt = precipMm(s), snow = snowShows(sn, amt);
        var slot = !showPrecipAmt ? ""
                 : snow ? weatherRoot.snowfallStr(sn, true, amt)
                 : weatherRoot.precipAmtStr(amt);
        // the chance prints at pctLabelMin and up, or alongside any rain amount
        var pct = (showPrecipPct && weatherRoot.hasPrecipChance(s)
                   && (s.precip >= pctLabelMin || (!snow && weatherRoot.hasPrecipAmt(amt))))
                  ? Math.round(s.precip) + "%" : "";
        return { slot: slot, pct: pct };
    }
    // The same as one string: two hours with the same key show the same label, so
    // hiding the chance lets hours that differ only in their chance merge.
    function _readoutKey(s) {
        var t = _readoutTexts(s);
        return t.slot + "|" + t.pct;
    }
    // The readout labels' fonts, as roGroup draws them: snow bold, the chance regular,
    // the rain amount smaller.
    // In the system font by name, so they change with it (see readoutPlan).
    FontMetrics { id: readoutBoldFont; font.family: Kirigami.Theme.defaultFont.family; font.bold: true; font.pixelSize: simple.graphReadoutFontSize }
    FontMetrics { id: readoutPctFont; font.family: Kirigami.Theme.defaultFont.family; font.pixelSize: simple.graphReadoutFontSize }
    FontMetrics { id: readoutAmtFont; font.family: Kirigami.Theme.defaultFont.family; font.pixelSize: Math.round(simple.graphReadoutFontSize * 0.85) }
    // Least room between two readouts' labels, between their text, not the rows it is
    // centred in (_readoutShape): side by side, so two labels in a line don't read as
    // one, and up or down a line's spacing, as two lines of text keep.
    readonly property real readoutGap: Math.round(Kirigami.Units.smallSpacing * 1.5)
    readonly property real readoutGapV: Kirigami.Units.smallSpacing
    // An hour's readout label as the plan places it: its width, and what readoutTopFor
    // places it up or down by (its temperature, its rain curve and its height), with
    // the top and bottom of its text measured from the group's top. Each label is
    // centred in a row of readoutRowH, 1.4 times the font, while its digits stand about
    // 0.7 of it, so the rows alone kept labels a row apart from each other even with
    // plenty of air between them (a label on the rain curve just under another one
    // left out). `inks` caches the text's measured outline by string for one plan.
    function _readoutShape(s, value, inks) {
        var t = _readoutTexts(s);
        var slotFm = snowShows(snowCm(s), precipMm(s)) ? readoutBoldFont : readoutAmtFont;
        var slotW = !t.slot ? 0 : slotFm.advanceWidth(t.slot);
        var slotH = showPrecipAmt ? readoutRowH : 0;
        var chanceRow = showPrecipPct && weatherRoot.hasPrecipChance(s);
        // the top and bottom of a row's text: its label centred in the row, the
        // outline measured from the baseline
        function ink(fm, text, rowTop) {
            var key = (fm === readoutBoldFont ? "b" : fm === readoutAmtFont ? "a" : "p") + text;
            var r = inks[key] || (inks[key] = fm.tightBoundingRect(text));
            var base = rowTop + (readoutRowH - fm.height) / 2 + fm.ascent;
            return [base + r.y, base + r.y + r.height];
        }
        // an empty row is transparent: the label runs from the first row that prints
        // to the last
        var slotInk = t.slot ? ink(slotFm, t.slot, 0) : null;
        var pctInk = t.pct ? ink(readoutPctFont, t.pct, slotH + 1) : null;
        return { w: Math.max(slotW, t.pct ? readoutPctFont.advanceWidth(t.pct) : 0),
                 temp: value, pY: precipY(weatherRoot.precipWashPct(s)),
                 h: slotH + 1 + (chanceRow ? readoutRowH : 0),
                 y0: slotInk ? slotInk[0] : pctInk ? pctInk[0] : 0,
                 y1: pctInk ? pctInk[1] : slotInk ? slotInk[1] : 0 };
    }
    readonly property var readoutPlan: {
        // _readoutKey consults these; reading them here too makes the plan rebuild
        // when the readout setting or the precipitation unit changes, the same
        // belt-and-braces readoutRowsByHour uses
        if (!samples || !samples.length || !weatherRoot) return null;
        var _unit = weatherRoot.precipImperial;
        // and the fonts the labels are measured in (_readoutShape): advanceWidth() is a
        // function call, which a binding doesn't watch, so a new font would otherwise
        // keep the widths of the old one
        var _fonts = [readoutBoldFont.font, readoutPctFont.font, readoutAmtFont.font];
        if (showPrecipAmt === undefined || showPrecipPct === undefined) return null;
        // (the hours read once: each read of a property is a lookup)
        var smp = samples, n = smp.length, shown = [], keys = [], spread = [], cand = [], i, j, k;
        // each hour's readout, formatted once: what it prints, null where none is wanted;
        // and whether the hour was spread from one of the provider's blocks (grid.js)
        for (i = 0; i < n; ++i) {
            shown.push(false);
            keys.push(_readoutWanted(smp[i]) ? _readoutKey(smp[i]) : null);
            spread.push(smp[i].spanHours > 1);
        }
        // at 12 hours, only the hours spread from blocks merge (see above)
        var eachHour = zoom === 0;
        // the candidates: each run of identical readouts, at its middle
        for (i = 0; i < n; i = j + 1) {
            j = i;
            if (keys[i] === null) continue;
            while (j + 1 < n && keys[j + 1] === keys[i] && (!eachHour || (spread[j] && spread[j + 1]))) ++j;
            // a run that prints nothing (the readout setting hides what it has) takes no room
            if (keys[i] !== "|") cand.push(Math.floor((i + j) / 2));
        }
        // wettest first: the amount (or the snow), then the chance, then the earlier hour
        function wet(g) { return Math.max(precipMm(smp[g]), snowCm(smp[g])); }
        function chance(g) { var p = smp[g].precip; return isNaN(p) ? 0 : p; }
        cand.sort(function (a, b) { return (wet(b) - wet(a)) || (chance(b) - chance(a)) || (a - b); });
        // each window's temperature scale, as tRange works it out for the window on
        // screen: it moves the labels that ride over their temperature labels. Kept as
        // where tempYIn puts 0° and how far one degree moves it (it is a straight
        // line), so placing a label in a window reads no properties.
        var pv = pointsVisible, last = maxHourPos, at0 = [], perDeg = [], w;
        var vals = curveValues, gusts = gustValues;
        var sec = secondCurve, seen = secondSeen, secShare = secondOn ? 1 : 0;
        for (w = 0; w <= last; ++w) {
            var lo = 1e9, hi = -1e9;
            for (i = w; i < Math.min(n, w + pv); ++i) {
                var v = vals[i];
                if (v < lo) lo = v;
                if (v > hi) hi = v;
                if (gusts.length && gusts[i] > hi) hi = gusts[i];
            }
            var wide = _withSecond(lo, hi, sec, seen, w, pv, secShare);
            var r = _tempSpan(wide[0], wide[1]), y0 = tempYIn(0, r[0], r[1]);
            at0.push(y0); perDeg.push(tempYIn(1, r[0], r[1]) - y0);
        }
        var place = _readoutTop, tempClear = readoutTempClear, lift = readoutLift, gapV = readoutGapV;
        // a label's group top in window w, where roGroup draws it once settled
        function topIn(sh, w) {
            return Math.max(0, place(at0[w] + perDeg[w] * sh.temp, sh.pY, sh.h, tempClear, lift));
        }
        // each where its label clears every label already placed: only labels closer
        // than readoutGap across are tested up and down, an hour or two apart, and a
        // pair clears where it does in any window that shows the two (only windows whose
        // scale differs from the one before are tried: else the two stand where they
        // did). Where it doesn't in the window on screen, _updateReadoutClashes leaves
        // the later one out there.
        var colW = innerW / pv, gap = readoutGap, placed = [], rank = [], shape = [], inks = {};
        for (k = 0; k < cand.length; ++k) {
            var g = cand[k], sh = _readoutShape(smp[g], vals[g], inks), x = g * colW, clear = true;
            for (var q = 0; q < placed.length && clear; ++q) {
                var o = placed[q];
                if (Math.abs(x - o.x) - (sh.w + o.sh.w) / 2 >= gap) continue;
                var wStart = Math.max(0, Math.max(g, o.g) - pv + 1), wEnd = Math.min(last, Math.min(g, o.g));
                clear = false;
                for (w = wStart; w <= wEnd && !clear; ++w) {
                    if (w > wStart && at0[w] === at0[w - 1] && perDeg[w] === perDeg[w - 1]) continue;
                    var ta = topIn(sh, w), tb = topIn(o.sh, w);
                    if (Math.max(ta + sh.y0 - (tb + o.sh.y1), tb + o.sh.y0 - (ta + sh.y1)) >= gapV) clear = true;
                }
            }
            if (clear) {
                placed.push({ g: g, x: x, sh: sh });
                shown[g] = true;
                rank[g] = placed.length;
                shape[g] = sh;
            }
        }
        // which hours show; the order they were placed in, first the wettest; and
        // where each one's text stands in its group (_readoutShape), for the clash pass
        return { shown: shown, rank: rank, shape: shape };
    }
    // Whether a precipitation readout with this box (plot coordinates) would land on a
    // temperature label, a new-day marker or a sunrise/sunset marker, within 2 px (the
    // `boxes` _clashBoxes collects).
    // With a large Precipitation font there can be no room left above those for the
    // readout to clear them (readoutTopFor, markerLift, sunMarkerLift each move the
    // label they place, but stop at the plot's top), and the readout is then left out
    // (roGroup.clash). Read at where the others settle, not where the entrance
    // animation has them, and from what places them, never from whether a readout
    // shows, so hiding one can't move what it was tested against.
    function readoutClash(x, y, w, h, boxes) {
        var gap = 2;
        for (var i = 0; i < boxes.length; ++i) {
            var b = boxes[i];
            if (x < b[0] + b[2] + gap && b[0] < x + w + gap && y < b[1] + b[3] + gap && b[1] < y + h + gap)
                return true;
        }
        return false;
    }
    // What readoutClash tests against, as [x, y, width, height] boxes: the labelled
    // temperature labels, and the new-day and sun markers on screen, where they settle.
    function _clashBoxes() {
        var out = [], i;
        for (i = 0; i < tempLabelRep.count; ++i) {
            var t = tempLabelRep.itemAt(i);
            if (t && t.labelled)
                out.push([t.x, curTempY(i) - t.height - Kirigami.Units.smallSpacing, t.width, t.height]);
        }
        var tLabelH = (weatherRoot ? weatherRoot.simpleGraphTempFontSize : 13) * 1.4;
        for (i = 0; i < dayMarkerRep.count; ++i) {
            var m = dayMarkerRep.itemAt(i);
            if (m && m.visible)
                out.push([m.x, Math.max(0, m.settledCy - tLabelH - m.height - m.settledLift), m.width, m.height]);
        }
        for (i = 0; i < sunMarkerRep.count; ++i) {
            var sm = sunMarkerRep.itemAt(i);
            if (sm && sm.visible)
                out.push([sm.x, Math.max(0, Math.min(plotH - sm.height, sm.settledY)), sm.width, sm.height]);
        }
        return out;
    }
    // The strongest gusts' labels (gustPeaks), with the wind: one flag a column where one
    // would land on something. After the readouts, so they give way to those.
    property var gustClashes: []
    function _placeGusts(boxes, texts) {
        var all = boxes.concat(texts.map(function (t) { return [t.x0, t.y0, t.x1 - t.x0, t.y1 - t.y0]; }));
        var out = [], i;
        for (i = 0; i < gustRep.count; ++i) {
            var g = gustRep.itemAt(i), c = false;
            if (g && g.planned) {
                c = readoutClash(g.x, g.settledTop, g.width, g.height, all);
                if (!c) all.push([g.x, g.settledTop, g.width, g.height]);
            }
            out.push(c);
        }
        if (String(out) !== String(gustClashes)) gustClashes = out;
    }
    // Which columns' readouts are left out, one flag each (roGroup.clash): those
    // readoutClash finds on a temperature label or marker, and those too close to a
    // wetter readout still shown in the window on screen. Worked out for all of them
    // in one pass via Qt.callLater. Triggered only from primary state/setting/font
    // changes (rather than watching derived per-frame curve arrays, which used to
    // re-fire 6–8× per frame and allocate a new array each time), plus sunMarkerRep's
    // belowF flip animation.
    property var readoutClashes: []
    signal labelsPlaced()   // at the end of each pass, whatever it changed
    readonly property font clashDefaultFont: Kirigami.Theme.defaultFont
    function _scheduleClashCheck() {
        if (visible && !dailyOverview) Qt.callLater(_updateReadoutClashes);
    }
    Connections {
        target: simple
        function onHourPosChanged()              { simple._scheduleClashCheck(); }
        function onDayMorphTChanged()            { simple._scheduleClashCheck(); }
        function onLblMorphTChanged()            { simple._scheduleClashCheck(); }
        function onLabelBaseChanged()            { simple._scheduleClashCheck(); }
        function onReadoutPlanChanged()          { simple._scheduleClashCheck(); }
        function onSamplesChanged()              { simple._scheduleClashCheck(); }
        function onAllDayStartsChanged()         { simple._scheduleClashCheck(); }
        function onSunMarkerModelChanged()       { simple._scheduleClashCheck(); }
        function onPlotWChanged()                { simple._scheduleClashCheck(); }
        function onPlotHChanged()                { simple._scheduleClashCheck(); }
        function onEdgeInsetChanged()            { simple._scheduleClashCheck(); }
        function onNPtsChanged()                 { simple._scheduleClashCheck(); }
        function onGraphReadoutFontSizeChanged() { simple._scheduleClashCheck(); }
        function onShowPrecipAmtChanged()        { simple._scheduleClashCheck(); }
        function onShowPrecipPctChanged()        { simple._scheduleClashCheck(); }
        function onDayMarkerShowsDateChanged()   { simple._scheduleClashCheck(); }
        function onReadingChanged()              { simple._scheduleClashCheck(); }
        // (the day markers stand on the precipitation too: once it has settled)
        function onPrecipShareChanged()          { if (simple.precipShare === (simple.showPrecip ? 1 : 0)) simple._scheduleClashCheck(); }
        function onSunMarkerFontPxChanged()      { simple._scheduleClashCheck(); }
        function onVisibleChanged()              { simple._scheduleClashCheck(); }
        function onDailyOverviewChanged()        { simple._scheduleClashCheck(); }
        function onClashDefaultFontChanged()     { simple._scheduleClashCheck(); }
    }
    Connections {
        target: simple.weatherRoot
        function onSimpleGraphTempFontSizeChanged() { simple._scheduleClashCheck(); }
        function onSimpleDayMarkerFontSizeChanged() { simple._scheduleClashCheck(); }
        function onUse24HourChanged()               { simple._scheduleClashCheck(); }
        function onUnitsChanged()                   { simple._scheduleClashCheck(); }
        function onPrecipImperialChanged()          { simple._scheduleClashCheck(); }
    }
    function _updateReadoutClashes() {
        if (!visible || dailyOverview) return;
        var out = [], changed = readoutClashes.length !== roRep.count, boxes = null;
        var slotH = showPrecipAmt ? readoutRowH : 0, plan = readoutPlan, texts = [];
        for (var i = 0; i < roRep.count; ++i) {
            var g = roRep.itemAt(i), c = false;
            if (g && g.planned) {
                var hasTop = showPrecipAmt && (g.snowOn || g.amtOn);
                var hasBot = showPrecipPct && g.pctOn;
                if (hasTop || hasBot) {
                    if (!boxes) boxes = _clashBoxes();
                    // Test only the visible text rows (skipping a transparent empty top
                    // slot or inactive bottom row, and using the active label width so
                    // an invisible latched string never causes a false clash).
                    var gh = g.stackHeight();
                    var top = Math.max(0, readoutTopFor(curTempY(i), curPrecipY(i), gh));
                    var visTop = hasTop ? top : top + slotH + 1;
                    var visBot = hasBot ? top + gh : top + slotH;
                    var visH = Math.max(0, visBot - visTop);
                    if (visH > 0) {
                        var visW = g.visWidth();
                        if (!(visW > 0)) visW = g.width;
                        var gx = Math.max(0, Math.min(plotW - g.width, xAt(i) - g.width / 2))
                               + (g.width - visW) / 2;
                        c = readoutClash(gx, visTop, visW, visH, boxes);
                        // where its text stands, for the test against the other readouts
                        // (one already left out over a temp label or marker won't draw,
                        // so it doesn't push a clear neighbour out of the way)
                        var sh = (!c && plan) ? plan.shape[g.nearG] : null;
                        if (sh)
                            texts.push({ i: i, rank: plan.rank[g.nearG], x0: gx, x1: gx + visW,
                                         y0: top + sh.y0, y1: top + sh.y1 });
                    }
                }
            }
            out.push(c);
        }
        // Two readouts the plan keeps apart in another window, but which come within
        // readoutGap across and readoutGapV up or down in this one (a label riding over
        // its temperature label moves with the window's temperature scale): placed in
        // rank order (wettest first), each is tested only against higher-ranked readouts
        // that actually survived in this window, so a hidden readout never suppresses a
        // clear neighbour.
        if (texts.length > 1) {
            texts.sort(function (a, b) { return a.rank - b.rank; });
            for (var a = 1; a < texts.length; ++a) {
                var A = texts[a];
                for (var b = 0; b < a; ++b) {
                    var B = texts[b];
                    if (out[B.i]) continue;
                    if (Math.max(A.x0 - B.x1, B.x0 - A.x1) < readoutGap
                            && Math.max(A.y0 - B.y1, B.y0 - A.y1) < readoutGapV) {
                        out[A.i] = true;
                        break;
                    }
                }
            }
        }
        if (reading !== "temp")
            _placeGusts(boxes || _clashBoxes(), texts.filter(function (t) { return !out[t.i]; }));
        for (i = 0; i < out.length; ++i)
            if (out[i] !== (readoutClashes[i] === true)) changed = true;
        if (changed) readoutClashes = out;   // a pass that changes nothing wakes nothing
        labelsPlaced();
    }
    // ── The hovered hour's number ─────────────────────────────────────────
    // On the curve, over the hour the pointer is at, where that hour has no number of its
    // own (showTempLabel: at 24 and 48 hours most have none): the header's temperature is
    // always the current one. A label of its own (hoverLabel), there and gone at once like
    // the highlight under it, and not while the graph moves either. -1 for none.
    readonly property int hoverNumberHour: graphMoving || dailyOverview || hoveredIndex < 0
        || showTempLabel(hoveredIndex) || isNaN(hourValues[hoveredIndex]) ? -1 : hoveredIndex
    // What it would land on stands aside meanwhile: one flag a column for the curve's other
    // numbers, the gusts' and the precipitation's, and one for each sun marker, which is
    // clear of the numbers under it but not of one beside it on a steep curve. (The day
    // markers stand high enough.)
    property var hoverClashes: ({ nums: [], gusts: [], readouts: [], suns: [] })
    onHoverNumberHourChanged: Qt.callLater(_updateHoverClashes)
    onLabelsPlaced: if (hoverNumberHour >= 0) Qt.callLater(_updateHoverClashes)
    function _updateHoverClashes() {
        var out = { nums: [], gusts: [], readouts: [], suns: [] }, i;
        if (hoverNumberHour >= 0) {
            var at = [[hoverLabel.x, hoverLabel.y, hoverLabel.width, hoverLabel.height]];
            for (i = 0; i < nPts; ++i) {
                var num = plot.numberBox(i), gust = plot.gustBox(i), ro = plot.readoutBox(i);
                out.nums.push(num !== null && readoutClash(num[0], num[1], num[2], num[3], at));
                out.gusts.push(gust !== null && readoutClash(gust[0], gust[1], gust[2], gust[3], at));
                out.readouts.push(ro !== null && readoutClash(ro[0], ro[1], ro[2], ro[3], at));
            }
            for (i = 0; i < sunMarkerRep.count; ++i) {
                var sun = sunMarkerRep.itemAt(i), edge = 3;   // (the glyph's empty margin)
                out.suns.push(!!sun && sun.visible && readoutClash(sun.x + edge, sun.y, sun.width - 2 * edge, sun.height, at));
            }
        }
        if (JSON.stringify(out) !== JSON.stringify(hoverClashes)) hoverClashes = out;
    }
    function readoutShownAt(g) {
        if (!readoutPlan) return true;
        return g >= 0 && g < readoutPlan.shown.length && readoutPlan.shown[g];
    }

    // Which rows a precipitation readout prints, as a bit mask — roGroup decides
    // the same way, so what the markers below dodge is exactly what is drawn:
    //   1 = the snow / rain-amount slot row
    //   2 = the chance %
    //   4 = the chance row takes up height (the hour publishes a chance at all;
    //       the row collapses to nothing when it doesn't)
    // 0 = nothing is printed. Split from its callers because the two markers feed
    // it from different places: the sun marker from the live morphing columns it
    // floats over, the new-day marker from the hours it travels with (see below).
    function readoutRows(pv, sv, av, cOn, shown) {
        if (!shown) return 0;                                   // thinned out, or merged into a neighbour
        var snowShown = snowShows(sv, av);
        var amtShown  = !snowShown && weatherRoot && weatherRoot.hasPrecipAmt(av);
        // the chance also shows whenever an amount is present, even below pctLabelMin
        var bits = (snowShown || amtShown ? 1 : 0)
                 | (cOn && (pv >= pctLabelMin || amtShown) ? 2 : 0)
                 | (cOn ? 4 : 0);
        // a row the readout setting hides is not on screen to be dodged
        return bits & ((showPrecipAmt ? 1 : 0) | (showPrecipPct ? 6 : 0));
    }
    // …from the live column values, for a marker that floats over the columns.
    function readoutRowsAt(c, g) {
        if (c < 0 || c >= nPts) return 0;
        return readoutRows(c < curPrecip.length    ? curPrecip[c]    : 0,
                           c < curSnow.length      ? curSnow[c]      : 0,
                           c < curPrecipAmt.length ? curPrecipAmt[c] : 0,
                           c < curChanceOn.length  ? curChanceOn[c]  : 0,
                           readoutShownAt(g));
    }
    // …from each hour's own data, for a marker pinned to an hour. Worked out once
    // per data load / zoom rather than per frame: markerLift asks about a dozen
    // hours every time the graph repaints. Reading `precipImperial` here is
    // deliberate — hasPrecipAmt answers by it (the precipitation unit, apart from the
    // temperature's), so the list has to be rebuilt when it changes.
    readonly property var readoutRowsByHour: {
        var out = [];
        if (!weatherRoot || !samples) return out;
        var _unit = weatherRoot.precipImperial;
        for (var h = 0; h < samples.length; ++h) {
            var s = samples[h];
            out.push(readoutRows(s.precip, snowCm(s), precipMm(s),
                                 weatherRoot.hasPrecipChance(s), readoutShownAt(h)));
        }
        return out;
    }
    function readoutRowsForHour(h) {
        return (h >= 0 && h < readoutRowsByHour.length) ? readoutRowsByHour[h] : 0;
    }
    // Air a readout keeps above the temperature curve before it gives up on riding
    // the rain curve and goes over the temperature LABEL instead.
    readonly property int readoutTempClear: Math.round(graphReadoutFontSize * 0.6)
    // Screen y of a precipitation readout's TOP edge, for a column whose
    // temperature curve is at tY and precipitation curve at pY, given the group's
    // height h.
    //
    // It rides just above the RAIN curve wherever that runs — including well under
    // the temperature curve, which is where rain usually sits and reads far more
    // naturally than parking every readout along the top of the graph. Only when
    // the two curves close up, and the group would no longer clear the temperature
    // curve there, does it fall back to its old place above the temperature label.
    function readoutTopFor(tY, pY, h) { return _readoutTop(tY, pY, h, readoutTempClear, readoutLift); }
    // …with what it reads from the settings passed in: `clear` readoutTempClear and
    // `lift` readoutLift. The readout plan places its labels in every window with it,
    // and reads those once rather than for each.
    function _readoutTop(tY, pY, h, clear, lift) {
        var onPrecip = pY - 14;
        if (onPrecip - h >= tY + clear) return onPrecip - h;
        return Math.min(tY - lift, onPrecip) - h;
    }
    // How far over the temperature curve a readout that climbs over its label stands:
    // the label's height, and a little air.
    readonly property real readoutLift: (weatherRoot ? weatherRoot.simpleGraphTempFontSize : 13) * 1.4
                                        + Kirigami.Units.smallSpacing + 3
    // How far a marker whose bottom edge sits at `bottom` must rise to keep
    // markerClearGap above hour `h`'s readout; 0 when that hour prints nothing or
    // already sits clear. It asks readoutTopFor where the group actually lands, so
    // the marker clears the real text rather than a guessed line count.
    //
    // The curve is read from the HOUR's own temperature and rain, not from the
    // morphing column the readout currently sits in. That keeps this steady while
    // the window slides — the column's value sweeps between two hours and its
    // assigned hour swaps at every half hour, and a marker chasing that would
    // shiver. Steady here means steady on screen: the lift is subtracted from the
    // marker's own curve-tracking y, so once a readout is being dodged the marker
    // parks just above it instead of riding the curve.
    function readoutNeed(h, bottom) {
        // With fewer forecast days this can run on the new samples before
        // readoutRowsByHour has caught up, for an hour that is no longer there.
        var rows = readoutRowsForHour(h), s = samples[h];
        if (!rows || !s || curveValues[h] === undefined) return 0;
        var slotH = showPrecipAmt ? readoutRowH : 0;
        var hgt = slotH + 1 + ((rows & 4) ? readoutRowH : 0);
        var top = Math.max(0, readoutTopFor(tempY(curveValues[h]),
                                            precipY(weatherRoot ? weatherRoot.precipWashPct(s) : 0),
                                            hgt));
        // an empty slot row is transparent space, so when only the chance prints,
        // the highest thing actually drawn is the row below it
        if (!(rows & 1)) top += slotH + 1;
        // a readout riding the rain curve is below the marker, so this comes out 0
        return Math.max(0, bottom - top + markerClearGap);
    }

    // How long a temperature label takes to dissolve in or out when the window
    // moves off (or onto) its hour. Short enough to be over well before the slide
    // lands, so the new set is settled by the time the curve arrives.
    readonly property int lblFadeDur: 250
    readonly property int lblMorphDelay: 220   // numbers hold this long before ticking
    property int lblMorphDur: 600              // then morph over this (set per gesture)
    // The value labels get a SHORTER settle tail than the curve (morphSettleTail) so the
    // numbers finish ticking a touch sooner. Stays ≥ (morphSettleTail − lblMorphDelay) or
    // the lblMorphActive→curTemps handoff would snap (curTemps isn't at morphTo yet).
    readonly property int lblSettleTail: 200
    // sunrise + sunset instants across the forecast days: {ms, rise}. Drives both
    // the warm bloom the temp line picks up at a crossing AND the glyph pinned above
    // it. Local-time ISO strings read on the same clock as the sample times
    // (wallMs), so they share an x-axis.
    readonly property var sunMarkerModel: {
        var out = [], dd = weatherRoot ? weatherRoot.dailyData : null;
        if (!dd) return out;
        for (var i = 0; i < dd.length; ++i) {
            if (dd[i].sunrise) out.push({ ms: wallMs(dd[i].sunrise), rise: true });
            if (dd[i].sunset)  out.push({ ms: wallMs(dd[i].sunset),  rise: false });
        }
        return out;
    }
    // A forecast's local time ("2026-10-25T02:00") as ms on a clock with no DST, the
    // frame the graph places its hours and sun events in. new Date() reads it on the
    // viewer's clock: on the night the viewer's clock changed, an hour step came out
    // as 0 h (spring) or 2 h (autumn), which hid the sun markers or put them at half
    // their place, and across the change they sat an hour out.
    function wallMs(iso) {
        var m = /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)/.exec(iso || "");
        return m ? Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5]) : NaN;
    }
    // curve-space x for a time instant, matching sunBloomPeaks's mapping so a glyph
    // sits exactly over the bloom: fractional sample index gFrac=(t−s0)/step, then
    // column (gFrac − hourPos) → screen x. NaN until the sample grid exists.
    // sample-grid origin + step (ms), cached per data load — xAtTime / sunMarkerLift /
    // sunBloomPeaks read these instead of re-parsing two Date strings on every call
    // (each runs per sun marker per frame during a drag). The samples are an hour
    // apart (hourlyGrid), on the wallMs clock.
    readonly property real sampleT0Ms:   (samples && samples.length) ? wallMs(samples[0].time) : NaN
    readonly property real sampleStepMs: 3600000
    function xAtTime(ms) {
        if (isNaN(sampleT0Ms) || isNaN(sampleStepMs) || sampleStepMs <= 0 || nPts < 1) return NaN;
        return edgeInset + ((ms - sampleT0Ms) / sampleStepMs - hourPos + 0.5) * (innerW / nPts);
    }
    // compact sun-event time, matching the hour axis: "6:18a" / "7:48p" (12h) or
    // "6:18" / "19:48" (24h); `ms` on the wallMs clock
    function sunTimeLabel(ms) {
        var d = new Date(ms), h = d.getUTCHours(), m = d.getUTCMinutes();
        var mm = (m < 10 ? "0" + m : m);
        if (weatherRoot && weatherRoot.use24Hour) return h + ":" + mm;
        var h12 = h % 12; if (h12 === 0) h12 = 12;
        return h12 + ":" + mm + (h < 12 ? "a" : "p");
    }
    // Extra height to lift a sun marker so it clears the per-hour precip/snow/amount
    // readouts that sit above the temp number — a sun glyph straddles up to a couple
    // of columns, so a readout there would otherwise jumble with its time. Returns
    // the tallest readout (in lines) among the marker's neighbouring columns, ×0,
    // so dry columns keep the marker tight to the temp number.
    function sunMarkerLift(px, mh, cy) {
        // off-plot markers aren't drawn, so their lift is irrelevant — skip the
        // 3-column scan entirely for markers outside the plot.
        if (nPts < 1 || isNaN(px) || px < 0 || px > plotW) return 0;
        var tempLabelH = (weatherRoot ? weatherRoot.simpleGraphTempFontSize : 13) * 1.4;
        // where the marker would sit with no lift at all — the box the readouts
        // below are tested against. Working from the UNLIFTED position keeps this
        // out of a circle with the delegate's own y.
        var baseTop = (cy !== undefined ? cy : curveYAtX(px)) - tempLabelH - mh - sunMarkGap;
        var col = Math.round((px - edgeInset) / (innerW / nPts) - 0.5), lift = 0;
        for (var c = col - 1; c <= col + 1; ++c) {
            var g = Math.round(hourPos) + c;
            var rows = readoutRowsAt(c, g);
            if (!rows) continue;
            var gh = (showPrecipAmt ? readoutRowH : 0) + 1 + ((rows & 4) ? readoutRowH : 0);
            var rTop = Math.max(0, readoutTopFor(curTempY(c), curPrecipY(c), gh));
            // only a readout whose box meets the marker's, or comes within
            // markerClearGap under it, is in the way — one riding the rain curve well
            // below it is not, and neither is one stacked high above it. (Touching
            // counts: readoutClash keeps 2 px, and left a label 1.6 px under out.)
            if (rTop + gh <= baseTop || rTop >= baseTop + mh + markerClearGap) continue;
            var need = baseTop + mh - rTop + markerClearGap;
            if (need > lift) lift = need;
        }
        return lift;
    }
    readonly property int nPts: curTemps.length

    readonly property real plotW:      Math.max(1, graphArea.width)
    readonly property real inset:      Kirigami.Units.gridUnit * 0.7   // edge breathing room
    // The room above the curve's highest point (topReserve) holds the temperature
    // labels and the markers over them. Its floor (baseReserve) is what a sunrise or
    // sunset marker needs to sit over a peak instead of dropping below the line: the
    // temperature label, the marker's glyph and time, its gap, and the 2 px its
    // wantBelow test keeps. It follows the Weather graph fonts, and the full plot
    // height grows with it, so the curve keeps its size (range = 0.87·curveH −
    // baseReserve): larger fonts make the view taller rather than the curve flatter.
    // When the day pills need a row of their own under the header (pillsUnderHeader),
    // or reach far enough below the hero to make the header taller (pillsBelowHeroRaw), or
    // larger toolbar icons push the hero down (heroDrop), or the curve's caption needs room
    // under the condition (curveCaption.over), the plot gives that height back, so the popup keeps its size and its last row — the hours — isn't pushed
    // out of view. All of it, to the pixel (the column's spacing above the pills' row
    // too): the view's height must not change when the pills move, or Plasma resizes
    // the popup mid-drag (see main.qml's _dragW).
    // Except the room for the day pills' dates (past five days): it is kept under
    // them at any day count (pillsKeepSecondLine, PillRow's secondLineRoom), and the
    // view is that much taller for it rather than the plot shorter. Given back, it
    // shrank the graph whenever the dates came in, however tall the popup.
    // That is the height the view asks for (plotBaseH, in graphArea's preferred
    // height). In a popup taller than that, the plot takes what it gave back from the
    // spare height, up to its full height (plotFullH): graphArea fills the height up to
    // that, and plotH follows the height graphArea gets. Wrapped pills in a narrow
    // popup made a tall one's graph shorter for nothing, the spare going into the gaps
    // between the rows.
    // Spare height past the full plot goes into the headroom (headroomExtra), up to
    // headroomExtraMax: enough for a sun marker to rise over a readout beside it as
    // well. The curves are scaled to the plot without it (curveH), so it lowers them
    // without stretching them; any more spare goes into the gaps as before.
    readonly property real plotFullH:  Kirigami.Units.gridUnit * 14.0 + (baseReserve - Kirigami.Units.gridUnit * 4.1)
    readonly property real plotBaseH:  plotFullH
                                       - (pillsUnderHeader ? underHeaderRow.implicitHeight
                                                             - underHeaderPills.secondLineHeight
                                                             + underHeaderRow.Layout.topMargin
                                                             + content.spacing : 0)
                                       - pillsBelowHeroUndated - Math.max(0, toolbar.heroDrop)
                                       - curveCaption.over
    // the graph's rows under the plot (the icons, the times) and its margins: graphArea
    // is the plot and these
    readonly property real graphRowsH: iconRowH + timeRowH + Kirigami.Units.smallSpacing * 2
                                       + Kirigami.Units.gridUnit * 0.5
    readonly property real headroomExtraMax: (showPrecipAmt ? readoutRowH : 0) + 1
                                             + (showPrecipPct ? readoutRowH : 0) + markerClearGap
    readonly property real plotH:      Math.max(plotBaseH, Math.min(plotFullH + headroomExtraMax, graphArea.height - graphRowsH))
    readonly property real headroomExtra: Math.max(0, plotH - plotFullH)
    readonly property real curveH:     plotH - headroomExtra            // what the curves are scaled to
    // a sun marker's glyph and time, stacked as the sunMarkerRep delegate stacks them
    readonly property real sunMarkerH: {
        var sz = Math.round(sunMarkerFontPx * 3.1);
        return sz - Math.round(sz * 0.22) + sunTimeProbe.implicitHeight;
    }
    readonly property real baseReserve: Math.max(Kirigami.Units.gridUnit * 4.1,
        Math.ceil((weatherRoot ? weatherRoot.simpleGraphTempFontSize : 13) * 1.4 + sunMarkerH + sunMarkGap + 3))
    readonly property real topReserve: baseReserve + headroomExtra   // room for temp labels + markers above the peak
    readonly property real precipBandH: curveH * 0.13                  // bottom margin the temp curve keeps clear (smaller → taller, more dramatic temp curve)
    readonly property real precipMaxFrac: 0.70                         // precip fill rises to this fraction of curveH at 100% chance — high chances overlap the temp curve, low ones stay a sliver near the floor
    readonly property real markerGap:   Kirigami.Units.gridUnit * 1.9  // base gap between a new-day marker and the temp curve/label
    // The new-day line's dash pattern, and a run long enough to reach the floor
    // from the highest a marker can sit. Fixed so the Repeater never rebuilds its
    // delegates mid-scroll — the run is cut to length by the clip around it.
    readonly property int dayLineDash: 3
    readonly property int dayLineGap:  4
    readonly property int dayLineDashes: Math.ceil(plotH / (dayLineDash + dayLineGap)) + 1
    readonly property real markerClearGap: Kirigami.Units.smallSpacing   // air left between a marker and a readout it dodges
    readonly property real sunMarkGap:     Kirigami.Units.smallSpacing * 3   // sun marker's own gap above the temp label
    // The sunrise and sunset markers' time, and with it their icon (sunMarkerFontPx * 3.1):
    // in proportion to the day labels (Appearance → Weather graph → Day markers font),
    // 11 px at its default of 14.
    readonly property int sunMarkerFontPx: Math.max(7, Math.round((weatherRoot ? weatherRoot.simpleDayMarkerFontSize : 14) * 11 / 14))
    readonly property real markerRamp:     Kirigami.Units.gridUnit       // how far out a marker starts easing over a readout
    // A new-day marker is icon + date WIDE — several columns at 48 hours — and it
    // is centred on its midnight line, so it reaches well past its own column.
    // Measured once from a representative date: every marker reads the short weekday
    // with the date under it (or the weekday alone, per the option), and
    // markerClearGap absorbs the few pixels one weekday name differs from another.
    // The date is a step smaller and dimmed, as under the Daily forecast's tab names
    // and the day buttons', and pulled up under the weekday as there.
    readonly property int dayMarkerDateFontPx: Math.round((weatherRoot ? weatherRoot.simpleDayMarkerFontSize : 12) * 5 / 6)
    readonly property int dayMarkerDatePull: Math.round(Kirigami.Units.smallSpacing / 2)
    readonly property bool dayMarkerShowsDate: weatherRoot ? weatherRoot.showDayMarkerDate : true
    // a sun marker's time label, measured for the room it needs (sunMarkerH)
    Label {
        id: sunTimeProbe
        visible: false
        text: "0:00"
        font.bold: true
        font.pixelSize: simple.sunMarkerFontPx
    }
    TextMetrics {
        id: dayMarkerDayMetrics
        font.family: Kirigami.Theme.defaultFont.family
        font.bold: true
        font.pixelSize: weatherRoot ? weatherRoot.simpleDayMarkerFontSize : 12
        text: (weatherRoot && samples.length) ? weatherRoot.weekdayText(samples[0].date) : ""
    }
    TextMetrics {
        id: dayMarkerDateMetrics
        font.family: Kirigami.Theme.defaultFont.family
        font.pixelSize: simple.dayMarkerDateFontPx
        text: (weatherRoot && samples.length) ? weatherRoot.monthDayText(samples[0].date) : ""
    }
    readonly property real dayMarkerHalfW: {
        var iconW = weatherRoot ? Math.round(weatherRoot.simpleDayMarkerFontSize * 2.25) : 27;
        var textW = Math.max(dayMarkerDayMetrics.width, dayMarkerShowsDate ? dayMarkerDateMetrics.width : 0);
        return (iconW + Kirigami.Units.smallSpacing + textW) / 2;
    }
    // Where a new-day marker `w` wide sits for a line at `lx`: centred on it, but
    // held dayMarkerEdge inside the plot for as long as the line is, so the edge
    // never cuts off its icon or date. Near an edge the marker stops and the line
    // walks on across under it; when the line reaches the marker's outer side it
    // takes the marker off the plot with it. Continuous at every hand-over, so a
    // scroll never makes the marker jump.
    readonly property real dayMarkerEdge: Kirigami.Units.smallSpacing
    function dayMarkerX(lx, w) {
        var e = dayMarkerEdge;
        return Math.min(Math.max(lx - w / 2, Math.min(lx, e)),
                        Math.max(lx - w, plotW - e - w));
    }
    // How far a new-day marker rises above the temp curve — the dashed line and
    // the icon + date share this lift, so the line always meets the label.
    // markerGap alone keeps it off the temperature label; on top of that it
    // clears any precipitation readout standing where it wants to be, the way the
    // sun markers do. It looks either side of its own midnight, not just at it:
    // the marker is icon + date WIDE and centred on its line, so the "2.0 mm" it
    // used to land on belongs to a neighbouring hour. `shift` is how far the
    // marker's centre sits off its line — non-zero only while a plot edge holds
    // it in (dayMarkerX) — and the hours it covers shift with it.
    function markerLift(g, shift, cy) {
        var lift = markerGap;
        if (nPts < 1) return lift;
        var colW = innerW / nPts;
        var tLabelH = (weatherRoot ? weatherRoot.simpleGraphTempFontSize : 13) * 1.4;
        // where the marker's bottom edge would sit with no lift at all
        var bottom = (cy !== undefined ? cy : markerCurveY(g, hourX(g))) - tLabelH;
        // half the width of the two boxes that must not meet: the marker, and a
        // readout label (~3.4 character-widths). markerRamp softens the cutoff, so an hour just out of reach
        // asks for part of the clearance rather than none.
        var span = dayMarkerHalfW + graphReadoutFontSize * 1.7;
        var off = shift || 0;
        // Walk the HOURS either side of the marker. They travel with the marker, so
        // both what they print and how far away they are stay put through a scroll
        // and the lift never hops — only the curve underneath it moves, and that
        // moves smoothly. The exception is a marker held in at an edge: the hours
        // slide under it there, and the ramp below eases each one in and out.
        var lo = Math.floor(g + (off - span - markerRamp) / colW);
        var hi = Math.ceil(g + (off + span + markerRamp) / colW);
        for (var h = lo; h <= hi; ++h) {
            var sep = Math.abs((h - g) * colW - off) - span;   // ≤ 0 → the boxes overlap
            if (sep >= markerRamp) continue;
            var need = readoutNeed(h, bottom);
            if (need <= lift) continue;
            // ease only the part that goes BEYOND the base gap, so a marker with
            // nothing to dodge keeps sitting exactly where it always did
            var eased = markerGap + (need - markerGap) * (sep <= 0 ? 1 : 1 - sep / markerRamp);
            if (eased > lift) lift = eased;
        }
        return lift;
    }
    readonly property real iconRowH: (weatherRoot ? weatherRoot.simpleHourlyIconSize : 24)
                                     + Kirigami.Units.smallSpacing * 2
    // grows with the configurable hour-axis font so a larger size never clips
    readonly property real timeRowH: Math.max(Math.round(Kirigami.Units.gridUnit * 1.2),
                                              Math.round((weatherRoot ? weatherRoot.simpleHourFontSize : 11) * 1.5))
    // The precipitation labels' font size (Appearance → Graph → Precipitation font):
    // the chance at it, snowfall at it in bold, the rain amount a step smaller. Their
    // rows (readoutRowH), the widths they are measured at (readoutBoldFont,
    // readoutPctFont, readoutAmtFont) and so which of them show without overlapping
    // (readoutPlan), and the room the temperature labels and the markers keep from them
    // all follow it; and the overview's labels (DailyOverviewGraph's readoutFontPx).
    readonly property int graphReadoutFontSize: weatherRoot ? weatherRoot.simplePrecipFontSize : 13
    // how long a precip/snow readout takes to fade as it crosses its visibility
    // threshold while scrolling. Asymmetric: a quick fade IN, a slower lingering fade
    // OUT. Each Behavior picks via its own on-flag — at fade start the flag already
    // holds the target state (on → in, off → out).
    readonly property int  readoutFadeDur:    150   // fade IN
    readonly property int  readoutFadeOutDur: 500   // fade OUT

    // one readout line — the height of both the amount/snow slot and the chance row
    readonly property int readoutRowH: Math.round(graphReadoutFontSize * 1.4)

    // y-scale tracks the interpolated values, so the vertical range eases too. One
    // pass over curTemps per frame (it re-allocates each frame) yields BOTH bounds;
    // tmin/tmax read the cached pair instead of walking the array twice.
    readonly property var tRange: {
        var a = curTemps; if (!a.length) return [0, 1];
        // on the way to another reading its own scale, from the start: the old one's shape
        // was put on it (onReadingChanged), and would jump on one that fits that shape alone
        if (readingMorph && dayMorphT < 1) return morphScale;
        var lo = 1e9, hi = -1e9;
        for (var i = 0; i < a.length; ++i) { var v = a[i]; if (v < lo) lo = v; if (v > hi) hi = v; }
        for (var k = 0; k < curGusts.length; ++k) if (curGusts[k] > hi) hi = curGusts[k];
        var wide = _withSecond(lo, hi, curSecond, curSeen, 0, a.length, secondShare);
        return _tempSpan(wide[0], wide[1]);
    }
    // A window's temperature scale from its lowest and highest temperature, with a
    // minimum span (4 °F ≈ 2.2 °C) so a near-flat window draws near-flat instead of
    // stretching a sub-degree wobble over the full graph height. (Also every window's
    // in readoutPlan.) The wind and the UV index stand on 0, up to at least a fresh
    // breeze and a moderate index: a calm or a dull day draws low, not as a peak.
    function _tempSpan(lo, hi, rd) {
        if (rd === undefined) rd = reading;
        if (weatherRoot && rd !== "temp") {
            var base = weatherRoot.graphReadingBase(rd);
            if (base > 0) return [0, Math.max(base, hi)];
        }
        var minSpan = rd === "pressure" ? weatherRoot.graphPressure(8)
                    : (weatherRoot && weatherRoot.units === "fahrenheit") ? 4 : 4 / 1.8;
        if (hi - lo < minSpan) { var mid = (lo + hi) / 2; lo = mid - minSpan / 2; hi = mid + minSpan / 2; }
        return [lo, hi];
    }
    readonly property real tmin: tRange[0]
    readonly property real tmax: tRange[1]

    // x for point `i` when a day fills the width as `count` equal cells, the
    // point centered in its cell. Cell-centering makes consecutive days in the
    // sliding filmstrip tile seamlessly (uniform spacing across day seams).
    function xAtFor(i, count) { return count > 0 ? edgeInset + (i + 0.5) * (innerW / count) : 0; }
    // curve column x: the curve is `nPts` columns wide (24 hourly / 12 every-2h).
    function xAt(i) { return xAtFor(i, nPts); }
    // entrance reveal factor: 0 = curves flat on the baseline, 1 = full shape.
    // The Canvas paints once at settled coordinates and rises on the GPU via a
    // vertical Scale transform anchored to plotH, so the 700 ms entrance triggers
    // zero CPU Canvas repaints. Labels and markers rise via revealY() without
    // distorting text or re-running lift/clearance scans.
    property real reveal: 1
    function revealY(y) { return plotH + (y - plotH) * reveal; }
    function tempY(t) { return tempYIn(t, tmin, tmax); }
    // …on the scale from tLo to tHi, the window on screen's or another (readoutPlan)
    function tempYIn(t, tLo, tHi) {
        var hi = topReserve, lo = plotH - precipBandH;
        return (tHi === tLo) ? (hi + lo) / 2
                             : hi + (tHi - t) / (tHi - tLo) * (lo - hi);
    }
    // height tracks the ABSOLUTE chance (0-100), not the window max, so a high
    // chance genuinely rises into the temp zone (overlap) while a dry window stays
    // a low sliver. Capped at precipMaxFrac of curveH at 100%.
    function precipY(p) {
        var frac = Math.max(0, Math.min(1, (isNaN(p) ? 0 : p) / 100));
        return plotH - frac * precipMaxFrac * curveH;
    }
    function curTempY(i)   { return tempY(curTemps[i]); }
    function curPrecipY(i) { return precipY(curPrecip[i]); }
    // …as it is drawn, sunk to the floor while the precipitation is switched off
    function drawnPrecipY(p) { return precipY((isNaN(p) ? 0 : p) * precipShare); }
    // y of the UPPER silhouette (temp or precip, whichever is higher) at an
    // arbitrary plot x (linear between points) — lets the new-day marker ride
    // just above whatever peaks there, dodging both a high temp curve and a tall
    // precip wash as they morph/slide during a scroll.
    function silY(i) { return Math.min(curTempY(i), drawnPrecipY(curPrecip[i])); }
    // linear-interpolate a per-column curve y at an arbitrary plot x. kind:
    // 0 = temp curve, 1 = precip curve, else = upper silhouette (min of the two).
    // Lets the sliding filmstrip overlays (new-day marker, precip/snow readouts)
    // ride whatever the morphing curve is doing at their panned x.
    function colYAtX(px, kind) {
        var n = nPts;
        if (n === 0) return topReserve;
        if (n === 1) return kind === 0 ? curTempY(0) : kind === 1 ? curPrecipY(0) : silY(0);
        // Columns are uniformly spaced (xAt(i) = edgeInset + (i + 0.5) * innerW / n):
        // O(1) direct indexing instead of scanning all columns.
        var step = innerW / n;
        var fi = step > 0 ? ((px - edgeInset) / step - 0.5) : 0;
        if (fi <= 0) return kind === 0 ? curTempY(0) : kind === 1 ? curPrecipY(0) : silY(0);
        if (fi >= n - 1) return kind === 0 ? curTempY(n - 1) : kind === 1 ? curPrecipY(n - 1) : silY(n - 1);
        var i = Math.floor(fi), f = fi - i;
        var y0 = kind === 0 ? curTempY(i) : kind === 1 ? curPrecipY(i) : silY(i);
        var y1 = kind === 0 ? curTempY(i + 1) : kind === 1 ? curPrecipY(i + 1) : silY(i + 1);
        return y0 + (y1 - y0) * f;
    }
    function curveYAtX(px) { return colYAtX(px, 2); }
    // The curve under new-day line `g` at x `lx`. Between the outer columns that
    // is the drawn curve. Past them colYAtX pins to the edge column, and that
    // column reshapes by a whole hour's change for every column of scroll — so a
    // marker reading it would bob, and now that a marker stays partly on screen
    // while its line carries it off the plot, the bob would show. Out there the
    // line's own hour is used instead: it is exactly what the edge column holds
    // at the moment the line crosses it, so the hand-over is seamless, and it
    // holds still while the marker leaves.
    function markerCurveY(g, lx) {
        if (nPts < 1 || dayMorphT < 1 || (lx >= xAt(0) && lx <= xAt(nPts - 1))
                || g < 0 || g >= samples.length)
            return curveYAtX(lx);
        var s = samples[g];
        return Math.min(tempY(curveValues[g]), drawnPrecipY(weatherRoot ? weatherRoot.precipWashPct(s) : 0));
    }
    // A precip-% readout shows on any column whose chance is at least this. It's a
    // STABLE threshold, not a moving-peak test: a column keeps its label while rain
    // is present there and the value just MORPHS as you scroll (like the temp
    // numbers), instead of blinking as a peak slides across fixed columns. Snow
    // labels use a fixed cm floor (0.1) the same way. A column's % is shown when its
    // hour's chance is at/above this; the seam between a wet and dry hour is handled
    // by OR-ing both endpoint hours (see pctOn), not by a hysteresis release point.
    readonly property int pctLabelMin:  20

    property bool wheelScrolling: false
    Timer {
        id: wheelScrollEnd
        interval: 180
        onTriggered: simple.wheelScrolling = false
    }
    readonly property bool scrolling: posAnim.running || flickAnim.running || dragging
    // Any motion of the hourly graph (drag, wheel notch, flick, curve settle morph,
    // touchpad slide, or entrance reveal) — suppresses the hover highlight so it stays
    // steady instead of jittering across moving curves.
    readonly property bool graphMoving: scrolling || dayMorphT < 1 || wheelScrolling || reveal < 1

    // Fixed [min,max] across all configured days so a given temperature maps to
    // the same colour on every tab (honest colours, not per-day relative).
    // The day overview's colours go by it too, whatever the hours show.
    readonly property var tempDomain: _domainOf((samples || []).map(function (s) { return s.temp; }))
    readonly property var curveDomain: reading === "feels" ? _domainOf(curveValues) : tempDomain
    function _domainOf(a) {
        var lo = 1e9, hi = -1e9;
        for (var i = 0; i < a.length; ++i) {
            var t = a[i];
            if (t < lo) lo = t;
            if (t > hi) hi = t;
        }
        return lo <= hi ? [lo, hi] : [0, 1];
    }
    function tempNorm(t) { return _normIn(tempDomain, t); }
    function _normIn(d, t) { return (t - d[0]) / Math.max(1, d[1] - d[0]); }
    // The curve's colour at a value: the temperatures by where they stand between the
    // forecast's coldest and warmest hour, the other readings on a scale of their own,
    // the same in every forecast (main.qml graphReadingWarmth): a storm is always red.
    function curveColor(v, alpha) {
        return rampColor(reading === "temp" || reading === "feels" || !weatherRoot
                         ? _normIn(curveDomain, v) : weatherRoot.graphReadingWarmth(reading, v), alpha);
    }
    // normalized temp (0..1) → "rgba(...)" via the ramp
    function rampColor(t, alpha) {
        var ramp = tempRamp, x = Math.max(0, Math.min(1, t));
        var lo = ramp[0], hi = ramp[ramp.length - 1];
        for (var i = 0; i < ramp.length - 1; ++i) {
            if (x >= ramp[i][0] && x <= ramp[i + 1][0]) { lo = ramp[i]; hi = ramp[i + 1]; break; }
        }
        var f = (x - lo[0]) / Math.max(1e-6, hi[0] - lo[0]);
        var r = Math.round(lo[1][0] + (hi[1][0] - lo[1][0]) * f);
        var g = Math.round(lo[1][1] + (hi[1][1] - lo[1][1]) * f);
        var b = Math.round(lo[1][2] + (hi[1][2] - lo[1][2]) * f);
        return "rgba(" + r + "," + g + "," + b + "," + alpha + ")";
    }

    function rgbaArr(c, a) { return "rgba(" + c[0] + "," + c[1] + "," + c[2] + "," + a.toFixed(3) + ")"; }

    // Sun events currently on (or just off) screen, as {off, rise}. `off` is the
    // fractional curve-column offset (0 = leftmost column, 1 = rightmost): a sun
    // instant maps to fractional sample index gFrac = (t − s0)/step, and column i
    // tracks global index (hourPos + i), so off = (gFrac − hourPos)/(nPts−1).
    // `step` is an hour (sampleStepMs). Margin = the bloom half-width
    // so a glow whose centre is just off-screen still bleeds in. Drives drawSunBloom.
    function sunBloomPeaks() {
        var evs = sunMarkerModel;
        if (!evs.length || nPts < 2 || !samples || samples.length < 2) return [];
        var s0 = sampleT0Ms, step = sampleStepMs;
        if (isNaN(s0) || isNaN(step) || step <= 0) return [];
        var denom = nPts - 1, hw = sunGlowHalfCols / denom, out = [];
        for (var i = 0; i < evs.length; ++i) {
            var off = ((evs[i].ms - s0) / step - hourPos) / denom;
            if (off > -hw && off < 1 + hw) out.push({ off: off, rise: evs[i].rise });
        }
        return out;
    }

    // Paint the radial sun bloom + line streak for every on-screen sun event.
    // Drawn straight onto the chart canvas (after the fills, before the crisp temp
    // line) so the line sits on top of its own glow. xs/ty are the live (morphing)
    // curve columns, `curve` the same with the hours past the edges (curvePoints) that
    // the line is drawn through; gx0/gx1 the horizontal span shared with the gradients. Each
    // event: a tall radial ellipse (core on the line, fading up, clipped above the
    // curve) plus a soft horizontal streak laid along the line itself.
    function drawSunBloom(ctx, xs, ty, curve, gx0, gx1, w) {
        var peaks = sunBloomPeaks();
        if (!peaks.length) return;
        var n = xs.length, spanX = gx1 - gx0;
        if (n < 2 || spanX <= 0) return;
        var denom = nPts - 1;
        var colW = spanX / denom;                 // px per curve column
        var rx = sunGlowHalfCols * colW;          // horizontal radius
        // upward reach measured in sun-glyph heights, so the glow never overshoots
        // the icon pinned above the line (icon = sunMarkerFontPx * 3.1, see marker delegate).
        var iconSz = sunMarkerFontPx * 3.1;
        var ry = iconSz * sunGlowRiseIcons;       // upward reach
        if (rx <= 0 || ry <= 0) return;

        // clip to the area ABOVE the temp curve (the whole trick from the design):
        // trace the curve, then close up-and-over the top so the glow can't spill below.
        ctx.save();
        ctx.beginPath();
        var ce = curve.xs.length - 1;
        ctx.moveTo(curve.xs[0], curve.ys[0]);
        smooth(ctx, curve.xs, curve.ys);
        ctx.lineTo(curve.xs[ce], 0);
        ctx.lineTo(curve.xs[0], 0);
        ctx.closePath();
        ctx.clip();

        for (var p = 0; p < peaks.length; ++p) {
            var off = peaks[p].off;
            var cx = gx0 + off * spanX;
            // line y at the (fractional) event column, so the core sits on the curve
            var colF = Math.max(0, Math.min(denom, off * denom));
            var i0 = Math.min(n - 2, Math.floor(colF)), fr = colF - i0;
            var cy = ty[i0] + (ty[i0 + 1] - ty[i0]) * fr;
            var neutral = [Math.round(sunGlowNeutral.r * 255), Math.round(sunGlowNeutral.g * 255),
                           Math.round(sunGlowNeutral.b * 255)];
            var pal = !sunGlowColored ? { core: neutral, mid: neutral }
                                      : (peaks[p].rise ? sunGlow.rise : sunGlow.set);
            var coreA = sunGlowColored ? sunGlowCoreA : sunGlowNeutralA;
            // local slope of the curve at the event: the chord between the bracketing
            // columns. The bloom is rotated by this so its wide axis lies ALONG the
            // line and the rise is perpendicular to it — on a steep section it follows
            // the curve instead of floating as a flat horizontal lens.
            var slopeAngle = Math.atan2(ty[i0 + 1] - ty[i0], xs[i0 + 1] - xs[i0]);

            // radial ellipse: a circle in a rotated, y-scaled frame → a feathered lens
            // that hugs the line at its local angle. Gaussian falloff (many stops) so the
            // rim dissolves smoothly; colour eases core→mid across the inner third;
            // alpha follows coreA·exp(−feather·r²), the last stop forced transparent.
            ctx.save();
            ctx.translate(cx, cy);
            ctx.rotate(slopeAngle);
            ctx.scale(1, ry / rx);
            var g = ctx.createRadialGradient(0, 0, 0, 0, 0, rx);
            var GSTOPS = 8;
            for (var gs = 0; gs <= GSTOPS; ++gs) {
                var gt = gs / GSTOPS;
                var cmix = Math.min(1, gt / 0.33);
                var gcol = [Math.round(pal.core[0] + (pal.mid[0] - pal.core[0]) * cmix),
                            Math.round(pal.core[1] + (pal.mid[1] - pal.core[1]) * cmix),
                            Math.round(pal.core[2] + (pal.mid[2] - pal.core[2]) * cmix)];
                var ga = gs === GSTOPS ? 0 : coreA * Math.exp(-sunGlowFeather * gt * gt);
                g.addColorStop(gt, rgbaArr(gcol, ga));
            }
            ctx.fillStyle = g;
            ctx.beginPath();
            ctx.arc(0, 0, rx, 0, 2 * Math.PI);
            ctx.fill();
            ctx.restore();
        }
        ctx.restore();   // drop the above-line clip

        // soft glowing streak along the line at each event: a horizontal gradient
        // that's transparent except a bump of `streak` colour around each peak,
        // stroked wide+faint then narrow+brighter to fake a blurred glow (Canvas
        // has no feGaussianBlur). Drawn unclipped — it rides the line, not above it.
        if (sunStreakHalfCols <= 0) return;   // streak off — nothing left to draw
        var denom2 = nPts - 1, shw = sunStreakHalfCols / denom2;
        var sg = ctx.createLinearGradient(gx0, 0, gx1, 0);
        sg.addColorStop(0, rgbaArr(peaks[0].rise ? sunGlow.rise.streak : sunGlow.set.streak, 0));
        for (var q = 0; q < peaks.length; ++q) {
            var e = peaks[q].off, sc = peaks[q].rise ? sunGlow.rise.streak : sunGlow.set.streak;
            // feathered bell ALONG the line: gaussian alpha across ±shw (same exp(−feather·u²)
            // profile as the radial) so the warm width fades smoothly instead of as a hard
            // triangle. Stops outside [0,1] (event scrolled near/off the edge) are dropped —
            // an out-of-range addColorStop throws and aborts the whole paint; the 0/1 anchor
            // stops still fade it cleanly.
            var SSTOPS = 6;
            for (var ss = -SSTOPS; ss <= SSTOPS; ++ss) {
                var su = ss / SSTOPS;                          // −1..1 across the streak
                var so = e + su * shw;
                if (so <= 0 || so >= 1) continue;
                var sa = Math.abs(ss) === SSTOPS ? 0
                       : sunGlowStreakA * Math.exp(-sunGlowFeather * su * su);
                sg.addColorStop(so, rgbaArr(sc, sa));
            }
        }
        sg.addColorStop(1, rgbaArr(peaks[peaks.length - 1].rise ? sunGlow.rise.streak : sunGlow.set.streak, 0));
        ctx.save();
        ctx.lineCap = "round";
        ctx.strokeStyle = sg;
        var passes = [[16, 0.32], [8, 0.62], [3.5, 1.0]];   // [width, alpha-scale]: wide+faint halo → mid → tight core, faking a blurred glow
        for (var s = 0; s < passes.length; ++s) {
            ctx.globalAlpha = passes[s][1];
            ctx.lineWidth = passes[s][0];
            ctx.beginPath();
            ctx.moveTo(curve.xs[0], curve.ys[0]);
            smooth(ctx, curve.xs, curve.ys);
            ctx.stroke();
        }
        ctx.restore();
    }

    // Precip colour is CONSISTENT — a fixed rain-blue independent of the chance
    // (the chance is conveyed by the fill HEIGHT, not its colour). Snowiness is
    // the only thing that shifts it: rain-blue → white in proportion to amount, or a
    // blue-grey on a light theme, where white all but vanished.
    readonly property var snowRGB: weatherRoot && weatherRoot.lightTheme ? [138, 160, 186]
                                                                         : [245, 250, 255]
    readonly property var precipRGB: [66, 165, 245]   // rain blue (#42a5f5)
    // Opacity of the band's TOP edge (config precipBandOpacity, a percentage); it
    // still fades toward the floor from there. 0 leaves the curve as a bare line.
    readonly property real precipBandA: (weatherRoot ? weatherRoot.precipBandOpacity : 30) / 100
    readonly property real precipLineA: 0.95          // consistent stroke opacity
    readonly property real precipFadeFloor: 0.18      // band alpha kept at the floor; the fill is dense at its top edge and fades down to this (vertical wash)
    readonly property real precipFadeExp:   1.4       // >1 = fade harder toward the floor while the top edge keeps full opacity
    // colour for one column: fixed blue, only snow shifts it toward white.
    function precipColorAt(snow, chance, isLine) {
        var s = Math.max(0, Math.min(1, snow));
        var r = Math.round(precipRGB[0] + (snowRGB[0] - precipRGB[0]) * s);
        var g = Math.round(precipRGB[1] + (snowRGB[1] - precipRGB[1]) * s);
        var b = Math.round(precipRGB[2] + (snowRGB[2] - precipRGB[2]) * s);
        var a = (isLine ? precipLineA : precipBandA);
        // a band turned all the way down means a bare line, snow included — without
        // this the snow boost below would keep painting one
        if (!isLine && a <= 0) return "rgba(" + r + "," + g + "," + b + ",0)";
        a = a + (1 - a) * s * 0.32;                   // snow reads a bit more opaque than rain
        return "rgba(" + r + "," + g + "," + b + "," + a.toFixed(3) + ")";
    }

    // canvas-side helpers
    function rgba(c, a) {
        return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255)
             + "," + Math.round(c.b * 255) + "," + a + ")";
    }
    // Monotone cubic (Steffen, 1990) → bezier, for the PRECIPITATION curve.
    //
    // smooth() above is Catmull-Rom, which is right for temperature but wrong for rain:
    // next to a flat run its control points pull the curve past the data, so a curve
    // about to climb out of a dry spell first dips BELOW the axis — by about a sixth of
    // the height it is climbing to, 10 px below the floor ahead of a 2 mm peak — and
    // vanishes there. Rain has a hard floor at zero, so the curve must never cross it.
    //
    // Steffen limits each tangent to at most twice either neighbouring secant and to
    // the average secant, and sets it level wherever the data turns or runs flat. That
    // keeps every segment between its own two endpoints: flat stretches stay exactly
    // flat, a rise leaves the floor with a level tangent, and a peak tops out at its
    // real value instead of overshooting. The ends are level too, so the curve meets
    // the flat extension drawn out to the plot edges without a corner.
    function smoothMonotone(ctx, xs, ys) {
        var n = xs.length;
        if (n < 2) return;
        var h = [], d = [], i;
        for (i = 0; i < n - 1; ++i) {
            h.push(xs[i + 1] - xs[i]);
            d.push(h[i] !== 0 ? (ys[i + 1] - ys[i]) / h[i] : 0);
        }
        var m = [0];
        for (i = 1; i < n - 1; ++i) {
            if (d[i - 1] * d[i] <= 0) { m.push(0); continue; }   // turning point or flat
            var p = (d[i - 1] * h[i] + d[i] * h[i - 1]) / (h[i - 1] + h[i]);
            m.push((d[i] > 0 ? 1 : -1)
                   * Math.min(2 * Math.abs(d[i - 1]), 2 * Math.abs(d[i]), Math.abs(p)));
        }
        m.push(0);
        for (i = 0; i < n - 1; ++i) {
            var t = h[i] / 3;
            ctx.bezierCurveTo(xs[i] + t,     ys[i] + m[i] * t,
                              xs[i + 1] - t, ys[i + 1] - m[i + 1] * t,
                              xs[i + 1],     ys[i + 1]);
        }
    }

    function smooth(ctx, xs, ys) {   // Catmull-Rom → bezier
        for (var i = 0; i < xs.length - 1; ++i) {
            var x0 = i > 0 ? xs[i - 1] : xs[i], y0 = i > 0 ? ys[i - 1] : ys[i];
            var x1 = xs[i], y1 = ys[i], x2 = xs[i + 1], y2 = ys[i + 1];
            var x3 = i + 2 < xs.length ? xs[i + 2] : x2, y3 = i + 2 < xs.length ? ys[i + 2] : y2;
            ctx.bezierCurveTo(x1 + (x2 - x0) / 6, y1 + (y2 - y0) / 6,
                              x2 - (x3 - x1) / 6, y2 - (y3 - y1) / 6, x2, y2);
        }
    }

    function clampPos(p) { return Math.max(0, Math.min(dayCount - 1, p)); }

    // Day stepping for the pill wheel. selectedDay only catches up once the pan
    // animation has moved hourPos, so stepping straight off it would swallow the
    // second and third notch of a fast scroll. pendingDay remembers where we are
    // headed and chains from there instead; it clears when the pan settles.
    property int pendingDay: -1
    function stepDay(delta) {
        var from = (pendingDay >= 0) ? pendingDay : selectedDay;
        var to = clampPos(from + delta);
        if (to === from) return;
        pendingDay = to;
        goToDay(to);
    }

    // entrance animation: the curves rise from the baseline into shape (no
    // day-scrolling). Plays when the view is created (layout switch recreates
    // it via the Loader) and again every time the popup is opened (the view
    // survives a close, so watch `expanded`). Scaled by Appearance → Weather
    // graph → Graph entrance duration (0 turns the animation off).
    readonly property int revealDuration: Math.round(700 * (weatherRoot ? weatherRoot.graphEntrancePercent : 100) / 100)
    NumberAnimation {
        id: revealAnim
        target: simple
        property: "reveal"
        from: 0
        to: 1
        duration: simple.revealDuration
        easing.type: Easing.OutCubic
    }
    function playReveal() {
        if (revealDuration <= 0) {
            revealAnim.stop();
            reveal = 1;
        } else {
            revealAnim.restart();
        }
    }
    function entranceReveal() {
        posAnim.stop(); flickAnim.stop();
        hourPos = 0;   // always reopen on today
        chosenDay = -1;
        dailyHoveredDay = -1;
        if (dailyOverviewLoader.item) dailyOverviewLoader.item.hoveredDay = -1;
        playReveal();
        if (!iconsLive) iconsLiveTimer.restart();
    }
    Component.onCompleted: if (visible && onScreen) entranceReveal()

    // Top of the header row, in view coordinates (the content's top margin). The header
    // content is positioned from the shared geometry in WeatherToolbar, which is in view
    // coordinates too; this converts between the two.
    readonly property int headerY: Math.round(pad * 1.0)
    // False while the popup is closed. Plasma keeps the view alive (and `visible`)
    // behind a hidden popup, so an animated icon gated on `visible` alone keeps
    // decoding frames for a window nobody can see.
    readonly property bool onScreen: Window.visibility !== Window.Hidden
    // The room beside the Weather Elements (the header row past the hero, which holds
    // a steady width) is too narrow for the day pills even on two rows — or, past five
    // days, for their sliding window on one, even with a single day in it: they move
    // under the header. Counted at
    // that room whether or not the pills are shown there, so where they are shown never
    // changes the answer.
    readonly property bool pillsUnderHeader: !rightBlock.pillsFit
    // How far wrapped day pills reach below the hero, which the header row then grows
    // by (with the room kept for their dates: negative when they end above it); and
    // how far they would reach without that room, which the plot gives back, as it
    // does for the row under the header.
    readonly property real pillsBelowHeroRaw: rightBlock.Layout.topMargin + rightBlock.implicitHeight
                                              - heroRow.Layout.topMargin - heroRow.implicitHeight
    readonly property real pillsBelowHeroUndated:
        Math.max(0, pillsBelowHeroRaw - (pillsUnderHeader ? 0 : rightBlock.pillsSecondLineHeight))
    // kept warm across layout switches now, so replay the curve reveal when the
    // view is shown again rather than relying on recreation
    function clearHoverState() {
        hoverX = NaN;
        dailyHoveredDay = -1;
        wheelScrollEnd.stop();
        wheelScrolling = false;
        if (dailyOverviewLoader.item) dailyOverviewLoader.item.hoveredDay = -1;
    }
    onVisibleChanged: {
        if (visible) {
            if (onScreen) entranceReveal();
        } else {
            clearHoverState();
        }
    }
    Connections {
        target: simple.weatherRoot
        function onExpandedChanged() {
            if (simple.weatherRoot.expanded) {
                if (simple.visible) {
                    simple.entranceReveal();
                } else {
                    posAnim.stop(); flickAnim.stop();
                    simple.hourPos = 0;   // still reopen on today when switched to later
                    simple.chosenDay = -1;
                }
            } else {
                simple.clearHoverState();
            }
        }
        function onDailyDataChanged() {
            if (simple.chosenDay >= 0)
                simple.chosenDay = simple.weatherRoot.dailyData.findIndex(d => d.date === simple._chosenDate);
        }
    }

    implicitWidth:  Math.max(Kirigami.Units.gridUnit * 34, content.implicitWidth + pad * 2)
    implicitHeight: content.implicitHeight + pad + Math.round(pad * 1.0)
    // the card layout's minimum (FullView), so both layouts squeeze to the same width
    Layout.minimumWidth: Kirigami.Units.gridUnit * 32 + pad * 2
    // and all of its height, as in the other layouts: nothing in it scrolls up or down.
    // It holds still while the pills move (see plotH), so a drag never sees it change.
    Layout.minimumHeight: implicitHeight

    // animations drive the window position (hourPos)
    NumberAnimation {
        id: posAnim
        target: simple
        property: "hourPos"
        duration: 600
        easing.type: Easing.InOutQuad
        onFinished: simple.pendingDay = -1   // chain closed; resume from selectedDay
    }
    NumberAnimation {
        id: flickAnim
        target: simple
        property: "hourPos"
        easing.type: Easing.OutCubic
    }
    // Paired with flickAnim for the FLING MORPH: cross-fades the curve (dayMorphT 0→1)
    // to the landing window while flickAnim pans the strip there. Given the SAME
    // per-fling duration as flickAnim so both finish together — dayMorphT hits 1 exactly
    // as hourPos reaches the target, so the cross-fade → windowAt() handoff doesn't snap.
    // Slow drag / touchpad stay 1:1 slides (they don't touch this); only a flick morphs.
    NumberAnimation {
        id: flickMorphAnim
        target: simple
        property: "dayMorphT"
        easing.type: Easing.OutQuart   // match morphAnim so readout digits settle in sync on a fling too
    }
    // Delayed VALUE-label morph: hold the numbers for lblMorphDelay, then tick them to
    // the new values over lblMorphDur (set per gesture ≥ the curve span, so when the
    // label morph ends curTemps is already at morphTo and the handoff doesn't jump).
    SequentialAnimation {
        id: lblMorphAnim
        PauseAnimation { duration: simple.lblMorphDelay }
        NumberAnimation { target: simple; property: "lblMorphT"; from: 0; to: 1
                          duration: simple.lblMorphDur; easing.type: Easing.OutCubic }
    }
    // The curve cross-fade outlasts the strip pan by this many ms, so the curve keeps
    // settling IN PLACE after the timeline has already reached the target — a slow,
    // decelerating finish (OutCubic). ⚠️ Must be ≥ 0: if the morph finished BEFORE the
    // pan, dayMorphT would hit 1 while hourPos≠target and snap curTemps from morphTo
    // back to windowAt(). Bump it for a longer lingering settle.
    readonly property int morphSettleTail: 450
    function clampHour(p) { return Math.max(0, Math.min(maxHourPos, p)); }
    function dayFirstSampleIndex(idx) {
        if (!weatherRoot || !weatherRoot.dailyData || !weatherRoot.dailyData[idx]) return 0;
        var date = weatherRoot.dailyData[idx].date;
        for (var i = 0; i < samples.length; ++i) if (samples[i].date === date) return i;
        return 0;
    }
    // day-tab click: the in-place curve morph (current → target day)
    NumberAnimation {
        id: morphAnim
        target: simple
        property: "dayMorphT"
        duration: 600   // overridden per tap in goToDay → pan + morphSettleTail (the settle tail)
        // Front-loaded (OutQuart) so most of each number's value travel happens
        // early and it settles into its final rounded digit sooner. With a
        // back-loaded/symmetric curve (e.g. InOutQuad) a big-delta readout keeps
        // ticking through digits deep into the slow tail while a small-delta one
        // settled long ago, so they read as out of sync — this compresses that
        // gap. Matches flickMorphAnim's decelerating feel.
        easing.type: Easing.OutQuart
    }
    // any free scroll (drag / wheel) abandons an in-flight curve morph (pill tap OR
    // fling) and its paired pan, returning the curve to following the window directly
    function cancelDayMorph() { morphAnim.stop(); flickMorphAnim.stop(); flickAnim.stop(); lblMorphAnim.stop(); simple.dayMorphT = 1; simple.lblMorphT = 1; }
    function flickTo(velocity) {                 // velocity in sample-index units/s
        // Sample-index units, so every one of these scales with the density — at the
        // same finger speed an hourly curve produces twice the index velocity of a
        // 2-hourly one. Scaled, a fling covers the same span of TIME either way.
        var maxVh = 42 * densityScale, decelh = 60 * densityScale;
        var vh = Math.max(-maxVh, Math.min(maxVh, velocity));
        if (Math.abs(vh) < 1.5 * densityScale) return;
        var dh = (vh < 0 ? -1 : 1) * (vh * vh) / (2 * decelh);
        var th = clampHour(simple.hourPos + dh);
        if (Math.abs(th - simple.hourPos) < 0.5 * densityScale) return;
        // land on a WHOLE hour so the fling morph hands off seamlessly to windowAt()
        var targetW = Math.round(th);
        if (targetW === Math.round(simple.hourPos)) return;
        var dur = Math.min(1000, Math.max(180, Math.abs(vh) / decelh * 1000));
        // FLING MORPH: cross-fade the curve in place to the landing window while the
        // strip pans there. The curve morph runs LONGER than the pan (dur +
        // morphSettleTail) so it keeps settling after the strip has arrived; it must
        // not be SHORTER than the pan or the morphTo → windowAt() handoff would snap.
        _snapMorph(targetW);
        flickAnim.stop(); flickAnim.from = simple.hourPos; flickAnim.to = targetW;
        flickAnim.duration = dur; flickAnim.start();
        flickMorphAnim.stop(); flickMorphAnim.from = 0; flickMorphAnim.to = 1;
        flickMorphAnim.duration = dur + morphSettleTail; flickMorphAnim.start();
        simple.lblMorphT = 0; lblMorphAnim.stop();
        lblMorphDur = dur + lblSettleTail; lblMorphAnim.start();
    }
    // Another reading for the curve: the one on screen reshapes into it where it is, from
    // the old reading's shape put on the new one's scale. Worked out here from the hours
    // rather than read from the curve's properties, which may or may not have caught up
    // with the new reading when this runs.
    property string _lastReading: ""
    onReadingChanged: {
        var old = _lastReading;
        _lastReading = reading;
        if (!old || dailyOverview || !visible || !onScreen || reveal < 1 || !samples.length) return;
        posAnim.stop(); cancelDayMorph();
        var w = Math.round(clampHour(hourPos));
        hourPos = w;
        function part(rd) {
            var all = _bridged(_hourValues(samples, rd));
            var v = valuesAt(all, w), g = valuesAt(_gustsOver(samples, all, rd), w);
            var sec = secondNeeded ? weatherRoot.secondAlong(samples, secondHours, rd) : null;
            var line = _secondOver(sec, all), s = valuesAt(line, w), seen = valuesAt(_seenIn(sec), w);
            var wide = _withSecond(Math.min.apply(null, v), Math.max.apply(null, v.concat(g)), s, seen, 0, v.length, secondShare);
            return { all: all, v: v, g: g, line: line, s: s, seen: seen, span: _tempSpan(wide[0], wide[1], rd) };
        }
        var from = part(old), to = part(reading);
        // A new forecast without the old reading, which is why it changed, has no shape to
        // start from: the new one shows at once.
        if (from.v.some(isNaN)) return;
        _snapMorph(w);
        var k = (to.span[1] - to.span[0]) / (from.span[1] - from.span[0]);
        function onNewScale(v) { return to.span[0] + (v - from.span[0]) * k; }
        morphFromT = from.v.map(onNewScale);
        var ends = _edgesAt(w, from.all, [], from.line);
        ends.tL = ends.gL = onNewScale(ends.tL);
        ends.tR = ends.gR = onNewScale(ends.tR);
        ends.sL = onNewScale(ends.sL);
        ends.sR = onNewScale(ends.sR);
        morphFromEdges = ends;
        morphFromSecond = from.s.map(onNewScale);
        morphToSecond = to.s;
        morphFromSeen = from.seen;
        morphToSeen = to.seen;
        morphToT = to.v;
        morphFromG = morphFromT.slice();   // the gusts rise out of the curve
        morphToG = to.g;
        morphScale = to.span;
        readingMorph = true;
        morphAnim.from = 0; morphAnim.to = 1;
        morphAnim.duration = 550;
        morphAnim.start();
    }
    // Snapshot the current curve columns as the morph SOURCE and the window at targetW
    // as the morph TARGET, then arm dayMorphT at 0. Shared by the day-pill morph
    // (goToDay) and the fling morph (flickTo). targetW must be a whole sample index so
    // the morph hands off cleanly to windowAt(targetW) when dayMorphT reaches 1.
    function _snapMorph(targetW) {
        var win = windowAt(targetW);
        morphFromBase = Math.round(hourPos);
        morphToBase = targetW;
        morphFromT = curTemps.slice();
        morphFromP = curPrecip.slice();
        morphFromS = curSnow.slice();
        morphFromA = curPrecipAmt.slice();
        morphFromC = curChanceOn.slice();
        morphToT = valuesAt(curveValues, targetW);
        morphFromG = curGusts.slice();
        morphToG = valuesAt(gustValues, targetW);
        morphFromSecond = curSecond.slice();
        morphToSecond = valuesAt(secondCurve, targetW);
        morphFromSeen = curSeen.slice();
        morphToSeen = valuesAt(secondSeen, targetW);
        readingMorph = false;
        morphToP = win.map(function(s) { return weatherRoot ? weatherRoot.precipWashPct(s) : 0; });
        morphToC = win.map(function(s) { return weatherRoot && weatherRoot.hasPrecipChance(s) ? 1 : 0; });
        morphToS = win.map(function(s) { return simple.snowCm(s); });
        morphToA = win.map(function(s) { return simple.precipMm(s); });
        simple.dayMorphT = 0;
    }
    // A day picked from the day pills. In the overview a day's own pill opens that
    // day's hours, as a click on its column of the chart does, while an arrow (past
    // five days) only moves the selection to the day it brings in; in the hours, the
    // graph goes to the day either way.
    // Home / 0 in the popup: back to the current hour, where the timeline starts
    // (today's first hour), panning there as a day pick does; in the overview, today.
    function goNow() { goToDay(0); }
    function pickDay(index, byArrow) {
        if (dailyOverview && !byArrow) openDayFromOverview(index);
        else goToDay(index);
    }
    function goToDay(idx) {
        // Cancel any in-flight pan/morph (a fling, a wheel notch, or a prior tap):
        // morphAnim and flickMorphAnim BOTH drive dayMorphT, so a leftover flick
        // morph would fight this one. (The old version only stopped posAnim.)
        idx = clampPos(idx);
        // Picked, so it stays highlighted even where the window cannot start on it
        // (the last day at 48 hours): the window then goes as far as it can.
        chosenDay = idx;
        if (dailyOverview) {
            pendingDay = -1;
            return;
        }
        var targetW = Math.round(clampHour(dayFirstSampleIndex(idx)));
        // Already there — nothing to pan or morph, only the highlight moves.
        if (targetW === Math.round(hourPos) && !posAnim.running && !flickAnim.running) {
            pendingDay = -1;
            return;
        }
        posAnim.stop(); flickAnim.stop(); morphAnim.stop(); flickMorphAnim.stop(); lblMorphAnim.stop();
        _snapMorph(targetW);
        // Pan the strip to the target day...
        posAnim.from = simple.hourPos; posAnim.to = targetW; posAnim.start();
        // ...while the curve cross-fade and the held-then-ticked value labels outlast
        // the pan by morphSettleTail — the SAME lingering settle as a wheel/fling
        // morph (notchMorph), so a pill tap finishes the way a scroll does instead of
        // stopping dead with the strip.
        morphAnim.from = 0; morphAnim.to = 1;
        morphAnim.duration = posAnim.duration + morphSettleTail; morphAnim.start();
        simple.lblMorphT = 0;
        lblMorphDur = posAnim.duration + lblSettleTail; lblMorphAnim.start();
    }
    // A mouse-wheel notch is a DISCRETE jump (fixed target), so like a flick it can
    // morph: cross-fade the curve in place to targetW while flickAnim pans the strip
    // there. Repeated notches (a fast scroll) chain via the in-flight flickAnim target.
    // Touchpad pixel-scroll stays a 1:1 slide — it's continuous, so it can't morph.
    // The toolbar's arrows and the Left / Right keys: as far as a wheel notch over the
    // graph goes, and the same way (chained off a pan in flight, from a whole hour);
    // in the overview a day.
    function stepGraph(delta) {
        if (dailyOverview) { stepDay(delta); return; }
        var baseh = flickAnim.running ? flickAnim.to : posAnim.running ? posAnim.to : hourPos;
        var targetW = clampHour(Math.round(baseh) + delta * scrollHours);
        if (targetW === Math.round(baseh)) return;
        chosenDay = -1;
        notchMorph(targetW);
    }
    // What a screen reader reads out after a key (main.qml speakTimer): the day, and for
    // the hours what the curve does over those on screen, "Temperature from Saturday 2
    // January 0:00 to Sunday 3 January 0:00: between 2° and 5°".
    function spoken(kind) {
        if (!weatherRoot) return "";
        var day = weatherRoot.spokenDay(selectedDay);
        return dailyOverview ? day : kind === "day" ? day + ". " + spokenWindow() : spokenWindow();
    }
    function spokenWindow() {
        var a = samples[Math.round(hourPos)], b = samples[Math.min(samples.length, Math.round(hourPos) + pointsVisible) - 1];
        if (!a || !b || !loVals.length) return "";
        function at(s) { return weatherRoot.spokenDate(s.date) + " " + weatherRoot.formatHour(s.time); }
        var said = i18nc("@info:whatsthis spoken by a screen reader: what the graph shows, its first and last hour, and the lowest and highest value",
                         "%1 from %2 to %3: between %4 and %5", weatherRoot.graphReadingName(reading), at(a), at(b),
                         spokenValue(Math.min.apply(null, loVals)), spokenValue(Math.max.apply(null, loVals)));
        var others = secondOn ? loSecond.filter(function (v, i) { return loSeen[i] > 0; }) : [];
        return !others.length ? said
             : said + ". " + i18nc("@info:whatsthis spoken by a screen reader: the second forecast's name, and its lowest and highest value over the same hours",
                                   "%1: between %2 and %3", weatherRoot.otherSource.name,
                                   spokenValue(Math.min.apply(null, others)), spokenValue(Math.max.apply(null, others)));
    }
    // a value of the curve with its unit: "17 km/h"
    function spokenValue(v) {
        return (weatherRoot.graphReadingStr(reading, printed(v) / valueSteps) + " " + weatherRoot.graphReadingUnit(reading)).trim();
    }
    // Enter in the overview opens the selected day's hours, as a click on it does.
    function activateSelectedDay() {
        if (dailyOverview) openDayFromOverview(selectedDay);
    }
    function notchMorph(targetW) {
        morphAnim.stop(); posAnim.stop();
        _snapMorph(targetW);
        var dur = simple.slideMs;
        flickAnim.stop(); flickAnim.from = simple.hourPos; flickAnim.to = targetW;
        flickAnim.duration = dur; flickAnim.start();
        flickMorphAnim.stop(); flickMorphAnim.from = 0; flickMorphAnim.to = 1;
        flickMorphAnim.duration = dur + morphSettleTail; flickMorphAnim.start();
        simple.lblMorphT = 0; lblMorphAnim.stop();
        lblMorphDur = dur + lblSettleTail; lblMorphAnim.start();
    }

    // toolbar buttons floated at the very top-right corner (mirrors FullView)
    WeatherToolbar {
        id: toolbar
        pad: simple.pad
        root: weatherRoot
        // the location line is centred on the top buttons; see WeatherToolbar.topDrop
        lineCap: rightBlock.capCenter
        // A step back and forward beside refresh, as in the other two layouts (the
        // range has its own buttons, GraphPills): a wheel notch's worth of hours, or
        // in the overview a day.
        stepButtons: true
        canStepBack: simple.dailyOverview ? simple.selectedDay > 0 : simple.hourPos > 0.01
        canStepForward: simple.dailyOverview ? simple.selectedDay < simple.dayCount - 1
                                             : simple.hourPos < simple.maxHourPos - 0.01
        stepBackText: simple.dailyOverview ? i18n("Previous day") : i18n("Earlier hours")
        stepForwardText: simple.dailyOverview ? i18n("Next day") : i18n("Later hours")
        onStepped: (delta) => simple.stepGraph(delta)
    }

    // What the curve shows and its unit, when it isn't the temperature, which the degrees
    // tell by themselves, and under it what the second forecast says (secondText): lines of
    // their own under the condition, where they stay whatever the graph does. (In a corner
    // of the plot they changed sides as labels slid under them.)
    Column {
        id: curveCaption
        readonly property string text: weatherRoot && !simple.dailyOverview && simple.reading !== "temp"
                                       ? weatherRoot.graphReadingCaption(simple.reading, simple.gustPeaksAny) : ""
        readonly property bool shown: text !== "" || simple.secondText !== ""
        visible: shown
        x: toolbar.heroRowX
        y: toolbar.heroRowY + heroRow.conditionBottom + gap
        readonly property int gap: 2
        // as far as the Weather Elements, where one is level with it, else the buttons
        readonly property real room: (heroRow.elementsWidthAt(heroRow.conditionBottom, heroRow.conditionBottom + gap + tall) > 0
                                      ? x + heroRow.elementsX : rightBlock.pillsStart) - Kirigami.Units.largeSpacing - x
        opacity: 0.6
        component CaptionLabel: Label {
            Accessible.ignored: true   // (the graph's own name says it, see spokenWindow)
            visible: text !== ""
            width: Math.min(implicitWidth, curveCaption.room)
            elide: Text.ElideRight
            font.pixelSize: weatherRoot ? weatherRoot.simpleHourFontSize : 11
            color: Kirigami.Theme.textColor
        }
        CaptionLabel { id: readingLine; text: curveCaption.text }
        CaptionLabel {
            id: secondLine
            // the difference whole or not at all: cut off, it was "(…"
            text: simple.secondText + (Math.ceil(secondWhole.advanceWidth) <= curveCaption.room ? simple.secondDelta : "")
            TextMetrics { id: secondWhole; font: secondLine.font; text: simple.secondText + simple.secondDelta }
        }
        // Its height: with the second forecast on always that of both lines, as the
        // temperature has only one and the graph would move with every change of reading.
        readonly property real tall: simple.secondText !== "" ? readingLine.implicitHeight * 2 : readingLine.implicitHeight
        // How far it reaches past the air between the header and what follows, which it
        // does with two lines or under a condition on two. The header row keeps that much
        // more room under it, and the plot gives it back (plotBaseH), so the view stays as
        // tall.
        readonly property real over: !shown ? 0
            : Math.max(0, Math.ceil(y + tall + gap - (simple.headerY + headerRow.implicitHeight + content.spacing
                                    + (simple.pillsUnderHeader ? underHeaderRow.Layout.topMargin : graphArea.Layout.topMargin))))
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.leftMargin: simple.pad
        anchors.rightMargin: simple.pad
        anchors.bottomMargin: simple.pad
        anchors.topMargin: simple.headerY
        spacing: Kirigami.Units.smallSpacing

        // ── Header ────────────────────────────────────────────────────────
        // Placed from the shared header geometry in WeatherToolbar (view coordinates,
        // converted here via headerY), so everything lands in the same spots as in the
        // card layout.
        RowLayout {
            id: headerRow
            Layout.fillWidth: true
            // Out to the view's right edge, past the content's padding: the day pills and
            // the layout buttons reach a pill's padding past the refresh glyph's edge, and
            // a row ending at the padding doesn't hand the input on that strip to them.
            Layout.rightMargin: -simple.pad
            Layout.bottomMargin: curveCaption.over
            // Pinned to the top of its cell. A popup taller than the content gets the
            // spare height spread between the rows (which gives the rows below their
            // breathing room), and a centred header would drift down with it, away
            // from where the other layout shows the same icon and location.
            Layout.alignment: Qt.AlignTop
            spacing: Kirigami.Units.largeSpacing

            // Icon, temperature, condition and Weather Elements — the same block as the
            // card layout's (see HeaderHero); only what differs is handed in here.
            HeaderHero {
                id: heroRow
                Layout.alignment: Qt.AlignTop
                Layout.leftMargin: toolbar.heroRowX - simple.pad
                Layout.topMargin: toolbar.heroRowY - simple.headerY
                weatherRoot: simple.weatherRoot
                toolbar: toolbar
                gapRoom: rightBlock.gapRoom
                metrics: simple.weatherRoot ? simple.weatherRoot.simpleHeaderMetrics : []
                asIcons: simple.weatherRoot ? simple.weatherRoot.simpleHeaderAsIcons : true
                // the hovered hour's (or overview day's) day while the pointer is over
                // the graph, else the selected one
                selectedDay: simple.dailyOverview
                             ? (simple.dailyHoveredDay >= 0 ? simple.dailyHoveredDay : simple.selectedDay)
                             : (simple.hoveredSample && simple.weatherRoot
                                ? simple.weatherRoot.dayIndexForDate(simple.hoveredSample.date) : simple.selectedDay)
                // the hour under the pointer, else the one the graph is focused on
                sample: simple.dailyOverview
                        ? simple.dayRepSample(simple.dailyHoveredDay >= 0 ? simple.dailyHoveredDay : simple.selectedDay)
                        : (simple.hoveredSample || simple.focusedSample)
                // what the header can be handed: any hour of the graph, any day button
                readingHours: simple.samples
                readingDays: simple.dayCount
                animate: simple.weatherRoot ? simple.weatherRoot.simpleHeaderAnim : false
                animCanBuild: simple.iconsLive
                animPlaying: simple.onScreen
            }

            Item { Layout.fillWidth: true }

            // Location, day pills and weather source — shared with the card layout, so
            // they hold the same spots in both (see HeaderRightBlock).
            HeaderRightBlock {
                id: rightBlock
                Layout.alignment: Qt.AlignTop
                Layout.fillWidth: true
                Layout.maximumWidth: implicitWidth
                Layout.topMargin: toolbar.buttonCenterY - simple.headerY - capCenter
                Layout.rightMargin: toolbar.rightInset
                pillsInBlock: !simple.pillsUnderHeader
                pillsKeepSecondLine: true   // see plotH
                weatherRoot: simple.weatherRoot
                toolbar: toolbar
                originX: content.x + headerRow.x
                // The location line is above the Weather Elements, so it may run over
                // them; it only has to stay clear of the temperature.
                leftBound: content.x + headerRow.x + heroRow.x + heroRow.heroTempWidth + Kirigami.Units.largeSpacing * 2
                // the pills and the layout buttons sit beside the Weather Elements: each
                // line stays clear of those level with it, by the row's spacing and the
                // spacer item's
                hero: heroRow
                heroX: content.x + headerRow.x + heroRow.x
                heroY: content.y + headerRow.y + heroRow.y
                heroGap: headerRow.spacing * 2
                locationFontSize: weatherRoot ? weatherRoot.locationFontSize : 26
                providerFontSize: weatherRoot ? weatherRoot.providerFontSize : 16
                pillCount: weatherRoot ? weatherRoot.graphDays : 0
                selectedDay: simple.selectedDay
                // the range buttons before the day pills, which slide between arrows
                // where they would wrap
                rangeShown: true
                pillsSlideWhenTight: true
                onDayClicked: (index, byArrow) => simple.pickDay(index, byArrow)
                onDayStepped: (delta) => simple.stepDay(delta)
            }
        }

        // The day pills, when the room beside the Weather Elements would take more than
        // two rows of them (large day-button text in a narrow popup). A row of their
        // own then, still right-aligned, and wrapping too if even that is too narrow.
        Item {
            id: underHeaderRow
            visible: simple.pillsUnderHeader
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
            // out to the view's edge, as the header row (see there)
            Layout.rightMargin: -simple.pad
            // with room for the pills' dates when they show none (see plotH)
            implicitHeight: underHeaderPills.implicitHeight + underHeaderPills.secondLineRoom
            // where the plates end: level with the pills in the header block
            readonly property real plateEnd: width - (toolbar.rightInset - rightBlock.pillsOverhang)
            // The range buttons at the row's left edge, level with the hero, all four
            // where they fit beside the day pills (at the width those want, and the full
            // gap), else one; and the day pills sliding between arrows where their names
            // don't fit beside the range either, as in the header (HeaderRightBlock's
            // pillsSlide, rangeGap).
            readonly property real rangeLeft: toolbar.heroRowX - simple.pad
            readonly property real fullGap: Kirigami.Units.largeSpacing * 2
            readonly property bool rangeFull: rangeLeft + underHeaderRange.fullWidth + fullGap
                                              + underHeaderPills.oneRowWidth <= plateEnd
            readonly property real rangeSlot: rangeFull ? underHeaderRange.fullWidth : underHeaderRange.compactWidth
            readonly property bool pillsSlide: !underHeaderPills.byCount
                                               && rangeLeft + rangeSlot + fullGap + underHeaderPills.namesWidth > plateEnd
            readonly property real rangeGap: (underHeaderPills.byCount || pillsSlide) ? Kirigami.Units.largeSpacing : fullGap
            readonly property real rangeRoom: rangeLeft + rangeSlot + rangeGap
            GraphPills {
                id: underHeaderRange
                compact: !underHeaderRow.rangeFull
                weatherRoot: simple.weatherRoot
                x: underHeaderRow.rangeLeft
            }
            DayPills {
                id: underHeaderPills
                x: underHeaderRow.plateEnd - implicitWidth
                wrapWidth: underHeaderRow.plateEnd - underHeaderRow.rangeRoom
                slide: underHeaderRow.pillsSlide
                weatherRoot: simple.weatherRoot
                count: weatherRoot ? weatherRoot.graphDays : 0
                selectedDay: simple.selectedDay
                onDayClicked: (index, byArrow) => simple.pickDay(index, byArrow)
                onDayStepped: (delta) => simple.stepDay(delta)
            }
        }

        // ── Graph: morphing curve + sliding icon/time filmstrip ────────────
        Item {
            id: graphArea
            Layout.fillWidth: true
            // pull the graph wider than the padded content column so it
            // stretches closer to the panel edges
            Layout.leftMargin: -simple.pad
            Layout.rightMargin: -simple.pad
            // lift the whole graph (curve + icon/time rows) up slightly, less the air the
            // views keep under the header
            Layout.topMargin: -Math.round(Kirigami.Units.gridUnit * 0.6) + toolbar.contentGap
            // asks for the plot's base height, and takes spare height up to its full
            // height and the extra headroom over it (see plotH): from the base, not
            // plotH, which follows this height
            Layout.preferredHeight: simple.plotBaseH + simple.graphRowsH
            Layout.maximumHeight: simple.plotFullH + simple.headroomExtraMax + simple.graphRowsH
            Layout.fillHeight: true
            clip: true
            // for a screen reader: what the curve does on screen; its hours are named on
            // their icons, and the overview's days on theirs
            Accessible.role: Accessible.Chart
            Accessible.name: simple.dailyOverview || simple.graphMoving ? i18n("Weather graph") : simple.spokenWindow()

            // wheel scroll: touchpad pixels = 1:1 slide; mouse notch = discrete jump that morphs
            WheelHandler {
                id: graphWheel
                enabled: !simple.dailyOverview
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                // leftover angle delta between notches — a touchpad sends many small
                // ones, and they must add up to a notch rather than each firing a
                // fractional step. Named `acc` because Wheel.step() writes it.
                property real acc: 0
                onWheel: (wheel) => {
                    wheel.accepted = true;
                    // Ctrl + wheel: a shorter or longer range, a step a notch (down =
                    // longer, as over the range buttons); the overview does the same
                    if ((wheel.modifiers & Qt.ControlModifier) !== 0) {
                        var zd = Wheel.step(graphWheel, wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x);
                        if (zd !== 0 && simple.weatherRoot) simple.weatherRoot.setGraphZoom(simple.zoom + zd);
                        return;
                    }
                    var pd = wheel.pixelDelta.x !== 0 ? wheel.pixelDelta.x
                           : wheel.pixelDelta.y !== 0 ? wheel.pixelDelta.y : 0;
                    // a touchpad gesture slides 1:1; a wheel notch steps, even if it
                    // carries a pixel delta (see Wheel.isGesture)
                    if (pd !== 0 && Wheel.isGesture(wheel)) {
                        // touchpad: 1:1 pixels, position follows the gesture (slides);
                        // continuous, so it can't morph (same as a slow finger-drag)
                        simple.cancelDayMorph();
                        posAnim.stop();
                        var hourW = simple.colW;
                        var slid = simple.clampHour(simple.hourPos - pd / hourW);
                        if (slid !== simple.hourPos) {
                            simple.chosenDay = -1;
                            simple.wheelScrolling = true;
                            wheelScrollEnd.restart();
                        }
                        simple.hourPos = slid;
                    } else {
                        // mouse notch: a discrete jump → MORPH the curve in place to the
                        // target while the strip pans there (see notchMorph).
                        var adh = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                        // One step per event, and step from a WHOLE hour. hourPos is a
                        // real — a drag leaves it fractional, and a pan in flight is
                        // fractional by definition — so rounding the RESULT made one
                        // notch travel 2 hours one way and 1 the other. Rounding the
                        // BASE first makes every notch exactly `notch` hours.
                        var steps = Wheel.step(graphWheel, adh);
                        if (steps === 0) return;
                        // chain off whichever pan is in flight so rapid notches stack
                        var baseh = flickAnim.running ? flickAnim.to
                                  : posAnim.running   ? posAnim.to
                                  : simple.hourPos;
                        var targetW = simple.clampHour(Math.round(baseh) + steps * simple.scrollHours);
                        // a notch that can't move the destination (spinning on at either
                        // end) must not re-arm the morph, or the readouts blink
                        if (targetW === Math.round(baseh)) return;
                        simple.chosenDay = -1;
                        simple.notchMorph(targetW);
                    }
                }
            }
            // free, pixel-sensitive horizontal drag with a momentum flick on release;
            // a clean click (without dragging past the threshold) opens that hour in
            // the Detailed view, matching clicking an hourly card in the card layout
            MouseArea {
                id: dragArea
                anchors.fill: parent
                enabled: !simple.dailyOverview
                preventStealing: true
                cursorShape: simple.dragging ? Qt.ClosedHandCursor : Qt.ArrowCursor
                property bool pressedDown: false
                property bool dragMoved: false
                property bool panning: false
                property real startPos: 0
                property real startX: 0
                property real startY: 0
                property real dragAnchorX: 0
                property real velocity: 0   // sample-index units / second, for the flick
                property real lastT: 0
                readonly property real dragThreshold: Math.max(6, Qt.styleHints.startDragDistance)
                onPressed: (m) => {
                    posAnim.stop(); flickAnim.stop(); simple.cancelDayMorph();
                    // freeze the labelled columns for the duration of a drag
                    simple.dragLabelBase = Math.round(simple.hourPos);
                    pressedDown = true;
                    dragMoved = false;
                    panning = false;
                    startPos = simple.hourPos;
                    startX = m.x;
                    startY = m.y;
                    dragAnchorX = m.x;
                    velocity = 0; lastT = Date.now();
                    simple.hoverX = m.x;
                }
                // The hover area above hears nothing while a button is held, so the
                // pointer's place comes from here during a drag: the hour it holds.
                onPositionChanged: (m) => {
                    simple.hoverX = m.x;
                    if (!pressedDown) return;
                    if (!panning) {
                        var dx = m.x - startX, dy = m.y - startY;
                        if (!dragMoved && Math.hypot(dx, dy) >= dragThreshold) dragMoved = true;
                        if (Math.abs(dx) < dragThreshold) return;
                        // Re-anchor on drag start so the curve slides smoothly with no jump.
                        panning = true;
                        dragMoved = true;
                        dragAnchorX = m.x;
                        lastT = Date.now();
                        simple.dragging = true;
                        return;
                    }
                    var now = Date.now(), dt = Math.max(1, now - lastT);
                    var hourW = simple.colW;
                    var newH = simple.clampHour(startPos - (m.x - dragAnchorX) / hourW);
                    velocity = 0.6 * velocity + 0.4 * ((newH - simple.hourPos) / dt * 1000);
                    if (newH !== simple.hourPos) simple.chosenDay = -1;   // a click alone keeps it
                    simple.hourPos = newH;
                    lastT = now;
                }
                onReleased: (m) => {
                    var wasClick = pressedDown && !dragMoved;
                    var wasPanning = panning;
                    pressedDown = false;
                    dragMoved = false;
                    panning = false;
                    simple.dragging = false;
                    if (wasClick) {
                        if (m.x >= 0 && m.x <= width && m.y >= 0 && m.y <= height) {
                            var s = simple.sampleAtX(m.x);
                            if (s && simple.weatherRoot) {
                                simple.hourPos = simple.clampHour(Math.round(simple.hourPos));
                                simple.hoverX = NaN;
                                simple.weatherRoot.showDetailedAt(s);
                                return;
                            }
                        }
                        if (!containsMouse) simple.hoverX = NaN;
                        return;
                    }
                    if (!containsMouse) simple.hoverX = NaN;   // let go off the graph
                    if (wasPanning) simple.flickTo(velocity);
                    else if (simple.hourPos !== Math.round(simple.hourPos))
                        simple.hourPos = simple.clampHour(Math.round(simple.hourPos));
                }
                onCanceled: () => {
                    pressedDown = false;
                    dragMoved = false;
                    panning = false;
                    simple.dragging = false;
                }
            }

            Column {
                id: gcol
                visible: !simple.dailyOverview
                width: graphArea.width
                spacing: Kirigami.Units.smallSpacing

                // ── plot (morphing canvas + value labels, in place) ──
                Item {
                    id: plot
                    width: gcol.width
                    height: simple.plotH
                    // Where the labels over the curve settle, for the second forecast's line to
                    // leave out: the curve's numbers, the gusts' and the precipitation's. Those
                    // meant to be there, not those already seen: nothing repaints the line once
                    // a label has faded in.
                    function labelRects() {
                        var out = [], aside = simple.hoverClashes;
                        for (var i = 0; i < simple.nPts; ++i) {
                            var num = numberBox(i), gust = gustBox(i), ro = readoutBox(i);
                            if (num && !aside.nums[i]) out.push(num);
                            if (gust && !aside.gusts[i]) out.push(gust);
                            if (ro && !aside.readouts[i]) out.push(ro);
                        }
                        if (hoverLabel.visible) out.push([hoverLabel.x, hoverLabel.y, hoverLabel.width, hoverLabel.height]);
                        return out;
                    }
                    // one column's, each as [x, y, width, height]; null where it has none
                    function numberBox(i) {
                        var num = tempLabelRep.itemAt(i);
                        return num && num.labelled
                            ? [num.x, simple.curTempY(i) - num.height - Kirigami.Units.smallSpacing, num.width, num.height] : null;
                    }
                    function gustBox(i) {
                        var gust = gustRep.itemAt(i);
                        return gust && gust.planned && simple.gustClashes[i] !== true
                            ? [gust.x, gust.settledTop, gust.width, gust.height] : null;
                    }
                    function readoutBox(i) {
                        var ro = roRep.itemAt(i);
                        return ro && ro.planned && !ro.clash ? ro.visBox() : null;
                    }

                    Canvas {
                        id: chart
                        anchors.fill: parent
                        // Qt 6 ignores Canvas.FramebufferObject (Canvas.Image is the
                        // only render target since 6.0): the curve is painted on the
                        // CPU into an image, so onPaint skips what it needn't draw.
                        // Threaded keeps that paint off the GUI thread (noticeably
                        // smoother during a continuous drag than Cooperative).
                        // Entrance reveal runs purely on the GPU via vertical Scale
                        // anchored to the bottom baseline (zero CPU repaints).
                        renderTarget: Canvas.Image
                        renderStrategy: Canvas.Threaded
                        property bool _hadHover: false
                        transform: Scale {
                            origin.x: 0
                            origin.y: chart.height
                            yScale: simple.reveal
                        }
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        Connections {
                            target: simple
                            function onCurTempsChanged()  { chart.requestPaint(); }
                            function onCurEdgesChanged()  { chart.requestPaint(); }
                            function onCurPrecipChanged() { chart.requestPaint(); }
                            function onPrecipShareChanged() { chart.requestPaint(); }
                            function onCurSecondChanged() { chart.requestPaint(); }
                            function onCurSeenChanged()   { chart.requestPaint(); }
                            function onSecondShareChanged() { chart.requestPaint(); }
                            // (the gaps for the labels in that line, see labelRects)
                            function onLabelsPlaced()     { if (simple.secondShare > 0) chart.requestPaint(); }
                            function onHoverClashesChanged() { if (simple.secondShare > 0) chart.requestPaint(); }
                            function onCurSnowChanged()   { chart.requestPaint(); }
                            function onColorModeChanged()  { chart.requestPaint(); }
                            function onSunGlowColoredChanged() { chart.requestPaint(); }
                            function onSunGlowNeutralChanged() { chart.requestPaint(); }
                            // settings: Precipitation gradient, and the graph's font
                            // and icon sizes, which move the curve's ends (edgeInset)
                            // and the sun markers over it
                            function onPrecipBandAChanged()    { chart.requestPaint(); }
                            function onEdgeInsetChanged()      { chart.requestPaint(); }
                            function onSunMarkerFontPxChanged() { chart.requestPaint(); }
                            function onHoveredIndexChanged()   { if (!simple.graphMoving) chart.requestPaint(); }
                            function onGraphMovingChanged()    { if (simple.hoveredIndex >= 0 || chart._hadHover) chart.requestPaint(); }
                        }

                        onPaint: {
                            var ctx = getContext("2d");
                            ctx.reset();
                            var ct = simple.curTemps, cp = simple.curPrecip;
                            var n = ct.length;
                            if (n === 0) return;

                            var xs = [], ty = [], py = [];
                            for (var i = 0; i < n; ++i) {
                                xs.push(simple.xAt(i));
                                ty.push(simple.tempY(ct[i]));
                                py.push(simple.drawnPrecipY(cp[i]));
                            }
                            // the curves run on through the hour past each edge — the
                            // temperature only as far as the scale's ends, which fit the
                            // hours on screen: an hour past them would send the curve
                            // diving out of the plot at the edge
                            var ed = simple.curEdges;
                            var tTop = simple.tempY(simple.tmax), tBottom = simple.tempY(simple.tmin);
                            function edgeY(t) { return Math.max(tTop, Math.min(tBottom, simple.tempY(t))); }
                            var tc = simple.curvePoints(xs, ty, edgeY(ed.tL), edgeY(ed.tR));
                            var pc = simple.curvePoints(xs, py, simple.drawnPrecipY(ed.pL), simple.drawnPrecipY(ed.pR));
                            var ce = tc.xs.length - 1;
                            var tCol = Kirigami.Theme.textColor;
                            // temperature fill + line: when colouring is on, a
                            // horizontal temp-colour gradient (cold blue → hot
                            // red), one stop per column, consistent across days
                            // via simple.curveDomain and lerping through the morph.
                            // When off, fall back to the flat neutral grey fade.
                            // horizontal gradient span (shared by temp + precip)
                            var gx0 = xs[0], gx1 = xs[n - 1];
                            if (gx1 <= gx0) gx1 = gx0 + 1;   // guard single point
                            // Only build the gradients the active colour mode actually uses.
                            var tBandStyle, tLineStyle;
                            if (!simple.colorTempBand) {
                                var gray = ctx.createLinearGradient(0, simple.topReserve, 0, height);
                                gray.addColorStop(0, simple.rgba(tCol, 0.22));
                                gray.addColorStop(1, simple.rgba(tCol, 0.02));
                                tBandStyle = gray;
                            }
                            if (!simple.colorTempLine)
                                tLineStyle = simple.rgba(tCol, 0.85);
                            if (simple.colorTempLine || simple.colorTempBand) {
                                var bandGrad = simple.colorTempBand ? ctx.createLinearGradient(gx0, 0, gx1, 0) : null;
                                var lineGrad = simple.colorTempLine ? ctx.createLinearGradient(gx0, 0, gx1, 0) : null;
                                // sample the colour ramp at a fixed few stops (not
                                // one per column) — the gradient is smooth, so this
                                // looks identical but halves the per-frame work
                                var STOPS = Math.min(n, 7);
                                for (var k = 0; k < STOPS; ++k) {
                                    var off = STOPS === 1 ? 0 : k / (STOPS - 1);
                                    var tv = ct[Math.round(off * (n - 1))];
                                    if (bandGrad) bandGrad.addColorStop(off, simple.curveColor(tv, simple.bandAlpha));
                                    if (lineGrad) lineGrad.addColorStop(off, simple.curveColor(tv, 1));
                                }
                                if (bandGrad) tBandStyle = bandGrad;
                                if (lineGrad) tLineStyle = lineGrad;
                            }

                            // Draw order matters here. The precip/snow band is
                            // painted FIRST so a vertical opacity fade can be masked
                            // onto it ALONE (destination-in) — dense at its top edge,
                            // melting toward the floor — without touching the temp
                            // fill. The temp area is then laid in BEHIND the faded
                            // band (destination-over), so the temp wash shows through
                            // the band's lower, fainter reaches.

                            // precip fill/line: a horizontal gradient that tints
                            // white where the forecast precipitation is snow
                            // (per-point curSnow), rain-blue otherwise. Falls back
                            // to flat neutral grey when precip colouring is off.
                            var cs = simple.curSnow;
                            var pBandStyle, pLineStyle;
                            // The band only where there is one: on screen somewhere above
                            // the floor, and not turned all the way down (Precipitation
                            // gradient at 0 leaves the line alone, see precipColorAt).
                            var pDry = true;
                            for (var pd = 0; pd < pc.ys.length && pDry; ++pd) pDry = pc.ys[pd] >= height - 0.5;
                            var bandOn = !pDry && (!simple.colorPrecip || simple.precipBandA > 0);
                            // no snow on screen: every column has the same colour (the
                            // chance doesn't tint it), so one colour does for the gradient
                            var anySnow = false;
                            for (var ps = 0; ps < n && ps < cs.length && !anySnow; ++ps) anySnow = simple.snowiness(cs[ps]) > 0;
                            if (simple.colorPrecip && !anySnow) {
                                pBandStyle = simple.precipColorAt(0, 0, false);
                                pLineStyle = simple.precipColorAt(0, 0, true);
                            } else if (simple.colorPrecip) {
                                var pBand = ctx.createLinearGradient(gx0, 0, gx1, 0);
                                var pLine = ctx.createLinearGradient(gx0, 0, gx1, 0);
                                // one stop per column so a sharp snow/rain change
                                // between hours stays crisp instead of averaged away.
                                for (var pk = 0; pk < n; ++pk) {
                                    var poff = n === 1 ? 0 : pk / (n - 1);
                                    var sv = pk < cs.length ? simple.snowiness(cs[pk]) : 0;
                                    var pv = pk < cp.length ? cp[pk] : 0;
                                    pBand.addColorStop(poff, simple.precipColorAt(sv, pv, false));
                                    pLine.addColorStop(poff, simple.precipColorAt(sv, pv, true));
                                }
                                pBandStyle = pBand;
                                pLineStyle = pLine;
                            } else {
                                pBandStyle = simple.rgba(tCol, 0.16);
                                pLineStyle = simple.rgba(tCol, 0.5);
                            }

                            // precipitation area (on past both edges) — the shaded band
                            // beneath the rain curve, as dense as precipBandA asks for
                            // (0 = nothing but the line).
                            if (bandOn) {
                                ctx.beginPath();
                                ctx.moveTo(pc.xs[0], pc.ys[0]);
                                simple.smoothMonotone(ctx, pc.xs, pc.ys);
                                ctx.lineTo(pc.xs[ce], height);
                                ctx.lineTo(pc.xs[0], height);
                                ctx.closePath();
                                ctx.fillStyle = pBandStyle;
                                ctx.fill();
                            }

                            // vertical wash: multiply the band's alpha by a top→floor
                            // ramp so it's dense at its top edge (the crisp precip
                            // line) and fades to precipFadeFloor at the floor. The
                            // canvas holds nothing but the band yet, so destination-in
                            // fades ONLY the band. Anchored screen-space from the
                            // band's highest point down — same y reads the same alpha.
                            var pTopY = Math.min.apply(null, py);
                            if (bandOn && pTopY < height - 0.5) {
                                var vFade = ctx.createLinearGradient(0, pTopY, 0, height);
                                // shape the falloff: full at the top edge, then drop
                                // away steeply (precipFadeExp) so the lower band thins
                                // out fast instead of staying opaque down to the floor.
                                var FADE_STOPS = 6;
                                for (var fi = 0; fi <= FADE_STOPS; ++fi) {
                                    var ft = fi / FADE_STOPS;
                                    var fa = simple.precipFadeFloor
                                           + (1 - simple.precipFadeFloor) * Math.pow(1 - ft, simple.precipFadeExp);
                                    vFade.addColorStop(ft, "rgba(0,0,0," + fa.toFixed(3) + ")");
                                }
                                ctx.globalCompositeOperation = "destination-in";
                                ctx.fillStyle = vFade;
                                ctx.fillRect(0, 0, width, height);
                                ctx.globalCompositeOperation = "source-over";
                            }

                            // temperature area (on past both edges), laid in BEHIND the
                            // faded band via destination-over so the temp wash shows
                            // through where the band has thinned out.
                            ctx.beginPath();
                            ctx.moveTo(tc.xs[0], tc.ys[0]);
                            simple.smooth(ctx, tc.xs, tc.ys);
                            ctx.lineTo(tc.xs[ce], height);
                            ctx.lineTo(tc.xs[0], height);
                            ctx.closePath();
                            ctx.globalCompositeOperation = "destination-over";
                            ctx.fillStyle = tBandStyle;
                            ctx.fill();

                            // hovered-hour highlight, clipped strictly inside the
                            // temperature area (from the temperature curve down to the
                            // X axis), matching the daily overview's ribbon highlight.
                            // Hidden while the graph is scrolling, dragging, or morphing.
                            var hg = simple.graphMoving ? -1 : simple.hoveredIndex;
                            chart._hadHover = (hg >= 0);
                            if (hg >= 0) {
                                var hcx = simple.hourX(hg);
                                var hw = simple.colW;
                                var colL = (hcx - hw / 2 <= simple.edgeInset + 0.5) ? 0 : (hcx - hw / 2);
                                var colR = (hcx + hw / 2 >= width - simple.edgeInset - 0.5) ? width : (hcx + hw / 2);
                                if (colR > 0 && colL < width) {
                                    var hCy = Math.max(0, Math.min(height - 1, simple.colYAtX(hcx, 0)));
                                    var isDark = tCol.hslLightness > 0.5;
                                    ctx.save();
                                    ctx.clip();
                                    ctx.globalCompositeOperation = "source-over";
                                    var hlGrad = ctx.createLinearGradient(0, hCy, 0, height);
                                    hlGrad.addColorStop(0, simple.rgba(tCol, isDark ? 0.19 : 0.13));
                                    hlGrad.addColorStop(1, simple.rgba(tCol, isDark ? 0.08 : 0.05));
                                    ctx.fillStyle = hlGrad;
                                    ctx.fillRect(colL, 0, colR - colL, height);
                                    ctx.restore();
                                }
                            }
                            ctx.globalCompositeOperation = "source-over";

                            // precipitation line, in a dry window too: there it is the thin
                            // floor line it is along every dry stretch of a wet window, so
                            // the graph doesn't lose it (and get it back) as it scrolls
                            // between the two. Gone with the precipitation switched off.
                            if (simple.precipShare > 0) {
                                ctx.globalAlpha = simple.precipShare;
                                ctx.beginPath();
                                ctx.moveTo(pc.xs[0], pc.ys[0]);
                                simple.smoothMonotone(ctx, pc.xs, pc.ys);
                                ctx.lineWidth = 2;
                                ctx.strokeStyle = pLineStyle;
                                ctx.stroke();
                                ctx.globalAlpha = 1;
                            }

                            // the gusts over the wind (curGusts): a faint band up to
                            // them, closed along the wind's curve, and its edge
                            var cg = simple.curGusts;
                            if (cg.length === n) {
                                var gy = [];
                                for (var gi = 0; gi < n; ++gi) gy.push(simple.tempY(cg[gi]));
                                var gc = simple.curvePoints(xs, gy, edgeY(ed.gL), edgeY(ed.gR));
                                ctx.beginPath();
                                ctx.moveTo(gc.xs[0], gc.ys[0]);
                                simple.smooth(ctx, gc.xs, gc.ys);
                                ctx.lineTo(tc.xs[ce], tc.ys[ce]);
                                simple.smooth(ctx, tc.xs.slice().reverse(), tc.ys.slice().reverse());
                                ctx.closePath();
                                ctx.fillStyle = simple.rgba(tCol, 0.07);
                                ctx.fill();
                                ctx.beginPath();
                                ctx.moveTo(gc.xs[0], gc.ys[0]);
                                simple.smooth(ctx, gc.xs, gc.ys);
                                ctx.lineWidth = 1.2;
                                ctx.strokeStyle = simple.rgba(tCol, 0.45);
                                ctx.stroke();
                            }

                            // the second forecast's line, behind the curve
                            var c2 = simple.curSecond, seen2 = simple.curSeen;
                            if (c2.length === n && seen2.length === n) {
                                var sy = [];
                                for (var si = 0; si < n; ++si) sy.push(simple.tempY(c2[si]));
                                var sc = simple.curvePoints(xs, sy, edgeY(ed.sL), edgeY(ed.sR));
                                simple.strokeSecond(ctx, sc.xs, sc.ys, xs, seen2, plot.labelRects());
                            }

                            // sun bloom: the warm radial glow + line streak at each
                            // sunrise/sunset, under the crisp line so the line tops its glow.
                            simple.drawSunBloom(ctx, xs, ty, tc, gx0, gx1, width);

                            // temperature line — drawn LAST so the temp curve always
                            // stays on top of the precip wash, even at 100% precip.
                            ctx.beginPath();
                            ctx.moveTo(tc.xs[0], tc.ys[0]);
                            simple.smooth(ctx, tc.xs, tc.ys);
                            ctx.lineWidth = simple.colorTempLine ? 2.2 : 2;
                            ctx.strokeStyle = tLineStyle;
                            ctx.stroke();

                            // hovered-hour anchor dot on the temperature curve
                            if (hg >= 0) {
                                var dotX = simple.hourX(hg);
                                if (dotX >= 0 && dotX <= width) {
                                    var dotY = simple.colYAtX(dotX, 0);
                                    var dotCol = Math.max(0, Math.min(n - 1, Math.round((dotX - simple.edgeInset) / simple.colW - 0.5)));
                                    var dotT = ct[dotCol];
                                    ctx.fillStyle = simple.colorTempLine
                                        ? simple.curveColor(dotT, 1)
                                        : simple.rgba(tCol, 0.95);
                                    ctx.beginPath();
                                    ctx.arc(dotX, dotY, simple.zoom === 2 ? 3.0 : 3.6, 0, 2 * Math.PI);
                                    ctx.fill();
                                }
                            }
                        }
                    }

                    // temperature value labels — one per curve column, shown on the
                    // hours showTempLabel() picks (axis hours + the day's extremes).
                    // The x of each is fixed by its column, so a label never slides.
                    //
                    // Which columns are labelled changes when the window moves, and it
                    // changes by a lot in the 48-hour view: a notch there replaces up to
                    // half the window, so around eight of the ~14 labels on screen belong
                    // to hours that have just arrived or just left. Flipping `visible`
                    // made those eight blink in and out at the moment the slide started;
                    // fading them dissolves one set into the other while the curve
                    // travels. The 12- and 24-hour views flip nothing at their default
                    // steps, so this costs them nothing.
                    Repeater {
                        id: tempLabelRep
                        model: simple.nPts
                        delegate: Label {
                            Accessible.ignored: true
                            required property int index
                            readonly property bool labelled: simple.showTempLabel(simple.labelBase + index)
                            opacity: labelled ? 1 : 0
                            visible: opacity > 0 && simple.hoverClashes.nums[index] !== true
                            Behavior on opacity { NumberAnimation { duration: simple.lblFadeDur; easing.type: Easing.InOutQuad } }
                            // Stay dormant while both unlabelled and fully faded out so hidden
                            // columns unsubscribe from lblTemps and skip text shaping & x layout.
                            readonly property bool active: labelled || visible
                            // tempStr prints a whole degree, so bind the text to the
                            // rounded value: it is recomputed every frame either way,
                            // but only signals a change when the digit actually turns —
                            // which is when the text needs building again.
                            readonly property real degree: active ? simple.printed(simple.lblTemps[index]) : 0
                            // inside the plot even where a reading is wider than the
                            // "-10°" edgeInset was measured from
                            readonly property real settledY: visible ? simple.curTempY(index) : 0
                            x: active ? Math.max(0, Math.min(simple.plotW - width, simple.xAt(index) - width / 2)) : 0
                            y: visible ? (simple.revealY(settledY) - height - Kirigami.Units.smallSpacing) : 0
                            text: (active && weatherRoot) ? weatherRoot.graphReadingStr(simple.reading, degree / simple.valueSteps) : ""
                            font.bold: true
                            font.pixelSize: weatherRoot ? weatherRoot.simpleGraphTempFontSize : 13
                            color: Kirigami.Theme.textColor
                        }
                    }
                    // …and the hovered hour's, where it has none there (hoverNumberHour)
                    Label {
                        id: hoverLabel
                        Accessible.ignored: true   // (for the pointer; a screen reader has the graph's own name)
                        readonly property int g: simple.hoverNumberHour
                        visible: g >= 0
                        x: visible ? Math.max(0, Math.min(simple.plotW - width, simple.hourX(g) - width / 2)) : 0
                        y: visible ? simple.colYAtX(simple.hourX(g), 0) - height - Kirigami.Units.smallSpacing : 0
                        text: visible && weatherRoot ? weatherRoot.graphReadingStr(simple.reading, simple.printed(simple.hourValues[g]) / simple.valueSteps) : ""
                        font.bold: true
                        font.pixelSize: weatherRoot ? weatherRoot.simpleGraphTempFontSize : 13
                        color: Kirigami.Theme.textColor
                    }
                    // the strongest gust of each day, over the gusts' edge (gustPeaks):
                    // per column, as the labels above
                    Repeater {
                        id: gustRep
                        model: simple.reading === "wind" ? simple.nPts : 0
                        delegate: Label {
                            Accessible.ignored: true
                            required property int index
                            readonly property int nearG: simple.labelBase + index
                            readonly property bool planned: simple.gustPeaks[nearG] === true
                            readonly property real gust: index < simple.curGusts.length ? simple.curGusts[index] : 0
                            readonly property real settledTop: visible || planned
                                ? Math.max(0, simple.tempY(gust) - height - 2) : 0
                            opacity: planned && simple.gustClashes[index] !== true ? 0.8 : 0
                            visible: opacity > 0 && simple.hoverClashes.gusts[index] !== true
                            Behavior on opacity { NumberAnimation { duration: simple.lblFadeDur; easing.type: Easing.InOutQuad } }
                            x: Math.max(0, Math.min(simple.plotW - width, simple.xAt(index) - width / 2))
                            y: simple.revealY(settledTop + height) - height
                            // as the gusts are printed everywhere ("11 km/h (G24)")
                            text: "G" + Math.round(index < simple.lblGusts.length ? simple.lblGusts[index] : gust)
                            font.pixelSize: weatherRoot ? weatherRoot.simpleGraphTempFontSize : 13
                            color: Kirigami.Theme.textColor
                        }
                    }
                    // precip-% + snow readouts at FIXED curve columns, like the temp
                    // value labels above: each rides curPrecipY/curTempY and its VALUE
                    // MORPHS live as you scroll/day-morph (curPrecip/curSnow interpolate),
                    // so the number animates in place. Visibility is a STABLE threshold
                    // (chance ≥ pctLabelMin / snowShows), not a moving-peak test —
                    // a column keeps its label while precip/snow is present there and
                    // only fades at the edges of a wet/snowy stretch, instead of blinking
                    // as a peak slides across columns. Top→bottom: snow, rain
                    // amount, chance (snow and rain amount are mutually exclusive).
                    Repeater {
                        id: roRep
                        model: simple.nPts
                        onCountChanged: simple._scheduleClashCheck()
                        delegate: Column {
                            id: roGroup
                            required property int  index
                            opacity: simple.hoverClashes.readouts[index] === true ? 0 : 1
                            // Stay dormant on unplanned, fully faded-out columns so they
                            // unsubscribe from per-frame curve arrays and skip string
                            // formatting, text shaping and layout while scrolling.
                            readonly property bool active: planned || visible
                            readonly property real pVal: active && index < simple.curPrecip.length ? simple.curPrecip[index] : 0
                            // printed rounded, so bind the label to the rounded value
                            readonly property int  pInt: Math.round(pVal)
                            readonly property bool chanceOn: active && index < simple.curChanceOn.length && simple.curChanceOn[index] === 1
                            readonly property real sVal: active && index < simple.curSnow.length   ? simple.curSnow[index]   : 0
                            // The hour this column shows (the nearest one mid-scroll, the
                            // nearer snapshot mid-morph), and whether the readout plan
                            // labels it.
                            readonly property int nearG: simple.morphing
                                ? (!simple.morphPastHalf ? simple.morphFromBase : simple.morphToBase) + index
                                : (!simple.nearCeil ? simple.hourFloor : simple.hourCeil) + index
                            readonly property bool planned: simple.readoutShownAt(nearG)
                            // Left out where it would still land on a temperature label or a
                            // marker, at a large Precipitation font, or too close to a wetter
                            // readout that is still shown (the plan keeps them clear in
                            // another window, not always in this one): tested at its settled
                            // box, for planned hours only (simple.readoutClashes).
                            readonly property bool clash: planned && simple.readoutClashes[index] === true
                            readonly property real keep: clash ? 0 : 1
                            // Precip % shows on EVERY hour above the threshold, including
                            // repeated flat runs (a steady 90% stretch is labelled every
                            // hour, not just at its start). It ALSO shows whenever this
                            // hour has an amount label (amtOn) — even below the threshold —
                            // so a shown amount always carries its chance alongside it.
                            // Snow shows on EVERY snowy hour too — a repeated amount
                            // is fresh accumulation (½in + ½in = 1in), not a repeat.
                            readonly property string sText:  (active && simple.snowShows(sVal, aVal)) ? weatherRoot.snowfallStr(sVal, true, aVal) : ""
                            // % visibility is a DETERMINISTIC function of the hour(s) this column
                            // represents — chance ≥ pctLabelMin OR a real amount — with NO sticky
                            // history. (The old hysteresis bled a wet hour's "on" onto dry
                            // neighbours: the fixed delegate slots get reused across hours while
                            // scrolling, so the same hour showed or hid depending on scroll path.)
                            // Mid-slide a column morphs between two hours, so OR both endpoints —
                            // a wet hour stays labelled across its one-hour transition and the
                            // label clears only once BOTH neighbours are dry. Settled (lo == hi)
                            // it reduces to the one real hour, so a given hour always reads the same.
                            function _onAt(arr, i) {
                                var s = i < arr.length ? arr[i] : null;
                                if (!s) return false;
                                // no chance published for this hour → nothing to print, even
                                // with an amount (that used to come out as "0%")
                                if (!weatherRoot || !weatherRoot.hasPrecipChance(s)) return false;
                                if (s.precip >= simple.pctLabelMin) return true;
                                return weatherRoot && weatherRoot.hasPrecipAmt(simple.precipMm(s));
                            }
                            readonly property bool pctOn: {
                                // Visibility tracks the NEAREST real hour to this slot, not an OR
                                // of both endpoints. OR kept a label lit over the gap between a wet
                                // and a dry hour, so a dry slot briefly showed a number mid-scroll
                                // then cleared on settle. Nearest flips once at the midpoint: the
                                // label travels with a wet hour and clears as a dry one becomes
                                // nearest. Settled (curFrac 0) it's the slot's own real hour.
                                if (!planned) return false;
                                if (simple.morphing)   // day-pill / fling: nearest morph snapshot
                                    return (!simple.morphPastHalf ? _pctOnAt(simple.morphFromP, simple.morphFromA, simple.morphFromC, index)
                                                                   : _pctOnAt(simple.morphToP,   simple.morphToA,   simple.morphToC,   index)) === 1;
                                return _onAt(!simple.nearCeil ? simple.loSamples : simple.hiSamples, index);
                            }
                            // Is the % label on for snapshot column i? — same rule as the
                            // settled state: chance over threshold, OR a real amount this hour.
                            function _pctOnAt(pArr, aArr, cArr, i) {
                                if (!(i < cArr.length && cArr[i])) return 0;   // no chance → no %
                                var p = i < pArr.length ? pArr[i] : 0;
                                if (p >= simple.pctLabelMin) return 1;
                                var a = i < aArr.length ? aArr[i] : 0;
                                return (weatherRoot && weatherRoot.hasPrecipAmt(a)) ? 1 : 0;
                            }
                            // Morph-tracked fade ONLY for a day-pill cross-fade (morphAnim): the
                            // % fades across the whole morph from its source-day to target-day
                            // visibility, so it finishes as the curve lands. A FLICK/wheel also
                            // drives dayMorphT but PANS the window, so a screen column maps to
                            // unrelated hours start vs end — there (and on scroll/settle) the
                            // plain on-flag + Behavior fade is correct.
                            readonly property real pctOpacity: {
                                if (!simple.showPrecipPct) return 0;   // hidden by the readout setting
                                if (morphAnim.running) {
                                    var fromOn = _pctOnAt(simple.morphFromP, simple.morphFromA, simple.morphFromC, index)
                                                 * (simple.readoutShownAt(simple.morphFromBase + index) ? 1 : 0);
                                    var toOn   = _pctOnAt(simple.morphToP,   simple.morphToA,   simple.morphToC,   index)
                                                 * (simple.readoutShownAt(simple.morphToBase + index) ? 1 : 0);
                                    return (fromOn + (toOn - fromOn) * simple.dayMorphT) * keep;
                                }
                                return pctOn ? keep : 0;
                            }
                            // Snow/amount visibility uses the NEAREST real hour (same rule as the
                            // chance %, see pctOn), so all three readout parts appear/clear together
                            // as you scroll instead of each flipping on its own interpolated
                            // threshold. The shown VALUE still morphs (sText/aText); only the
                            // show/hide point is unified.
                            function _nearSnow() {
                                if (simple.morphing) {
                                    var a = !simple.morphPastHalf ? simple.morphFromS : simple.morphToS;
                                    return index < a.length ? a[index] : 0;
                                }
                                var arr = !simple.nearCeil ? simple.loSamples : simple.hiSamples;
                                return index < arr.length ? simple.snowCm(arr[index]) : 0;
                            }
                            function _nearAmt() {
                                if (simple.morphing) {
                                    var a = !simple.morphPastHalf ? simple.morphFromA : simple.morphToA;
                                    return index < a.length ? a[index] : 0;
                                }
                                var arr = !simple.nearCeil ? simple.loSamples : simple.hiSamples;
                                return index < arr.length ? simple.precipMm(arr[index]) : 0;
                            }
                            readonly property bool   snowOn: planned && simple.snowShows(_nearSnow(), _nearAmt())
                            // Snow fades ACROSS a day-pill cross-fade (morphAnim) like the %,
                            // rather than popping at its snowShows threshold partway through the
                            // morph. Scroll/settle keep the on-flag + Behavior fade.
                            readonly property real snowOpacity: {
                                if (!simple.showPrecipAmt) return 0;   // hidden by the readout setting
                                if (morphAnim.running) {
                                    var f = _snowOnAt(simple.morphFromS, simple.morphFromA, index)
                                            && simple.readoutShownAt(simple.morphFromBase + index) ? 1 : 0;
                                    var t = _snowOnAt(simple.morphToS,   simple.morphToA,   index)
                                            && simple.readoutShownAt(simple.morphToBase + index) ? 1 : 0;
                                    return (f + (t - f) * simple.dayMorphT) * keep;
                                }
                                return snowOn ? keep : 0;
                            }
                            // Liquid precip AMOUNT, shown on every wet hour like snow
                            // (each hour's rain is fresh, not a repeat). Gated on the
                            // FORMATTED value so a trace that rounds to "0.00 in" is
                            // hidden, and suppressed while it's snowing — the snow row
                            // above already carries that hour's accumulation.
                            readonly property real   aVal:   active && index < simple.curPrecipAmt.length ? simple.curPrecipAmt[index] : 0
                            // aVal morphs every frame of a scroll; aQ is the same number
                            // rounded to what actually gets printed, so the formatting
                            // below runs when the text changes rather than every frame.
                            readonly property real   aQ:     (active && weatherRoot) ? weatherRoot.precipAmtQ(aVal) : 0
                            readonly property string aText:  (active && weatherRoot) ? weatherRoot.precipAmtStr(aQ) : ""
                            // (the snow check reads the amount itself, not snowOn, which the
                            // readout plan can switch off for an hour it doesn't label)
                            readonly property bool   amtOn:  planned && !simple.snowShows(_nearSnow(), _nearAmt()) && weatherRoot
                                                             && weatherRoot.hasPrecipAmt(_nearAmt())
                            // Does snow own the slot at snapshot column i?
                            function _snowOnAt(sArr, aArr, i) {
                                return simple.snowShows(i < sArr.length ? sArr[i] : 0,
                                                        i < aArr.length ? aArr[i] : 0);
                            }
                            // Amount fades across a day-pill morph like the % and snow. On at a
                            // snapshot column = a real amount AND not snowing there (snow's label
                            // carries that hour instead). Scroll/settle keep the Behavior fade.
                            function _amtOnAt(sArr, aArr, i) {
                                if (_snowOnAt(sArr, aArr, i)) return 0;   // snowing → snow owns the slot
                                var a = i < aArr.length ? aArr[i] : 0;
                                return (weatherRoot && weatherRoot.hasPrecipAmt(a)) ? 1 : 0;
                            }
                            readonly property real amtOpacity: {
                                if (!simple.showPrecipAmt) return 0;   // hidden by the readout setting
                                if (morphAnim.running) {
                                    var f = _amtOnAt(simple.morphFromS, simple.morphFromA, index)
                                            * (simple.readoutShownAt(simple.morphFromBase + index) ? 1 : 0);
                                    var t = _amtOnAt(simple.morphToS,   simple.morphToA,   index)
                                            * (simple.readoutShownAt(simple.morphToBase + index) ? 1 : 0);
                                    return (f + (t - f) * simple.dayMorphT) * 0.9 * keep;
                                }
                                return amtOn ? 0.9 * keep : 0;
                            }
                            // each readout fades itself (below) so a value crossing its
                            // threshold while scrolling animates in/out instead of popping.
                            // BUT sText/aText blank EXACTLY when snowOn/amtOn flip false,
                            // so the fade-OUT would have an empty string to fade (= an
                            // instant vanish, not a fade). Latch the last non-empty text in
                            // sShown/aShown so the label keeps something visible while it
                            // fades out, then catches the new value on the way back in. (The
                            // chance label needs no latch — its "NN%" text is always set.)
                            property string sShown: ""
                            property string aShown: ""
                            onSTextChanged: if (sText.length > 0) sShown = sText
                            onATextChanged: if (aText.length > 0) aShown = aText
                            spacing: 1
                            // Skip positioning & scene-graph work on dry/thinned columns while
                            // staying visible across both fade-in start and fade-out completion.
                            visible: snowOpacity > 0 || amtOpacity > 0 || pctOpacity > 0
                                     || snowLbl.opacity > 0 || amtLbl.opacity > 0 || pctLbl.opacity > 0
                            // Active visible text width for _updateReadoutClashes() — ignores
                            // invisible latched sShown/aShown strings from earlier hours.
                            function visWidth() {
                                var topW = (simple.showPrecipAmt && (snowOn || amtOn))
                                         ? Math.max(snowOn ? snowLbl.implicitWidth : 0,
                                                    amtOn  ? amtLbl.implicitWidth  : 0) : 0;
                                var botW = (simple.showPrecipPct && pctOn) ? pctLbl.implicitWidth : 0;
                                return Math.max(topW, botW);
                            }
                            // The group's height from the rows it stacks (the Column's 1 px
                            // spacing stays even when the slot is 0 px tall), not from `height`:
                            // _updateReadoutClashes() can run before the Column is laid out,
                            // while that is still 0, and nothing runs it again when it then
                            // changes. Read as 0, a one-row readout riding over its temperature
                            // label was tested on top of that label and left out for good — a
                            // snow or rain amount seen with the chance on, gone with it off.
                            function stackHeight() {
                                return (simple.showPrecipAmt ? simple.readoutRowH : 0) + 1
                                     + (simple.showPrecipPct && chanceOn ? simple.readoutRowH : 0);
                            }
                            // [x, y, width, height] of the lines it shows, settled; null for
                            // none. Worked out here, as settledTop is 0 until it is seen.
                            function visBox() {
                                var top = simple.showPrecipAmt && (snowOn || amtOn), bottom = simple.showPrecipPct && pctOn;
                                if (!top && !bottom) return null;
                                var w = visWidth(), rowH = simple.readoutRowH;
                                var y0 = Math.max(0, simple.readoutTopFor(simple.curTempY(index), simple.curPrecipY(index), stackHeight()));
                                return [x + (width - w) / 2, y0 + (top || !simple.showPrecipAmt ? 0 : rowH + spacing),
                                        w, (top ? rowH : 0) + (bottom ? rowH : 0)];
                            }
                            readonly property real settledTop: visible
                                ? Math.max(0, simple.readoutTopFor(simple.curTempY(index),
                                                                   simple.curPrecipY(index), height)) : 0
                            x: active ? Math.max(0, Math.min(simple.plotW - width, simple.xAt(index) - width / 2)) : 0
                            y: visible ? Math.max(0, simple.revealY(settledTop + height) - height) : 0
                            // Snow + rain-amount share ONE fixed-height slot above the
                            // chance. They're mutually exclusive, so one cross-fades into
                            // the other IN PLACE; and because the slot's height is FIXED
                            // (never collapses), toggling either never reflows the group —
                            // it's a pure opacity fade, no vertical "slide". An empty slot
                            // is just transparent space over the graph (invisible), and the
                            // group is at most 2 lines (slot + chance), same as before.
                            Item {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.max(snowLbl.implicitWidth, amtLbl.implicitWidth)
                                height: simple.showPrecipAmt ? simple.readoutRowH : 0
                                Label {
                                    Accessible.ignored: true
                                    id: snowLbl
                                    anchors.centerIn: parent
                                    opacity: roGroup.snowOpacity
                                    visible: opacity > 0
                                    // disabled during a day-pill morph: snowOpacity rides
                                    // dayMorphT directly, so the Behavior would fight it.
                                    Behavior on opacity { enabled: !morphAnim.running; NumberAnimation { duration: roGroup.snowOn ? simple.readoutFadeDur : simple.readoutFadeOutDur; easing.type: Easing.InOutQuad } }
                                    text: roGroup.sShown
                                    color: simple.snowLabelColor
                                    font.bold: true
                                    font.pixelSize: simple.graphReadoutFontSize
                                }
                                // amount is a finer, lighter detail so the % stays prominent
                                Label {
                                    Accessible.ignored: true
                                    id: amtLbl
                                    anchors.centerIn: parent
                                    opacity: roGroup.amtOpacity   // 0.9 = its lighter "detail" base
                                    visible: opacity > 0
                                    Behavior on opacity { enabled: !morphAnim.running; NumberAnimation { duration: roGroup.amtOn ? simple.readoutFadeDur : simple.readoutFadeOutDur; easing.type: Easing.InOutQuad } }
                                    text: roGroup.aShown
                                    color: simple.colorPrecip ? simple.precipColor : Kirigami.Theme.textColor
                                    font.pixelSize: Math.round(simple.graphReadoutFontSize * 0.85)
                                }
                            }
                            // chance % — the bottom readout row. Collapses to nothing for an
                            // hour with no published chance, so the amount above sits where
                            // the % would have been rather than over an empty row. Chance
                            // availability doesn't change while scrolling a single provider's
                            // data, so this never reflows mid-gesture.
                            Item {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: pctLbl.implicitWidth
                                height: (roGroup.chanceOn && simple.showPrecipPct) ? simple.readoutRowH : 0
                                Label {
                                    Accessible.ignored: true
                                    id: pctLbl
                                    anchors.centerIn: parent
                                    opacity: roGroup.pctOpacity
                                    visible: opacity > 0
                                    // disabled only during a day-pill morph: morphAnim drives
                                    // pctOpacity frame-by-frame, so the Behavior would fight it.
                                    // Enabled for flick/scroll/settle so those still fade normally.
                                    Behavior on opacity { enabled: !morphAnim.running; NumberAnimation { duration: roGroup.pctOn ? simple.readoutFadeDur : simple.readoutFadeOutDur; easing.type: Easing.InOutQuad } }
                                    text: roGroup.active ? (roGroup.pInt + "%") : ""
                                    color: simple.colorPrecip ? simple.precipColor : Kirigami.Theme.textColor
                                    font.pixelSize: simple.graphReadoutFontSize
                                }
                            }
                        }
                    }
                    // New-day markers: moon + date over a dashed line down to the
                    // floor, at any fixed column whose hour is 00:00 (it snaps column
                    // to column as you scroll, in keeping with the reshape-in-place
                    // columns).
                    Repeater {
                        id: dayMarkerRep
                        model: simple.allDayStarts
                        delegate: Item {
                            id: dayMarker
                            required property var modelData        // the midnight's global sample index
                            readonly property int g: modelData
                            readonly property var sample: (g >= 0 && g < simple.samples.length) ? simple.samples[g] : null
                            readonly property real lineX: simple.hourX(g)
                            // day-representative forecast entry (matches the Card day
                            // tab), keyed by the marker's date rather than the 00:00 code
                            readonly property var dayEntry: (weatherRoot && sample)
                                ? weatherRoot.dailyData[weatherRoot.dayIndexForDate(sample.date)] : null
                            // A midnight outside the window has no marker at rest: the
                            // day after the last hour was cut in half at the edge.
                            opacity: simple.windowFade(g, 1)
                            visible: sample !== null && opacity > 0
                                     && lineX > -width && lineX < plot.width + width
                            width: markerRow.width
                            height: markerRow.height
                            // centred on the line, but never cut off by a plot edge
                            // while the line is on screen (see dayMarkerX)
                            x: visible ? simple.dayMarkerX(lineX, width) : 0
                            readonly property real settledCy: visible ? simple.markerCurveY(g, lineX) : 0
                            readonly property real settledLift: visible ? simple.markerLift(g, x + width / 2 - lineX, settledCy) : 0
                            y: {
                                if (!visible) return 0;
                                var tLabelH = (weatherRoot ? weatherRoot.simpleGraphTempFontSize : 13) * 1.4;
                                return Math.max(0, simple.revealY(settledCy) - tLabelH - height - settledLift);
                            }
                            Row {
                                id: markerRow
                                spacing: Kirigami.Units.smallSpacing
                                Kirigami.Icon {
                                    // new-day marker icon — a touch larger than the row text, and
                                    // scaled with the day label's font so the two stay in proportion
                                    width: weatherRoot ? Math.round(weatherRoot.simpleDayMarkerFontSize * 2.25) : 27
                                    height: width
                                    roundToIconSize: false   // render at the exact size; don't snap to 22/32
                                    anchors.verticalCenter: parent.verticalCenter
                                    // in the pack's colours, or without them its one-colour
                                    // icon (Meteocons' monochrome, conditionIconMono) in the
                                    // theme's text colour (Appearance → Graph → Day markers);
                                    // the monochrome pack is drawn in the text colour either way
                                    readonly property bool colored: weatherRoot ? weatherRoot.dayMarkerIconColored : true
                                    isMask: weatherRoot ? (weatherRoot.iconPackIsMask || !colored) : false
                                    color: Kirigami.Theme.textColor
                                    source: (weatherRoot && dayMarker.dayEntry)
                                            ? (colored ? weatherRoot.conditionIcon(dayMarker.dayEntry.code, 1)
                                                       : weatherRoot.conditionIconMono(dayMarker.dayEntry.code, 1))
                                            : "weather-clear-night"
                                }
                                // the weekday, and under it the day and month in the
                                // system's date format, a step smaller and dimmed (or the
                                // weekday alone); the two centred on each other, as on
                                // the day buttons and the Daily forecast's tabs
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: -simple.dayMarkerDatePull
                                    Label {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        Accessible.ignored: true
                                        text: (weatherRoot && dayMarker.sample) ? weatherRoot.weekdayText(dayMarker.sample.date) : ""
                                        font.bold: true
                                        opacity: 0.8
                                        font.pixelSize: weatherRoot ? weatherRoot.simpleDayMarkerFontSize : 12
                                    }
                                    Label {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        visible: simple.dayMarkerShowsDate
                                        Accessible.ignored: true
                                        text: (weatherRoot && dayMarker.sample) ? weatherRoot.monthDayText(dayMarker.sample.date) : ""
                                        font.pixelSize: simple.dayMarkerDateFontPx
                                        opacity: 0.55
                                    }
                                }
                            }
                            // The dashed line, from the marker's own bottom edge down to
                            // the floor of the graph. Plain rectangles, not a Canvas: a
                            // Canvas spanning the plot has to re-rasterise on the CPU
                            // every frame the curve moves under it, while these are
                            // scene-graph nodes the renderer only translates. Being part
                            // of the marker also means the line cannot drift from it —
                            // they share one y instead of recomputing the same lift twice.
                            // It stays on the midnight itself when an edge holds the
                            // marker off-centre, so it can hang from anywhere under it.
                            Item {
                                x: Math.round(dayMarker.lineX - dayMarker.x)
                                y: dayMarker.height
                                width: 1
                                height: Math.max(0, plot.height - dayMarker.y - dayMarker.height)
                                clip: true   // the dash run is cut to length here
                                Column {
                                    spacing: simple.dayLineGap
                                    Repeater {
                                        // Built only while the marker shows: there's a
                                        // marker for every midnight of the forecast, and
                                        // ~40 dashes each for all of them slowed every
                                        // forecast switch or refresh by up to ~90 ms.
                                        model: dayMarker.visible ? simple.dayLineDashes : 0
                                        delegate: Rectangle {
                                            width: 1
                                            height: simple.dayLineDash
                                            color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                                                           Kirigami.Theme.textColor.b, 0.45)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    // sunrise / sunset glyph + time, pinned above the temp label at the
                    // curve x where the line picks up its warm bloom (same xAtTime
                    // mapping, so glyph and bloom stay aligned through scroll/morph).
                    // High z keeps the whole marker ABOVE every other graph label
                    // (temp numbers, precip %/amount) when columns crowd together.
                    Repeater {
                        id: sunMarkerRep
                        model: simple.sunMarkerModel
                        delegate: Column {
                            required property var modelData
                            required property int index
                            // (its two parts hidden, not itself: the clash pass reads `visible`)
                            readonly property bool aside: simple.hoverClashes.suns[index] === true
                            readonly property real mx: simple.xAtTime(modelData.ms)
                            readonly property real sz: Math.round(simple.sunMarkerFontPx * 3.1)
                            z: 50
                            spacing: -Math.round(sz * 0.22)   // pull the time up under the icon's empty bottom margin
                            // Outside the window only as long as a quarter hour: a sun
                            // event falls between hours, so a longer fade would leave one
                            // just past the last hour half drawn at rest.
                            opacity: isNaN(mx) ? 0 : simple.windowFade((modelData.ms - simple.sampleT0Ms) / simple.sampleStepMs, 0.25)
                            visible: opacity > 0 && mx > -sz && mx < plot.width + sz
                            x: visible ? Math.max(0, Math.min(simple.plotW - width, mx - width / 2)) : 0
                            // above the temp number when there's headroom; when the curve
                            // rides high (no room for the icon+time+readout stack) drop
                            // BELOW the line, where nothing else is drawn. Instead of
                            // SKIPPING between the two, animate the flip: belowF eases 0↔1
                            // and y lerps between the above/below anchors. Both anchors
                            // track the live curve, so only the FLIP animates — continuous
                            // curve-tracking stays lag-free (belowF holds at 0 or 1).
                            readonly property real markGap: simple.sunMarkGap
                            readonly property real cyV: visible ? simple.curveYAtX(mx) : 0
                            readonly property real aboveY: visible ? (cyV
                                - ((weatherRoot ? weatherRoot.simpleGraphTempFontSize : 13) * 1.4)
                                - height - markGap - simple.sunMarkerLift(mx, height, cyV)) : 0
                            readonly property real belowY: visible ? (cyV + markGap) : 0
                            readonly property bool wantBelow: visible && aboveY < 2
                            property real belowF: wantBelow ? 1 : 0
                            onBelowFChanged: simple._scheduleClashCheck()
                            Behavior on belowF { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
                            readonly property real settledY: aboveY + (belowY - aboveY) * belowF
                            y: visible ? Math.max(0, Math.min(simple.plotH - height,
                                                              simple.revealY(cyV) + (settledY - cyV))) : 0
                            // sunrise / sunset, the Element icon pack's with the graph's "Use
                            // colored day markers" (Appearance → Graph), else Meteocons'
                            // monochrome in the text colour (ReadingImage)
                            ReadingImage {
                                anchors.horizontalCenter: parent.horizontalCenter
                                opacity: parent.aside ? 0 : 1
                                width: parent.sz; height: parent.sz
                                weatherRoot: simple.weatherRoot
                                name: parent.modelData.rise ? "sunrise" : "sunset"
                                colored: weatherRoot ? weatherRoot.dayMarkerIconColored : true
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                opacity: parent.aside ? 0 : 1
                                text: weatherRoot ? simple.sunTimeLabel(parent.modelData.ms) : ""
                                Accessible.name: weatherRoot ? weatherRoot.spokenTime(parent.modelData.rise ? "sunrise" : "sunset", text) : ""
                                // each time matches its own glyph: sunrise the icon's gold, sunset
                                // sunGold — or, with the day markers' colours off, the theme's
                                // text colour like the monochrome icon above it
                                color: !(weatherRoot && weatherRoot.dayMarkerIconColored) ? Kirigami.Theme.textColor
                                       : (parent.modelData.rise ? simple.sunRiseColor : simple.sunGold)
                                font.bold: true
                                font.pixelSize: simple.sunMarkerFontPx
                            }
                        }
                    }
                }

                // small gap between the graph and the icon row (the icon + time
                // rows below sit just under the graph)
                Item { width: 1; height: Kirigami.Units.gridUnit * 0.1 }

                // ── hour icons ──
                Item {
                    width: gcol.width
                    height: simple.iconRowH
                    clip: true
                    // A sliding pool of icons — stable delegates that pan via
                    // hourX and recycle their hour once per window shift.
                    Repeater {
                        model: simple.filmCount
                        delegate: Item {
                            id: hrIconC
                            required property int index
                            readonly property int g: simple.filmG(index)
                            readonly property var modelData: (g >= 0 && g < simple.samples.length) ? simple.samples[g] : null
                            readonly property real cx: simple.hourX(g)
                            // Only labelled hours get an icon — at day width the curve
                            // has 24 points and 24 icons would overlap into a smear.
                            // gone outside the window, its edge room included (windowFade)
                            opacity: simple.windowFade(g, 1)
                            visible: shown && opacity > 0 && cx > -width && cx < gcol.width + width
                            width: weatherRoot ? weatherRoot.simpleHourlyIconSize : 24
                            height: width
                            x: cx - width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            // the pool only holds labelled hours now (see filmBase), so this
                            // is just "is there a sample here"
                            readonly property bool shown: modelData !== null
                            Accessible.role: Accessible.StaticText
                            Accessible.name: {
                                if (!visible || !modelData || simple.graphMoving || !weatherRoot) return "";
                                var said = weatherRoot.spokenHour(modelData, false), v = simple.hourValues[g];
                                return simple.reading === "temp" || simple.reading === "wind" || isNaN(v) ? said
                                    : said + ", " + weatherRoot.graphReadingName(simple.reading) + " " + simple.spokenValue(v);
                            }
                            ConditionIcon {
                                anchors.fill: parent
                                weatherRoot: simple.weatherRoot
                                // probability-aware code: a likely-rain hour shows rain even if the code reads cloudy
                                code: (weatherRoot && hrIconC.modelData)
                                    ? weatherRoot.precipAwareCode(hrIconC.modelData.code, hrIconC.modelData.precip,
                                                                  hrIconC.modelData.precipAmt, hrIconC.modelData.snow,
                                                                  hrIconC.modelData.temp) : -1
                                day: hrIconC.modelData ? hrIconC.modelData.day : 1
                                cloud: hrIconC.modelData ? hrIconC.modelData.cloud : NaN
                                animate: weatherRoot ? weatherRoot.simpleAnimatedIcons : false
                                // These slots are recycled: mid-scroll a slot takes a new hour at
                                // every step. A condition already on screen switches at once (the
                                // animation is shared); one never built waits for the graph to rest.
                                canBuild: simple.iconsLive && !simple.scrolling
                                playing: simple.onScreen && !simple.scrolling
                            }
                        }
                    }
                }

                // ── time axis ──
                Item {
                    width: gcol.width
                    height: simple.timeRowH
                    clip: true
                    // A sliding pool of hour labels that pan with the scroll
                    Repeater {
                        model: simple.filmCount
                        delegate: Label {
                            Accessible.ignored: true
                            required property int index
                            readonly property int g: simple.filmG(index)
                            readonly property var modelData: (g >= 0 && g < simple.samples.length) ? simple.samples[g] : null
                            readonly property real cx: simple.hourX(g)
                            opacity: simple.windowFade(g, 1)   // as the icons above
                            visible: modelData !== null && opacity > 0
                                     && cx > -width && cx < gcol.width + width
                            x: cx - width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData ? new Date(modelData.time).toLocaleTimeString(Qt.locale(), weatherRoot && weatherRoot.use24Hour ? "H:mm" : "h AP") : ""
                            font.pixelSize: weatherRoot ? weatherRoot.simpleHourFontSize : 11
                        }
                    }
                }
            }

            // ── hover scrubbing ──
            // Topmost on purpose, ABOVE the labels. The drag MouseArea underneath
            // used to do this, but hover events go to the frontmost item that wants
            // them and do not fall through — so the moment the pointer crossed an
            // hour, temperature or day label the drag area stopped seeing it, the
            // hovered hour cleared, and the readouts snapped back to the current
            // hour. Sitting on top means nothing in the graph can shadow it.
            //
            // acceptedButtons: NoButton keeps it hover-only: presses, drags and
            // flicks pass straight through to the MouseArea below, so scrolling is
            // untouched.
            MouseArea {
                anchors.fill: parent
                enabled: !simple.dailyOverview
                visible: !simple.dailyOverview
                acceptedButtons: Qt.NoButton
                hoverEnabled: true
                cursorShape: simple.dragging ? Qt.ClosedHandCursor : Qt.ArrowCursor
                onPositionChanged: (m) => { simple.hoverX = m.x; }
                onExited: simple.hoverX = NaN
                onContainsMouseChanged: if (!containsMouse) simple.hoverX = NaN
            }

            // Multi-day High/Low overview (zoom level 3), built lazily on first use.
            Loader {
                id: dailyOverviewLoader
                anchors.fill: parent
                active: simple.dailyOverview || simple._dailyBuilt
                visible: simple.dailyOverview
                onLoaded: simple._dailyBuilt = true
                sourceComponent: Component {
                    DailyOverviewGraph {
                        weatherRoot: simple.weatherRoot
                        graphView: simple
                        selectedDay: simple.selectedDay
                        onHoveredDayChanged: simple.dailyHoveredDay = hoveredDay
                        onDayPicked: (idx) => simple.openDayFromOverview(idx)
                        onDayStepped: (delta) => simple.stepDay(delta)
                    }
                }
            }
        }
    }
}
