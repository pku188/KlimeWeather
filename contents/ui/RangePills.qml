/*
 * The Weather graph's range buttons: 12 hours, 24 hours, 48 hours and the multi-day
 * overview, as pills beside the day pills. Tapping one shows that range at once; the
 * mouse wheel over them steps one along per notch, down = the longer one.
 *
 * Where the row is too narrow for all four beside the day pills, they become one pill
 * with the range shown (compact): a tap moves on to the next range, round to the
 * first after the overview, and the wheel steps as over the full row. Room is kept for
 * the widest range's pill (compactWidth), and the views end the row at the same spot
 * whatever it shows, so the day pills beside it never move.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import org.kde.kirigami as Kirigami

PillRow {
    id: range
    property var weatherRoot: null
    property bool compact: false

    readonly property int zoom: weatherRoot ? weatherRoot.graphZoom : 1
    readonly property var fullLabels: [
        i18nc("the Weather graph's 12-hour range", "12 h"),
        i18nc("the Weather graph's 24-hour range", "24 h"),
        i18nc("the Weather graph's 48-hour range", "48 h"),
        i18ncp("the Weather graph's multi-day overview", "%1 day", "%1 days",
               weatherRoot ? weatherRoot.graphDays : 5)
    ]
    // The four pills' width side by side, and the room for the compact pill: the
    // widest label's.
    readonly property real fullWidth: {
        var _font = measuredIn, w = 0;   // a new font measures again (PillRow)
        for (var i = 0; i < fullLabels.length; ++i) w += pillWidth(fullLabels[i], "", "");
        return w + (fullLabels.length - 1) * spacing;
    }
    readonly property real compactWidth: {
        var _font = measuredIn, w = 0;   // a new font measures again (PillRow)
        for (var i = 0; i < fullLabels.length; ++i) w = Math.max(w, pillWidth(fullLabels[i], "", ""));
        return w;
    }

    labels: compact ? [fullLabels[zoom]] : fullLabels
    selectedIndex: compact ? 0 : zoom
    choice: i18n("Graph range")
    readonly property var _fullNames: [12, 24, 48].map(function (h) {
        return i18ncp("@info:whatsthis spoken by a screen reader: the graph's range", "%1 hour", "%1 hours", h);
    }).concat([fullLabels[3]])
    names: compact ? [_fullNames[zoom]] : _fullNames
    fontPx: weatherRoot ? weatherRoot.dayPillFontSize : Kirigami.Theme.defaultFont.pixelSize + 2

    onPicked: (index) => {
        if (!weatherRoot) return;
        weatherRoot.setGraphZoom(compact ? (zoom + 1) % fullLabels.length : index);
    }
    onStepped: (delta) => { if (weatherRoot) weatherRoot.setGraphZoom(zoom + delta); }

    // what the pills are, and the popup's keys that step the range (+ / −)
    tooltips: {
        if (!weatherRoot) return [];
        if (compact) return [weatherRoot.keyedTip(i18n("Graph range: click or scroll to change"), "+ / −")];
        var tip = weatherRoot.keyedTip(i18n("Graph range"), "+ / −");
        return fullLabels.map(function () { return tip; });
    }
}
