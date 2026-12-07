/*
 * A step back and a step forward, left of the refresh button (WeatherToolbar): the
 * Detailed view's previous and next hour, the Daily forecast's hourly cards and the
 * Weather graph a mouse wheel notch either way (in the graph's overview, a day). The
 * wheel does all of it too, but a touchpad's fine steps make
 * that hard to do a step at a time. At either end the button that would go further is
 * disabled: no hover plate, no tooltip, dimmed.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls

Row {
    id: steps
    property var root: null   // weatherRoot reference
    property bool canBack: false
    property bool canForward: false
    property string backText: ""
    property string forwardText: ""
    signal stepped(int delta)
    // the glyphs' size: the toolbar's (Appearance → Common → Toolbar icon size)
    property int iconSize: root ? root.toolbarIconSize : 24
    spacing: 2

    ToolbarButton {
        glyphSize: steps.iconSize
        iconName: "arrow-back"
        enabled: steps.canBack
        disabledOpacity: 0.5
        onClicked: steps.stepped(-1)
        // with the key that does the same (the popup's Left / Right)
        ToolTip.text: steps.root ? steps.root.keyedTip(steps.backText, "←") : steps.backText
    }
    ToolbarButton {
        glyphSize: steps.iconSize
        iconName: "arrow-forward"
        enabled: steps.canForward
        disabledOpacity: 0.5
        onClicked: steps.stepped(1)
        ToolTip.text: steps.root ? steps.root.keyedTip(steps.forwardText, "→") : steps.forwardText
    }
}
