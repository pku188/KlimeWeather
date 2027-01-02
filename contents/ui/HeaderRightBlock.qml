/*
 * The right-hand side of the popup header, shared by the three layouts, in three lines:
 * the weather alert mark while there is an alert, the location (a button that opens
 * the location settings) and the weather source, level with the refresh button; under
 * them the layout buttons — Forecast, Graph, Details; and under those the day pills.
 *
 * The source ends before the top-right buttons (the view's own and refresh, see
 * WeatherToolbar), and the location before the source, by about the same gap (the
 * source a little nearer the buttons), and the alert mark under half that before the
 * location — in every layout (WeatherToolbar.buttonsLeft). A longer name grows to the
 * left, over the free space above the Weather Elements, and only elides once it would
 * reach the temperature (`leftBound`); a name too long for the room beside a full
 * source makes the source shorten to its logo first.
 *
 * The layout buttons and the day pills end level with the refresh button's plate,
 * and wrap onto a second row when the room between the Weather Elements and that
 * edge is too narrow for one: each line measured from the elements that can come
 * level with it (`layoutLeftBound`, `pillsLeftBound`), so the day pills, lower down,
 * get the room a long first element leaves beside the shorter ones under it. The
 * layout buttons, short names on purpose ("Forecast", "Graph", "Details"; the
 * settings' tabs have the long ones), are on the same line in every layout. The Daily
 * forecast has no day pills (pillsShown: false); the Weather graph and the Detailed
 * view take them out too (pillsInBlock: false) when even two rows are not enough —
 * or, past five days, when their sliding window doesn't fit on one even showing a
 * single day (it shows fewer days where five don't fit) — and show them on a row of
 * their own under the header instead.
 *
 * In the Weather graph the day pills' row starts with its own buttons (rangeShown): what
 * the curve shows, and the range buttons — all four where they fit beside the day pills,
 * else one showing the range (GraphPills).
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

ColumnLayout {
    id: block
    property var weatherRoot: null
    property Item toolbar: null            // the view's WeatherToolbar (shared header geometry)
    // Where the parent row starts, and the x the location must stay right of, both in
    // the view's coordinates (the toolbar's coordinates too, as it fills the view).
    property real originX: 0
    property real leftBound: 0
    // The view's HeaderHero, the Weather Elements the layout buttons and the day pills
    // sit beside: where its row starts, in the view's coordinates, and the air the
    // lines keep from the elements.
    property Item hero: null
    property real heroX: 0
    property real heroY: 0
    property real heroGap: 0
    // The x a line spanning top..bottom must stay right of, all in the view's
    // coordinates: clear of the Weather Elements that can come level with it
    // (HeaderHero.elementsWidthAt), not of the widest of them all, so a long first
    // element (the date) doesn't narrow the day pills' line beside a short third.
    function leftBoundAt(top, bottom) {
        return hero ? heroX + hero.elementsX + _elementsRoomAt(top - heroY, bottom - heroY) : 0;
    }
    // The room they take there, with the air kept from them; none under the last of
    // them, where the line can start as far left as they do. In the hero's coordinates.
    function _elementsRoomAt(top, bottom) {
        var w = hero.elementsWidthAt(top, bottom);
        return w > 0 ? w + heroGap : 0;
    }
    // Where the layout buttons' line and the day pills' line start, in the view's
    // coordinates: from the gaps and the layout buttons' rows, not from where the
    // column lays the lines out, which follows from the bounds below.
    readonly property real layoutTop: viewY + locationLine.implicitHeight + layoutLine.Layout.topMargin
    readonly property real pillsTop: layoutTop + layoutButtons.implicitHeight + pillsGap
    // The x the layout buttons must stay right of: beside one row of them, where they
    // fit on one; else beside the two rows they wrap onto.
    readonly property real _layoutOneRowBound: leftBoundAt(layoutTop, layoutTop + layoutButtons.lineHeight)
    readonly property real _layoutOneRowWidth: {
        var w = layoutButtons.pillWidths, sum = 0;
        for (var i = 0; i < w.length; ++i) sum += w[i];
        return w.length ? sum + (w.length - 1) * layoutButtons.spacing : 0;
    }
    readonly property real layoutLeftBound: _layoutOneRowWidth <= plateEnd - (_layoutOneRowBound - viewX)
        ? _layoutOneRowBound
        : leftBoundAt(layoutTop, layoutTop + layoutButtons.lineHeight * 2 + layoutButtons.spacing)
    // The x the day pills (and the graph's range buttons) must stay right of: beside
    // their row, with the dates under the names where they show them. From the pills'
    // line height, not their rows: how many rows they take follows from this.
    readonly property real pillsLeftBound: leftBoundAt(pillsTop, pillsTop + pills.lineHeight
                                                       + (pills.byCount ? pills.secondLineHeight : 0))
    // The widest gap between the temperature and the Weather Elements (HeaderHero) that
    // leaves the layout buttons on one row, and the day pills, beside the graph's one range
    // button, room for three days — or beside all four range buttons, where a narrower gap
    // still makes room for them. Worked out without that gap, nor anything placed by it,
    // so the gap can follow it — and only once the block is built: until then, asking the
    // pills for their widths also builds their place, which follows from the gap.
    property bool _built: false
    Component.onCompleted: _built = true
    readonly property real gapRoom: {
        if (!_built || !hero || !toolbar) return Infinity;
        var room = toolbar.buttonsRight - heroX - hero.elementsXNoGap;
        var top = layoutTop - heroY, line = layoutButtons.lineHeight;   // in the hero's coordinates
        var least = room - _layoutOneRowWidth - _elementsRoomAt(top, top + line);
        if (pillsShown) {
            top += line + pillsGap;
            room -= _elementsRoomAt(top, top + pills.lineHeight + (pills.byCount ? pills.secondLineHeight : 0));
            least = Math.min(least, room - pills.leastWidth
                                    - (rangeShown ? range.compactWidth + Kirigami.Units.largeSpacing * 2 : 0));
            var full = room - rangeFullRowWidth;
            if (rangeShown && full >= toolbar.headerGapMin) least = Math.min(least, full);
        }
        return least;
    }
    property int locationFontSize: 26
    property int providerFontSize: 16
    property bool pillsShown: true
    property bool pillsInBlock: true
    // Keep room under the day pills for the dates they show past five days, also when
    // they show none (the graph layout: see SimpleView's plotH).
    property bool pillsKeepSecondLine: false
    // how much taller the pills' row is with their dates
    readonly property int pillsSecondLineHeight: pills.secondLineHeight
    // where the line of the range buttons and the day pills starts, in the view's
    // coordinates
    readonly property real pillsStart: viewX + (range.visible ? range.x : pills.x)
    property int pillCount: 0
    property int selectedDay: -1
    signal dayClicked(int index, bool byArrow)   // see DayPills
    signal dayStepped(int delta)

    // The Weather graph's range buttons (GraphPills), in the day pills' row before
    // them, a separator between (up to five days); the other layouts have none.
    property bool rangeShown: false
    // the room for that row: from the Weather Elements to the plates' end
    readonly property real pillsRoom: plateEnd - (pillsLeftBound - viewX)
    // All four range buttons where they fit on one row beside the day pills (at the
    // width the day pills want, not the width they get, so the answer never changes the
    // room it is worked out for, and at the gap that goes with it: see rangeGap); else
    // one, showing the range (compact). The room the range takes then, without the gap.
    readonly property real rangeFullRowWidth: range.fullWidth + pills.oneRowWidth
                                              + Kirigami.Units.largeSpacing * (pills.byCount ? 1 : 2)
    readonly property bool rangeFull: rangeFullRowWidth <= pillsRoom
    readonly property real rangeSlot: rangeShown ? (rangeFull ? range.fullWidth : range.compactWidth) : 0
    // Where the view lets them (pillsSlideWhenTight: the Weather graph and the
    // Detailed view), up to five
    // day pills slide in a window between arrows when their names don't fit on one
    // row beside the range (at the full gap) — rather than wrapping onto a second row.
    property bool pillsSlideWhenTight: false
    readonly property bool pillsSlide: pillsSlideWhenTight && !pills.byCount
        && pills.namesWidth + (rangeShown ? rangeSlot + Kirigami.Units.largeSpacing * 2 : 0) > pillsRoom
    // The gap between the range buttons and the day pills. Half as wide when the day
    // pills open with an arrow (past five days, or sliding): the arrow takes the
    // separator's place and brings air of its own round its glyph, so the full gap set
    // the range apart from the arrow farther than from the first day without one.
    readonly property real rangeGap: (pills.byCount || pillsSlide) ? Kirigami.Units.largeSpacing : Kirigami.Units.largeSpacing * 2
    readonly property real rangeRoom: rangeShown ? rangeSlot + rangeGap : 0

    // Middle of the location's capitals from the block's top; the view aligns the
    // block so this sits level with the toolbar buttons.
    readonly property real capCenter: locationLine.y + locationButton.capCenter
    // How far the pills' plates end past where the names end (nameEnd): the graph's
    // row of pills under the header ends this far past the block, level with the
    // pills in it.
    readonly property real pillsOverhang: plateEnd - nameEnd
    // Whether the day pills fit beside the Weather Elements: on at most two rows, or
    // past five days on one, with as few days in the window as it takes (see DayPills). The Weather graph and the Detailed view
    // move them under the header where they don't.
    readonly property bool pillsFit: pills.fitsBeside

    // The block's left edge in the view's coordinates. Everything in it is placed by
    // hand from the view and may extend past that edge, so nothing widens the block.
    readonly property real viewX: originX + x
    // The block's top in the view's coordinates: the views put capCenter on the
    // toolbar's buttonCenterY.
    readonly property real viewY: toolbar ? toolbar.buttonCenterY - capCenter : 0
    // In the block's coordinates, where the source's name ends: level with the outer
    // edge of the refresh glyph.
    readonly property real nameEnd: (toolbar ? toolbar.width - toolbar.rightInset : viewX + width) - viewX
    // where the pills' and the layout buttons' plates end: level with the refresh
    // button's plate
    readonly property real plateEnd: toolbar ? toolbar.buttonsRight - viewX : nameEnd
    // the gap over the day pills' line: as far under the layout buttons as those are
    // under the first line
    readonly property real pillsGap: toolbar ? toolbar.secondRowGap : Kirigami.Units.smallSpacing

    spacing: 0

    Item {
        id: locationLine
        Layout.fillWidth: true
        implicitWidth: 0
        implicitHeight: locationButton.implicitHeight

        // All in this item's coordinates (it starts at the block's left edge).
        // Air between a name and what follows it: a pill's and the source's side
        // padding and a row's spacings.
        readonly property real gap: sourceButton.sidePad * 2 + Kirigami.Units.largeSpacing
                                    + Kirigami.Units.smallSpacing
        // the refresh button's glyph starts 2 px into the button (its hover plate)
        readonly property real glyphLeft: (block.toolbar ? block.toolbar.buttonsLeft + 2 : block.viewX + width)
                                          - block.viewX
        readonly property real leftLimit: block.leftBound - block.viewX
        // the alert mark's gap before the location — half the gap, less 4 px — and the
        // room it takes, gap included
        readonly property real alertGap: Math.round(gap / 2) - 4
        readonly property real alertRoom: alertMark.visible ? alertMark.width + alertGap : 0
        // where the source's name ends — a little nearer the refresh button than the
        // gap — and where it starts at its full width
        readonly property real sourceNameEnd: glyphLeft - gap + Kirigami.Units.smallSpacing
        readonly property real fullSourceNameStart: sourceNameEnd - (sourceButton.implicitWidth - sourceButton.sidePad * 2)

        ProviderButton {
            id: sourceButton
            // the logo alone when a full source leaves the location less than its name
            readonly property bool logoOnly: locationLine.fullSourceNameStart - locationLine.gap
                                             - locationLine.leftLimit - locationLine.alertRoom < locationButton.implicitWidth
            width: logoOnly ? logoOnlyWidth : implicitWidth
            height: implicitHeight
            x: locationLine.sourceNameEnd + sidePad - width
            // centred on the location's capitals, the line the toolbar buttons are on
            y: Math.round(locationButton.capCenter - height / 2)
            root: block.weatherRoot
            toolbar: block.toolbar
            fontSize: block.providerFontSize
        }

        LocationButton {
            id: locationButton
            readonly property real rightLimit: sourceButton.x + sourceButton.sidePad - locationLine.gap
            width: Math.min(implicitWidth, Math.max(0, rightLimit - locationLine.leftLimit - locationLine.alertRoom))
            height: implicitHeight
            x: rightLimit - width
            root: block.weatherRoot
            toolbar: block.toolbar
            fontSize: block.locationFontSize
        }

        // the weather alert, alertGap before the location, centred on its capitals as the
        // toolbar buttons are
        AlertIndicator {
            id: alertMark
            weatherRoot: block.weatherRoot
            toolbar: block.toolbar
            width: implicitWidth
            height: implicitHeight
            x: locationButton.x - locationLine.alertGap - width
            y: Math.round(locationButton.capCenter - height / 2)
        }
    }

    // The layout buttons, the same line in every layout: secondRowGap under whichever
    // reaches lower, the location or the refresh button (larger toolbar icons).
    Item {
        id: layoutLine
        Layout.fillWidth: true
        Layout.topMargin: (block.toolbar ? Math.max(0, block.toolbar.buttonsBottom
                                                       - (block.viewY + locationLine.implicitHeight))
                                           + block.toolbar.secondRowGap
                                         : Kirigami.Units.smallSpacing)
        implicitWidth: 0
        implicitHeight: layoutButtons.implicitHeight

        PillRow {
            id: layoutButtons
            readonly property var root: block.weatherRoot
            x: block.plateEnd - implicitWidth
            wrapWidth: block.plateEnd - (block.layoutLeftBound - block.viewX)
            // on a shared track, reading apart from the day pills under them
            segmented: true
            choice: i18nc("@label a screen reader's name for the buttons Forecast, Graph and Details", "Layout")
            // in the order of popupLayouts: the layouts' short names, which the buttons
            // always show (the long ones in a narrow popup wrapped, or swapped back and
            // forth with these)
            labels: [i18nc("the Daily forecast layout's button", "Forecast"),
                     i18nc("the Weather graph layout's button", "Graph"),
                     i18nc("the Detailed view layout's button", "Details")]
            selectedIndex: root ? root.popupLayouts.indexOf(root.popupLayout) : -1
            // each with its key in the popup: 1, 2, 3
            tooltips: root ? labels.map(function (l, i) { return root.keyedTip(l, String(i + 1)); }) : []
            fontPx: root ? root.layoutButtonFontSize : Kirigami.Theme.defaultFont.pixelSize
            onPicked: (index) => { if (root) root.setLayout(root.popupLayouts[index]); }
            // and the wheel keeps switching them until the pointer moves (main.qml
            // layoutWheelHeld)
            onStepped: (delta) => { if (root) { root.layoutWheelHeld = true; root.stepLayout(delta); } }
        }
    }

    // The day pills, as far under the layout buttons as those are under the first
    // line. No room is kept without them: the layout buttons above stay where they are
    // either way. With pillsKeepSecondLine, room for their dates is kept under pills
    // that have none, so the block is as tall either way.
    Item {
        id: pillsLine
        readonly property bool shown: block.pillsShown && block.pillsInBlock
        Layout.fillWidth: true
        Layout.topMargin: shown ? block.pillsGap : 0
        implicitWidth: 0
        implicitHeight: shown ? Math.max(pills.rowHeight, pills.implicitHeight)
                                + (block.pillsKeepSecondLine ? pills.secondLineRoom : 0) : 0
        DayPills {
            id: pills
            visible: pillsLine.shown
            // rows are right-aligned within the pills' own width
            x: block.plateEnd - implicitWidth
            // from the room beside the Weather Elements to the plates' end, less the
            // range buttons' room in the Weather graph
            wrapWidth: block.pillsRoom - block.rangeRoom
            slide: block.pillsSlide
            weatherRoot: block.weatherRoot
            count: block.pillCount
            selectedDay: block.selectedDay
            onDayClicked: (index, byArrow) => block.dayClicked(index, byArrow)
            onDayStepped: (delta) => block.dayStepped(delta)
        }
        // The range buttons end a gap before the day pills' plates, level with their
        // first row, with a faint separator in the middle of the gap. Where the day
        // pills open with an arrow (past five days, or sliding), the gap goes without one.
        GraphPills {
            id: range
            visible: pillsLine.shown && block.rangeShown
            compact: !block.rangeFull
            weatherRoot: block.weatherRoot
            x: pills.x - block.rangeGap - implicitWidth
            y: Math.round((pills.rowHeight - rowHeight) / 2)
        }
        Rectangle {
            visible: range.visible && !pills.windowed
            width: 1
            height: Math.round(range.rowHeight * 0.6)
            x: pills.x - Math.round(block.rangeGap / 2)
            y: range.y + Math.round((range.rowHeight - height) / 2)
            color: Kirigami.Theme.textColor
            opacity: 0.25
        }
    }

    // Stale marker (see main.qml weatherStale): when the shown data has aged past the
    // threshold, say how old it is instead of passing it off as current.
    Label {
        Layout.alignment: Qt.AlignRight
        visible: block.weatherRoot && block.weatherRoot.weatherStale
        text: block.weatherRoot ? block.weatherRoot.staleAgeText() : ""
        opacity: 0.6
        font.italic: true
        font.pixelSize: Math.round(block.locationFontSize * 0.5)
    }
}
