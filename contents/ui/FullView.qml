/*
 * Full (popup) representation — header, daily tabs, and a continuous
 * scrollable/draggable hourly timeline with day-break dividers. Scrolling the
 * timeline highlights the matching day tab; clicking a tab scrolls to that day.
 * Copyright 2026  pku188, bvlthvzvr — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import "wheel.js" as Wheel

Item {
    id: full

    property var weatherRoot
    // The highlighted day. Normally the day whose card sits at the strip's left edge
    // (leadDay), but a day picked from the tabs wins (chosenDay): the strip cannot
    // scroll far enough to bring the LAST days to the left edge — met.no's sparse
    // 6-hour days are only a few cards wide — so tracking the edge alone would leave
    // an earlier day highlighted, with its sun times and totals in the header.
    // Any scroll of the strip itself hands the selection back to the edge.
    property int leadDay: 0
    property int chosenDay: -1
    readonly property int selectedDay: (chosenDay >= 0 && chosenDay < dayTabsRep.count) ? chosenDay : leadDay
    // The date picked: chosenDay counts from the forecast's first day, which moves on
    // with the first forecast fetched after midnight (onDailyDataChanged below).
    property string _chosenDate: ""
    onChosenDayChanged: {
        var d = weatherRoot && chosenDay >= 0 ? weatherRoot.dailyData[chosenDay] : null;
        _chosenDate = d ? d.date : "";
    }
    // hour whose card the pointer is over, so the header's Weather Elements read it
    // like the graph scrubs: its hour, and for the day-based ones (precip/snow totals,
    // sun, high/low) its day. null when not hovering, so they fall back to the active
    // card's hour and the selected day.
    property var hoveredHourSample: null
    // Timeline index of the entry at the strip's left edge.
    readonly property int leadEntry: leadingEntry(hourlyFlick.contentX)
    // The active card: the hour the Weather Elements read when no card is hovered.
    // The card at the strip's left edge, as the graph reads the hour its window starts
    // at, so scrolling the cards moves the elements through the hours too — unscrolled,
    // the current hour. With a day picked that the strip can't bring to its edge (the
    // last ones), the card that day opens on instead, so the hour and the day-based
    // elements speak of the same day.
    // While the strip scrolls to a picked day, the card it lands on, from the start:
    // following the edge there walked the hour-based elements through every hour it
    // passed (the Date element's icon through the times of day), where the day-based
    // ones change once.
    readonly property var activeHourSample: {
        var tl = timeline;
        if (!tl.length || !weatherRoot) return null;
        var edge = (chosenDay >= 0 && scrollAnim.running) ? leadingEntry(scrollAnim.to) : leadEntry;
        var i = Math.max(0, Math.min(tl.length - 1, edge));
        if (chosenDay >= 0 && weatherRoot.dayIndexForDate(tl[i].date) !== selectedDay)
            i = leadingEntry(dayCardX(selectedDay));
        // a day divider stands for the day it opens: that day's first card
        while (i < tl.length - 1 && tl[i].dayBreak) ++i;
        return tl[i].dayBreak ? null : tl[i];
    }

    // Uniform padding around the whole popup
    readonly property int pad: Math.round(Kirigami.Units.gridUnit * 0.85)
    // How much further in the day tabs and the hourly cards start and end: the same for
    // both, so their outer edges line up. The day tabs' arrows sit in this margin.
    readonly property int cardsInset: Kirigami.Units.largeSpacing

    // Top of the header row, in view coordinates (the content's top margin plus the
    // header's own lift). The header content is positioned from the shared geometry in
    // WeatherToolbar, which is in view coordinates too; this converts between the two.
    readonly property int headerY: Math.round(pad * 0.4) - Math.round(Kirigami.Units.gridUnit * 0.35)

    // Hourly timeline geometry (used for both layout and scroll math)
    // Card width FLEXES to the visible strip: a whole number of cards fills the
    // width exactly, so the last card is never chopped off — whatever width the box
    // ends up (on the desktop it's dictated by the graph layout's size). Falls back
    // to the base width before the strip has a width. ponytail: targets hour cards;
    // a day-break divider in view leaves a small remainder, but the common
    // resting view (today, no midnight in frame) fills cleanly.
    readonly property int hourCardBaseW: Math.round(Kirigami.Units.gridUnit * 5.9)
    // How many is a function of the width, as a deal needs it for one the strip doesn't
    // have yet (redeal).
    // The day tabs stand in line with the cards when there are enough days to fill their
    // row, so the cards don't get narrower than a tab's text needs then: at "↑ -48° ↓ -50°"
    // that is wider than a card can be, and there is one card fewer. With fewer days the
    // tabs are wider than the cards anyway, and their text sets no limit.
    // The cards' own readouts set one too: with a wide reading, a large or a bold font
    // there are fewer cards, each wide enough for it.
    function _cardCountIn(avail) {
        if (avail <= 0) return 1;
        var n = Math.min(Math.round(avail / (hourCardBaseW + hourGapBase)),
                         Math.floor((avail + hourGapBase)
                                    / (readoutWidth + Kirigami.Units.largeSpacing + hourGapBase)));
        var tabs = Math.floor((avail + hourGapBase) / (dayTabsBox.tabMinWidth + hourGapBase));
        if (dayTabsRep.count >= tabs) n = Math.min(n, tabs);
        return Math.max(1, n);
    }
    readonly property int hourCardCount: _cardCountIn(hourlyFlick.width)
    readonly property int hourCardW: {
        var avail = hourlyFlick.width;
        if (avail <= 0) return hourCardBaseW;
        return Math.max(Math.round(hourCardBaseW * 0.8),
                        Math.floor((avail - (hourCardCount - 1) * hourGapBase) / hourCardCount));
    }
    // Entrance "deal" timing. cardDealDurationPercent scales the per-card animation
    // AND the stagger between cards together, so the whole sequence keeps its shape
    // at any speed: 100 = the original pace, 60 = the default, 50 = twice as fast,
    // 0 = instant. Set from the Cards tab ("Card entrance duration").
    readonly property int  dealDurationBase: 550   // per-card slide/fade/scale, ms
    readonly property int  dealStaggerBase:  75    // delay added per card, ms
    readonly property real dealPercent: (weatherRoot ? weatherRoot.cardDealDurationPercent : 60) / 100
    readonly property int  dealDuration: Math.max(0, Math.round(dealDurationBase * dealPercent))
    readonly property int  dealStagger:  Math.max(0, Math.round(dealStaggerBase  * dealPercent))
    // How wide the strip will be once the popup has this layout's size: its saved width
    // (detailPopupWidth, the popup's content) — or its implicit width before one is
    // saved — less this view's sides. A switch from another layout shows this view, and so deals
    // its cards, while the popup still has that layout's size: judged by the strip's
    // width then (574 px from the graph's 620), only the cards that fitted it dealt, and
    // the ones the larger popup showed a moment later were already at rest.
    // On the desktop the box's width this layout gets back instead (main.qml's
    // desktopViewWidth): the popup's saved width has nothing to do with it there, and
    // a box wider than that left the cards past it at rest.
    // In the System Tray too it is as wide as it is: the popup there keeps its size from
    // one layout to the next.
    readonly property real dealWidth: {
        if (!weatherRoot || weatherRoot.inSystemTray) return hourlyFlick.width;
        if (hourlyFlick.width <= 0) return hourlyFlick.width;
        var w = weatherRoot.planar
            ? weatherRoot.desktopViewWidth("cards", Math.max(implicitWidth, Layout.minimumWidth))
            : (Plasmoid.configuration.detailPopupWidth || Math.round(implicitWidth));
        if (w <= 0) return hourlyFlick.width;
        // never under the view's minimum, as the popup isn't either (main.qml's applySize)
        return Math.max(w, Math.ceil(Layout.minimumWidth)) - (width - hourlyFlick.width);
    }

    // As tall as what a card shows — the hour, the weather icon, the temperature and a
    // row for each readout chosen — with some air above and below. Worked out from the
    // fonts and the settings, not from a card, so all of them are as tall, whatever
    // their hour has to show.
    readonly property int hourCardH: {
        var n = hourLines.length;
        return Math.ceil(hourTimeProbe.implicitHeight + hourTempProbe.implicitHeight)
             + (weatherRoot ? weatherRoot.hourlyIconSize : 32) + 2 * hourCardSpacing
             + n * (hourCardSpacing + hourMetricRowH) + Math.max(0, n - 1) * hourMetricGap
             + 2 * Kirigami.Units.largeSpacing;
    }
    // the readouts chosen (main.qml hourlyMetrics)
    readonly property var hourLines: weatherRoot ? weatherRoot.hourlyMetrics : []
    // the font of the cards' readouts and the day tabs' precipitation (Appearance → Daily
    // forecast → Weather elements font)
    readonly property int elementsFontPx: weatherRoot ? weatherRoot.forecastElementsFontSize : 13
    // between a readout's icon, its reading and the wind's arrow
    readonly property int readoutSpacing: Math.round(elementsFontPx * 0.4)
    // The widest a readout gets over the forecast's hours, with its icon or the wind's
    // arrow. It reads the font too, so a new font measures again (see tabNameBold), and
    // runs on the steady clock, as some readings ask which hour is now (see measureSteady).
    // While main.qml writes a forecast it keeps the width it has, to measure once.
    // Hidden, it measures all the same, unlike DetailedView.textWidths: it doesn't read
    // `visible`, so showing this layout measures nothing, and holding a new forecast's few
    // ms back until then would only add them to the switch.
    FontMetrics {
        id: readoutFont
        font.family: Kirigami.Theme.defaultFont.family
        font.pixelSize: full.elementsFontPx
        font.weight: weatherRoot ? weatherRoot.forecastElementsFontWeight : Font.Normal
    }
    readonly property var _readoutHeld: ({ width: 0 })
    readonly property real readoutWidth: {
        var _font = readoutFont.font;
        if (!weatherRoot) return 0;
        if (weatherRoot.applyingWeather) return _readoutHeld.width;
        return _readoutHeld.width = weatherRoot.measureSteady(_measureReadouts);
    }
    function _measureReadouts() {
        var w = 0, seen = {};
        for (var i = 0; i < timeline.length; ++i) {
            if (timeline[i].dayBreak) continue;
            for (var j = 0; j < hourLines.length; ++j) {
                var ro = weatherRoot.hourlyReadout(hourLines[j], timeline[i]);
                var key = ro.id + "|" + ro.val;
                if (!ro.val.length || seen[key]) continue;
                seen[key] = true;
                var icon = weatherRoot.hourlyMetricIcon(ro.id, timeline[i]);
                w = Math.max(w, Math.ceil(readoutFont.advanceWidth(ro.val))
                    + (icon ? weatherRoot.readingIconWidth(icon, elementsFontPx) + readoutSpacing : 0)
                    + (ro.id === "wind" ? weatherRoot.windArrowSize + readoutSpacing : 0));
            }
        }
        return w;
    }
    // between a card's lines, and more of it between two readouts
    readonly property int hourCardSpacing: Kirigami.Units.smallSpacing * 2
    readonly property int hourMetricGap: Kirigami.Units.smallSpacing
    // a card's hour and temperature, for their heights (hourCardH), and a day tab's
    // reading (rowsHeight)
    Label {
        id: hourTimeProbe
        visible: false
        text: "0"
        font.bold: true
        font.pixelSize: weatherRoot ? weatherRoot.hourFontSize : 14
    }
    Label {
        id: hourTempProbe
        visible: false
        text: "0"
        font.bold: true
        font.pixelSize: weatherRoot ? weatherRoot.hourlyTempFontSize : 13
    }
    Label {
        id: dayReadingProbe
        visible: false
        text: "0"
        font.pixelSize: full.elementsFontPx
        font.weight: weatherRoot ? weatherRoot.forecastElementsFontWeight : Font.Normal
    }
    // Air in the day tabs on top of the spacing between their lines, so their readings
    // stand as far apart as the hourly cards' do: over the temperatures and under the
    // last line, and more of it over each of the day's readings.
    readonly property int dayLineGap: Kirigami.Units.smallSpacing
    readonly property int dayReadingGap: Math.round(Kirigami.Units.gridUnit * 0.55)
    // how many readings the day tabs have: the precipitation and the sunshine
    readonly property int dayReadings: !weatherRoot ? 0
        : (weatherRoot.showDayPrecip ? 1 : 0) + (weatherRoot.showDaySunshine ? 1 : 0)
    // The height that comes and goes with the settings: the cards', and the day tabs'
    // readings. The popup follows it (main.qml followForecastRows) — the tabs' own air
    // is in it for a popup saved before they had any.
    readonly property int rowsHeight: hourCardH + 2 * dayLineGap
        + dayReadings * (Math.ceil(dayReadingProbe.implicitHeight) + Kirigami.Units.smallSpacing + dayReadingGap)
    // A reading under a day tab's temperatures, its icon before it. The icon, colour and
    // font are the hourly cards' readouts' (Weather elements style and font). `dim`: a day
    // with none of it, so the others stand out.
    component DayReading: RowLayout {
        id: dayReading
        property bool shown: false
        property string icon: ""
        property string reading: ""   // styled text
        property bool dim: false
        // from its text, not the row's own width, which goes with the view when hidden
        readonly property real contentWidth: shown && reading.length > 0 && full.weatherRoot
            ? full.weatherRoot.readingIconWidth(icon, full.elementsFontPx) + spacing + dayReadingLabel.implicitWidth : 0
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: full.dayReadingGap
        visible: shown
        spacing: full.readoutSpacing
        opacity: dim ? 0.5 : 1
        ReadingIcon {
            visible: dayReading.reading.length > 0
            weatherRoot: full.weatherRoot
            name: dayReading.icon
            fontPx: full.elementsFontPx
            colored: full.weatherRoot ? full.weatherRoot.hourlyIconsColored : false
            opacity: colored ? 1 : 0.75
        }
        Label {
            Accessible.ignored: true
            id: dayReadingLabel
            textFormat: Text.StyledText
            font.pixelSize: full.elementsFontPx
            font.weight: full.weatherRoot ? full.weatherRoot.forecastElementsFontWeight : Font.Normal
            text: dayReading.reading
        }
    }
    // A day-break marker takes a WHOLE card slot, not a narrow one. hourCardW is
    // sized so a whole number of cards exactly fills the strip, which keeps the
    // right edge flush — but only while every element in the row is one card wide.
    // A narrow divider broke that grid: any scroll position with a divider on
    // screen shifted everything by (hourCardW - dayBreakW), so the last card came
    // out sliced. Giving the divider a full slot makes the row a uniform grid
    // again, so every snap position is flush by construction. The label itself is
    // unchanged — it just centres in a wider box, which is where the extra width
    // goes (the "responsive margins" around it).
    readonly property int dayBreakW: hourCardW
    readonly property int hourGapBase: Kirigami.Units.smallSpacing * 2
    // The gap absorbs the leftover, so the grid fills the viewport EXACTLY.
    // hourCardW has to be a whole number of pixels, and flooring it leaves a few px
    // of slack — enough for a sliver of the NEXT card to show past the right edge
    // (a 4 px stripe at 1460 px wide, on every scroll position). Widening the gaps
    // by a fraction of a pixel each instead consumes that slack, which also makes
    // the scrollable range an exact multiple of the card pitch — that is what lets
    // the final card come to rest flush rather than half cut off.
    // Spread over the gaps rather than taken out of the strip's width because the
    // width is what the layout gives us: deriving the Flickable's width from the
    // card grid would feed back into the view's implicitWidth on the desktop.
    readonly property real hourGap: {
        var avail = hourlyFlick.width;
        if (avail <= 0 || hourCardCount <= 1) return hourGapBase;
        return Math.max(2, (avail - hourCardCount * hourCardW) / (hourCardCount - 1));
    }
    // from one card's left edge to the next one's
    readonly property real cardPitch: hourCardW + hourGap
    // Fixed height for a per-hour readout row. Each card always reserves this
    // height per configured metric (even when a given hour has no value, e.g.
    // snow on a dry hour), so the centered time/icon/temp cluster sits at the
    // same Y on every card instead of drifting between 1- and 2-readout hours.
    // Must clear the TALLEST content — the wind glyph at 1.6× the readout font.
    // Its line box runs taller than its em, so + smallSpacing of headroom keeps
    // it fully inside the row (else it overflows downward and crowds line 2); and the
    // wind arrow, which has a size of its own.
    readonly property int hourMetricRowH: Math.max(
        Kirigami.Units.iconSizes.small, weatherRoot ? weatherRoot.windArrowSize : 0,
        Math.round(elementsFontPx * 1.6)
            + Kirigami.Units.smallSpacing)

    // ── "Corner split" precip gradient for hourly cards (precip-corner-split.js) ──
    // Rain blooms from the BOTTOM-LEFT corner in blue; snow blooms from the
    // TOP-RIGHT corner in white. Each corner grows + brightens with its share of
    // the precip chance, so a wintry-mix hour shows a diagonal of both, an all-rain
    // hour is just blue, an all-snow hour just white. Dry/low hours stay clean.
    readonly property var  rainBlue:      [66, 165, 245]    // #42a5f5 rain hue
    readonly property var  snowWhite:     [234, 242, 255]   // snow
    readonly property real rainTideFloor: weatherRoot ? weatherRoot.precipDisplayFloor : 15   // shared floor: % at/under which a card stays clean (no wash, no readout)
    function rainTideT(pct) {                // overall intensity 0..1 (0 at floor, 1 at 100%)
        if (isNaN(pct)) return 0;
        var t = (pct - rainTideFloor) / (100 - rainTideFloor);
        return t < 0 ? 0 : (t > 1 ? 1 : t);
    }
    // The faintest background a card can show from a real chance: whole-percent chances
    // start washing at floor + 1 (21%), i.e. one step of the floor..100 range. An hour
    // with measurable precipitation but no chance published (met.no outside the Nordics)
    // gets at least this, so 0.1-0.5 mm — which maps under the floor — isn't left blank
    // while its card plainly reads as rain.
    readonly property real rainTideMinT: 1 / (100 - rainTideFloor)
    // Fraction of the precip falling as snow (0 = all rain → blue corner, 1 = all
    // snow → white corner). Gate on the SAME icon the card shows (precipAwareCode)
    // so a snow glyph ALWAYS gets a white corner — even a flurry that accumulates to
    // ~0. Then grade the split by air temp: a clearly-cold hour reads pure white,
    // while a near-freezing snow hour keeps a blue corner too (the wintry-mix
    // diagonal). Rain-coded hours stay all blue.
    function snowFraction(code, precip, precipAmt, snowCm, temp) {
        var ic = weatherRoot ? weatherRoot.precipAwareCode(code, precip, precipAmt, snowCm, temp) : code;
        // Sleet (68/69/83/84, main.qml isSleetCode) is a rain/snow MIX — give it a
        // half-and-half wash so the corner shows both colours, matching the sleet
        // glyph (MET Norway's sleet and the near-freezing rain precipAwareCode turns
        // into sleet land here; pure blue read as plain rain). Freezing rain
        // (56/57/66/67) keeps the same wash it had when the near-freezing hours were
        // still given 66: v2.10 moved those to 68/83 and left this check behind, so
        // every sleet corner came out all blue.
        if (ic === 56 || ic === 57 || ic === 66 || ic === 67
                || (weatherRoot && weatherRoot.isSleetCode(ic))) return 0.5;
        if (!((ic >= 71 && ic <= 77) || ic === 85 || ic === 86)) return 0;   // icon says rain → all blue
        if (isNaN(temp)) return 1;
        var f = weatherRoot && weatherRoot.units === "fahrenheit";
        var tAllSnow = f ? 31 : -0.5, tAllRain = f ? 37 : 3;
        var frac = (tAllRain - temp) / (tAllRain - tAllSnow);
        frac = frac < 0 ? 0 : (frac > 1 ? 1 : frac);
        return Math.max(0.45, frac);         // snow per icon → keep a visible blue hint when marginal
    }
    function tideRgbaStr(c, a) { return "rgba(" + c[0] + "," + c[1] + "," + c[2] + "," + a.toFixed(3) + ")"; }

    // true while the hourly strip is in motion (drag/flick or wheel/tab animation);
    // hourly card animations pause during this for smooth scrolling
    readonly property bool scrolling: hourlyFlick.moving || scrollAnim.running

    // Animated icons are built only once the popup has been opened and the cards
    // have been dealt: until then the static icons show, which look the same at
    // rest, so neither the first frame nor the deal waits on building them. Stays
    // true — built icons are kept and just hold still while the popup is closed.
    property bool iconsLive: false
    Timer {
        id: iconsLiveTimer
        // the deal's length: its per-card stagger (capped at ten cards) plus one card's own
        interval: 10 * full.dealStagger + full.dealDuration + 50
        onTriggered: if (full.onScreen && full.visible) full.iconsLive = true
    }

    // bumping this re-deals the hourly cards (entrance animation). Fires on
    // creation, on every popup open, and on becoming visible again — the view is
    // now kept warm across layout switches (main.qml), so a switch reveals it
    // rather than rebuilding it; onVisibleChanged replays the intro on that switch.
    property int dealRun: 0
    // Timeline index of the first entry on screen when a deal starts. The stagger counts
    // from it, so a deal replayed on a strip that is scrolled away from the start (the
    // layout switch keeps the scroll position) still cascades from the left edge instead
    // of every card waiting out the maximum delay and landing at once.
    property int dealBase: 0
    // The last one on screen then, or the one after it, as a strip resting between two
    // cards shows one more. Both are for the strip at the width it is about to have
    // (dealWidth), not by where the cards are now: at the last layout's width other ones
    // can be on screen, and the resized popup showed cards left at rest.
    property int dealEnd: 0
    function redeal() {
        dealBase = Math.min(leadingEntry(stripPlace * cardPitch), _lastPlaceIn(dealWidth));
        dealEnd = dealBase + _cardCountIn(dealWidth);
        dealRun++;
        if (!iconsLive) iconsLiveTimer.restart();
    }
    Component.onCompleted: { syncTimelineModel(); if (visible && onScreen) redeal(); }
    onVisibleChanged: if (visible) redeal()
    Connections {
        target: full.weatherRoot
        function onExpandedChanged() {
            if (full.weatherRoot.expanded) {
                scrollAnim.stop();
                full.stripPlace = 0;
                hourlyFlick.contentX = 0;   // always reopen on today's tab
                full.chosenDay = -1;
                dayTabsBox.keepSelectedShown(false);   // today's tab in view at once
                if (full.visible) full.redeal();
            }
        }
        // The days count from a new first one after midnight, while a scrolled desktop
        // widget stays on the hours it shows: the highlight follows them, or the header
        // and the tab would be a day ahead. A picked day that is over is no pick.
        function onDailyDataChanged() {
            if (full.chosenDay >= 0)
                full.chosenDay = full.weatherRoot.dailyData.findIndex(d => d.date === full._chosenDate);
            full.leadDay = full.leadingDay(hourlyFlick.contentX);
        }
    }

    // False while the popup is closed. Plasma keeps the view alive (and `visible`)
    // behind a hidden popup, so an animated icon gated on `visible` alone keeps
    // decoding frames for a window nobody can see.
    readonly property bool onScreen: Window.visibility !== Window.Hidden

    // toolbar buttons floated at the very top-right corner (out of the header
    // flow, so they don't push the condition/location down)
    WeatherToolbar {
        id: toolbar
        pad: full.pad
        root: weatherRoot
        // the location line is centred on the top buttons; see WeatherToolbar.topDrop
        lineCap: rightBlock.capCenter
        // beside refresh, a wheel notch along the hourly cards either way
        stepButtons: true
        canStepBack: full.canScrollBack
        canStepForward: full.canScrollForward
        stepBackText: i18n("Earlier hours")
        stepForwardText: i18n("Later hours")
        onStepped: (delta) => full.scrollNotch(delta)
    }

    implicitWidth:  content.implicitWidth  + pad * 2
    implicitHeight: content.implicitHeight + pad + Math.round(pad * 0.4)
    Layout.minimumWidth: Kirigami.Units.gridUnit * 32 + pad * 2
    // all of its height, as nothing in it scrolls up or down: a saved popup height
    // under it (a header that has grown since) cut the hourly cards off at the bottom
    Layout.minimumHeight: implicitHeight

    // Continuous hourly model — rebuilds after each fetch and when the day count
    // changes (those properties are read here to register the dependency).
    readonly property var timeline: {
        if (!weatherRoot) return [];
        var _dep1 = weatherRoot.allHourly;
        var _dep2 = weatherRoot.dailyDays;
        return weatherRoot.timeline();
    }

    // ── The card strip's model, kept in step with `timeline` ─────────────
    // The strip used to take `timeline` (a plain JS array) as its model directly.
    // Qt reuses the cards when a new array has the same LENGTH, but rebuilds every
    // one of them when the length changes — and the length changes on the first
    // refresh after each hour turns, when the hour that just passed drops off the
    // front. That rebuilt all ~160 cards in the background every hour, and the next
    // popup open paid to render them from scratch: the "slow again after a while".
    //
    // This ListModel is updated IN PLACE instead: hours that have passed are removed
    // from the front, rows whose content changed are overwritten, new ones appended.
    // A typical hourly refresh now destroys one card and creates none.
    //
    // Each row holds the whole entry in ONE role. One role per field would be
    // unsafe: ListModel fills a field a row doesn't have with a type default, so a
    // day divider would read `temp` as 0 and an hour `dayBreak` as false. A single
    // role keeps undefined as undefined and NaN as NaN, exactly as `timeline` has it.
    ListModel { id: timelineModel }
    property var _syncedTimeline: []   // what timelineModel currently holds, in order
    function _entryKey(e) { return e.dayBreak ? "break|" + e.date : e.time; }
    function _sameEntry(a, b) {
        var ka = Object.keys(a), kb = Object.keys(b);
        if (ka.length !== kb.length) return false;
        for (var i = 0; i < ka.length; ++i) {
            var x = a[ka[i]], y = b[ka[i]];
            if (x !== y && !(x !== x && y !== y)) return false;   // NaN equals NaN here
        }
        return true;
    }
    function syncTimelineModel() {
        var next = timeline || [], cur = _syncedTimeline, i, dropped = 0;
        // 1. drop what has scrolled into the past: find the new first entry among the
        //    current rows and remove everything before it. No match (a new location,
        //    provider or day count) → nothing to drop; rows are overwritten below.
        if (next.length && cur.length) {
            var firstKey = _entryKey(next[0]);
            for (i = 0; i < cur.length; ++i) {
                if (_entryKey(cur[i]) !== firstKey) continue;
                if (i > 0) { timelineModel.remove(0, i); cur = cur.slice(i); dropped = i; }
                break;
            }
        }
        // 2. overwrite rows in place — only the ones whose content actually changed
        var common = Math.min(cur.length, next.length);
        for (i = 0; i < common; ++i)
            if (!_sameEntry(cur[i], next[i])) timelineModel.set(i, { entry: next[i] });
        // 3. append anything new at the end, in one insert; or trim what's left over
        if (next.length > common) {
            var add = [];
            for (i = common; i < next.length; ++i) add.push({ entry: next[i] });
            timelineModel.append(add);
        } else if (cur.length > common) {
            timelineModel.remove(common, cur.length - common);
        }
        _syncedTimeline = next.slice();
        // keep a scrolled strip on the same hour when expired ones drop off the front,
        // and never past the end when fewer cards remain (Forecast days, another source)
        var prevPlace = stripPlace;
        if (dropped > 0 && stripPlace > 0) stripPlace = Math.max(0, stripPlace - dropped);
        stripPlace = Math.min(stripPlace, _lastPlaceIn(dealWidth));
        if (stripPlace !== prevPlace) placeStrip();
    }
    onTimelineChanged: syncTimelineModel()

    // x offset to open a day at its configured start hour (detailDayStartHour:
    // 6 = 6AM, skipping the overnight cards; 0 = midnight) — except "today"
    // (index 0), which opens at its first available card, i.e. the current hour.
    //
    // A 6-hour BLOCK is never skipped. The start-hour rule exists to skip a long
    // overnight run of hourly cards; a day of blocks has only about four cards, so
    // applying it there throws away a quarter of the day — with met.no's
    // 02/08/14/20 blocks a 6AM start would open on 08–14 and hide 02–08 entirely.
    // So the day opens at the first card that is EITHER a block or at/after the
    // start hour, whichever comes first. That also handles the mixed day where
    // met.no's hourly data runs out partway: its couple of overnight hourly cards
    // are still skipped, but the 02–08 block that follows them is not.
    function dayCardX(dayIdx) {
        if (!weatherRoot || dayIdx < 0 || dayIdx >= weatherRoot.dailyData.length) return 0;
        var date = weatherRoot.dailyData[dayIdx].date;
        var pos = 0, firstPos = -1;
        for (var i = 0; i < timeline.length; ++i) {
            var e = timeline[i];
            if (!e.dayBreak && e.date === date) {
                if (firstPos < 0) firstPos = pos;
                if (dayIdx !== 0 && (e.spanHours > 1
                        || new Date(e.time).getHours() >= weatherRoot.detailDayStartHour)) return pos;
            }
            pos += (e.dayBreak ? dayBreakW : hourCardW) + hourGap;
        }
        return firstPos < 0 ? 0 : firstPos;
    }

    // Timeline index of the entry at the left edge for a given scroll offset (one in
    // the gap after an entry: the next one), -1 past the last. Worked out rather than
    // walked to, as day breaks are as wide as cards (dayBreakW): this runs on every
    // frame of a scroll.
    function _entryAt(contentX) {
        var pitch = cardPitch;
        if (pitch <= 0) return timeline.length ? 0 : -1;
        var i = Math.max(0, Math.floor(contentX / pitch));
        if (contentX - i * pitch >= hourCardW) ++i;
        return i < timeline.length ? i : -1;
    }
    function leadingEntry(contentX) {
        return Math.max(0, _entryAt(contentX));
    }

    // which day index sits at the left edge for a given scroll offset
    function leadingDay(contentX) {
        if (!weatherRoot) return 0;
        var i = _entryAt(contentX);
        return i >= 0 ? weatherRoot.dayIndexForDate(timeline[i].date) : 0;
    }

    // Where the strip was scrolled to, in cards from its start (a fraction between two).
    // Its pixel offset can't tell: the cards flex with the strip, so at another width the
    // same offset is another card's place, further off the later the day. And a layout
    // switch gives this view the other layouts' widths while it is hidden, where the
    // strip may end short of the offset: Flickable pulls it back then, and the last day
    // came back cards too early, cut off at the edges. So only a scroll sets the place
    // (scrollAnim, or the user's drag), and a new width puts the strip back on it.
    property real stripPlace: 0
    // the furthest place of a strip that wide: its last cards filling it
    function _lastPlaceIn(avail) {
        return Math.max(0, timeline.length - _cardCountIn(avail));
    }
    function placeStrip() {
        if (hourlyFlick.moving && visible) return;   // the user's to move; it snaps at the end
        var x = Math.min(stripPlace * cardPitch, Math.max(0, hourlyFlick.contentWidth - hourlyFlick.width));
        if (scrollAnim.running) {
            if (Math.abs(scrollAnim.to - x) < 1) return;
            // a scroll the resize caught: its target is where that card was
            scrollAnim.stop();
            pendingDay = -1;
        }
        hourlyFlick.contentX = x;
    }

    // clicking a day tab animates the timeline to that day's first card
    // Left edges of the CARD entries only, in strip order. Wheel stepping works on
    // this list rather than on pixel distances, so "2 cards" always advances by two
    // hours of forecast: a day divider between them is passed over without
    // consuming a step, and no snap-to-nearest can round the move up or down.
    readonly property var cardXs: {
        var out = [], pos = 0;
        for (var i = 0; i < timeline.length; ++i) {
            var e = timeline[i];
            if (!e.dayBreak) out.push(pos);
            pos += (e.dayBreak ? dayBreakW : hourCardW) + hourGap;
        }
        return out;
    }
    function cardIndexAt(x) {
        var best = 0, bd = Infinity;
        for (var i = 0; i < cardXs.length; ++i) {
            var d = Math.abs(cardXs[i] - x);
            if (d < bd) { bd = d; best = i; }
        }
        return best;
    }
    // x offset `n` cards along from whatever card `fromX` is resting on.
    function stepCardsX(fromX, n) {
        if (!cardXs.length) return fromX;
        var i = Math.max(0, Math.min(cardXs.length - 1, cardIndexAt(fromX) + n));
        var maxX = Math.max(0, hourlyFlick.contentWidth - hourlyFlick.width);
        return Math.max(0, Math.min(maxX, cardXs[i]));
    }

    // One mouse wheel notch along the hourly cards, dir +1 later and -1 earlier:
    // cardsPerScroll cards, gliding for the user's Scroll animation (Appearance → Daily
    // forecast). The wheel over the strip and the arrows beside refresh both take it.
    // What a screen reader reads out after a key (main.qml speakTimer): the first hour on
    // the strip after one that scrolls it, else the day.
    function spoken(kind) {
        if (!weatherRoot) return "";
        var i = leadingEntry(stripPlace * cardPitch), list = timeline;
        if (i < list.length && list[i].dayBreak) ++i;
        return kind === "hour" && i < list.length ? weatherRoot.spokenHour(list[i], true)
                                                  : weatherRoot.spokenDay(selectedDay);
    }
    function scrollNotch(dir) {
        // chain off the in-flight target so rapid notches stack
        var base = scrollAnim.running ? scrollAnim.to : hourlyFlick.contentX;
        var targetX = stepCardsX(base, dir * (weatherRoot ? weatherRoot.cardsPerScroll : 1));
        // a notch against the end stop moves nothing, so it leaves a picked day
        // selected rather than flipping the highlight back
        if (Math.abs(targetX - base) < 0.5) return;
        chosenDay = -1;
        scrollAnim.stop();
        scrollAnim.duration = weatherRoot ? weatherRoot.cardSlideMs : scrollAnim.quickMs;
        scrollAnim.from = hourlyFlick.contentX;
        scrollAnim.to = targetX;
        scrollAnim.start();
    }
    // whether a notch would move the strip, either way: the arrows' enabled state
    readonly property real _stripTarget: scrollAnim.running ? scrollAnim.to : hourlyFlick.contentX
    readonly property bool canScrollBack: _stripTarget > 0.5
    readonly property bool canScrollForward: _stripTarget < hourlyFlick.contentWidth - hourlyFlick.width - 0.5

    // Day stepping for the tab wheel. selectedDay only catches up once the scroll
    // animation has moved contentX, so a fast second notch would otherwise step
    // from the day we are still leaving. pendingDay remembers the destination.
    property int pendingDay: -1
    function stepDay(delta) {
        var maxDay = (weatherRoot ? Math.min(weatherRoot.dailyDays, weatherRoot.dailyData.length) : 1) - 1;
        var from = (pendingDay >= 0) ? pendingDay : selectedDay;
        var to = Math.max(0, Math.min(maxDay, from + delta));
        if (to === from) return;
        pendingDay = to;
        chosenDay = to;
        scrollToDay(to);
    }

    // Home / 0 in the popup: back to the current hour, the strip's start, with today
    // selected again as the strip there shows it.
    function goNow() {
        pendingDay = -1;
        chosenDay = -1;
        if (_stripTarget < 0.5) return;
        scrollAnim.stop();
        scrollAnim.duration = scrollAnim.quickMs;
        scrollAnim.from = hourlyFlick.contentX;
        scrollAnim.to = 0;
        scrollAnim.start();
    }
    function scrollToDay(dayIdx) {
        var target = Math.min(dayCardX(dayIdx),
                              Math.max(0, hourlyFlick.contentWidth - hourlyFlick.width));
        scrollAnim.stop();
        scrollAnim.duration = scrollAnim.quickMs;
        scrollAnim.from = hourlyFlick.contentX;
        scrollAnim.to = target;
        scrollAnim.start();
    }

    // snap a raw scroll offset to the nearest hour-card left edge, so a drag/
    // flick/wheel never rests mid-card (which crops the edge cards). Walks the
    // same running `pos` as dayCardX/leadingDay; day-break dividers aren't snap
    // targets (you rest on a card, not on a divider). Clamped to the scrollable
    // range, so the far end stays flush-right.
    function nearestCardX(x) {
        var maxX = Math.max(0, hourlyFlick.contentWidth - hourlyFlick.width);
        x = Math.max(0, Math.min(maxX, x));
        // maxX is a candidate in its own right. The card grid and the scrollable
        // range don't quite share a boundary (hourCardW is floored, leaving a few
        // px of slack), so without this the nearest card edge to the end can sit a
        // whole slot short — leaving the final card half off-screen with no way to
        // reach it by scrolling. It was most obvious under met.no, where a day is
        // four wide blocks rather than 24 cards.
        var pos = 0, best = maxX, bestDist = Math.abs(maxX - x);
        for (var i = 0; i < timeline.length; ++i) {
            var e = timeline[i];
            if (!e.dayBreak) {
                var d = Math.abs(pos - x);
                if (d < bestDist) { bestDist = d; best = pos; }
            }
            pos += (e.dayBreak ? dayBreakW : hourCardW) + hourGap;
        }
        return Math.max(0, Math.min(maxX, best));
    }

    // One column. A grid layout rather than a column, so the day tabs and the hourly
    // strip can trade places (Layout.row): weatherRoot.hourlyCardsFirst puts the
    // strip on top, right under the header.
    GridLayout {
        id: content
        columns: 1
        rowSpacing: Kirigami.Units.smallSpacing
        columnSpacing: 0
        anchors.fill: parent
        anchors.leftMargin: full.pad
        anchors.rightMargin: full.pad
        anchors.bottomMargin: full.pad
        anchors.topMargin: Math.round(full.pad * 0.4)
        readonly property bool cardsFirst: full.weatherRoot ? full.weatherRoot.hourlyCardsFirst : false
        // the air under the header, and the wider gap between the tabs and the strip,
        // whichever comes first
        readonly property int underHeader: Kirigami.Units.smallSpacing + toolbar.contentGap
        readonly property int betweenRows: Math.round(Kirigami.Units.largeSpacing * 1.6)

        // ── Header ────────────────────────────────────────────────────────
        // Placed from the shared header geometry in WeatherToolbar (view coordinates,
        // converted here via headerY), so everything lands in the same spots as in the
        // graph layout.
        RowLayout {
            id: headerRow
            Layout.row: 0
            Layout.fillWidth: true
            // Out to the view's right edge, past the content's padding: the day pills and
            // the layout buttons reach a pill's padding past the refresh glyph's edge, and
            // a row ending at the padding doesn't hand the input on that strip to them.
            Layout.rightMargin: -full.pad
            // Pinned to the top of its cell. A popup taller than the content gets the
            // spare height spread between the rows (which gives the rows below their
            // breathing room), and a centred header would drift down with it, away
            // from where the other layout shows the same icon and location.
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: full.headerY - content.anchors.topMargin
            spacing: Kirigami.Units.largeSpacing

            // Icon, temperature, condition and Weather Elements — the same block as the
            // graph layout's (see HeaderHero); only what differs is handed in here.
            HeaderHero {
                id: heroRow
                Layout.alignment: Qt.AlignTop
                Layout.leftMargin: toolbar.heroRowX - full.pad
                Layout.topMargin: toolbar.heroRowY - full.headerY
                weatherRoot: full.weatherRoot
                toolbar: toolbar
                gapRoom: rightBlock.gapRoom
                metrics: full.weatherRoot ? full.weatherRoot.headerMetrics : []
                asIcons: full.weatherRoot ? full.weatherRoot.headerAsIcons : true
                // the hovered card's day while the pointer is over the strip, else the
                // selected one
                selectedDay: full.hoveredHourSample && full.weatherRoot
                             ? full.weatherRoot.dayIndexForDate(full.hoveredHourSample.date) : full.selectedDay
                // the hovered card while the pointer is over the strip, else the active
                // card (the current hour's until the strip is scrolled)
                sample: full.hoveredHourSample || full.activeHourSample
                // what the header can be handed: any hourly card, any day tab
                readingHours: full.timeline
                readingDays: dayTabsRep.count
                animate: full.weatherRoot ? full.weatherRoot.fullHeaderAnim : false
                animCanBuild: full.iconsLive
                animPlaying: full.onScreen
            }

            Item { Layout.fillWidth: true }

            // Location, day pills and weather source — shared with the graph layout, so
            // they hold the same spots in both (see HeaderRightBlock).
            HeaderRightBlock {
                id: rightBlock
                Layout.alignment: Qt.AlignTop
                Layout.fillWidth: true
                Layout.maximumWidth: implicitWidth
                Layout.topMargin: toolbar.buttonCenterY - full.headerY - capCenter
                Layout.rightMargin: toolbar.rightInset
                weatherRoot: full.weatherRoot
                toolbar: toolbar
                originX: content.x + headerRow.x
                // The location line is above the Weather Elements, so it may run over
                // them; it only has to stay clear of the temperature.
                leftBound: content.x + headerRow.x + heroRow.x + heroRow.heroTempWidth + Kirigami.Units.largeSpacing * 2
                // the layout buttons sit beside the Weather Elements: they stay clear of
                // those level with them, by the row's spacing and the spacer item's
                hero: heroRow
                heroX: content.x + headerRow.x + heroRow.x
                heroY: content.y + headerRow.y + heroRow.y
                heroGap: headerRow.spacing * 2
                locationFontSize: weatherRoot ? weatherRoot.locationFontSize : 26
                providerFontSize: weatherRoot ? weatherRoot.providerFontSize : 16
                // the card layout has no day pills: their row stays empty
                pillsShown: false
            }
        }

        // ── Daily tabs (count limited by the Forecast days setting) ───────────
        // The tabs share the row equally, but never get narrower than an hourly card:
        // there are at most as many of them as cards, and then each stands right in line
        // with a card. The days that don't fit are left out from the end, and an arrow in
        // the margin at either side says days are left out there (a click on it picks the
        // nearest of them). The tabs shown follow the selected day, moving only as far as
        // it takes — a wheel notch over them brings in one tab — and slide there as the
        // hourly cards do (Appearance → Daily forecast → Scroll animation). So stepping
        // onto a day left out (the wheel over the tabs, or scrolling the cards into it)
        // brings it in, and a wider popup shows more.
        Item {
            id: dayTabsBox
            Layout.row: content.cardsFirst ? 2 : 1
            Layout.fillWidth: true
            Layout.topMargin: content.cardsFirst ? content.betweenRows : content.underHeader
            Layout.leftMargin: full.cardsInset
            Layout.rightMargin: full.cardsInset
            implicitHeight: dayTabsRow.height

            // The widest contents of any tab (not only the ones shown, so how many fit
            // doesn't change as they move), and the least a tab can be for them: a
            // little air on either side, so the highlight never touches them. Mostly
            // less than a card; a large font or long temperatures can need more, and
            // the cards then keep to it too (_cardCountIn).
            property real tabContentWidth: 0
            readonly property real tabMinWidth: tabContentWidth + Kirigami.Units.smallSpacing
            // how many tabs are shown, and whether days are left out
            readonly property int tabsFit: width > 0 ? Math.min(dayTabsRep.count, full.hourCardCount) : dayTabsRep.count
            readonly property bool overflow: tabsFit < dayTabsRep.count
            // Each tab's width, the gap between two, and from one tab's start to the next
            // one's. Worked out as the hourly cards' are (hourCardW, hourGap), so as many
            // tabs as cards get exactly the cards' places.
            readonly property int tabWidth: tabsFit > 0
                ? Math.max(0, Math.floor((width - (tabsFit - 1) * full.hourGapBase) / tabsFit)) : 0
            readonly property real spacing: tabsFit > 1 ? Math.max(0, (width - tabsFit * tabWidth) / (tabsFit - 1)) : 0
            readonly property real pitch: tabWidth + spacing
            // The margin at either side, from the tabs out to the popup's edge.
            readonly property int sideRoom: full.cardsInset + full.pad
            // The first tab shown, and the same as the strip slides there (in tabs).
            property int firstTab: 0
            property real shownFirst: 0
            NumberAnimation {
                id: tabsSlide
                target: dayTabsBox
                property: "shownFirst"
                easing.type: Easing.OutCubic      // as the hourly cards' scroll (scrollAnim)
            }
            function measureTabs() {
                var w = 0;
                for (var i = 0; i < dayTabsRep.count; ++i) {
                    var t = dayTabsRep.itemAt(i);
                    if (t) w = Math.max(w, t.contentWidth);
                }
                tabContentWidth = w;
            }
            // Moves the tabs shown as little as it takes to bring the selected day in,
            // and keeps them a full row at the end. With `slide`, the strip glides
            // there for the user's Scroll animation; otherwise (a resize, a new
            // forecast, the popup opening) it is there at once.
            function keepSelectedShown(slide) {
                var n = dayTabsRep.count, fit = tabsFit, sel = full.selectedDay;
                var first = Math.max(0, Math.min(firstTab, n - fit));
                if (sel >= 0 && sel < n) {
                    if (sel < first) first = sel;
                    else if (sel >= first + fit) first = sel - fit + 1;
                }
                firstTab = first;
                var ms = full.weatherRoot ? full.weatherRoot.cardSlideMs : 0;
                if (slide && ms > 0) {
                    if (tabsSlide.running && tabsSlide.to === first) return;
                    tabsSlide.stop();
                    if (shownFirst === first) return;
                    // from where the strip is, so rapid notches stack smoothly
                    tabsSlide.from = shownFirst;
                    tabsSlide.to = first;
                    tabsSlide.duration = ms;
                    tabsSlide.start();
                } else {
                    tabsSlide.stop();
                    shownFirst = first;
                }
            }
            onTabsFitChanged: keepSelectedShown(false)
            Connections {
                target: full
                function onSelectedDayChanged() { dayTabsBox.keepSelectedShown(true); }
            }
            // The name is measured in bold, as the selected tab shows it, so selecting
            // one doesn't change what fits.
            Label {
                id: tabNameProbe
                visible: false
                font.pixelSize: weatherRoot ? weatherRoot.dailyNameFontSize : 16
                font.bold: true
            }
            FontMetrics {
                id: tabNameBold
                font: tabNameProbe.font
            }

            // Wheel over the day tabs, and the arrows in the margins beside them, steps
            // whole days: down = later, up = earlier, matching the card strip's own scroll
            // direction. scrollToDay honours the "Day starts at" setting (and its
            // 6-hour-block exemption) because it goes through dayCardX, exactly like a tab
            // click.
            Item {
                anchors.fill: parent
                anchors.leftMargin: -dayTabsBox.sideRoom
                anchors.rightMargin: -dayTabsBox.sideRoom
                WheelHandler {
                    id: dayTabsWheel
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    property real acc: 0
                    onWheel: (wheel) => {
                        wheel.accepted = true;
                        var ad = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                        var dir = Wheel.step(dayTabsWheel, ad);
                        if (dir !== 0) full.stepDay(dir);
                    }
                }
            }

            // Where the tabs show; the strip of all of them slides inside it.
            Item {
                anchors.fill: parent
                clip: dayTabsBox.overflow

                // Single selection highlight that SLIDES between tabs, under them. It
                // goes where the selected tab comes to rest, not where the sliding
                // strip has it on the way: when the tabs move along under a selection
                // at the edge, the highlight stays put rather than wobbling with them.
                Rectangle {
                    readonly property Item sel: dayTabsRep.count > full.selectedDay
                                                ? dayTabsRep.itemAt(full.selectedDay) : null
                    visible: sel !== null
                    x: sel ? sel.x - dayTabsBox.firstTab * dayTabsBox.pitch : 0
                    y: sel ? sel.y : 0
                    width: sel ? sel.width : 0
                    height: sel ? sel.height : 0
                    radius: 8
                    color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                                   Kirigami.Theme.textColor.b, 0.10)
                    Behavior on x     { NumberAnimation { duration: 250; easing.type: Easing.InOutQuad } }
                    Behavior on width { NumberAnimation { duration: 250; easing.type: Easing.InOutQuad } }
                }

                Row {
                    id: dayTabsRow
                    x: -dayTabsBox.shownFirst * dayTabsBox.pitch
                    spacing: dayTabsBox.spacing

                    Repeater {
                        id: dayTabsRep
                        model: weatherRoot ? weatherRoot.dailyData.slice(0, weatherRoot.dailyDays) : []
                        onCountChanged: Qt.callLater(dayTabsBox.keepSelectedShown, false)
                        delegate: Rectangle {
                            id: dayTab
                            required property int index
                            required property var modelData

                            // the widest of its contents (see dayTabsBox.tabContentWidth)
                            // (it reads the bold font too, so a new font measures
                            // again: advanceWidth() is a call a binding doesn't watch)
                            readonly property real contentWidth: {
                                var _font = tabNameBold.font;
                                return Math.max(
                                    Math.ceil(tabNameBold.advanceWidth(tabName.text)),
                                    !weatherRoot || weatherRoot.showDayDate ? tabDate.implicitWidth : 0,
                                    weatherRoot ? weatherRoot.dailyIconSize : 24,
                                    tabHiLo.implicitWidth,
                                    tabPrecip.contentWidth, tabSunshine.contentWidth);
                            }
                            onContentWidthChanged: Qt.callLater(dayTabsBox.measureTabs)
                            Component.onCompleted: Qt.callLater(dayTabsBox.measureTabs)
                            // in view, or partly while the strip slides: its icon may play
                            readonly property bool inView: index > dayTabsBox.shownFirst - 1
                                                           && index < dayTabsBox.shownFirst + dayTabsBox.tabsFit

                            width: dayTabsBox.tabWidth
                            height: dayCol.implicitHeight + Kirigami.Units.largeSpacing * 2 + full.dayLineGap
                            radius: 8
                            readonly property bool selected: index === full.selectedDay
                            // selection is drawn by the sliding highlight; tabs only
                            // paint their hover state
                            color: tabHover.hovered ? Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                                          Kirigami.Theme.textColor.b, 0.06) : "transparent"
                            Behavior on color { ColorAnimation { duration: 200 } }

                            function pick() {
                                full.chosenDay = dayTab.index;
                                full.scrollToDay(dayTab.index);
                            }
                            HoverHandler { id: tabHover }
                            TapHandler { onTapped: dayTab.pick() }
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: weatherRoot ? weatherRoot.spokenDay(index) : ""
                            Accessible.checkable: true
                            Accessible.checked: selected
                            Accessible.onPressAction: pick()
                            Accessible.onToggleAction: pick()

                            ColumnLayout {
                                id: dayCol
                                y: Kirigami.Units.largeSpacing
                                width: parent.width
                                spacing: Kirigami.Units.smallSpacing
                                Label {
                                    Accessible.ignored: true
                                    id: tabName
                                    Layout.alignment: Qt.AlignHCenter
                                    text: weatherRoot ? weatherRoot.dayName(dayTab.index, true) : ""
                                    font.pixelSize: weatherRoot ? weatherRoot.dailyNameFontSize : 16
                                    font.bold: dayTab.selected
                                }
                                // the date under the name, in the system's date format (no year)
                                Label {
                                    Accessible.ignored: true
                                    id: tabDate
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.topMargin: -Math.round(Kirigami.Units.smallSpacing / 2)
                                    visible: weatherRoot ? weatherRoot.showDayDate : true
                                    text: weatherRoot ? weatherRoot.dailyDate(dayTab.index) : ""
                                    // follows the day name, a step smaller
                                    font.pixelSize: Math.round((weatherRoot ? weatherRoot.dailyNameFontSize : 16) * 5 / 6)
                                    font.bold: dayTab.index === 0   // today's date stands out; stays dimmed
                                    opacity: 0.55
                                }
                                ConditionIcon {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.preferredWidth:  weatherRoot ? weatherRoot.dailyIconSize : 24
                                    Layout.preferredHeight: weatherRoot ? weatherRoot.dailyIconSize : 24
                                    weatherRoot: full.weatherRoot
                                    // daily tabs always show the day variant
                                    code: dayTab.modelData ? dayTab.modelData.code : -1
                                    day: 1
                                    animate: weatherRoot ? weatherRoot.animatedDailyIcons : false
                                    canBuild: full.iconsLive
                                    playing: full.onScreen && dayTab.inView
                                }
                                Label {
                                    Accessible.ignored: true
                                    id: tabHiLo
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.topMargin: full.dayLineGap
                                    textFormat: Text.StyledText
                                    font.pixelSize: weatherRoot ? weatherRoot.dailyTempFontSize : 15
                                    // "↑ high  ↓ low", high in orange and low in blue — or both in
                                    // the theme's text colour (Appearance → Daily forecast →
                                    // Weather elements style → Use colored H/L)
                                    text: weatherRoot
                                        ? "<b>" + weatherRoot._hiLoText(dayTab.modelData.hi, dayTab.modelData.lo, weatherRoot.dailyHiLoColored)
                                          + "</b>" : ""
                                }
                                // the day's precipitation total and its hours of sunshine
                                // (Appearance → Daily forecast → Daily tabs)
                                DayReading {
                                    id: tabPrecip
                                    readonly property real mm: dayTab.modelData ? dayTab.modelData.precipSum : NaN
                                    shown: weatherRoot ? weatherRoot.showDayPrecip : false
                                    icon: "raindrops"
                                    reading: weatherRoot ? weatherRoot.dayPrecipText(mm) : ""
                                    dim: !weatherRoot || !weatherRoot.precipPrints(mm)
                                }
                                DayReading {
                                    id: tabSunshine
                                    shown: weatherRoot ? weatherRoot.showDaySunshine : false
                                    icon: "sunshine"
                                    reading: weatherRoot ? weatherRoot.daySunshineText(dayTab.modelData) : ""
                                    dim: !dayTab.modelData || !(dayTab.modelData.sunshineSec >= 60)
                                }
                            }
                        }
                    }
                }
            }

            // The hint that days are left out: an arrow in the margin at that side, drawn
            // as the day buttons' arrows are (PillRow), with their plate under the
            // pointer. A click picks the nearest day left out there, as a click on its
            // tab would. It answers over the whole margin, a wider target than the arrow
            // alone.
            Repeater {
                id: tabsArrows
                model: [-1, 1]
                delegate: Item {
                    id: tabsArrow
                    required property int modelData
                    // the nearest day left out on this side
                    readonly property int day: modelData < 0 ? dayTabsBox.firstTab - 1
                                                             : dayTabsBox.firstTab + dayTabsBox.tabsFit
                    readonly property bool shown: dayTabsBox.overflow && day >= 0 && day < dayTabsRep.count
                    // how far the arrow stands off the tab beside it
                    readonly property int standOff: Math.round(Kirigami.Units.smallSpacing * 0.75)
                    x: modelData < 0 ? -width : dayTabsBox.width
                    width: dayTabsBox.sideRoom
                    height: dayTabsBox.height
                    visible: arrowIcon.opacity > 0
                    // the plate under the pointer, round-ended and upright like the day
                    // buttons' arrows on their two-line row: as wide as reaches the tab
                    // beside it, and no further
                    Rectangle {
                        anchors.centerIn: arrowIcon
                        width: arrowIcon.width + 2 * tabsArrow.standOff
                        height: Math.round(width * 1.5)
                        radius: width / 2
                        color: arrowHover.hovered && tabsArrow.shown
                               ? Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                                         Kirigami.Theme.textColor.b, 0.08) : "transparent"
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }
                    Kirigami.Icon {
                        id: arrowIcon
                        x: tabsArrow.modelData < 0 ? tabsArrow.width - width - tabsArrow.standOff : tabsArrow.standOff
                        anchors.verticalCenter: parent.verticalCenter
                        width: Kirigami.Units.iconSizes.small
                        height: width
                        source: tabsArrow.modelData < 0 ? "arrow-left" : "arrow-right"
                        isMask: true
                        color: Kirigami.Theme.textColor
                        opacity: tabsArrow.shown ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData < 0 ? i18n("Previous day") : i18n("Next day")
                    Accessible.onPressAction: if (shown) pick()
                    HoverHandler { id: arrowHover }
                    function pick() {
                        // Read before picking it: the pick moves the tabs shown, and
                        // `day` with them, to the next day left out.
                        var to = day;
                        full.chosenDay = to;
                        full.scrollToDay(to);
                    }
                    TapHandler {
                        enabled: tabsArrow.shown
                        onTapped: tabsArrow.pick()
                    }
                }
            }
        }

        // ── Continuous hourly timeline (scroll + drag) ────────────────────
        Flickable {
            id: hourlyFlick
            Layout.row: content.cardsFirst ? 1 : 2
            Layout.fillWidth: true
            Layout.preferredHeight: full.hourCardH + Kirigami.Units.smallSpacing * 2
            Layout.topMargin: content.cardsFirst ? content.underHeader : content.betweenRows
            Layout.leftMargin: full.cardsInset
            Layout.rightMargin: full.cardsInset
            contentWidth: hourlyRow.width
            contentHeight: height
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            // Whenever the pointer isn't over the hourly strip at all, drop the hovered
            // hour so the header readouts fall back to the current ("now") reading. The
            // per-card HoverHandlers pick the hour while inside; this is the robust catch-all
            // for leaving the section (a fast exit can skip a card's own hovered=false, and
            // a stale identity-guard miss would otherwise leave the header stuck on an hour).
            HoverHandler { onHoveredChanged: if (!hovered) full.hoveredHourSample = null }

            // track scroll direction so cards deal in from the side they enter
            property real _prevContentX: 0
            property int scrollDir: 1   // 1 = entering from right, -1 = from left
            onContentXChanged: {
                scrollDir = contentX >= _prevContentX ? 1 : -1;
                _prevContentX = contentX;
                if (moving && full.visible) full.stripPlace = contentX / full.cardPitch;
                full.leadDay = full.leadingDay(contentX);
            }
            // the cards are as wide as the new width makes them only once their row is
            // laid out again, which changes contentWidth
            onWidthChanged: full.placeStrip()
            onContentWidthChanged: full.placeStrip()
            // the user took the strip itself: the edge day is the selection again
            onMovementStarted: full.chosenDay = -1

            // A free drag/flick settles at an arbitrary offset, cropping the cards
            // at both edges. Snap the resting offset to the nearest card boundary.
            onMovementEnded: {
                var t = full.nearestCardX(contentX);
                if (Math.abs(t - contentX) > 1) {
                    scrollAnim.stop();
                    scrollAnim.duration = scrollAnim.quickMs;
                    scrollAnim.from = contentX;
                    scrollAnim.to = t;
                    scrollAnim.start();
                }
            }

            // vertical mouse wheel (or touchpad) scrolls the strip horizontally,
            // animated through the same scrollAnim used by tab clicks. One notch
            // (120) moves cardsPerScroll cards; touchpad pixel deltas move 1:1.
            WheelHandler {
                id: stripWheel
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                // Whole notches only. A touchpad reports many small angle deltas, and
                // dividing each one by 120 gave fractional steps that then rounded
                // differently depending on where the strip happened to be resting —
                // which is why "1 card per scroll" sometimes moved two.
                property real acc: 0
                onWheel: (wheel) => {
                    // Consume the event. This handler sits ON a Flickable, which does
                    // its own wheel scrolling — leaving the event unaccepted lets both
                    // act on the same notch, and the strip travels further than a step.
                    wheel.accepted = true;
                    var maxX = Math.max(0, hourlyFlick.contentWidth - hourlyFlick.width);
                    var ad = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                    var pd = wheel.pixelDelta.y !== 0 ? wheel.pixelDelta.y : wheel.pixelDelta.x;
                    // touchpad pixel deltas stay continuous (clamped) to keep scroll smooth;
                    // a wheel notch steps whole cards even if it carries a pixel delta
                    if (pd !== 0 && Wheel.isGesture(wheel)) {
                        full.chosenDay = -1;
                        scrollAnim.stop();
                        scrollAnim.duration = scrollAnim.quickMs;
                        scrollAnim.from = hourlyFlick.contentX;
                        scrollAnim.to = Math.max(0, Math.min(maxX, hourlyFlick.contentX - pd));
                        scrollAnim.start();
                        return;
                    }
                    var dir = Wheel.step(stripWheel, ad);
                    if (dir !== 0) full.scrollNotch(dir);
                }
            }

            // Every move of the strip runs through this one animation; each start sets
            // its length. A wheel notch takes the user's cardSlideMs. Tab clicks, touchpad
            // scrolling and the snap after a drag keep quickMs: a touchpad has to track the
            // fingers, and a long glide there only lags behind them.
            NumberAnimation {
                id: scrollAnim
                readonly property int quickMs: 140
                target: hourlyFlick
                property: "contentX"
                duration: quickMs
                easing.type: Easing.OutCubic
                onStarted: full.stripPlace = to / full.cardPitch
                onFinished: full.pendingDay = -1   // chain closed; resume from selectedDay
            }

            Row {
                id: hourlyRow
                spacing: full.hourGap

                Repeater {
                    model: timelineModel
                    delegate: Loader {
                        id: cardLoader
                        required property int index
                        required property var entry        // the timeline element (see timelineModel)
                        // everything inside the card reads `modelData`, as it did when the
                        // Repeater was fed the array directly
                        readonly property var modelData: entry
                        sourceComponent: modelData.dayBreak ? dayBreakCard : hourCard

                        // "Deal The Cards" entrance: slide in from the right + fade,
                        // 75 ms stagger per card. Resting state is visible — the
                        // card is only hidden when a deal is triggered, so cards
                        // created later (data refresh) just show normally.
                        transform: [
                            Translate { id: dealTr },
                            Scale {
                                id: dealScale
                                origin.x: cardLoader.width / 2
                                origin.y: cardLoader.height / 2
                                yScale: xScale
                            }
                        ]
                        SequentialAnimation {
                            id: dealAnim
                            // cap the stagger at ~the visible strip so offscreen
                            // cards don't lag seconds behind. Clamped at 0 too: a
                            // delegate being removed reports index -1, and a negative
                            // duration is rejected with a warning per card.
                            PauseAnimation { duration: Math.max(0, Math.min(cardLoader.index - full.dealBase, 10)) * full.dealStagger }
                            ParallelAnimation {
                                NumberAnimation {
                                    target: cardLoader; property: "opacity"
                                    from: 0; to: 1; duration: full.dealDuration
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: [0.2, 0.7, 0.25, 1, 1, 1]
                                }
                                NumberAnimation {
                                    target: dealTr; property: "x"
                                    from: cardLoader.dealFromX; to: 0; duration: full.dealDuration
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: [0.2, 0.7, 0.25, 1, 1, 1]
                                }
                                NumberAnimation {
                                    target: dealScale; property: "xScale"
                                    from: 0.75; to: 1; duration: full.dealDuration
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: [0.2, 0.7, 0.25, 1, 1, 1]
                                }
                            }
                        }
                        property real dealFromX: 60
                        function deal() {
                            // Only cards on screen take part — on screen once the popup
                            // has its size, which on a layout switch it doesn't have yet
                            // (full.redeal), or as it is now, should a frame be drawn
                            // before that. The strip holds a week of cards and
                            // animating all of them on every open is wasted work; the
                            // rest come to rest immediately and still slide in as they
                            // are scrolled into view (slideIn below).
                            // (A strip not laid out yet has no view to test against, so
                            // everything deals, as it always did.)
                            var shown = inView
                                        || (index >= full.dealBase && index <= full.dealEnd);
                            if (hourlyFlick.width > 0 && !shown) {
                                dealAnim.stop();
                                slideInAnim.stop();
                                opacity = 1;
                                dealTr.x = 0;
                                dealScale.xScale = 1;
                                return;
                            }
                            // One before the strip's left edge once resized only fades:
                            // sliding, its side would show at that edge.
                            slideInAnim.stop();
                            dealFromX = index < full.dealBase ? 0 : 60;
                            opacity = 0;
                            dealTr.x = dealFromX;
                            dealScale.xScale = 0.75;
                            dealAnim.restart();
                        }
                        Connections {
                            target: full
                            function onDealRunChanged() { cardLoader.deal(); }
                        }

                        // Re-deal each card as it scrolls/drags into view — same
                        // slide+fade as the entrance, dealt from the side it enters.
                        // Gated on full.scrolling so it never fights the entrance
                        // (which runs with no scroll in progress).
                        readonly property bool inView:
                            (x + width) > hourlyFlick.contentX
                            && x < (hourlyFlick.contentX + hourlyFlick.width)
                        onInViewChanged: if (inView && full.scrolling)
                                             slideIn(hourlyFlick.scrollDir < 0 ? -130 : 130)
                        // Qt Quick draws every card in the strip on every frame, not only the
                        // ones its clip lets through, and each card carries its own Canvas
                        // texture that nothing can batch: a week of cards cost the popup a
                        // few milliseconds of every frame whenever anything on it moved. So
                        // cards off the strip are hidden from the renderer, with a card's
                        // margin either side so none pops in at an edge. The card is hidden,
                        // not this Loader, so the Row keeps every card's place.
                        readonly property bool onStrip:
                            (x + width) > hourlyFlick.contentX - width
                            && x < (hourlyFlick.contentX + hourlyFlick.width + width)
                        Binding {
                            target: cardLoader.item; property: "visible"; value: cardLoader.onStrip
                            when: cardLoader.item !== null
                        }
                        ParallelAnimation {
                            id: slideInAnim
                            NumberAnimation {
                                target: cardLoader; property: "opacity"; to: 1; duration: 650
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: [0.2, 0.7, 0.25, 1, 1, 1]
                            }
                            NumberAnimation {
                                target: dealTr; property: "x"; to: 0; duration: 650
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: [0.2, 0.7, 0.25, 1, 1, 1]
                            }
                            NumberAnimation {
                                target: dealScale; property: "xScale"; to: 1; duration: 650
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: [0.2, 0.7, 0.25, 1, 1, 1]
                            }
                        }
                        function slideIn(fromX) {
                            dealAnim.stop();
                            opacity = 0;
                            dealTr.x = fromX;
                            dealScale.xScale = 0.75;
                            slideInAnim.restart();
                        }

                        Component {
                            id: dayBreakCard
                            Item {
                                width: full.dayBreakW
                                height: full.hourCardH
                                Label {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    font.bold: true
                                    opacity: 0.8
                                }
                            }
                        }

                        Component {
                            id: hourCard
                            Rectangle {
                                id: card
                                width: full.hourCardW
                                height: full.hourCardH
                                radius: 8
                                // the hour this card shows, aliased so the inner metric
                                // Repeater (whose own modelData is a metric id) can reach it
                                readonly property var hourData: modelData

                                // hovering a card feeds its hour to the header metrics; the
                                // identity guard means sliding A→B doesn't let A's exit wipe
                                // B's freshly-set value (whichever order the events fire).
                                HoverHandler {
                                    id: cardHover
                                    onHoveredChanged: {
                                        if (hovered) full.hoveredHourSample = card.hourData;
                                        else if (full.hoveredHourSample === card.hourData) full.hoveredHourSample = null;
                                    }
                                }

                                // is this card within the visible strip? (its Loader's, which
                                // works it out from the same place and width)
                                readonly property bool inView: cardLoader.inView
                                // a card opens its hour in the Detailed view: a touch
                                // lighter, its edge clearer, while the pointer is on it
                                color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                                               Kirigami.Theme.textColor.b, cardHover.hovered ? 0.10 : 0.06)
                                border.width: 1
                                border.color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                                                      Kirigami.Theme.textColor.b, cardHover.hovered ? 0.24 : 0.11)
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Behavior on border.color { ColorAnimation { duration: 120 } }
                                // a drag of the strip moves past the threshold, so it never
                                // counts as a click
                                function open() { if (full.weatherRoot) full.weatherRoot.showDetailedAt(hourData); }
                                TapHandler { onTapped: card.open() }
                                // the cards off the strip are left out: a week of hours
                                Accessible.role: Accessible.Button
                                Accessible.ignored: !inView
                                Accessible.name: inView && weatherRoot ? weatherRoot.spokenHour(hourData, false) : ""
                                Accessible.onPressAction: open()

                                // "Corner split" precip wash: rain blooms blue from the
                                // bottom-left, snow white from the top-right, each sized
                                // and brightened by its share of the chance (so a wintry
                                // mix shows both). Behind the content, clipped to the
                                // rounded card; blank for dry hours. See precip-corner-split.js.
                                // Off with Appearance → Daily forecast → Hourly cards → Show
                                // precipitation gradient unticked.
                                // How strong the wash is (0 = none): the wash intensity, not
                                // the raw chance, as a sample with no chance (met.no outside
                                // the Nordics) falls back to its amount, so its rain still
                                // shows (see precipWashPct); raining with no chance to scale
                                // by, never less than the minimum.
                                readonly property real tideT: {
                                    if (!weatherRoot) return 0;
                                    var t = full.rainTideT(weatherRoot.precipWashPct(modelData));
                                    if (weatherRoot.precipWithoutChance(modelData) && t < full.rainTideMinT) t = full.rainTideMinT;
                                    return t;
                                }
                                // Only the hours with a wash get a canvas: most hours are dry,
                                // and each canvas kept an image of its card once painted. It
                                // paints when it's made and when its wash changes; it used to
                                // paint again each time its card scrolled onto the strip too
                                // (its effective visibility changing), mid-scroll.
                                Loader {
                                    anchors.fill: parent
                                    active: card.tideT > 0 && (weatherRoot ? weatherRoot.hourlyPrecipGradient : true)
                                    sourceComponent: Canvas {
                                        id: tide
                                        readonly property real t: card.tideT
                                        readonly property real snowFrac: full.snowFraction(modelData.code, modelData.precip, modelData.precipAmt, modelData.snow, modelData.temp)
                                        onTChanged:        requestPaint()
                                        onSnowFracChanged: requestPaint()
                                        onWidthChanged:    requestPaint()
                                        onHeightChanged:   requestPaint()
                                        Component.onCompleted: requestPaint()
                                        onPaint: {
                                            var ctx = getContext("2d"); ctx.reset();
                                            var w = width, h = height;
                                            var t = tide.t;
                                            if (t <= 0 || w <= 0 || h <= 0) return;
                                            // clip to the card's rounded rect so the blooms
                                            // don't square off the corners
                                            var r = card.radius;
                                            ctx.beginPath();
                                            ctx.moveTo(r, 0);
                                            ctx.arcTo(w, 0, w, h, r);
                                            ctx.arcTo(w, h, 0, h, r);
                                            ctx.arcTo(0, h, 0, 0, r);
                                            ctx.arcTo(0, 0, w, 0, r);
                                            ctx.closePath();
                                            ctx.clip();
                                            var diag = Math.max(w, h);
                                            var snowT = t * tide.snowFrac;          // top-right, white
                                            var rainT = t * (1 - tide.snowFrac);    // bottom-left, blue
                                            if (snowT > 0) {
                                                var sR = (0.5 + snowT * 0.6) * diag;
                                                var g = ctx.createRadialGradient(w, 0, 0, w, 0, sR);
                                                g.addColorStop(0,   full.tideRgbaStr(full.snowWhite, 0.20 + 0.40 * snowT));
                                                g.addColorStop(0.7, full.tideRgbaStr(full.snowWhite, 0));
                                                g.addColorStop(1,   full.tideRgbaStr(full.snowWhite, 0));
                                                ctx.fillStyle = g; ctx.fillRect(0, 0, w, h);
                                            }
                                            if (rainT > 0) {
                                                var rR = (0.5 + rainT * 0.6) * diag;
                                                var g2 = ctx.createRadialGradient(0, h, 0, 0, h, rR);
                                                g2.addColorStop(0,   full.tideRgbaStr(full.rainBlue, 0.18 + 0.40 * rainT));
                                                g2.addColorStop(0.7, full.tideRgbaStr(full.rainBlue, 0));
                                                g2.addColorStop(1,   full.tideRgbaStr(full.rainBlue, 0));
                                                ctx.fillStyle = g2; ctx.fillRect(0, 0, w, h);
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: full.hourCardSpacing   // its height: see hourCardH
                                    Label {
                                        Accessible.ignored: true
                                        Layout.alignment: Qt.AlignHCenter
                                        font.pixelSize: weatherRoot ? weatherRoot.hourFontSize : 14
                                        font.bold: true
                                        text: weatherRoot ? weatherRoot.formatSlot(modelData) : ""
                                    }
                                    ConditionIcon {
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.preferredWidth:  weatherRoot ? weatherRoot.hourlyIconSize : 32
                                        Layout.preferredHeight: weatherRoot ? weatherRoot.hourlyIconSize : 32
                                        weatherRoot: full.weatherRoot
                                        // probability-aware code: a likely-rain hour shows rain even if the code reads cloudy
                                        code: weatherRoot ? weatherRoot.precipAwareCode(modelData.code, modelData.precip, modelData.precipAmt, modelData.snow, modelData.temp) : modelData.code
                                        day: modelData.day
                                        cloud: modelData.cloud
                                        animate: weatherRoot ? weatherRoot.animatedHourlyIcons : false
                                        // cards share one animation per condition, so a card scrolled
                                        // in shows a condition already on screen at once; one not yet
                                        // built waits for the strip to rest
                                        canBuild: full.iconsLive && !full.scrolling
                                        // moves only while on screen, and holds still while scrolling
                                        playing: full.onScreen && card.inView && !full.scrolling
                                    }
                                    Label {
                                        Accessible.ignored: true
                                        Layout.alignment: Qt.AlignHCenter
                                        font.bold: true
                                        font.pixelSize: weatherRoot ? weatherRoot.hourlyTempFontSize : 13
                                        text: weatherRoot ? weatherRoot.tempStr(modelData.temp) : ""
                                    }
                                    // up to four configurable readouts (Appearance → Daily
                                    // forecast → Hourly cards). Each line resolves its first
                                    // element against this card's hour (card.hourData), falling back
                                    // to the line's next ones when that is empty
                                    // (e.g. dry hour for snow → precip chance). `effId` is the
                                    // metric that actually produced the value, so the icon and
                                    // wind glyph follow the fallback when it kicks in.
                                    Repeater {
                                        model: full.hourLines
                                        delegate: RowLayout {
                                            id: hMetricRow
                                            required property int index
                                            required property var modelData   // a readout line: element ids
                                            readonly property var m: card.hourData
                                            readonly property var ro: weatherRoot ? weatherRoot.hourlyReadout(modelData, m) : ({ id: "", val: "" })
                                            readonly property string effId: ro.id
                                            readonly property string val: ro.val
                                            Layout.alignment: Qt.AlignHCenter
                                            // The extra gap goes between two readouts rather than
                                            // above the first, which stays near the temperature.
                                            Layout.topMargin: index === 0 ? 0 : full.hourMetricGap
                                            // Always reserve the row's height (even when this hour has
                                            // no value for the metric) so the centered cluster above
                                            // doesn't shift; the contents simply hide when val is empty.
                                            Layout.preferredHeight: full.hourMetricRowH
                                            spacing: full.readoutSpacing
                                            ReadingIcon {   // the readout's icon (main.qml hourlyMetricIcon);
                                                            // the wind has none — its direction
                                                            // arrow or its gust follows it instead
                                                visible: hMetricRow.val.length > 0 && name.length > 0
                                                weatherRoot: full.weatherRoot
                                                name: weatherRoot ? weatherRoot.hourlyMetricIcon(hMetricRow.effId, hMetricRow.m) : ""
                                                // Appearance → Daily forecast → Weather elements style → Use
                                                // colored icons; the monochrome ones a little dimmed
                                                colored: weatherRoot ? weatherRoot.hourlyIconsColored : false
                                                opacity: colored ? 1 : 0.75
                                                fontPx: full.elementsFontPx
                                            }
                                            Label {
                                                Accessible.ignored: true
                                                readonly property bool tinted: !!weatherRoot && weatherRoot.hourlyValuesColored
                                                font.pixelSize: full.elementsFontPx
                                                font.weight: weatherRoot ? weatherRoot.forecastElementsFontWeight : Font.Normal
                                                opacity: 0.9
                                                // in its weather colour with Appearance → Daily forecast → Weather
                                                // elements style → Use weather-specific color, else the text colour
                                                textFormat: tinted ? Text.StyledText : Text.PlainText
                                                text: tinted ? weatherRoot.hourlyValueTinted(hMetricRow.effId, hMetricRow.m, hMetricRow.val)
                                                             : hMetricRow.val
                                            }
                                            Kirigami.Icon {   // the plain wind's direction
                                                visible: hMetricRow.val.length > 0 && hMetricRow.effId === "wind" && hMetricRow.m && !isNaN(hMetricRow.m.windDir)
                                                source: Qt.resolvedUrl("../icons/wind-direction.svg")
                                                isMask: true
                                                color: Kirigami.Theme.textColor
                                                roundToIconSize: false
                                                rotation: (weatherRoot && hMetricRow.m) ? weatherRoot.windArrowRotation(hMetricRow.m.windDir) : 0
                                                Layout.preferredWidth: weatherRoot ? weatherRoot.windArrowSize : 21
                                                Layout.preferredHeight: Layout.preferredWidth
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
