/*
 * The left half of the popup header, shared by the layouts: the current-condition
 * icon and temperature, the condition under them, and the Weather Elements beside
 * them (none in the Detailed view, whose elements are all below the header).
 * Everything that differs between the layouts comes in through the properties below
 * — which elements to list, which hour and day they read, and how the animated icon
 * behaves — and the view decides where the row sits. The right-hand block's lower
 * lines ask it how far the Weather Elements reach beside each of them (elementsWidthAt).
 *
 * Moved here from FullView and SimpleView, which each carried a copy.
 * Copyright 2026  pku188, bvlthvzvr — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

RowLayout {
    id: heroRow
    property var weatherRoot: null
    property Item toolbar: null       // the view's WeatherToolbar (shared header geometry)
    property var metrics: []          // the Weather Elements to list: up to four lines of ids,
                                      // each an element and its fallbacks (elementlines.js)
    property bool asIcons: true       // their style: an icon before each value, or its name
    property int selectedDay: 0       // the day the day-based elements report on
    property var sample: null         // the hour the elements read, and the wind arrow follows
    property bool animate: false      // the animated icon, when the view has it on
    property bool animCanBuild: true  // the view's go-ahead to build it (see ConditionIcon)
    property bool animPlaying: false  // and to let it move
    // the icon+temperature row's width: the view keeps its location clear of it
    readonly property real heroTempWidth: heroTemp.width
    readonly property int conditionPull: toolbar ? toolbar.conditionPull : 0
    // where the condition ends, in this row's coordinates: the Weather graph's caption
    // goes under it
    readonly property real conditionBottom: conditionColumn.y + condition.y + condition.height
    // Every hour the view can hand in as `sample` (by hover or focus), and how many
    // days it can select — what elementsSteadyWidth has to make room for.
    property var readingHours: []
    property int readingDays: 0
    // ── A steady width for the Weather Elements ──
    // The widest the column can get over what the view can show: every hour it can
    // hand in (hovering the graph or an hourly card) and every day it can select.
    // The column holds that width while its readings change. In a popup narrow
    // enough that the location, day buttons and source sit right after it, they
    // otherwise moved with every reading — a hover across the graph slid them back
    // and forth. Worked out once per forecast and settings change, and only while
    // the header is shown (the layout warming up in the background skips it): hidden,
    // it keeps its widths, and measures again once shown only if something they depend
    // on has changed meanwhile (see DetailedView.textWidths).
    // On the steady clock (main.qml's measureSteady): the Date element's readings
    // read the clock, which made this run again every minute. It reads the font too,
    // so a new font measures again: advanceWidth() is a function call, which a
    // binding doesn't watch.
    // While main.qml writes a forecast (applyingWeather) it keeps the widths it has, to
    // measure once when the forecast is in (see DetailedView.textWidths).
    // Kept per line too (elementsSteadyWidths: in the order of `metrics`, the widest of a
    // line's elements, the wind arrow included, 0 for a line with nothing to show), so the
    // right-hand block's lines can stay clear of just the elements beside them (elementsWidthAt).
    readonly property var elementsSteadyWidths: {
        var _turn = _measureTurn, _font = elementsFont.font;
        if (!_widthHeld.shown) { _widthHeld.stale = true; return _widthHeld.last; }
        if (weatherRoot && weatherRoot.applyingWeather) return _widthHeld.last;
        var w = weatherRoot ? weatherRoot.measureSteady(_measureElements) : [];
        _widthHeld.last = w;
        _widthHeld.stale = false;
        return w;
    }
    readonly property real elementsSteadyWidth: Math.max.apply(null, [0].concat(elementsSteadyWidths))
    readonly property var _widthHeld: ({ last: [], shown: false, stale: true })
    property int _measureTurn: 0   // a step makes elementsSteadyWidths run again
    function _syncMeasuring() {
        _widthHeld.shown = visible;
        if (visible && _widthHeld.stale) ++_measureTurn;
    }
    onVisibleChanged: _syncMeasuring()
    Component.onCompleted: _syncMeasuring()
    function _measureElements() {
        if (!weatherRoot || !metrics || !metrics.length) return [];
        var hours = readingHours || [], days = Math.min(readingDays, weatherRoot.dailyData.length);
        var gap = Kirigami.Units.smallSpacing;
        function widthOf(id) {
            var seen = {}, w = 0, i, icons = _iconsFor(id);
            // now, each day (the day totals and sun times), and each hour (the rest)
            var texts = [_reading(id, -1, null)];
            for (i = 0; i < days; ++i) texts.push(_reading(id, i, null));
            for (i = 0; i < hours.length; ++i)
                if (hours[i] && !hours[i].dayBreak) texts.push(_reading(id, -1, hours[i]));
            for (i = 0; i < texts.length; ++i) {
                var t = texts[i];
                if (!t || seen[t]) continue;
                seen[t] = true;
                w = Math.max(w, icons ? _partsWidth(t) : elementsFont.advanceWidth(_plainText(t)));
            }
            if (w <= 0) return 0;
            if (id === "wind") w += gap * 2 + weatherRoot.windArrowSize;         // the arrow after the speed
            return Math.ceil(w) + 1;
        }
        return metrics.map(function (line) { return Math.max.apply(null, line.map(widthOf)); });
    }

    // ── Where the Weather Elements end beside a line ──
    // For a line right of the column spanning top..bottom (this row's coordinates):
    // how far the widest element that can come level with it reaches from the column's
    // start (elementsX), at its steady width; 0 where none can. A line never reaches
    // left of the column: the condition may run into the gap up to there (see
    // ConditionLabel.maxWidth).
    // An element without a reading takes its row out (visible: hasReading, when an
    // hour is hovered or a day picked) and the rows under it move up, so an element
    // only ever rises from where it is with every row shown, never sinks: each one
    // whose full row ends below `top` can come level with the line, if the column
    // starts above `bottom`. Worked out from those full rows rather than the rows
    // shown, it holds while the readings change, and nothing runs again on a hover
    // or a day pick. An element with nothing to show (width 0) never takes a row.
    // Unmeasured (a layout warming up in the background, see elementsSteadyWidth): the
    // column's width, wherever the line is.
    function elementsWidthAt(top, bottom) {
        var y = elementsColumn.y, widths = elementsSteadyWidths, w = 0;
        if (!widths.length) return elementsColumn.width;
        if (y >= bottom) return 0;
        // (the widths may be of the lines before a change, not measured again yet)
        for (var i = 0; i < Math.min(widths.length, metrics.length); ++i) {
            if (!(widths[i] > 0)) continue;
            y += metrics[i].indexOf("wind") >= 0 ? windRowHeight : rowHeight;
            if (y > top) w = Math.max(w, widths[i]);
            y += elementsColumn.spacing;
        }
        return w;
    }
    // An element's row, the same whatever it reads: a line of the elements' font (the
    // Label, and the icon style's values in the same font, taller than their icons'
    // slots), and the wind's as tall as its arrow where that is taller.
    readonly property real rowHeight: rowProbe.implicitHeight
    readonly property real windRowHeight: Math.max(rowHeight, weatherRoot ? weatherRoot.windArrowSize : 21)
    // whether an element shows as icon parts: all of them in the icon style, and the rise
    // and set times in either
    function _iconsFor(id) { return asIcons || (!!weatherRoot && weatherRoot.elementIconsOnly(id)); }
    // An element as the column prints it, for measuring: its text, or as icons its parts
    // (JSON, so identical readings are measured once). Uncoloured so width measurement
    // never depends on theme or weather-specific colours (see measureSteady).
    function _reading(id, day, sample) {
        if (!_iconsFor(id)) return weatherRoot.metricText(id, day, sample);
        var p = weatherRoot.metricParts(id, day, sample, false);
        return p.length ? JSON.stringify(p) : "";
    }
    // the width of an icon-style element (ElementReading): an icon slot and its value
    // per part, with the spacings between them
    function _partsWidth(json) {
        var p = JSON.parse(json), w = 0, fontPx = elementsFont.font.pixelSize;
        for (var i = 0; i < p.length; ++i)
            w += iconSlot + Math.round(fontPx * 0.3) + elementsFont.advanceWidth(_plainText(p[i].text))
                 + (i > 0 ? Math.round(fontPx * 0.6) : 0);
        return w;
    }
    // Every element's icon sits centred in a slot this wide, so the values start level
    // (the widest artwork — sunrise, sunset — fits it).
    readonly property int iconSlot: Math.round((weatherRoot ? weatherRoot.headerInfoFontSize : 14) * 1.6)
    // what a styled Weather Element prints, without its markup (colours only)
    function _plainText(t) {
        return t.replace(/<[^>]*>/g, "").replace(/&#160;|&nbsp;/g, "\u00a0")
                .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&");
    }
    // The gap after the temperature: the toolbar's, or as much of it as leaves the lines
    // right of the elements their room (the view's HeaderRightBlock.gapRoom).
    property real gapRoom: Infinity
    readonly property int headerGap: toolbar
        ? Math.max(toolbar.headerGapMin, Math.floor(Math.min(toolbar.headerGap, gapRoom))) : 0
    // where the elements would start without it, whatever it is
    readonly property real elementsXNoGap: heroTemp.implicitWidth + spacing
    // and where they do, worked out rather than read off the column, which only moves
    // there once it is laid out
    readonly property real elementsX: elementsXNoGap + headerGap
    spacing: Kirigami.Units.largeSpacing

    // Icon and temperature, with the condition right under them. Its width
    // is the icon+temperature row's, so a long condition wraps there rather
    // than widening this column and pushing the Weather Elements aside
    // (see ConditionLabel for how an overlong word is handled).
    ColumnLayout {
        id: conditionColumn
        Layout.alignment: Qt.AlignTop
        spacing: 0

        // The icon and temperature centre on each other only. When the
        // Weather Elements shared their row, the column's line count set the
        // height they centred on, so a fourth element pushed them down.
        RowLayout {
            id: heroTemp
            spacing: Kirigami.Units.largeSpacing

            Item {
                // hero size, shrunk for the visually-heavy clear-night moon
                readonly property int heroSz: Math.round((weatherRoot ? weatherRoot.heroIconSize : 88)
                    * (weatherRoot ? weatherRoot.heroScale(weatherRoot.heroCode, weatherRoot.heroDay) : 1))
                Layout.preferredWidth:  heroSz
                Layout.preferredHeight: heroSz
                Layout.alignment: Qt.AlignVCenter
                Layout.topMargin: -Math.round(Kirigami.Units.gridUnit * 0.45)   // lift the icon a little

                ConditionIcon {
                    anchors.fill: parent
                    weatherRoot: heroRow.weatherRoot
                    code: weatherRoot ? weatherRoot.heroCode : -1
                    day: weatherRoot ? weatherRoot.heroDay : 1
                    cloud: weatherRoot ? weatherRoot.heroCloud : NaN
                    animate: heroRow.animate
                    canBuild: heroRow.animCanBuild
                    playing: heroRow.animPlaying
                }
            }
            Label {
                id: tempLabel
                text: weatherRoot ? weatherRoot.temperatureText : "—"
                color: Kirigami.Theme.textColor
                font.pixelSize: weatherRoot ? weatherRoot.tempFontSize : 54
                font.bold: true
                Layout.alignment: Qt.AlignVCenter
                Layout.topMargin: -Math.round(Kirigami.Units.gridUnit * 0.7)   // lift the temperature a little
            }
        }
        ConditionLabel {
            id: condition
            Layout.topMargin: heroRow.conditionPull
            // The icon+temperature row plus the gap before the Weather Elements: the
            // gap belongs to this column (see below), so the condition can run into it
            // without widening the column and pushing the elements aside.
            maxWidth: heroTemp.implicitWidth + heroRow.headerGap
            text: weatherRoot ? weatherRoot.conditionText(weatherRoot.heroCode, weatherRoot.heroDay) : ""
            baseSize: weatherRoot ? weatherRoot.conditionFontSize : 26
        }
    }
    ColumnLayout {
        id: elementsColumn
        spacing: heroRow.toolbar ? heroRow.toolbar.elementsGap : 0
        Layout.alignment: Qt.AlignTop
        // held at the steady width (see above), whatever the rows shown take, and at no
        // width where a view shows no elements here (a layout fills its row by default)
        Layout.fillWidth: false
        Layout.preferredWidth: Math.max(implicitWidth, heroRow.elementsSteadyWidth)
        // First line's capitals level with the tops of the temperature digits,
        // measured from both fonts so it holds at any size of either.
        Layout.topMargin: Math.round(tempLabel.y + tempLabel.baselineOffset + tempDigits.tightBoundingRect.y
                                     - (elementsFont.ascent + elementsCap.tightBoundingRect.y))
        TextMetrics { id: tempDigits; font: tempLabel.font; text: "0" }
        FontMetrics {
            id: elementsFont
            font.family: Kirigami.Theme.defaultFont.family
            font.weight: weatherRoot ? weatherRoot.headerInfoFontWeight : Font.DemiBold
            font.pixelSize: weatherRoot ? weatherRoot.headerInfoFontSize : 14
        }
        TextMetrics { id: elementsCap; font: elementsFont.font; text: "H" }
        // a line as the elements' Label draws it, for its height (rowHeight); hidden,
        // so the column leaves it out
        Label {
            id: rowProbe
            visible: false
            text: "0"
            font.weight: elementsFont.font.weight
            font.pixelSize: elementsFont.font.pixelSize
        }
        // No margin of its own: the gap after the temperature (headerGap) is held by
        // the column on the left, whose condition is sized to include it. The
        // elements start at the same x either way; the condition just gets to use
        // that space.
        // the user's Weather Elements (up to 4); the alert mark is beside the location
        // (HeaderRightBlock)
        Repeater {
            model: heroRow.metrics
            delegate: RowLayout {
                id: metricRow
                required property int index
                required property var modelData
                // the hour the readouts are showing — the arrow below points
                // the way ITS wind blows, not some other hour's
                readonly property var sample: heroRow.sample
                // the element shown: the line's own, or a fallback where that has
                // nothing to show
                readonly property string elementId: weatherRoot
                    ? weatherRoot.headerLineElement(modelData, heroRow.selectedDay, heroRow.sample) : ""
                readonly property bool icons: heroRow._iconsFor(elementId)
                // day-based elements (sun, precipitation and snow totals) follow the
                // view's selected day; the rest read the hour it hands in
                readonly property string metric: (weatherRoot && !icons)
                    ? weatherRoot.metricText(elementId, heroRow.selectedDay, heroRow.sample) : ""
                // as icons: each value after the hourly cards' icon for it
                readonly property var parts: (weatherRoot && icons)
                    ? weatherRoot.metricParts(elementId, heroRow.selectedDay, heroRow.sample,
                                              weatherRoot.weatherSpecificColors) : []
                readonly property bool hasReading: icons ? parts.length > 0 : metric.length > 0
                visible: hasReading
                Accessible.role: Accessible.StaticText
                Accessible.name: weatherRoot && hasReading
                    ? weatherRoot.spokenElement(elementId, heroRow.selectedDay, heroRow.sample) : ""
                spacing: Kirigami.Units.smallSpacing
                Label {
                    Accessible.ignored: true
                    visible: !metricRow.icons
                    textFormat: Text.StyledText
                    font.weight: weatherRoot ? weatherRoot.headerInfoFontWeight : Font.DemiBold
                    font.pixelSize: weatherRoot ? weatherRoot.headerInfoFontSize : 14
                    text: metricRow.metric
                }
                ElementReading {
                    visible: metricRow.icons && metricRow.parts.length > 0
                    weatherRoot: heroRow.weatherRoot
                    parts: metricRow.parts
                    fontPx: weatherRoot ? weatherRoot.headerInfoFontSize : 14
                    fontWeight: weatherRoot ? weatherRoot.headerInfoFontWeight : Font.DemiBold
                    coloredIcons: weatherRoot ? weatherRoot.readingIconsColored : false
                    iconSlot: heroRow.iconSlot
                }
                Kirigami.Icon {   // wind direction, after the speed (and its gust)
                    visible: metricRow.elementId === "wind" && metricRow.hasReading
                             && metricRow.sample && !isNaN(metricRow.sample.windDir)
                    source: Qt.resolvedUrl("../icons/wind-direction.svg")
                    isMask: true
                    color: Kirigami.Theme.textColor
                    roundToIconSize: false
                    rotation: (weatherRoot && metricRow.sample)
                              ? weatherRoot.windArrowRotation(metricRow.sample.windDir) : 0
                    // a little air after the reading it belongs to
                    Layout.leftMargin: Kirigami.Units.smallSpacing
                    Layout.preferredWidth: weatherRoot ? weatherRoot.windArrowSize : 21
                    Layout.preferredHeight: Layout.preferredWidth
                    Layout.alignment: Qt.AlignVCenter
                }
            }
        }
    }
}
