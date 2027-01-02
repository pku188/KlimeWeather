/*
 * A reading's icon as an Image (main.qml readingIcon): in colour, the Element icon
 * pack's (Appearance → Common, or the Detailed view's own) — Meteocons' flat or line
 * style with its greys drawn in `tint`, or the user's own folder — else Meteocons'
 * monochrome one drawn in `tint`. An icon the custom folder doesn't have shows
 * the flat one instead of nothing — feels like, which had the thermometer until it got
 * its own icon, the folder's thermometer first.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import org.kde.kirigami as Kirigami

Image {
    id: img
    property var weatherRoot: null
    property string name: ""
    property bool colored: false
    property color tint: Kirigami.Theme.textColor
    // in the Detailed view: from its own pack, and drawn less bold (see readingIcon)
    property bool detailed: false

    readonly property string wanted: weatherRoot && name ? weatherRoot.readingIcon(name, colored, tint, detailed) : ""
    readonly property string standIn: weatherRoot && colored && name === "feels-like"
                                      ? weatherRoot.readingIcon("thermometer", true, tint, detailed) : ""
    property int _missing: 0   // of `wanted` and the stand-in, how many weren't there
    onWantedChanged: _missing = 0
    onStatusChanged: {
        if (status !== Image.Error || !colored || _missing) return;
        _missing = standIn ? 1 : 2;
        // (a second missing file leaves the status as it is, so it is looked at)
        if (standIn) Qt.callLater(function () { if (img.status === Image.Error && img._missing === 1) img._missing = 2; });
    }

    sourceSize: Qt.size(width, height)
    source: !_missing || !weatherRoot ? wanted : _missing === 1 ? standIn : weatherRoot.readingIconFlat(name, tint)
}
