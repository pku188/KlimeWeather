/*
 * The Weather graph's own buttons, before its day pills: what the curve shows
 * (GraphReadingButton) and the range buttons (RangePills), as one block to the views that
 * place it (HeaderRightBlock, SimpleView's row under the header). `compact` is the range
 * buttons' one pill; fullWidth and compactWidth are the block's either way.
 * Copyright 2027  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import org.kde.kirigami as Kirigami

Item {
    id: graphPills
    property var weatherRoot: null
    property alias compact: range.compact
    readonly property real _before: reading.implicitWidth + Kirigami.Units.smallSpacing
    readonly property real fullWidth: _before + range.fullWidth
    readonly property real compactWidth: _before + range.compactWidth
    readonly property int rowHeight: range.rowHeight
    implicitWidth: _before + range.implicitWidth
    implicitHeight: range.implicitHeight

    GraphReadingButton {
        id: reading
        weatherRoot: graphPills.weatherRoot
        fontPx: range.fontPx
        height: range.rowHeight
    }
    RangePills {
        id: range
        x: graphPills._before
        weatherRoot: graphPills.weatherRoot
    }
}
