/*
 * The day pills of the graph layout and the Detailed view (today + the view's other
 * days): a PillRow of the days' names. Tapping one picks that day; the mouse wheel
 * over them steps a day per notch, down = later, matching the direction the view
 * itself scrolls.
 *
 * Past five days (Forecast days over 5) they show up to five days at a time, between
 * two arrows: a sliding window. The days shown follow the selected day, moving only
 * as far as it takes, so the wheel slides them a day at a time once it passes either
 * end. An arrow picks the nearest day left out on its side, which brings it in; at
 * either end of the forecast that side's arrow is greyed out. Each day carries its
 * date under its name, which also keeps the pills about as wide wherever the window
 * is. On one row only: in a popup too narrow for five days beside the Weather
 * Elements, the window shows fewer (windowSize), down to one, and only where even
 * that doesn't fit do the views move it under the header (fitsBeside). Up to five
 * days, the names alone.
 *
 * Up to five days the window also opens where a view asks for it (slide): in the
 * Weather graph and the Detailed view, when the names don't fit on one row beside the
 * Weather Elements (and the graph's range buttons). As many days as fit then show between the arrows, without dates,
 * instead of the pills wrapping onto a second row.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import org.kde.kirigami as Kirigami

PillRow {
    id: days
    property var weatherRoot: null
    property int count: 0
    property int selectedDay: -1
    // A day picked: by its own pill, or by an arrow bringing it in (byArrow), which
    // the graph's overview tells apart (a day's pill opens its hours there).
    signal dayClicked(int index, bool byArrow)
    signal dayStepped(int delta)

    // the days there are pills for: as many as asked, as far as the forecast goes
    readonly property int dayCount: weatherRoot && weatherRoot.dailyData
                                    ? Math.min(count, weatherRoot.dailyData.length) : 0
    // Whether there are more days than the five shown at most, and how many the
    // window shows: five, or as many as fit beside the Weather Elements on one row
    // (wrapWidth) where five don't. The pills then keep their place in the header, and
    // the graph its height, rather than moving under the header as a row of their own.
    readonly property int maxWindow: 5
    // Windowed for the count (past five days, with dates), or because the view asks
    // for it up to five days (slide, without dates), when the names don't fit.
    property bool slide: false
    readonly property bool byCount: dayCount > maxWindow
    readonly property bool windowed: byCount || (slide && dayCount > 1)
    readonly property int windowSize: {
        var cap = byCount ? maxWindow : dayCount;
        if (!windowed || wrapWidth <= 0) return cap;
        for (var k = cap; k > 1; --k)
            if (_widestFor(k) <= wrapWidth) return k;
        return 1;
    }
    // The first day shown. Moves as little as it takes to keep the selected day in,
    // and keeps the window full at the end.
    property int firstDay: 0
    function keepSelectedShown() {
        if (!windowed) { firstDay = 0; return; }
        var first = Math.max(0, Math.min(firstDay, dayCount - windowSize)), sel = selectedDay;
        if (sel >= 0 && sel < dayCount) {
            if (sel < first) first = sel;
            else if (sel >= first + windowSize) first = sel - windowSize + 1;
        }
        firstDay = first;
    }
    onSelectedDayChanged: keepSelectedShown()
    onDayCountChanged: keepSelectedShown()
    onWindowSizeChanged: keepSelectedShown()
    Component.onCompleted: keepSelectedShown()

    readonly property int _first: windowed ? firstDay : 0
    readonly property int _shown: windowed ? windowSize : dayCount
    // the pill index of the first day: after the left arrow when windowed
    readonly property int _lead: windowed ? 1 : 0
    readonly property bool _moreBefore: windowed && _first > 0
    readonly property bool _moreAfter: windowed && _first + windowSize < dayCount

    function _date(i) { return weatherRoot ? weatherRoot.dailyDate(i) : ""; }
    labels: {
        var root = days.weatherRoot, out = [];
        if (!root) return out;
        if (days.windowed) out.push("");
        for (var i = days._first; i < days._first + days._shown; ++i) out.push(root.dayName(i, true));
        if (days.windowed) out.push("");
        return out;
    }
    choice: i18nc("@label a screen reader's name for the day buttons", "Day")
    names: {
        var root = days.weatherRoot, out = [];
        if (!root) return out;
        if (windowed) out.push(i18n("Previous day"));
        for (var i = _first; i < _first + _shown; ++i) out.push(root.spokenDay(i));
        if (windowed) out.push(i18n("Next day"));
        return out;
    }
    // windowed for the count, each day's date under its name, in the system's date
    // format (a window for want of room shows the names alone)
    subLabels: {
        if (!byCount) return [];
        var out = [""];
        for (var i = _first; i < _first + windowSize; ++i) out.push(_date(i));
        out.push("");
        return out;
    }
    icons: {
        if (!windowed) return [];
        var out = ["arrow-left"];
        for (var i = 0; i < windowSize; ++i) out.push("");
        out.push("arrow-right");
        return out;
    }
    disabled: {
        if (!windowed) return [];
        var out = [!_moreBefore];
        for (var i = 0; i < windowSize; ++i) out.push(false);
        out.push(!_moreAfter);
        return out;
    }
    selectedIndex: selectedDay >= _first && selectedDay < _first + _shown ? selectedDay - _first + _lead : -1
    fontPx: weatherRoot ? weatherRoot.dayPillFontSize : Kirigami.Theme.defaultFont.pixelSize + 2
    onPicked: (index) => {
        if (days.windowed && index === 0) {
            if (!days._moreBefore) return;
            // The days brought in can be narrower and the row shorter, which would
            // move this arrow from under the pointer: the row keeps its width (and the
            // arrow its place) until the pointer leaves it.
            days.holdWidth();
            days.dayClicked(days._first - 1, true);
        } else if (days.windowed && index === days.labels.length - 1) {
            if (days._moreAfter) days.dayClicked(days._first + days.windowSize, true);
        } else {
            days.dayClicked(days._first + index - days._lead, false);
        }
    }
    onStepped: (delta) => days.dayStepped(delta)
    // a held row (see onPicked) lets go with the popup too, which can close under a
    // pointer that never left the row
    Connections {
        target: days.weatherRoot
        function onExpandedChanged() { days.releaseHold(); }
    }

    // Each day's pill width: its name, with its date under it past five days. Whatever
    // the room or the window, so the views can decide from it whether the pills slide
    // without that decision changing what it is worked out from.
    readonly property var _dayWidths: {
        if (!weatherRoot) return [];
        var _font = measuredIn, out = [];   // a new font measures again (PillRow)
        for (var i = 0; i < dayCount; ++i) out.push(pillWidth(weatherRoot.dayName(i, true), byCount ? _date(i) : "", ""));
        return out;
    }
    // every day side by side, without arrows
    readonly property real namesWidth: {
        var w = 0;
        for (var i = 0; i < _dayWidths.length; ++i) w += _dayWidths[i];
        return _dayWidths.length ? w + (_dayWidths.length - 1) * spacing : 0;
    }
    // The widest a window of k days gets, over every place it can be: how many days
    // the window shows, and whether it fits beside the Weather Elements, are decided
    // at that width, so sliding the window never changes either.
    function _widestFor(k) {
        var widest = 0, arrows = 2 * pillWidth("", "", "arrow") + (k + 1) * spacing;
        for (var f = 0; f + k <= _dayWidths.length; ++f) {
            var w = arrows;
            for (var i = f; i < f + k; ++i) w += _dayWidths[i];
            widest = Math.max(widest, w);
        }
        return widest;
    }
    readonly property real widestWidth: windowed ? _widestFor(windowSize) : 0
    // The pills' width on one row as they would be with all the room they want: five
    // days at their widest past five days, else every day side by side. Whatever the
    // room, so a view can decide what else fits beside them (the graph's range buttons)
    // without that decision changing the room it is made for.
    readonly property real oneRowWidth: byCount ? _widestFor(Math.min(maxWindow, dayCount)) : namesWidth
    // the room a view keeps for them: three days (between arrows if there are more)
    readonly property real leastWidth: dayCount > 3 ? _widestFor(3) : namesWidth
    // Whether the pills fit beside the Weather Elements (wrapWidth): windowed on one
    // row at its widest, otherwise on at most two rows.
    readonly property bool fitsBeside: windowed ? (wrapWidth <= 0 || widestWidth <= wrapWidth) : rows <= 2
}
