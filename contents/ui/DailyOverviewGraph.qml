/*
 * Multi-day overview for the Weather graph (zoom level 3): shows all configured
 * forecast days (3–10) at once with smooth High/Low temperature curves tinted by
 * SimpleView's tempRamp, a translucent temperature-spread ribbon between them, and
 * KlimeWeather's monotone daily precipitation/snow wash along the bottom.
 *
 * Hovering a day updates the header's readouts; clicking a day drills straight into
 * that day in the hourly graph.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import org.kde.kirigami as Kirigami
import "wheel.js" as Wheel

Item {
    id: overview

    property var weatherRoot
    property var graphView
    property int selectedDay: 0
    property int hoveredDay: -1

    signal dayPicked(int dayIndex)
    signal dayStepped(int delta)

    // Days shown: every day in the graph's span (3–10) that the provider supplied.
    readonly property var days: {
        if (!weatherRoot || !weatherRoot.dailyData || !graphView) return [];
        var dd = weatherRoot.dailyData, n = Math.min(graphView.dayCount, dd.length), out = [];
        for (var i = 0; i < n; ++i) out.push(dd[i]);
        return out;
    }
    readonly property int count: days.length
    readonly property int activeDay: hoveredDay >= 0 && hoveredDay < count ? hoveredDay : selectedDay

    readonly property real plotW: Math.max(1, width)
    readonly property real plotH: graphView ? graphView.plotH : Kirigami.Units.gridUnit * 14
    readonly property real iconRowH: graphView ? graphView.iconRowH : 32
    readonly property real timeRowH: graphView ? graphView.timeRowH : 18
    readonly property real reveal: graphView ? graphView.reveal : 1

    readonly property int tempFontPx: weatherRoot ? weatherRoot.simpleGraphTempFontSize : 13
    readonly property int axisFontPx: weatherRoot ? weatherRoot.simpleHourFontSize : 11
    readonly property int readoutFontPx: graphView ? graphView.graphReadoutFontSize : 13
    readonly property int rawIconSz: weatherRoot ? weatherRoot.simpleHourlyIconSize : 24
    readonly property bool showsDate: weatherRoot ? weatherRoot.showDayMarkerDate : true

    // Measure representative edge labels so the first and last day's numbers, icons
    // and weekday labels are never clipped at the sides.
    TextMetrics {
        id: tempMetrics
        font.bold: true
        font.pixelSize: overview.tempFontPx
        text: weatherRoot ? weatherRoot.tempStr(-10) : "-10°"
    }
    TextMetrics {
        id: weekdayMetrics
        font.pixelSize: overview.axisFontPx
        text: (weatherRoot && overview.count > 0) ? weatherRoot.weekdayText(overview.days[0].date) : "Wed"
    }
    TextMetrics {
        id: fullAxisMetrics
        font.pixelSize: overview.axisFontPx
        text: (weatherRoot && overview.count > 0)
            ? weatherRoot.weekdayDateText(overview.days[0].date)
            : "Wed, 30/11"
    }

    readonly property real edgeInset: {
        var n = Math.max(2, count);
        var half = Math.max(rawIconSz, tempMetrics.width, weekdayMetrics.width) / 2 + Kirigami.Units.smallSpacing;
        return Math.max(0, Math.min(plotW / 5, (half - plotW / (2 * n)) * n / (n - 1)));
    }
    readonly property real innerW: Math.max(1, plotW - 2 * edgeInset)
    readonly property real colW: count > 0 ? innerW / count : innerW
    readonly property int iconSz: Math.max(16, Math.min(rawIconSz, Math.floor(colW - 4)))
    // Show "Wed, 02/12" when columns have room, falling back cleanly to "Wed" on dense
    // 8–10 day popups so axis labels never collide.
    readonly property bool axisWithDate: showsDate && (fullAxisMetrics.width + Kirigami.Units.largeSpacing * 1.5 <= colW)

    function xAt(i) { return count > 0 ? edgeInset + (i + 0.5) * colW : plotW / 2; }

    // Daily temperature vertical scale: spans every day's low through high, with the
    // same minimum-span floor SimpleView uses so a steady week doesn't exaggerate a
    // 1° ripple.
    readonly property var tRange: {
        var lo = 1e9, hi = -1e9;
        for (var i = 0; i < days.length; ++i) {
            var d = days[i];
            if (!isNaN(d.lo) && d.lo < lo) lo = d.lo;
            if (!isNaN(d.hi) && d.hi > hi) hi = d.hi;
        }
        if (lo > hi) return [0, 1];
        var minSpan = (weatherRoot && weatherRoot.units === "fahrenheit") ? 4 : 4 / 1.8;
        if (hi - lo < minSpan) { var mid = (lo + hi) / 2; lo = mid - minSpan / 2; hi = mid + minSpan / 2; }
        return [lo, hi];
    }
    readonly property real tmin: tRange[0]
    readonly property real tmax: tRange[1]

    readonly property real topPad: Math.max(Kirigami.Units.gridUnit * 1.6, tempFontPx * 1.6 + Kirigami.Units.smallSpacing)
    readonly property real botPad: Math.max(plotH * 0.16, tempFontPx * 1.6 + Kirigami.Units.smallSpacing * 1.5)
    function tempY(t) {
        if (isNaN(t)) return plotH;
        var y = (tmax === tmin) ? (topPad + plotH - botPad) / 2
                                : topPad + (tmax - t) / (tmax - tmin) * (plotH - botPad - topPad);
        return plotH + (y - plotH) * reveal;
    }

    // Daily precipitation volume in mm-equivalent (snowfall cm >= liquid mm on cold days
    // without double-counting Open-Meteo's already melted snow equivalent). Scaled
    // against at least 10 mm so a 0.5 mm drizzle stays low near the floor while heavy
    // rain or snow rises gracefully.
    function precipMm(d) { return (d && !isNaN(d.precipSum)) ? Math.max(0, d.precipSum) : 0; }
    function snowCm(d)   { return (d && !isNaN(d.snowSum))   ? Math.max(0, d.snowSum)   : 0; }
    function effPrecip(d) { return Math.max(precipMm(d), snowCm(d)); }
    readonly property real precipPeak: {
        var peak = 10;
        for (var i = 0; i < days.length; ++i) {
            var e = effPrecip(days[i]);
            if (e > peak) peak = e;
        }
        return peak;
    }
    function precipY(d) {
        var frac = Math.max(0, Math.min(1, effPrecip(d) / precipPeak));
        var maxFrac = (graphView ? graphView.precipMaxFrac : 0.70) * 0.80;
        return plotH - frac * maxFrac * plotH * reveal;
    }
    // How white to tint a day's precipitation wash: pure rain blue when dry/rain-only,
    // blending toward snow white in proportion to both snow share and snowfall depth.
    function daySnowFrac(d) {
        var sn = snowCm(d);
        if (!(sn > 0)) return 0;
        var eff = Math.max(sn, precipMm(d));
        var share = Math.min(1, sn / Math.max(0.01, eff));
        var depth = 1 - Math.exp(-sn / 1.2);
        return Math.min(1, share * depth);
    }

    function tempNorm(t) {
        if (graphView) return graphView.tempNorm(t);
        var span = Math.max(1, tmax - tmin);
        return (t - tmin) / span;
    }

    function dayIndexAtX(px) {
        if (count <= 0) return -1;
        var idx = Math.floor((px - edgeInset) / colW);
        return Math.max(0, Math.min(count - 1, idx));
    }

    // Readout text for a day's precipitation/snow/chance, respecting precipLabelMode
    // and the user's precipitation unit.
    function dayPrecipLabel(d) {
        if (!d || !weatherRoot || !graphView) return { text: "", isSnow: false, pct: "" };
        var sn = snowCm(d), mm = precipMm(d);
        var amt = "", isSnow = false;
        if (graphView.showPrecipAmt) {
            if (sn >= 0.1) { amt = weatherRoot.snowfallStr(sn, true); isSnow = true; }
            else if (weatherRoot.hasPrecipAmt(mm)) { amt = weatherRoot.precipAmtStr(mm); }
        }
        var pct = "";
        if (graphView.showPrecipPct && !isNaN(d.precipChanceMax)
                && (d.precipChanceMax >= graphView.pctLabelMin || amt.length > 0)) {
            pct = Math.round(d.precipChanceMax) + "%";
        }
        return { text: amt, isSnow: isSnow, pct: pct };
    }

    Column {
        id: col
        width: overview.width
        spacing: Kirigami.Units.smallSpacing

        // ── Plot: Hi/Lo curves, spread band, precip wash & value labels ──
        Item {
            id: plot
            width: col.width
            height: overview.plotH

            Canvas {
                id: dailyChart
                anchors.fill: parent
                renderTarget: Canvas.Image
                renderStrategy: Canvas.Threaded
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                Connections {
                    target: overview
                    function onDaysChanged()        { dailyChart.requestPaint(); }
                    function onRevealChanged()      { dailyChart.requestPaint(); }
                    function onHoveredDayChanged()  { dailyChart.requestPaint(); }
                    function onActiveDayChanged()   { dailyChart.requestPaint(); }
                    function onEdgeInsetChanged()   { dailyChart.requestPaint(); }
                    function onTempFontPxChanged()  { dailyChart.requestPaint(); }
                }
                Connections {
                    target: overview.graphView
                    function onColorModeChanged()   { dailyChart.requestPaint(); }
                    function onPrecipBandAChanged() { dailyChart.requestPaint(); }
                }
                Connections {
                    target: overview.weatherRoot
                    function onUnitsChanged()          { dailyChart.requestPaint(); }
                    function onPrecipImperialChanged() { dailyChart.requestPaint(); }
                }
                readonly property color themeText: Kirigami.Theme.textColor
                onThemeTextChanged: requestPaint()

                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    var ds = overview.days, n = ds.length;
                    if (n === 0 || !overview.graphView) return;
                    var s = overview.graphView;

                    var xs = [], hiY = [], loY = [], py = [], snowFracs = [];
                    for (var i = 0; i < n; ++i) {
                        var d = ds[i];
                        var hi = isNaN(d.hi) ? overview.tmax : d.hi;
                        var lo = isNaN(d.lo) ? hi : d.lo;
                        xs.push(overview.xAt(i));
                        hiY.push(overview.tempY(hi));
                        loY.push(overview.tempY(lo));
                        py.push(overview.precipY(d));
                        snowFracs.push(overview.daySnowFrac(d));
                    }

                    // Extend flat to the plot edges, matching the hourly graph's full-bleed look.
                    var exs  = [0].concat(xs, [width]);
                    var eHiY = [hiY[0]].concat(hiY, [hiY[n - 1]]);
                    var eLoY = [loY[0]].concat(loY, [loY[n - 1]]);
                    var ePy  = [py[0]].concat(py, [py[n - 1]]);
                    var ce = exs.length - 1;
                    var gx0 = xs[0], gx1 = Math.max(gx0 + 1, xs[n - 1]);
                    var tCol = Kirigami.Theme.textColor;

                    // 1. Precipitation wash first so destination-in vertical fade masks ONLY it.
                    var pTopY = Math.min.apply(null, py);
                    var pDry = pTopY >= height - 0.5;
                    var bandOn = !pDry && (!s.colorPrecip || s.precipBandA > 0);
                    var anySnow = false;
                    for (var ps = 0; ps < n && !anySnow; ++ps) anySnow = snowFracs[ps] > 0;

                    var pBandStyle, pLineStyle;
                    if (s.colorPrecip && !anySnow) {
                        pBandStyle = s.precipColorAt(0, 0, false);
                        pLineStyle = s.precipColorAt(0, 0, true);
                    } else if (s.colorPrecip) {
                        var pBand = ctx.createLinearGradient(gx0, 0, gx1, 0);
                        var pLine = ctx.createLinearGradient(gx0, 0, gx1, 0);
                        for (var pk = 0; pk < n; ++pk) {
                            var poff = n === 1 ? 0 : pk / (n - 1);
                            pBand.addColorStop(poff, s.precipColorAt(snowFracs[pk], 0, false));
                            pLine.addColorStop(poff, s.precipColorAt(snowFracs[pk], 0, true));
                        }
                        pBandStyle = pBand;
                        pLineStyle = pLine;
                    } else {
                        pBandStyle = s.rgba(tCol, 0.16);
                        pLineStyle = s.rgba(tCol, 0.5);
                    }

                    if (bandOn) {
                        ctx.beginPath();
                        ctx.moveTo(exs[0], ePy[0]);
                        s.smoothMonotone(ctx, exs, ePy);
                        ctx.lineTo(exs[ce], height);
                        ctx.lineTo(exs[0], height);
                        ctx.closePath();
                        ctx.fillStyle = pBandStyle;
                        ctx.fill();

                        var vFade = ctx.createLinearGradient(0, pTopY, 0, height);
                        var FADE_STOPS = 6;
                        for (var fi = 0; fi <= FADE_STOPS; ++fi) {
                            var ft = fi / FADE_STOPS;
                            var fa = s.precipFadeFloor
                                   + (1 - s.precipFadeFloor) * Math.pow(1 - ft, s.precipFadeExp);
                            vFade.addColorStop(ft, "rgba(0,0,0," + fa.toFixed(3) + ")");
                        }
                        ctx.globalCompositeOperation = "destination-in";
                        ctx.fillStyle = vFade;
                        ctx.fillRect(0, 0, width, height);
                        ctx.globalCompositeOperation = "source-over";
                    }

                    // 2. Temperature ribbon between High and Low curves (behind faded precip).
                    var hiStyle = s.rgba(tCol, 0.88);
                    var loStyle = s.rgba(tCol, 0.55);
                    var midBandStyle = s.rgba(tCol, 0.14);
                    if (s.colorTempLine || s.colorTempBand) {
                        var hiGrad = ctx.createLinearGradient(gx0, 0, gx1, 0);
                        var loGrad = ctx.createLinearGradient(gx0, 0, gx1, 0);
                        var bandGrad = ctx.createLinearGradient(gx0, 0, gx1, 0);
                        for (var tk = 0; tk < n; ++tk) {
                            var toff = n === 1 ? 0 : tk / (n - 1);
                            var hiV = isNaN(ds[tk].hi) ? overview.tmax : ds[tk].hi;
                            var loV = isNaN(ds[tk].lo) ? hiV : ds[tk].lo;
                            hiGrad.addColorStop(toff, s.rampColor(overview.tempNorm(hiV), 1));
                            loGrad.addColorStop(toff, s.rampColor(overview.tempNorm(loV), 0.82));
                            bandGrad.addColorStop(toff, s.rampColor(overview.tempNorm((hiV + loV) / 2), s.bandAlpha * 0.85));
                        }
                        if (s.colorTempLine) { hiStyle = hiGrad; loStyle = loGrad; }
                        if (s.colorTempBand) midBandStyle = bandGrad;
                    }

                    var revXs = exs.slice().reverse();
                    var revLoY = eLoY.slice().reverse();
                    ctx.beginPath();
                    ctx.moveTo(exs[0], eHiY[0]);
                    s.smooth(ctx, exs, eHiY);
                    ctx.lineTo(revXs[0], revLoY[0]);
                    s.smooth(ctx, revXs, revLoY);
                    ctx.closePath();
                    ctx.globalCompositeOperation = "destination-over";
                    ctx.fillStyle = midBandStyle;
                    ctx.fill();

                    // 3. Hovered-day highlight, clipped strictly inside the temperature
                    //    ribbon (between the High and Low curves).
                    var hl = overview.hoveredDay >= 0 && overview.hoveredDay < n ? overview.hoveredDay : -1;
                    if (hl >= 0) {
                        var colL = (hl === 0) ? 0 : (xs[hl] - overview.colW / 2);
                        var colR = (hl === n - 1) ? width : (xs[hl] + overview.colW / 2);
                        var isDark = tCol.hslLightness > 0.5;
                        ctx.save();
                        ctx.clip();
                        ctx.globalCompositeOperation = "source-over";
                        var hlTop = Math.min(hiY[hl], loY[hl]);
                        var hlBot = Math.max(hlTop + 1, Math.max(hiY[hl], loY[hl]));
                        var hlGrad = ctx.createLinearGradient(0, hlTop, 0, hlBot);
                        hlGrad.addColorStop(0, s.rgba(tCol, isDark ? 0.19 : 0.13));
                        hlGrad.addColorStop(1, s.rgba(tCol, isDark ? 0.10 : 0.06));
                        ctx.fillStyle = hlGrad;
                        ctx.fillRect(colL, 0, colR - colL, height);
                        ctx.restore();
                    }
                    ctx.globalCompositeOperation = "source-over";

                    // 4. Precipitation monotone stroke (drawn even when precipBandA === 0, if wet).
                    if (!pDry) {
                        ctx.beginPath();
                        ctx.moveTo(exs[0], ePy[0]);
                        s.smoothMonotone(ctx, exs, ePy);
                        ctx.lineWidth = 2;
                        ctx.strokeStyle = pLineStyle;
                        ctx.stroke();
                    }

                    // 5. Low & High temperature curve strokes on top.
                    ctx.beginPath();
                    ctx.moveTo(exs[0], eLoY[0]);
                    s.smooth(ctx, exs, eLoY);
                    ctx.lineWidth = 1.8;
                    ctx.strokeStyle = loStyle;
                    ctx.stroke();

                    ctx.beginPath();
                    ctx.moveTo(exs[0], eHiY[0]);
                    s.smooth(ctx, exs, eHiY);
                    ctx.lineWidth = s.colorTempLine ? 2.3 : 2.1;
                    ctx.strokeStyle = hiStyle;
                    ctx.stroke();

                    // 6. Hovered-day anchor dots on the High and Low curves.
                    if (hl >= 0) {
                        var hHi = isNaN(ds[hl].hi) ? overview.tmax : ds[hl].hi;
                        var hLo = isNaN(ds[hl].lo) ? hHi : ds[hl].lo;
                        ctx.fillStyle = s.colorTempLine ? s.rampColor(overview.tempNorm(hHi), 1) : s.rgba(tCol, 0.95);
                        ctx.beginPath();
                        ctx.arc(xs[hl], hiY[hl], 3.8, 0, 2 * Math.PI);
                        ctx.fill();

                        ctx.fillStyle = s.colorTempLine ? s.rampColor(overview.tempNorm(hLo), 0.95) : s.rgba(tCol, 0.75);
                        ctx.beginPath();
                        ctx.arc(xs[hl], loY[hl], 3.3, 0, 2 * Math.PI);
                        ctx.fill();
                    }
                }
            }

            // ── High / Low temperature labels & daily precip totals (one per day, max 10) ──
            Repeater {
                model: overview.days
                delegate: Item {
                    id: dayCol
                    required property int index
                    required property var modelData
                    readonly property real cx: overview.xAt(index)
                    readonly property real hiPos: overview.tempY(modelData.hi)
                    readonly property real loPos: overview.tempY(modelData.lo)
                    readonly property real pPos:  overview.precipY(modelData)
                    readonly property bool isHi:  index === overview.activeDay
                    readonly property var  pInfo: overview.dayPrecipLabel(modelData)
                    width: plot.width
                    height: plot.height

                    // High temperature above upper curve
                    Label {
                        id: hiLbl
                        visible: !isNaN(dayCol.modelData.hi)
                        x: Math.max(0, Math.min(plot.width - width, dayCol.cx - width / 2))
                        y: Math.max(0, dayCol.hiPos - height - Kirigami.Units.smallSpacing)
                        text: weatherRoot ? weatherRoot.tempStr(Math.round(dayCol.modelData.hi)) : ""
                        font.bold: true
                        font.pixelSize: overview.tempFontPx
                        color: Kirigami.Theme.textColor
                    }

                    // Low temperature below lower curve
                    Label {
                        id: loLbl
                        visible: !isNaN(dayCol.modelData.lo)
                        x: Math.max(0, Math.min(plot.width - width, dayCol.cx - width / 2))
                        y: Math.min(plot.height - height - 2, dayCol.loPos + Kirigami.Units.smallSpacing)
                        text: weatherRoot ? weatherRoot.tempStr(Math.round(dayCol.modelData.lo)) : ""
                        font.bold: dayCol.isHi
                        font.pixelSize: overview.tempFontPx
                        color: Kirigami.Theme.textColor
                        opacity: dayCol.isHi ? 1.0 : 0.78
                    }

                    // Daily precipitation amount / snow / chance readout riding the precip curve,
                    // tucked clear of the Low label (and only shown when it fits without overlap).
                    Column {
                        id: precipLblCol
                        readonly property bool hasText: dayCol.pInfo.text.length > 0 || dayCol.pInfo.pct.length > 0
                        readonly property real rawY: Math.max(0, Math.min(plot.height - height - 2, dayCol.pPos - height - 4))
                        readonly property bool clearsLow: (rawY >= loLbl.y + loLbl.height + 2)
                                                       || (rawY + height <= loLbl.y - 2)
                        // When a tall precip wave reaches into the temperature band and meets
                        // the Low label, lift above the High label if there's headroom; else hide.
                        readonly property real liftedY: hiLbl.y - height - 2
                        readonly property bool canLift: !clearsLow && liftedY >= 0
                        visible: hasText && (clearsLow || canLift) && width <= overview.colW + 4
                        spacing: 0
                        x: Math.max(0, Math.min(plot.width - width, dayCol.cx - width / 2))
                        y: clearsLow ? rawY : liftedY

                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: dayCol.pInfo.text.length > 0
                            text: dayCol.pInfo.text
                            font.bold: dayCol.pInfo.isSnow
                            font.pixelSize: Math.round(overview.readoutFontPx * (dayCol.pInfo.isSnow ? 0.92 : 0.85))
                            color: !(overview.graphView && overview.graphView.colorPrecip) ? Kirigami.Theme.textColor
                                 : dayCol.pInfo.isSnow
                                   ? (weatherRoot && weatherRoot.lightTheme ? "#0277bd" : overview.graphView.snowLabelColor)
                                   : overview.graphView.precipColor
                        }
                        Label {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: dayCol.pInfo.pct.length > 0 && (!dayCol.pInfo.text.length || overview.colW >= 58)
                            text: dayCol.pInfo.pct
                            font.bold: true
                            font.pixelSize: Math.round(overview.readoutFontPx * 0.88)
                            color: (overview.graphView && overview.graphView.colorPrecip)
                                   ? overview.graphView.precipColor : Kirigami.Theme.textColor
                        }
                    }
                }
            }
        }

        // Small gap matching SimpleView's hourly graph spacing
        Item { width: 1; height: Kirigami.Units.gridUnit * 0.1 }

        // ── Day weather icons ──
        Item {
            width: col.width
            height: overview.iconRowH
            clip: true

            Repeater {
                model: overview.days
                delegate: Item {
                    required property int index
                    required property var modelData
                    readonly property real cx: overview.xAt(index)
                    width: overview.iconSz
                    height: overview.iconSz
                    x: cx - width / 2
                    anchors.verticalCenter: parent.verticalCenter

                    ConditionIcon {
                        anchors.fill: parent
                        weatherRoot: overview.weatherRoot
                        code: modelData.code
                        day: 1
                        animate: weatherRoot ? weatherRoot.simpleAnimatedIcons : false
                        canBuild: overview.graphView ? overview.graphView.iconsLive : false
                        playing: overview.graphView ? overview.graphView.onScreen : false
                    }
                }
            }
        }

        // ── Day axis (short weekday, plus date when columns have room) ──
        Item {
            width: col.width
            height: overview.timeRowH
            clip: true

            Repeater {
                model: overview.days
                delegate: Label {
                    required property int index
                    required property var modelData
                    readonly property bool isActive: index === overview.activeDay
                    x: Math.max(0, Math.min(col.width - width, overview.xAt(index) - width / 2))
                    anchors.verticalCenter: parent.verticalCenter
                    text: !weatherRoot ? ""
                        : overview.axisWithDate
                          ? weatherRoot.weekdayDateText(modelData.date)
                          : weatherRoot.weekdayText(modelData.date)
                    font.pixelSize: overview.axisFontPx
                    font.bold: isActive
                    opacity: isActive ? 1.0 : 0.78
                }
            }
        }
    }

    // ── Interaction: hover scrubbing, click to zoom into a day, wheel to step days ──
    WheelHandler {
        id: dailyWheel
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real acc: 0
        onWheel: (wheel) => {
            wheel.accepted = true;
            var ad = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
            var dir = Wheel.step(dailyWheel, ad);
            if (dir !== 0) overview.dayStepped(dir);
        }
    }
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: (m) => { overview.hoveredDay = overview.dayIndexAtX(m.x); }
        onExited: overview.hoveredDay = -1
        onContainsMouseChanged: if (!containsMouse) overview.hoveredDay = -1
        onClicked: (m) => {
            var idx = overview.dayIndexAtX(m.x);
            if (idx >= 0) overview.dayPicked(idx);
        }
    }
}
