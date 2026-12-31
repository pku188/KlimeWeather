/*
 * The header chrome shared by the three layouts: the pin in the top-left corner,
 * refresh in the top-right corner with the view's own buttons left of it — every
 * layout's step back and forward (StepButtons) — and the header geometry the layouts
 * place their content by,
 * so the icon, temperature, location, source and buttons sit in the same spots in
 * every layout. The layouts themselves are switched with the buttons under the
 * location (HeaderRightBlock).
 *
 * All of it is laid out for 24 px toolbar glyphs; a different Toolbar icon size
 * (Appearance → Common) moves the header with the buttons by the difference. So does
 * a location font too large for the buttons' line (see topDrop).
 * Copyright 2026  pku188, bvlthvzvr — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import org.kde.kirigami as Kirigami

Item {
    id: bar
    property real pad: 0
    property var root: null   // weatherRoot reference
    // Middle of the location line's capitals from that line's top (the view's
    // HeaderRightBlock.capCenter). The line is centred on the top buttons; see topDrop.
    property real lineCap: 0
    // The view's own buttons, left of refresh: a step back and forward (StepButtons),
    // each enabled while there is a step that way.
    property bool stepButtons: false
    property bool canStepBack: false
    property bool canStepForward: false
    property string stepBackText: ""
    property string stepForwardText: ""
    signal stepped(int delta)

    // The glyphs' size, and how far it is from the 24 px the geometry below is laid
    // out for.
    readonly property int iconSize: root ? root.toolbarIconSize : 24
    readonly property int iconGrowth: iconSize - 24
    // a button: its glyph and the 2 px hover plate around it
    readonly property int buttonSize: iconSize + 4
    // The highest the location may reach: where it starts with the default icons and
    // font, just above the view's top edge.
    readonly property int lineTopMin: -Math.round(Kirigami.Units.gridUnit / 6)
    // How far the buttons — and with them the whole header — go down to keep the
    // location below lineTopMin. It is centred on the buttons, so small icons beside a
    // large location font lifted the name out of the popup.
    readonly property int topDrop: Math.max(0, Math.round(lineTopMin + lineCap - (-4 + buttonSize / 2)))

    // ── Geometry, in the view's own coordinates ──────────────────────────────
    // How far the header content moves right to clear the pin, which grows to the
    // right with the icon size. The same where the pin is hidden (desktop, System
    // Tray), so the header icon keeps one margin in every version of the widget.
    readonly property int headerShift: Math.round(Kirigami.Units.gridUnit * 1.2) + iconGrowth
    // Top-left corner of the row holding the weather icon, temperature and Weather
    // Elements. Both views convert these into their own layout margins. It goes down
    // by half the icon growth, as the location's line does (it is centred on the top
    // buttons), so the location keeps its distance from the Weather Elements — and by
    // the whole topDrop, which moves the line down with the buttons. heroLower px lower
    // than it first was: in a narrow popup a long location name runs on above the
    // Weather Elements, and sat too close to them — the more so once the view's buttons
    // beside refresh pushed the location further left.
    readonly property int heroRowX: Math.round(pad) - Math.round(Kirigami.Units.gridUnit * 0.6) + headerShift
    readonly property int heroDrop: Math.round(iconGrowth / 2) + topDrop
    readonly property int heroLower: 8
    readonly property int heroRowY: Math.round(Kirigami.Units.gridUnit * 1.2) + heroLower + heroDrop
    // Air the views add between the header and what follows it (the daily tabs, the
    // graph, the Detailed view's elements).
    readonly property int contentGap: 6
    // Extra space after the temperature, before the Weather Elements, so the two read
    // apart. The condition under the temperature may run into it (see HeaderHero). In a
    // narrow popup it gives way, down to headerGapMin, where the lines beside the Weather
    // Elements need the room (HeaderRightBlock's gapRoom).
    readonly property int headerGap: Math.round(Kirigami.Units.gridUnit * 1.6)
    readonly property int headerGapMin: Math.round(Kirigami.Units.gridUnit * 1)
    // Air between two of the Weather Elements' rows: at 4 px they still read as one block.
    readonly property int elementsGap: Math.round(Kirigami.Units.gridUnit * 0.45)
    // Pull of the condition text up under the icon and temperature: the big
    // temperature line carries a deep descent below its digits. Not all the way up —
    // the icon's artwork reaches low on some conditions (a sun's rays), and the
    // condition reads as stuck to it without a little air in between.
    // And 4 px of that pull given back, so the condition never hugs the icon. A fixed
    // offset, the same in both layouts, rather than lining it up with the Weather
    // Elements: those differ in count and height between the layouts (a wind line
    // is a little taller), so anything tied to them would sit differently in each.
    readonly property int conditionPull: -Math.round(Kirigami.Units.gridUnit * 0.5) + 4
    // Vertical centre of the corner buttons' glyphs; the location sits on this line.
    readonly property real buttonCenterY: row.y + buttonSize / 2
    // Left edge of the top-right buttons (the view's own and refresh): the source and
    // the location line up with it.
    readonly property real buttonsLeft: row.x
    // Bottom edge of the corner buttons, and the right edge of their plates: the day
    // pills' and the layout buttons' plates end there too.
    readonly property real buttonsBottom: row.y + buttonSize
    readonly property real buttonsRight: row.x + row.width
    // Space between the first line — the location and the corner buttons, whichever
    // reaches lower — and the layout buttons below it, and between those and the day
    // pills: the same twice, so the three lines keep their rhythm. Wide enough that each
    // reads as a line of its own; at 12 px the header looked crowded, a narrow popup's
    // above all.
    readonly property int secondRowGap: Math.round(Kirigami.Units.gridUnit * 0.5) + 9
    // Gap between the right-hand block (source button) and the view's right edge.
    // Lines the text up with the outer edge of the rightmost button's glyph.
    readonly property int rightInset: Math.round(pad * 0.35) + 4

    // Spans the whole view so both corners can be anchored. It has no input handling
    // of its own, so presses, hover and wheel still reach the view underneath.
    anchors.fill: parent
    z: 10

    // Shared plain in-scene tooltip for all top-row controls (pin, step arrows,
    // refresh, location, weather source); sits above header content and never
    // intercepts pointer events.
    function setTipTarget(item, want) {
        if (want) topTip.showFor(item);
        else topTip.hide(item);
    }

    Connections {
        target: bar.root
        function onExpandedChanged() {
            if (bar.root && !bar.root.expanded) topTip.dismissImmediate();
        }
        function onEscapePressed() { topTip.hide(); }
    }

    TopRowTooltip {
        id: topTip
        anchors.fill: parent
        z: 100
    }

    PinButton {
        id: pin
        // Level with the top buttons' glyphs: those buttons add a 2 px plate margin
        // around the same size of glyph the pin draws edge to edge.
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.topMargin: row.anchors.topMargin + 2
        anchors.leftMargin: Math.round(bar.pad * 0.35)
        root: bar.root
        toolbar: bar
        size: bar.iconSize
        // pinning is meaningless on the desktop (the widget is always shown), and the
        // system tray draws its own pin button in the tray header — only a standalone
        // panel popup needs ours
        visible: !(root && (root.planar || root.inSystemTray))
    }

    Row {
        id: row
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: -4 + bar.topDrop
        anchors.rightMargin: Math.round(bar.pad * 0.35)
        spacing: 2

        StepButtons {
            visible: bar.stepButtons
            root: bar.root
            toolbar: bar
            canBack: bar.canStepBack
            canForward: bar.canStepForward
            backText: bar.stepBackText
            forwardText: bar.stepForwardText
            onStepped: (delta) => bar.stepped(delta)
        }
        // a little air between the view's buttons and refresh
        Item {
            visible: bar.stepButtons
            width: Kirigami.Units.smallSpacing
            height: 1
        }
        ToolbarButton {
            toolbar: bar
            glyphSize: bar.iconSize
            iconName: "refresh"
            enabled: bar.root && !bar.root.loading
            onClicked: if (bar.root) bar.root.fetchWeather()
            tipText: bar.root ? bar.root.refreshToolTip() : i18n("Refresh")
        }
    }
}
