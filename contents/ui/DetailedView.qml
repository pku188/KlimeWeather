/*
 * The Detailed view: the header the other layouts have — without Weather Elements of
 * its own — and under it every element for one hour at once (Appearance → Detailed
 * view → Detailed view Elements), three to a row: the sun, the date and the moon
 * first by default.
 *
 * The mouse wheel anywhere on it moves an hour per notch, down = later, and so do the
 * arrows beside refresh, where the Weather graph has its zoom. The day
 * buttons, in the graph layout's spot, jump to a day: at the "Day starts at" hour
 * (General), today at the current hour. The hour shown is weatherRoot's
 * detailedFocusTime: a click on an hourly card sets it, and it goes back to the current
 * hour when the view is left.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami
import "wheel.js" as Wheel
import "detailedelements.js" as DetailedElements

Item {
    id: dv

    property var weatherRoot

    readonly property int pad: Math.round(Kirigami.Units.gridUnit * 0.85)
    // Top of the header row, in view coordinates (as in the graph layout).
    readonly property int headerY: Math.round(pad * 1.0)
    // False while the popup is closed (see SimpleView).
    readonly property bool onScreen: Window.visibility !== Window.Hidden
    readonly property int fontPx: weatherRoot ? weatherRoot.detailedFontSize : 15
    readonly property int fontWeight: weatherRoot ? weatherRoot.detailedFontWeight : Font.DemiBold
    readonly property int iconSize: Math.round(fontPx * 2.6)
    // between a reading's icon and its text: a few pixels past the spacing, which the
    // wider artwork (the wind's, the cloud's) nearly filled
    readonly property int iconGap: Kirigami.Units.largeSpacing + Math.round(fontPx * 0.3)
    // The rows' widest and the room between them were made for the elements' default
    // 16 px font: a larger one, whose elements are wider and taller, widens and spaces
    // the rows in step, so they keep as much room around them in a popup made larger
    // for it. A smaller one keeps them as they are.
    readonly property real fontScale: Math.max(1, fontPx / 16)

    // ── Coming in ──
    // As the Daily forecast deals its cards, when the view shows, when the popup opens
    // and when the hour changes: the elements rise into place and fade in, in a wave
    // from the top left — each a stagger after the one before it in its row or its
    // column (see DetailedElement.enter). Appearance → Detailed view → Element entrance
    // duration scales the pace, 0 none.
    readonly property real entrancePace: (weatherRoot ? weatherRoot.detailedEntrancePercent : 60) / 100
    readonly property int entranceDuration: Math.round(550 * entrancePace)
    readonly property int entranceStagger: Math.round(80 * entrancePace)
    // Animated icons are built only once the popup is open and the elements' entrance
    // has finished (mirroring FullView and SimpleView): until then the static SVG
    // shows, which looks identical at rest, so neither the first frame nor the wave
    // waits on VectorImage compilation or GPU shader/FBO creation. Re-armed when
    // hidden so a condition change while closed never blocks the next open click
    // either (already-cached icons still attach and play immediately).
    property bool iconsLive: false
    readonly property int _entranceTotalMs: {
        if (entranceDuration <= 0) return 0;
        var maxStep = Math.max(0, rows.length - 1 + 2);
        return maxStep * entranceStagger + entranceDuration;
    }
    Timer {
        id: iconsLiveTimer
        interval: dv._entranceTotalMs + 50
        onTriggered: if (dv.onScreen && dv.visible) dv.iconsLive = true
    }
    function _playEntrance() {
        entrance();
        if (onScreen && !iconsLive) iconsLiveTimer.restart();
    }
    signal entrance()
    Component.onCompleted: {
        _syncMeasuring();
        if (visible) Qt.callLater(dv._playEntrance);
    }
    onOnScreenChanged: {
        if (!onScreen) {
            iconsLiveTimer.stop();
            iconsLive = false;
        } else if (visible && !iconsLive) {
            iconsLiveTimer.restart();
        }
    }
    // shown, it comes in; left, it is back at the current hour for the next time
    onVisibleChanged: {
        _syncMeasuring();
        if (visible) {
            _playEntrance();
        } else {
            iconsLiveTimer.stop();
            iconsLive = false;
            if (weatherRoot) weatherRoot.detailedFocusTime = "";
        }
    }
    Connections {
        target: dv.weatherRoot
        function onExpandedChanged() { if (dv.weatherRoot.expanded && dv.visible) dv._playEntrance(); }
    }

    // ── The hour shown ──
    // Every hour the view can show: its days' forecast, from the current hour on.
    readonly property var hours: {
        if (!weatherRoot) return [];
        var _hourly = weatherRoot.allHourly;   // refreshes with every forecast…
        var _turn = halfHour;                  // …and as the hours turn, between them
        return weatherRoot.timeline(weatherRoot.detailedDays).filter(function (e) { return !e.dayBreak; });
    }
    // the clock to the half hour: the hours shown move on with it (half an hour for
    // the time zones that start their hours then)
    readonly property int halfHour: weatherRoot ? Math.floor(weatherRoot.clockMs / 1800000) : 0
    readonly property int dayCount: weatherRoot ? Math.min(weatherRoot.detailedDays, weatherRoot.dailyData.length) : 0
    // The hour detailedFocusTime names, or the first after it once it has passed; with
    // none named, the current hour.
    readonly property int index: {
        var t = weatherRoot ? weatherRoot.detailedFocusTime : "";
        if (!t || !hours.length) return 0;
        for (var i = 0; i < hours.length; ++i) {
            if (hours[i].time >= t) return i;
            // A stretched hour from a MET Norway 6-hour block (clicked in the graph)
            // falls inside hours[i]'s span rather than starting the next block.
            if (hours[i].spanHours > 1 && i + 1 < hours.length && hours[i + 1].time > t) return i;
        }
        return hours.length - 1;
    }
    readonly property bool isNow: index === 0
    readonly property var sample: hours.length ? hours[index] : (weatherRoot ? weatherRoot.currentHourSample : null)
    // what a screen reader reads out after a key (main.qml speakTimer)
    function spoken(kind) { return weatherRoot ? weatherRoot.spokenHour(sample, true) : ""; }
    readonly property int selectedDay: sample && weatherRoot ? weatherRoot.dayIndexForDate(sample.date) : 0

    // The hour as new Date() reads the forecast's own times (the location's clock) —
    // now, to the minute, for the current hour — and as a true instant (main.qml's
    // clock, which ticks on each minute's turn).
    // Shown, on the minute's clock; hidden (another layout, or the popup closed) on the
    // steady one, so the sun and moon arcs and the moon's rise and set aren't worked
    // out again every minute for nobody to see. Shown again, it is the minute's.
    readonly property bool _live: visible && onScreen
    readonly property real _clockNow: !weatherRoot ? Date.now()
        : _live ? weatherRoot.clockMs : weatherRoot.measureSteady(weatherRoot._clock)
    readonly property var refDate: !weatherRoot ? new Date()
        : isNow || !sample ? weatherRoot.locAt(_clockNow) : new Date(sample.time)
    readonly property real refUtcMs: !weatherRoot ? Date.now()
        : isNow || !sample ? _clockNow
        : _live ? weatherRoot.sampleUtcMs(sample)
        : weatherRoot.measureSteady(function () { return weatherRoot.sampleUtcMs(sample); })

    // an hour before the one shown, and one after it (the hour buttons)
    readonly property bool canHourBack: index > 0
    readonly property bool canHourForward: index < hours.length - 1
    function selectIndex(i) {
        if (!weatherRoot || !hours.length) return;
        i = Math.max(0, Math.min(hours.length - 1, i));
        if (i === index) return;
        weatherRoot.detailedFocusTime = i === 0 ? "" : hours[i].time;
        entrance();   // the new hour comes in as the view does
    }
    // A day opens at the "Day starts at" hour, today at the current hour — or at its
    // first 6-hour block, which that hour would skip (as the card layout's day tabs).
    function dayStartIndex(d) {
        if (!weatherRoot || d <= 0 || d >= weatherRoot.dailyData.length) return 0;
        var date = weatherRoot.dailyData[d].date, first = -1;
        for (var i = 0; i < hours.length; ++i) {
            var h = hours[i];
            if (h.date !== date) continue;
            if (first < 0) first = i;
            if (h.spanHours > 1 || new Date(h.time).getHours() >= weatherRoot.detailDayStartHour) return i;
        }
        return Math.max(0, first);
    }
    function goToDay(d) { selectIndex(dayStartIndex(Math.max(0, Math.min(dayCount - 1, d)))); }
    function stepDay(delta) { goToDay(selectedDay + delta); }
    // Home / 0 in the popup: back to the current hour
    function goNow() { selectIndex(0); }

    // An hour per notch, anywhere on the view but the buttons, which have their own.
    WheelHandler {
        id: hourWheel
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real acc: 0
        onWheel: (wheel) => {
            wheel.accepted = true;
            var ad = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
            var dir = Wheel.step(hourWheel, ad);
            if (dir !== 0) dv.selectIndex(dv.index + dir);
        }
    }

    // ── The elements ──
    readonly property var rows: weatherRoot ? DetailedElements.rows(weatherRoot.detailedElements) : []
    // Each reading's widest text over every hour the view can show — its name and its
    // value — so the columns hold still while the hour changes.
    // In the system font by name, so they change with it (see textWidths).
    FontMetrics { id: labelFont; font.family: Kirigami.Theme.defaultFont.family; font.pixelSize: dv.fontPx }
    FontMetrics { id: valueFont; font.family: Kirigami.Theme.defaultFont.family; font.pixelSize: dv.fontPx; font.weight: dv.fontWeight }
    function _plain(t) {
        return String(t).replace(/<[^>]*>/g, "").replace(/&#160;|&nbsp;/g, " ")
                        .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&");
    }
    // On the steady clock (main.qml's measureSteady): the Date and Moon elements'
    // values read the clock, which made this run again every minute. It reads the
    // fonts too, so a new font measures again: advanceWidth() is a function call,
    // which a binding doesn't watch.
    // While main.qml writes a forecast (applyingWeather) it answers with the widths it
    // has: reading nothing else then, it measures once when the forecast is in, rather
    // than once for each value written.
    // Hidden, it keeps the widths too, and measures again once shown only if something
    // they depend on has changed meanwhile (`stale`: this ran while hidden). It used to
    // read `visible`, so every switch to this layout, and every opening of the System
    // Tray's popup, measured the whole forecast again. `shown` is a plain field for that
    // reason, set by _syncMeasuring; false until the view is complete, so that creating
    // it measures once, with the fonts, rows and dayCount settled, rather than 4×.
    readonly property var textWidths: {
        var _turn = _measureTurn, _fonts = [labelFont.font, valueFont.font];
        if (!_widthsHeld.shown) { _widthsHeld.stale = true; return _widthsHeld.last; }
        if (weatherRoot && weatherRoot.applyingWeather) return _widthsHeld.last;
        var w = weatherRoot ? weatherRoot.measureSteady(_measureTexts) : ({});
        _widthsHeld.last = w;   // a plain object's field: no change signal, no loop
        _widthsHeld.stale = false;
        return w;
    }
    readonly property var _widthsHeld: ({ last: ({}), shown: false, stale: true })
    property int _measureTurn: 0   // a step makes textWidths run again
    function _syncMeasuring() {
        _widthsHeld.shown = visible;
        if (visible && _widthsHeld.stale) ++_measureTurn;
    }
    function _measureTexts() {
        var out = {};
        if (!weatherRoot) return out;
        var days = weatherRoot.dailyData || [];
        var nDays = Math.min(dayCount, days.length);
        var cutoff = nDays > 0 ? days[nDays - 1].date : "";
        var dayOf = {};
        for (var d = 0; d < days.length; ++d) dayOf[days[d].date] = d;
        // Measure over allHourly (bounded by cutoff) instead of dv.hours, which
        // rebuilds on 30-min halfHour ticks: opening the popup after sitting idle
        // then never re-measures the whole forecast on the click frame.
        // Hours already over are skipped as timeline() skips them (allHourly starts
        // at midnight), so no past hour widens a column; locNow() reads Date.now(),
        // which no binding follows, so the clock still doesn't re-run this.
        var all = weatherRoot.allHourly || [];
        var nowMs = weatherRoot.locNow().getTime();
        var span = [];
        for (var k = 0; k < all.length; ++k) {
            var hk = all[k];
            if (cutoff !== "" && hk.date > cutoff) break;
            if (new Date(hk.time).getTime() + (hk.spanHours > 0 ? hk.spanHours : 1) * 3600000 < nowMs) continue;
            span.push(hk);
        }
        for (var r = 0; r < rows.length; ++r) {
            for (var c = 0; c < rows[r].length; ++c) {
                var id = rows[r][c];
                if (id === "sun" || id === "moon" || out[id] !== undefined) continue;
                var w = valueFont.advanceWidth("—"), seen = {};
                var cueW = weatherRoot.metricHasDetail(id) ? (Math.max(10, Math.round(dv.fontPx * 0.78)) + 4) : 0;
                // Daily-only metrics depend on dayIdx/date rather than individual
                // hours, so measure once per day instead of 24× per day.
                if (id === "hiLo" || id === "precipSum" || id === "snowSum"
                        || id === "sunshine" || id === "pollen") {
                    for (var di0 = 0; di0 < nDays; ++di0) {
                        var dayStub = id === "pollen" ? ({ time: days[di0].date + "T12:00", date: days[di0].date }) : null;
                        var dl = weatherRoot.metricLabel(id, di0, dayStub);
                        var dvStr = _plain(weatherRoot.metricValue(id, di0, dayStub, false));
                        var dkey = dl + "|" + dvStr;
                        if (seen[dkey]) continue;
                        seen[dkey] = true;
                        w = Math.max(w, labelFont.advanceWidth(dl) + cueW, valueFont.advanceWidth(dvStr));
                    }
                } else {
                    for (var i = 0; i < span.length; ++i) {
                        var h = span[i];
                        var di = dayOf[h.date] !== undefined ? dayOf[h.date] : 0;
                        // the weather: its condition over its temperature (DetailedElement)
                        var label = id === "weather"
                            ? weatherRoot.conditionText(weatherRoot.precipAwareCode(h.code, h.precip, h.precipAmt, h.snow, h.temp), h.day)
                            : weatherRoot.metricLabel(id, di, h);
                        var value = id === "weather" ? weatherRoot.tempStr(h.temp)
                            : _plain(weatherRoot.metricValue(id, di, h, false));
                        var key = label + "|" + value;
                        if (seen[key]) continue;
                        seen[key] = true;
                        w = Math.max(w, labelFont.advanceWidth(label) + cueW, valueFont.advanceWidth(value));
                    }
                    // the current hour shows the header's weather (DetailedElement)
                    if (id === "weather")
                        w = Math.max(w, labelFont.advanceWidth(weatherRoot.conditionText(weatherRoot.heroCode, weatherRoot.heroDay)),
                                     valueFont.advanceWidth(weatherRoot.temperatureText));
                }
                out[id] = Math.ceil(w) + 1;
            }
        }
        return out;
    }
    function blockWidth(id) {
        return iconSize + iconGap + (textWidths[id] || 0);
    }

    WeatherToolbar {
        id: toolbar
        pad: dv.pad
        root: weatherRoot
        // the location line is centred on the top buttons; see WeatherToolbar.topDrop
        lineCap: rightBlock.capCenter
        // beside refresh, the previous and the next hour
        stepButtons: true
        canStepBack: dv.canHourBack
        canStepForward: dv.canHourForward
        stepBackText: i18n("Previous hour")
        stepForwardText: i18n("Next hour")
        onStepped: (delta) => dv.selectIndex(dv.index + delta)
    }

    // The day pills move under the header when the room beside the date line would
    // take more than two rows of them, or past five days doesn't fit their sliding
    // window on one (as in the graph layout).
    readonly property bool pillsUnderHeader: !rightBlock.pillsFit

    // The width the rows ask for: three equal columns, each as wide as the widest
    // reading in any of them (columnWidths, steady while the hour changes) and a gap,
    // so no name or value is cut short. The sun and the moon, whose lines change with
    // the clock, are left out: they are narrower than the readings beside them.
    readonly property int columnGap: Math.round(Kirigami.Units.gridUnit * fontScale)
    readonly property real rowsWidth: {
        var widest = Math.max.apply(null, rowsColumn.columnWidths);
        return widest > iconSize + iconGap ? 3 * (widest + Math.max(columnGap, Kirigami.Units.smallSpacing)) : 0;
    }
    // At least as wide as its rows ask for: the popup opens at this width before one
    // is saved, and on the desktop it is the box's natural size and its minimum.
    implicitWidth:  Math.max(Kirigami.Units.gridUnit * 34, content.implicitWidth + pad * 2,
                             Math.ceil(rowsWidth) + pad * 2)
    implicitHeight: content.implicitHeight + pad + Math.round(pad * 1.0)
    // the other layouts' minimum, so they all squeeze to the same width; and all of its
    // height, as nothing in it scrolls (the wheel moves the hour)
    Layout.minimumWidth: Kirigami.Units.gridUnit * 32 + pad * 2
    Layout.minimumHeight: implicitHeight

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.leftMargin: dv.pad
        anchors.rightMargin: dv.pad
        anchors.bottomMargin: dv.pad
        anchors.topMargin: dv.headerY
        spacing: Kirigami.Units.smallSpacing

        // ── Header ── (placed from the shared header geometry, as in the graph layout)
        RowLayout {
            id: headerRow
            Layout.fillWidth: true
            // Out to the view's right edge, past the content's padding: the day pills and
            // the layout buttons reach a pill's padding past the refresh glyph's edge, and
            // a row ending at the padding doesn't hand the input on that strip to them.
            Layout.rightMargin: -dv.pad
            Layout.alignment: Qt.AlignTop
            spacing: Kirigami.Units.largeSpacing

            // Icon, temperature and condition: the elements are all below.
            HeaderHero {
                id: heroRow
                Layout.alignment: Qt.AlignTop
                Layout.leftMargin: toolbar.heroRowX - dv.pad
                Layout.topMargin: toolbar.heroRowY - dv.headerY
                weatherRoot: dv.weatherRoot
                toolbar: toolbar
                gapRoom: rightBlock.gapRoom
                metrics: []
                animate: dv.weatherRoot ? dv.weatherRoot.fullHeaderAnim : false
                animCanBuild: dv.iconsLive
                animPlaying: dv.onScreen
            }

            Item { Layout.fillWidth: true }

            HeaderRightBlock {
                id: rightBlock
                Layout.alignment: Qt.AlignTop
                Layout.fillWidth: true
                Layout.maximumWidth: implicitWidth
                Layout.topMargin: toolbar.buttonCenterY - dv.headerY - capCenter
                Layout.rightMargin: toolbar.rightInset
                pillsInBlock: !dv.pillsUnderHeader
                weatherRoot: dv.weatherRoot
                toolbar: toolbar
                originX: content.x + headerRow.x
                leftBound: content.x + headerRow.x + heroRow.x + heroRow.heroTempWidth + Kirigami.Units.largeSpacing * 2
                // no Weather Elements here: the lines stay clear of where they would start
                hero: heroRow
                heroX: content.x + headerRow.x + heroRow.x
                heroY: content.y + headerRow.y + heroRow.y
                heroGap: headerRow.spacing * 2
                locationFontSize: weatherRoot ? weatherRoot.locationFontSize : 26
                providerFontSize: weatherRoot ? weatherRoot.providerFontSize : 16
                pillCount: dv.dayCount
                selectedDay: dv.selectedDay
                // where the day pills would wrap, they slide between arrows (as in the
                // Weather graph)
                pillsSlideWhenTight: true
                onDayClicked: (index) => dv.goToDay(index)
                onDayStepped: (delta) => dv.stepDay(delta)
            }
        }

        // The day pills on a row of their own (see pillsUnderHeader), right-aligned,
        // sliding between arrows there too where their names don't fit on one row.
        Item {
            id: underHeaderRow
            visible: dv.pillsUnderHeader
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
            // out to the view's edge, as the header row (see there)
            Layout.rightMargin: -dv.pad
            implicitHeight: underHeaderPills.implicitHeight
            // where the plates end: level with the pills in the header block
            readonly property real plateEnd: width - (toolbar.rightInset - rightBlock.pillsOverhang)
            DayPills {
                id: underHeaderPills
                x: underHeaderRow.plateEnd - implicitWidth
                wrapWidth: underHeaderRow.plateEnd
                slide: !byCount && namesWidth > underHeaderRow.plateEnd
                weatherRoot: dv.weatherRoot
                count: dv.dayCount
                selectedDay: dv.selectedDay
                onDayClicked: (index) => dv.goToDay(index)
                onDayStepped: (delta) => dv.stepDay(delta)
            }
        }

        // ── Elements, a row at a time ──
        ColumnLayout {
            id: rowsColumn
            Layout.fillWidth: true
            // never narrower than the rows ask for (dv.rowsWidth), which a long name in a
            // large font can take past the usual widest
            Layout.maximumWidth: Math.max(Math.round(Kirigami.Units.gridUnit * 52 * dv.fontScale), Math.ceil(dv.rowsWidth))
            Layout.alignment: Qt.AlignHCenter | Qt.AlignTop
            Layout.topMargin: Kirigami.Units.largeSpacing * 2 + toolbar.contentGap
            spacing: Math.round(Kirigami.Units.gridUnit * 1.3 * dv.fontScale)

            // For each column, the widest reading in it: the column's readings start
            // where that one centres, so they line up.
            readonly property var columnWidths: {
                var out = [0, 0, 0];
                for (var r = 0; r < dv.rows.length; ++r)
                    for (var c = 0; c < dv.rows[r].length; ++c) {
                        var id = dv.rows[r][c];
                        if (id !== "sun" && id !== "moon") out[c] = Math.max(out[c], dv.blockWidth(id));
                    }
                return out;
            }

            Repeater {
                model: dv.rows
                delegate: Item {
                    id: rowItem
                    required property var modelData
                    required property int index
                    readonly property real colW: width / 3
                    function isSky(id) { return id === "sun" || id === "moon"; }
                    // The line under the sun and the moon is often wider than their column:
                    // it may reach a little past it, into the view's padding or under a
                    // reading, but not where the other of the two is beside it. Where the
                    // longest it gets is wider still, both split it in two, and end level.
                    readonly property bool captionSplit: {
                        var ids = modelData, sides = isSky(ids[1]) && (isSky(ids[0]) || isSky(ids[2]));
                        var most = colW + (sides ? -2 * Kirigami.Units.smallSpacing : dv.pad);
                        for (var i = 0; i < cells.count; ++i) {
                            var cell = cells.itemAt(i);
                            if (cell && cell.captionWidest > most) return true;
                        }
                        return false;
                    }
                    Layout.fillWidth: true
                    implicitHeight: {
                        var h = 0;
                        for (var i = 0; i < cells.count; ++i) {
                            var cell = cells.itemAt(i);
                            if (cell) h = Math.max(h, cell.implicitHeight);
                        }
                        return h;
                    }
                    Repeater {
                        id: cells
                        model: rowItem.modelData
                        delegate: DetailedElement {
                            id: cell
                            required property var modelData
                            required property int index
                            readonly property bool special: rowItem.isSky(modelData)
                            // the room its column leaves its text
                            readonly property real textRoom: rowItem.colW - dv.iconSize - dv.iconGap
                                                             - Kirigami.Units.smallSpacing
                            // the sun and the moon centre in their cell; the readings line up
                            // in their column
                            readonly property real spanW: special ? implicitWidth : rowsColumn.columnWidths[index]
                            // (with a line wider than that, as far as the view's edges)
                            readonly property real midX: index * rowItem.colW + (rowItem.colW - spanW) / 2
                            x: Math.round(special ? Math.max(-dv.pad, Math.min(rowItem.width + dv.pad - spanW, midX))
                                                  : Math.max(index * rowItem.colW, midX))
                            // the sun and the moon end level, their last lines on one line;
                            // the other elements sit in the middle of the row
                            y: special ? rowItem.height - height : Math.round((rowItem.height - height) / 2)
                            width: implicitWidth
                            height: implicitHeight
                            weatherRoot: dv.weatherRoot
                            elementId: modelData
                            sample: dv.sample
                            isNow: dv.isNow
                            dayIdx: dv.selectedDay
                            refDate: dv.refDate
                            refUtcMs: dv.refUtcMs
                            fontPx: dv.fontPx
                            fontWeight: dv.fontWeight
                            iconGap: dv.iconGap
                            iconCanBuild: dv.iconsLive
                            iconPlaying: dv.onScreen
                            textWidth: Math.min(dv.textWidths[modelData] || 0, Math.max(0, textRoom))
                            room: special ? Math.max(1, rowItem.colW - 2 * Kirigami.Units.largeSpacing) : 0
                            captionSplit: rowItem.captionSplit
                            Connections {
                                target: dv
                                function onEntrance() {
                                    cell.enter((rowItem.index + cell.index) * dv.entranceStagger, dv.entranceDuration);
                                }
                            }
                        }
                    }
                }
            }
        }

        // the rows keep together at the top of a taller popup
        Item { Layout.fillHeight: true }
    }
}
