/*
 * Weather — a simple weather widget for KDE Plasma 6
 * Copyright 2026  pku188, bvlthvzvr
 * SPDX-License-Identifier: GPL-2.0-or-later
 *
 * Original work. Weather data comes from a pluggable provider — see
 * providers/ for the adapters and the model contract they implement.
 */
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Effects
import QtQuick.LocalStorage
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.notification
import "wheel.js" as Wheel
import "providers"
import "providers/grid.js" as Grid
import "providers/compare.js" as Compare
import "providers/solar.js" as Solar
import "providers/sources.js" as Sources
import "../icons/meteocons/readings/monochrome.js" as MonoReadings
import "../icons/meteocons/readings/line.js" as LineReadings
import "../icons/meteocons/readings/flat.js" as FlatReadings
import "../icons/meteocons/weather.js" as WeatherIcons
import "../icons/klime/readings.js" as OwnReadings
import "iconweights.js" as IconWeights
import "panelelements.js" as PanelElements
import "detailedelements.js" as DetailedElements
import "elementlines.js" as ElementLines
import "moon.js" as Moon
import "precipspells.js" as PrecipSpells

PlasmoidItem {
    id: root

    readonly property bool keepOpen: Plasmoid.configuration.keepOpen || false
    function setKeepOpen(v) { Plasmoid.configuration.keepOpen = v; }
    // The popup's layout, picked with the buttons under the location, in this order:
    // "cards" the Daily forecast, "graph" the Weather graph, "details" the Detailed
    // view. Never picked (empty), the Daily forecast.
    readonly property var popupLayouts: ["cards", "graph", "details"]
    readonly property string popupLayout: {
        var l = Plasmoid.configuration.popupLayout || "";
        return popupLayouts.indexOf(l) >= 0 ? l : "cards";
    }
    readonly property bool simpleLayout:   popupLayout === "graph"
    readonly property bool detailedLayout: popupLayout === "details"
    function setLayout(l) { if (popupLayouts.indexOf(l) >= 0) Plasmoid.configuration.popupLayout = l; }
    // the wheel over the layout buttons: one layout along per notch, stopping at either end
    function stepLayout(delta) {
        var i = Math.max(0, Math.min(popupLayouts.length - 1, popupLayouts.indexOf(popupLayout) + delta));
        setLayout(popupLayouts[i]);
    }
    // Set by a wheel notch over the layout buttons, until the pointer moves: the wheel
    // keeps switching layouts meanwhile, wherever the popup thinks the pointer is (see
    // the catcher at the end of fullRepresentation).
    property bool layoutWheelHeld: false
    // The hour the Detailed view shows, as its sample's time; "" the current hour. Back
    // to the current hour whenever the view is left (DetailedView) and the popup opens;
    // a click on an hourly card sets it before it opens the view.
    property string detailedFocusTime: ""
    onExpandedChanged: function () {
        root.layoutWheelHeld = false;
        if (!root.expanded) return;
        root.detailedFocusTime = "";
        root.tickClock();
    }
    function showDetailedAt(sample) {
        if (!sample || sample.dayBreak) return;
        detailedFocusTime = sample.time;
        setLayout("details");
    }
    // Graph zoom: a whole day on screen (2-hour labels) or half a day (hourly
    // labels). Both draw the same hourly curve — see SimpleView's pointsVisible.
    // Also reachable from Appearance → Graph; this is the in-place shortcut.
    // Graph zoom, one step at a time: 0 = 12 hours, 1 = 24 hours, 2 = 48 hours,
    // 3 = multi-day High/Low overview across all graphDays.
    function zoomGraphIn()  { if (graphZoom > 0) Plasmoid.configuration.graphZoom = graphZoom - 1; }
    function zoomGraphOut() { if (graphZoom < 3) Plasmoid.configuration.graphZoom = graphZoom + 1; }
    function setGraphZoom(z) { Plasmoid.configuration.graphZoom = Math.max(0, Math.min(3, z)); }
    // ── For screen readers ────────────────────────────────────────────────
    // Most of the popup is pictures and bare numbers ("3°" under a cloud). What a day, an
    // hour or an element says is put in words here, as the name of the item that stands
    // for it; the texts inside it are left out (Accessible.ignored), which would repeat
    // it piece by piece, tags of their styled text and all. The popup also reads out
    // what a key has changed (fullRepresentation's speakTimer).
    function spokenPlain(styled) {
        return String(styled).replace(/<[^>]*>/g, "").replace(/&#160;|&nbsp;/g, " ").replace(/&lt;/g, "<")
                             .replace(/&gt;/g, ">").replace(/&amp;/g, "&")
                             .replace(/[\u2190-\u21ff]/g, "")   // arrows: a trend's, high and low
                             .replace(/\s+/g, " ").trim();
    }
    function spokenDate(date) {
        return date ? new Date(date + "T12:00").toLocaleDateString(Qt.locale(), "dddd d MMMM") : "";
    }
    function _spokenPrecip(list) {
        var on = list.filter(function (t) { return !!t; });
        return !on.length ? [] : [i18nc("@info:whatsthis spoken by a screen reader: a day's total, or an hour's chance and amount", "precipitation %1", on.join(", "))];
    }
    // "Saturday 2 January: Sleet, high 5°, low 2°, precipitation 4.5 mm"
    function spokenDay(idx) {
        var d = idx >= 0 && idx < dailyData.length ? dailyData[idx] : null;
        if (!d) return "";
        var out = [conditionText(d.code, 1)];
        if (!isNaN(d.hi) && !isNaN(d.lo)) out.push(_spokenHiLo(d));
        if (precipPrints(d.precipSum)) out = out.concat(_spokenPrecip([spokenPlain(_precipAmount(d.precipSum, false))]));
        return i18nc("@info:whatsthis spoken by a screen reader: a day or an hour, then its weather", "%1: %2",
                     spokenDate(d.date), out.join(", "));
    }
    function _spokenHiLo(d) {
        return i18nc("@info:whatsthis spoken by a screen reader: a day's highest and lowest temperature",
                     "high %1, low %2", tempStr(d.hi), tempStr(d.lo));
    }
    // "15:00: Sleet, 4°, precipitation 40%, 0.2 mm, Wind: 17 km/h", after its date where
    // the hour stands on its own
    function spokenHour(s, dated) {
        if (!s || s.dayBreak) return "";
        var w = _weatherOf(s), out = [conditionText(w.code, w.day), w.temp];
        out = out.concat(_spokenPrecip([s.precip > 0 ? Math.round(s.precip) + "%" : "", precipAmtStr(s.precipAmt)]));
        if (!isNaN(s.wind)) out.push(i18n("Wind: %1", windLabel(s.wind)));
        return i18nc("@info:whatsthis spoken by a screen reader: a day or an hour, then its weather", "%1: %2",
                     (dated ? spokenDate(s.date) + " " : "") + formatSlot(s), out.join(", "));
    }
    function spokenTime(what, clock) {
        return what === "sunrise" ? i18nc("@info:whatsthis spoken by a screen reader, with the time", "Sunrise %1", clock)
             : what === "sunset" ? i18nc("@info:whatsthis spoken by a screen reader, with the time", "Sunset %1", clock)
             : what === "moonrise" ? i18nc("@info:whatsthis spoken by a screen reader, with the time", "Moonrise %1", clock)
             : i18nc("@info:whatsthis spoken by a screen reader, with the time", "Moonset %1", clock);
    }
    // an element as the Weather Elements' text style has it, "Pressure: 979 hPa"
    function spokenElement(id, dayIdx, hourSample) {
        var p;
        if (id === "sun" || id === "moonTimes") {
            p = metricParts(id, dayIdx, hourSample, false);
            return p.length < 2 ? "" : spokenTime(id === "sun" ? "sunrise" : "moonrise", spokenPlain(p[0].text)) + ", "
                                     + spokenTime(id === "sun" ? "sunset" : "moonset", spokenPlain(p[1].text));
        }
        if (id === "hiLo") {
            p = dailyData[dayIdx > 0 && dayIdx < dailyData.length ? dayIdx : 0];
            return p && !isNaN(p.hi) && !isNaN(p.lo) ? _spokenHiLo(p) : "";
        }
        if (id === "wind") {
            var ws = _at(hourSample, "wind", windSpeed), gs = _at(hourSample, "gust", windGust);
            if (isNaN(ws)) return "";
            var h = hourSample || currentHourSample;
            p = [i18n("Wind: %1", windLabel(ws))];
            if (Math.round(gs) > Math.round(ws)) p.push(i18n("Gusts") + " " + windLabel(Math.round(gs)));
            if (h && typeof h.windDir === "number" && !isNaN(h.windDir) && windNum(ws) > 0)
                p.push(i18nc("wind direction from compass point and bearing", "From %1 (%2°)",
                             compassDir(h.windDir), Math.round(((h.windDir % 360) + 360) % 360)));
            return p.join(", ");
        }
        return spokenPlain(metricText(id, dayIdx, hourSample));
    }

    // ── What the Weather graph's curve shows (SimpleView) ─────────────────
    // The readings in the order of their list (GraphReadingButton), the one picked, and
    // those the forecast has: a reading missing from more than a quarter of its hours
    // is not offered, and the temperature shows in its place while it stays picked.
    readonly property var graphReadings: ["temp", "feels", "wind", "pressure", "uv"]
    readonly property string graphReading: graphReadings.indexOf(Plasmoid.configuration.graphReading) >= 0
                                           ? Plasmoid.configuration.graphReading : "temp"
    readonly property var graphReadingsKnown: {
        var hours = allHourly || [];
        return graphReadings.filter(function (id) {
            if (id === "temp" || !hours.length) return true;
            var missing = 0;
            for (var i = 0; i < hours.length; ++i) if (isNaN(root.graphReadingValue(id, hours[i]))) ++missing;
            return missing <= hours.length / 4;
        });
    }
    readonly property string graphReadingShown: graphReadingsKnown.indexOf(graphReading) >= 0 ? graphReading : "temp"
    // The multi-day overview is always of the temperatures: another reading picked there
    // opens the hours, which show it.
    readonly property string graphReadingOnScreen: graphZoom === 3 ? "temp" : graphReadingShown
    function setGraphReading(id) {
        Plasmoid.configuration.graphReading = id;
        if (id !== "temp" && graphZoom === 3) setGraphZoom(1);
    }
    // whether the graph draws the precipitation with it, in the hours and the overview
    readonly property bool graphPrecipitation: Plasmoid.configuration.graphPrecipitation !== false
    function setGraphPrecipitation(on) { Plasmoid.configuration.graphPrecipitation = on; }
    // and the other forecast behind it (see "The graph's second forecast")
    readonly property bool graphSecondSource: Plasmoid.configuration.graphSecondSource === true
    function setGraphSecondSource(on) { Plasmoid.configuration.graphSecondSource = on; }
    // The wheel over the button (stopping at the ends; not in the overview, where a stray
    // turn would leave it) and the G key (round to the first).
    function stepGraphReading(delta, round) {
        if (graphZoom === 3 && !round) return;
        var ids = graphReadingsKnown, n = ids.length, to = ids.indexOf(graphReadingOnScreen) + delta;
        if (round) to = (to + n) % n;
        if (to >= 0 && to < n) setGraphReading(ids[to]);
    }
    function graphReadingName(id) {
        return id === "feels" ? i18n("Feels like") : id === "wind" ? i18n("Wind")
             : id === "pressure" ? i18n("Pressure") : id === "uv" ? i18n("UV Index") : i18n("Temperature");
    }
    // An hour's value as the number it is printed as, NaN where the forecast has none.
    function graphReadingValue(id, hourSample) {
        return id === "feels" ? _at(hourSample, "feels") : id === "wind" ? _at(hourSample, "wind")
             : id === "uv" ? _at(hourSample, "uv") : id === "pressure" ? graphPressure(_displayPressure(hourSample))
             : _at(hourSample, "temp");
    }
    function graphPressure(hPa) {
        return pressureUnitApi === "inHg" ? hPa * 0.02952998 : pressureUnitApi === "mmHg" ? hPa * 0.75006158 : hPa;
    }
    // Its labels: how many steps to a whole number they print, one as text, and the
    // widest there is, which the graph keeps room for at its ends.
    function graphReadingSteps(id) {
        return id === "uv" || (id === "wind" && windUnitApi === "ms") ? 10
             : id === "pressure" && pressureUnitApi === "inHg" ? 100 : 1;
    }
    function graphReadingStr(id, v) {
        if (id === "temp" || id === "feels") return tempStr(v);
        var steps = graphReadingSteps(id);
        return steps === 100 ? v.toFixed(2) : String(Math.round(v * steps) / steps);
    }
    function graphReadingWidest(id) {
        return id === "temp" || id === "feels" ? tempStr(-10)
             : id === "pressure" ? graphReadingStr(id, graphPressure(1013)) : graphReadingSteps(id) === 10 ? "10.5" : "100";
    }
    // The least the top of a scale that stands on 0 is: 30 km/h of wind, a UV index of
    // 4. 0 for the readings whose scale follows their own lowest and highest.
    function graphReadingBase(id) {
        return id === "wind" ? _userWind(30) : id === "uv" ? 4 : 0;
    }
    // Where a value stands on the graph's cold-to-hot colours (SimpleView tempRamp), 0 to
    // 1: a calm wind teal and a storm red, the UV index from green at none to red at 8,
    // and the pressure from blue in a deep low to amber in a strong high — the surface
    // pressure by the sea-level one it stands for, or a high place's were all deep lows.
    function graphReadingWarmth(id, v) {
        return id === "wind" ? 0.35 + 0.65 * Math.min(1, v / _userWind(75))
             : id === "uv" ? 0.55 + 0.45 * Math.min(1, v / 8)
             : Math.max(0, Math.min(1, (v / graphPressure(1) / _surfaceShare - 985) / 50)) * 0.78;
    }
    // How much of the sea-level pressure the one shown is, over the forecast: 1 for the
    // sea-level pressure itself, 0.89 for the surface pressure at 1000 m.
    readonly property real _surfaceShare: {
        var sea = 0, surface = 0, hours = pressureSurface ? allHourly || [] : [];
        for (var i = 0; i < hours.length; ++i) {
            if (isNaN(hours[i].pressure) || isNaN(hours[i].surfacePressure)) continue;
            sea += hours[i].pressure;
            surface += hours[i].surfacePressure;
        }
        return sea > 0 && surface > 0 ? surface / sea : 1;
    }
    // its unit, where its values don't carry one (the temperatures' degrees)
    function graphReadingUnit(id) {
        return id === "wind" ? windUnitLabel : id === "pressure" ? pressureStr(1000).replace(/^[\d.,\s]+/, "") : "";
    }
    // What the line under the graph's condition says of it: its name and its unit.
    function graphReadingCaption(id, gusts) {
        var unit = graphReadingUnit(id);
        if (id === "wind" && gusts)
            return i18nc("@label the Weather graph's two curves, then their unit", "Wind and gusts, %1", unit);
        return !unit ? graphReadingName(id)
                     : i18nc("@label what the Weather graph's curve shows, then its unit", "%1, %2", graphReadingName(id), unit);
    }
    // A button's tooltip with the popup's key for it (fullRepresentation's handleKey):
    // "Refresh (R / F5)". The keys are listed in General → Shortcuts too.
    function keyedTip(text, keys) {
        return text ? i18nc("@info:tooltip a button's name, then its keyboard key(s) in brackets", "%1 (%2)", text, keys) : "";
    }
    // Emitted when Escape is pressed inside the popup so non-popup overlays (like
    // TopRowTooltip) dismiss without consuming Escape from Plasma.
    signal escapePressed()
    hideOnWindowDeactivate: !keepOpen
    // Build the popup's content in the background when the widget loads, instead of
    // on the first click. Without it the first open had to construct the whole view
    // (and every hourly card) while you waited; Plasma already knows how to do this
    // lazily and off the interaction path. Costs nothing extra over a session: once
    // opened, the popup content is kept anyway.
    preloadFullRepresentation: true

    // On the desktop the theme's standard frame, as most widgets have. Background
    // transparency (Appearance → Common) fades it, all the way for a widget that
    // floats over the wallpaper. Not ConfigurableBackground: that adds edit mode's
    // "Show Background" button, a second switch for the same frame, and one users
    // didn't find while the widget started frameless (see _keepHiddenBackground).
    // No-op on the panel.
    Plasmoid.backgroundHints: PlasmaCore.Types.StandardBackground
    // Keep the widget visible in the System Tray when set to "Shown when relevant".
    Plasmoid.status: PlasmaCore.Types.ActiveStatus

    // Panel and System Tray hover tooltip (Appearance → Panel → Hover tooltip):
    // 0 = Off, 1 = Compact (city, temp, condition — also used as the 1-line subtitle
    // in the System Tray's hidden-icons list), 2 = Extended (PanelTooltip rich summary).
    // Suppressed while `expanded` is true so hovering a pinned popup's panel icon
    // never floats a tooltip over the open popup.
    readonly property int panelTooltipMode: Math.max(0, Math.min(2, Plasmoid.configuration.panelTooltipMode ?? 1))
    property Item _extendedTooltip: null
    property Item _tooltipReset: null
    Component {
        id: panelTooltipComponent
        PanelTooltip { weatherRoot: root }
    }
    Component {
        id: tooltipResetComponent
        Item { visible: false }
    }
    function _syncExtendedTooltip(resetIfOff) {
        var want = panelTooltipMode === 2;
        if (want && !_extendedTooltip) {
            _extendedTooltip = panelTooltipComponent.createObject(null);
        } else if (!want && _extendedTooltip) {
            var old = _extendedTooltip;
            _extendedTooltip = null;
            old.destroy();
        } else if (resetIfOff && panelTooltipMode === 0 && !toolTipItem) {
            // Work around Plasma's ToolTipArea keeping its cached DefaultToolTip
            // instance when Compact (toolTipItem === null) switches to Off: briefly
            // assigning a non-null item and clearing it on the next tick forces
            // ToolTipArea::setMainItem(nullptr) so hovering shows no blank square.
            var probe = tooltipResetComponent.createObject(null);
            _tooltipReset = probe;
            Qt.callLater(function () {
                if (root._tooltipReset === probe) root._tooltipReset = null;
                if (probe) probe.destroy();
            });
        }
    }
    onPanelTooltipModeChanged: _syncExtendedTooltip(true)
    Component.onDestruction: {
        if (_extendedTooltip) { _extendedTooltip.destroy(); _extendedTooltip = null; }
        if (_tooltipReset) { _tooltipReset.destroy(); _tooltipReset = null; }
    }

    // Data that has gone stale says how old it is here: the panel itself carries no
    // stale marker (see CompactView), and a tooltip is read rather than glanced at.
    toolTipMainText: {
        if (panelTooltipMode === 0 || expanded) return "";
        return hasLocation && weatherCode >= 0
            ? i18nc("@info:tooltip location and current temperature", "%1 · %2", locationShortName, temperatureText)
            : Plasmoid.title;
    }
    toolTipSubText: {
        if (panelTooltipMode === 0 || expanded) return "";
        if (!hasLocation || weatherCode < 0) return Plasmoid.metaData.description;
        var cond = conditionText(heroCode, heroDay);
        return weatherStale
            ? i18nc("@info:tooltip current weather condition, then how long ago the forecast was last updated",
                    "%1 · %2", cond, staleAgeText())
            : cond;
    }
    toolTipItem: _tooltipReset
                 ? _tooltipReset
                 : ((panelTooltipMode === 2 && !expanded && hasLocation && weatherCode >= 0)
                    ? _extendedTooltip : null)

    // On the desktop (not the panel) the full rep is embedded directly — its size
    // is the applet box, not a popup window. The popup machinery below no-ops here.
    readonly property bool planar: Plasmoid.formFactor === PlasmaCore.Types.Planar

    // True when hosted inside Plasma's System Tray containment rather than directly on
    // a panel or desktop. Re-checked in Component.onCompleted and when display hints
    // change in case containment wasn't wired up yet during initial property evaluation.
    property bool inSystemTray: _detectInSystemTray()
    function _detectInSystemTray() {
        try {
            var c = Plasmoid.containment;
            if (c) {
                if ((c.pluginName || "").indexOf("systemtray") >= 0) return true;
                if (c.containmentType === 129) return true;   // Plasma::Containment::CustomEmbedded
            }
        } catch (e) {}
        try {
            if ((Plasmoid.containmentDisplayHints & PlasmaCore.Types.ContainmentDrawsPlasmoidHeading) !== 0)
                return true;
        } catch (e) {}
        return false;
    }
    Connections {
        target: Plasmoid
        function onContainmentDisplayHintsChanged() {
            if (!root.inSystemTray && root._detectInSystemTray())
                root.inSystemTray = true;
        }
    }

    // Background transparency (Appearance → Common) as the background's opacity; 1
    // leaves the theme's background as it is. It fades the popup's background (see
    // fullRepresentation) and the desktop frame below.
    readonly property real backgroundOpacity: 1 - Math.max(0, Math.min(100, Plasmoid.configuration.backgroundTransparency ?? 0)) / 100
    // The box the desktop holds the widget in: the container this item is the content
    // (applet) of, from Plasma's desktop layout. Not an API of the widget's, so used
    // only where nothing else reaches.
    readonly property Item desktopBox: {
        if (!planar) return null;
        for (var p = root.parent; p; p = p.parent)
            if (p.applet === root) return p;
        return null;
    }
    // The frame around the widget on the desktop (backgroundHints), which the
    // containment draws as the box's background.
    readonly property Item desktopFrame: desktopBox ? desktopBox.background || null : null
    // A box too small for the view. The layout gives a widget it has no size for yet a
    // 96×96 box, and grows a box to its minimum only through a signal it hooks up once
    // the box has its place on the grid; a box that never got one stays as it is (seen
    // with two widgets added in one go by a script, and with a box reaching past the
    // screen's edge), the view spilling out of its frame. Then the layout's own
    // placement is asked for again: the nearest free spot where the whole box fits,
    // which also hooks the box up for later growth. Not while it is being moved or
    // resized; once things settle, and again when a size changes or edit mode ends.
    readonly property size desktopBoxNeeds: desktopBox ? Qt.size(desktopBox.Layout.minimumWidth, desktopBox.Layout.minimumHeight) : Qt.size(0, 0)
    readonly property size desktopBoxHas: desktopBox ? Qt.size(desktopBox.width, desktopBox.height) : Qt.size(0, 0)
    property int _desktopBoxTries: 0
    onDesktopBoxNeedsChanged: {
        _desktopBoxTries = 0;
        desktopBoxCheck.restart();
        // a new layout's view still loading: its size again once it has its minimum
        if (Date.now() - _desktopSwitchMs < 3000) Qt.callLater(_restoreDesktopSize);
        else Qt.callLater(_keepDesktopCorner);
    }
    onDesktopBoxHasChanged: {
        desktopBoxCheck.restart();
        // and once the box has grown, should Plasma grow it after the minimum's change
        if (Date.now() - _desktopSwitchMs >= 3000) Qt.callLater(_keepDesktopCorner);
    }
    // Settled: the desktop out of edit mode (the layout's editMode; the box's own is
    // only on while the widget is held) and the box not being dragged. Settling again,
    // the widget may have been moved somewhere roomier, so the check runs again with
    // its tries back, as for a new size.
    readonly property bool desktopBoxSettled: desktopBox
        ? !desktopBox.editMode && !desktopBox.dragActive && !(desktopBox.layout && desktopBox.layout.editMode)
        : false
    // edit mode (or a drag) under way, as opposed to the box not there yet
    property bool _desktopBoxWasBusy: false
    // refresh size and corner once desktopBoxCheck settles after a drag/edit-mode drop,
    // in case Plasma's drop-snap Behavior is still easing x/y onto the grid
    property bool _desktopReanchor: false
    onDesktopBoxSettledChanged: {
        if (!desktopBoxSettled) {
            if (desktopBox) _desktopBoxWasBusy = true;
            return;
        }
        _desktopBoxTries = 0;
        desktopBoxCheck.restart();
        // the size edit mode leaves is the shown layout's from now on; not the size a
        // box has as it first appears, before the widget has loaded
        if (_desktopBoxWasBusy) {
            _desktopBoxWasBusy = false;
            _desktopReanchor = true;
            _rememberDesktopSize(false);
            _anchorDesktopBox(false);
        }
    }
    Timer {
        id: desktopBoxCheck
        interval: 500
        onTriggered: {
            var box = root.desktopBox;
            if (!box || !box.layout || typeof box.layout.positionItem !== "function"
                    || !root.desktopBoxSettled) return;
            if (box.width + 0.5 >= box.Layout.minimumWidth && box.height + 0.5 >= box.Layout.minimumHeight) {
                root._desktopBoxTries = 0;
                var force = root._desktopReanchor;
                root._desktopReanchor = false;
                // a layout with no size of its own yet keeps the first it fits at, and
                // the widget its corner (_desktopRight) where it first fits — or where
                // the last drag/edit-mode drop finished snapping
                root._rememberDesktopSize(!force);
                root._anchorDesktopBox(!force);
                return;
            }
            if (root._desktopBoxTries >= 3) return;
            root._desktopBoxTries++;
            // Asked for at the size a widget added the usual way starts at (the view's
            // stand-in size while it loads, see fullRep's _deskW), or the view's own if
            // larger; the layout makes it smaller where only less fits, never below the
            // minimum.
            var padW = (box.leftPadding || 0) + (box.rightPadding || 0);
            var padH = (box.topPadding || 0) + (box.bottomPadding || 0);
            box.width = Math.max(box.width, box.Layout.minimumWidth,
                                 Kirigami.Units.gridUnit * 32 + padW);
            box.height = Math.max(box.height, box.Layout.minimumHeight,
                                  Kirigami.Units.gridUnit * 20 + padH);
            box.layout.positionItem(box);
        }
    }
    // A size for each layout. Plasma keeps one box per desktop widget, which it grows
    // to a layout's minimum but never shrinks: a widget sized for the Forecast kept the
    // taller Detailed view's height once switched back. So each layout remembers its
    // box's size (desktopLayoutSizes): the size edit mode last left it at, else the
    // first it fitted at. Switching to a layout brings its size back, never below its
    // minimum, through the layout's own placement as above, which frees the room a
    // larger box took (and moves a box that grows where others now are).
    property real _desktopSwitchMs: 0
    function _desktopSizes() {
        try {
            var s = JSON.parse(Plasmoid.configuration.desktopLayoutSizes || "{}");
            return s && typeof s === "object" ? s : {};
        } catch (e) {
            return {};
        }
    }
    function _rememberDesktopSize(keepExisting) {
        var box = desktopBox;
        if (!box || !desktopBoxSettled) return;
        // a box still growing to its minimum has no size anyone chose, nor one whose
        // widget hasn't loaded yet (no minimum: the box measures 0×0 then)
        if (box.Layout.minimumWidth <= 0 || box.Layout.minimumHeight <= 0
                || box.width + 0.5 < box.Layout.minimumWidth || box.height + 0.5 < box.Layout.minimumHeight) return;
        var sizes = _desktopSizes(), had = sizes[popupLayout];
        var w = Math.round(box.width), h = Math.round(box.height);
        if (had && (keepExisting || (had[0] === w && had[1] === h))) return;
        sizes[popupLayout] = [w, h];
        Plasmoid.configuration.desktopLayoutSizes = JSON.stringify(sizes);
    }
    // Right after the switch's bindings have settled (the new view's minimum, and the
    // box Plasma grows to it in the same step), so a box shrinks as quickly as one
    // grows; again as the new view's minimum changes while it loads (onDesktopBoxNeedsChanged).
    onPopupLayoutChanged: {
        if (!desktopBox) return;
        // Anchor before the box grows for the new layout if desktopBoxCheck hasn't fired yet,
        // and don't let a pending post-drag re-anchor overwrite the corner after a switch.
        _anchorDesktopBox(true);
        _desktopReanchor = false;
        _desktopSwitchMs = Date.now();
        Qt.callLater(_restoreDesktopSize);
    }
    // All the settings replaced at once, by a profile or a reset: the box takes the size
    // that came with them for the layout shown, as on a switch. None comes with a reset,
    // or with a profile from a widget on a panel: the box then stays as it is, where a
    // first switch to a layout would fit it to the view's minimum.
    function _desktopSettingsReplaced() {
        if (!desktopBox) return;
        if (!_desktopSizes()[popupLayout]) {
            _rememberDesktopSize(true);
            return;
        }
        _anchorDesktopBox(true);
        _desktopReanchor = false;
        _desktopSwitchMs = Date.now();
        _restoreDesktopSize();
    }
    function _restoreDesktopSize() {
        var box = desktopBox;
        if (!box || !box.layout || typeof box.layout.positionItem !== "function"
                || !desktopBoxSettled) return;
        _anchorDesktopBox(true);
        var size = _desktopSizes()[popupLayout];
        var w, h;
        if (size && size.length === 2) {
            w = Math.max(Number(size[0]) || 0, box.Layout.minimumWidth);
            h = Math.max(Number(size[1]) || 0, box.Layout.minimumHeight);
        } else {
            // First switch to a layout with no remembered size yet: fit to its own
            // natural size instead of keeping and locking in the previous layout's
            // larger box (desktopBoxCheck remembers it once settled).
            if (box.Layout.minimumWidth <= 0 || box.Layout.minimumHeight <= 0) return;
            w = box.Layout.minimumWidth;
            h = box.Layout.minimumHeight;
        }
        // Plasma rounds a box's size up to whole cells of its grid as it places it, and
        // its x to the nearest cell: a size off the grid (a view's natural width, 898)
        // came out a cell wider (912), its right edge a cell past the corner. Rounded
        // here, the corner holds.
        var cw = box.layout.cellWidth || 0, ch = box.layout.cellHeight || 0;
        if (cw > 0) w = Math.ceil((w - 0.01) / cw) * cw;
        if (ch > 0) h = Math.ceil((h - 0.01) / ch) * ch;
        // from the top right corner (see _desktopRight), wider or narrower to the left
        var x = _desktopRight >= 0 ? Math.max(0, _desktopRight - w) : box.x;
        var y = _desktopTop >= 0 ? _desktopTop : box.y;
        if (Math.abs(box.width - w) < 1 && Math.abs(box.height - h) < 1
                && Math.abs(box.x - x) < 1 && Math.abs(box.y - y) < 1) return;
        // The desktop eases its boxes' x and y (a Behavior, for drops): assigned, they
        // read back the old place until the easing moves them, and the layout's
        // placement, reading them at once, kept the box where it was. An animation's
        // own writes pass a Behavior by, so PropertyActions move the box at once.
        _boxXAction.target = box;
        _boxXAction.value = x;
        _boxYAction.target = box;
        _boxYAction.value = y;
        _boxXAction.start();
        _boxYAction.start();
        box.width = w;
        box.height = h;
        box.layout.positionItem(box);
    }
    PropertyAction { id: _boxXAction; property: "x" }
    PropertyAction { id: _boxYAction; property: "y" }
    // The width a layout's view gets on the desktop once a switch has brought its size
    // back (_restoreDesktopSize): its remembered box (or the view's own minimum before a
    // size is saved), never under the box's minimum and rounded up to whole cells of the
    // desktop grid just as _restoreDesktopSize does, less the box's padding; 0 off the
    // desktop. The Forecast layout deals its hourly cards as it shows, while the box
    // still has the last layout's size (FullView's dealWidth). minViewW is the least
    // the view takes, its contents' width or its own minimum: the box's, as fullRep's
    // _deskW has it.
    function desktopViewWidth(layout, minViewW) {
        var box = desktopBox;
        if (!box) return 0;
        var pad = (box.leftPadding || 0) + (box.rightPadding || 0);
        var minBoxW = minViewW > 0 ? minViewW + pad : box.Layout.minimumWidth;
        var size = _desktopSizes()[layout];
        var w = (size && size.length === 2) ? Math.max(Number(size[0]) || 0, minBoxW) : minBoxW;
        if (w <= 0) return 0;
        var cw = (box.layout && box.layout.cellWidth) || 0;
        if (cw > 0) w = Math.ceil((w - 0.01) / cw) * cw;
        return w - pad;
    }
    // The corner a switch keeps: the top right, where every layout has its layout
    // buttons, so they stay put from one layout to the next, a narrower or wider one
    // changing to the left; the widget has one place, not one per layout. Where the
    // widget was last put (edit mode, or a drag, ended) or first fitted at. A layout
    // too wide to grow left from it is placed where it fits by the layout; the next
    // switch to a narrower one comes back to the corner.
    property real _desktopRight: -1
    property real _desktopTop: -1
    function _anchorDesktopBox(keepExisting) {
        var box = desktopBox;
        if (!box || box.width <= 0 || box.Layout.minimumWidth <= 0) return;
        if (keepExisting && _desktopRight >= 0) return;
        _desktopRight = box.x + box.width;
        _desktopTop = box.y;
    }
    // Content grown outside a switch (a new widget's location set, which replaces the
    // narrower "No location set" view; a larger font; a longer place name): Plasma
    // grows the box to the right, keeping its left edge, so the layout buttons left the
    // corner, and the next switch brought them back with a jump (32 px, the first switch
    // on a new widget). Right after the growth the box goes back to the corner, grown
    // to the left as a switch does. Only past the corner: a box the layout placed
    // elsewhere, one too wide to grow left near the screen's edge, stays where it is.
    function _keepDesktopCorner() {
        var box = desktopBox;
        if (!box || !box.layout || typeof box.layout.positionItem !== "function"
                || !desktopBoxSettled || _desktopRight < 0) return;
        if (box.x + box.width <= _desktopRight + 0.5) return;
        _boxXAction.target = box;
        _boxXAction.value = Math.max(0, _desktopRight - box.width);
        _boxXAction.start();
        box.layout.positionItem(box);
    }
    // another containment's box (the widget moved to another screen): its own corner
    onDesktopBoxChanged: { _desktopRight = -1; _desktopTop = -1; _desktopBoxWasBusy = false; _desktopReanchor = false; }
    Binding {
        target: root.desktopFrame
        when: root.desktopFrame !== null
        property: "opacity"
        value: root.backgroundOpacity
        restoreMode: Binding.RestoreBindingOrValue
    }
    // The frame's solid look, the one the panel popup has. Where the Plasma style has a
    // "blurred" frame (Breeze's is 80% of the background colour), the desktop draws that
    // one over a blurred, contrast-boosted copy of the wallpaper, which left the colour
    // washed out next to the popup's; the style's plain frame is the background colour
    // itself. See-through from Background transparency alone, then.
    Binding {
        target: root.desktopFrame
        when: root.desktopFrame !== null && "prefix" in root.desktopFrame
        property: "prefix"
        value: ""
        restoreMode: Binding.RestoreBindingOrValue
    }
    // The blurred copy of the wallpaper, an item of its own under the frame, stays: a
    // faded frame shows the wallpaper lightly frosted behind it. Plasma's
    // BasicAppletContainer draws it as a MultiEffect with the style's contrast - 1
    // (-0.8 for a contrast of 0.2), which pulls the wallpaper most of the way to flat
    // mid-grey: the washed-out look. It also gives it the style's saturation - 1 (+0.7
    // for the usual 1.7), which turns dark colours vivid: a navy night sky glows bright
    // blue. Both 0 here, so the wallpaper keeps its own colours. The blur itself is an
    // inner MultiEffect (the outer one's source); Plasma's blurMax of 128 (a spread of
    // about 33 px) carries bright spots of the wallpaper, stars, lit clouds, far into
    // the dark around them. A blurMax of 32 (about 8 px) only softens the detail and
    // leaves the dark areas dark; lighter than KWin's popup blur (about 100 px), on
    // purpose. The blur is drawn in full while the frame is translucent (1–99%), so no
    // sharp wallpaper detail shows through the frame; at 0% (solid) and 100%
    // (frameless) it is off.
    readonly property Item desktopFrameBlur: desktopFrame && desktopFrame.maskItem ? desktopFrame.maskItem : null
    readonly property Item desktopFrameBlurSource: desktopFrameBlur && desktopFrameBlur.source ? desktopFrameBlur.source : null
    Binding {
        target: root.desktopFrameBlur
        when: root.desktopFrameBlur !== null
        property: "opacity"
        value: root.backgroundOpacity > 0 && root.backgroundOpacity < 1 ? 1 : 0
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: root.desktopFrameBlur
        when: root.desktopFrameBlur !== null && "contrast" in root.desktopFrameBlur
        property: "contrast"
        value: 0
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: root.desktopFrameBlur
        when: root.desktopFrameBlur !== null && "saturation" in root.desktopFrameBlur
        property: "saturation"
        value: 0
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: root.desktopFrameBlurSource
        when: root.desktopFrameBlurSource !== null && "blurMax" in root.desktopFrameBlurSource
        property: "blurMax"
        value: 32
        restoreMode: Binding.RestoreBindingOrValue
    }
    // Whether this widget instance fades its own background: embedded on the desktop,
    // or a standalone panel popup (not the System Tray, whose popup is shared with
    // other widgets).
    readonly property bool fadesOwnBackground: planar || !inSystemTray
    // Live Window and Complementary palette values pushed up from fullRep (the item
    // that actually lives inside the visible desktop or popup window; probes placed on
    // root never sync on a panel because PlasmoidItem itself isn't visible there and
    // KirigamiPlasmaStyle skips syncColors() on invisible items).
    property bool  _fullWindowLight: false
    property color _fullWindowText: Kirigami.Theme.textColor
    property color _fullFadedText: "#fcfcfc"
    // On a light theme, once the frame is faded from lightTextTransparency on (70–100%),
    // what sits behind the widget shows through more than the light frame does, and dark
    // text over it needed a light halo, which blurred every glyph and icon. Switch to
    // light Complementary text + fullRep's drop shadow there, while keeping dark themes
    // on their own palette all the way to 100% (they already have light text).
    // Applied ONLY on fullRep's inner viewTheme (never on root, whose child CompactApplet
    // hosts the panel bar's CompactView — touching root.Kirigami.Theme turned panel bar
    // icons and fonts white on a light panel). Menus and tooltips inside viewTheme
    // inherit its colours, so they turn dark along with the light text.
    readonly property int lightTextTransparency: 70
    readonly property bool fadedLightText: fadesOwnBackground
            && Math.round((1 - backgroundOpacity) * 100) >= lightTextTransparency
            && _fullWindowLight
    // The full view's active text colour (desktop widget or popup), separate from
    // root.Kirigami.Theme so the panel bar (CompactView) is never affected.
    readonly property color viewTextColor: fadedLightText ? _fullFadedText
        : fadesOwnBackground ? _fullWindowText : Kirigami.Theme.textColor
    // The widget used to start frameless on the desktop, with edit mode's "Show
    // Background" button to add the frame. A frame shown and then hidden again with it
    // stays hidden: as a fully transparent background, the one switch left. The
    // button stored its choice as the applet's user background hints, which Plasma
    // reads back on every start but ignores now (no ConfigurableBackground); resetting
    // them to the frame makes this happen only once. Never pressed, the button
    // stored nothing, and that widget gets the frame like a new one.
    function _keepHiddenBackground() {
        if (!planar) return;
        var framed = PlasmaCore.Types.StandardBackground | PlasmaCore.Types.TranslucentBackground;
        if (Plasmoid.userBackgroundHints & framed) return;
        Plasmoid.configuration.backgroundTransparency = 100;
        Plasmoid.userBackgroundHints = PlasmaCore.Types.StandardBackground;
    }
    Connections {
        target: Plasmoid
        function onUserBackgroundHintsChanged() { root._keepHiddenBackground(); }
    }

    // ── Live weather state ────────────────────────────────────────────────
    property real temperature: NaN
    property int  weatherCode: -1
    property real cloudCover: NaN     // %, drives the overcast-snow icon
    property real pressure:   NaN     // hPa at sea level (both providers report it there)
    property real surfacePressure: NaN // hPa at ground/station elevation
    property real locationElevation: NaN // metres above sea level (model grid elevation)
    property bool loading: false
    // The most recent weather request failed (network down, HTTP error, unreadable
    // body). Cleared by the next success. With no data at all, the popup says so.
    property bool fetchFailing: false

    readonly property string locationName: Plasmoid.configuration.locationName || "—"
    // just the city/region for the header — drop the ", Region, Country" that
    // geocoding tacks on (the saved-locations list shows that part by the coords)
    readonly property string locationShortName: {
        var c = locationName.indexOf(",");
        return c >= 0 ? locationName.substring(0, c).trim() : locationName;
    }
    // false until the user sets a location (any method); gates fetching and drives
    // the "no location" empty state. Out of the box there is no default city.
    readonly property bool   hasLocation:  Plasmoid.configuration.locationConfigured
    // What the system locale measures in — Plasma's Region & Language → Measurement
    // Units, i.e. LC_MEASUREMENT: Locale.MetricSystem, ImperialUSSystem or
    // ImperialUKSystem. Every unit set to "Follow system locale" reads it directly,
    // each by that locale's own custom (see units, windUnitApi, pressureUnitApi).
    readonly property int localeMeasurement: Qt.locale().measurementSystem
    // The temperature unit. "system": °F where the locale is US imperial. The UK's imperial system still
    // gives its temperatures in °C, so it stays Celsius.
    readonly property string temperatureUnitSetting: Plasmoid.configuration.temperatureUnit || "system"
    readonly property string units: temperatureUnitSetting === "system"
        ? (localeMeasurement === Locale.ImperialUSSystem ? "fahrenheit" : "celsius")
        : temperatureUnitSetting
    // Days the forecast shows, today included, in every layout (General → Forecast
    // days): 1 to 10.
    readonly property int    forecastDays: Math.max(1, Math.min(10, Plasmoid.configuration.forecastDays || 5))
    // Days to ask the provider for: the days shown and the one after (the graph's last
    // day closes on its first hour, see grid.js), and at least a week and a day, as
    // before the days went past a week. A new count is a new request.
    readonly property int fetchDays: Math.max(8, forecastDays + 1)
    onFetchDaysChanged: Qt.callLater(fetchWeather)
    // the card layout's daily tabs
    readonly property int    dailyDays: forecastDays
    // Days the graph spans: at least 3. Three is what BOTH providers can draw at hourly
    // resolution — met.no's hourly data runs out around hour 54 and only 6-hour blocks
    // follow, so its later days are stretched blocks (a smooth curve through them, see
    // grid.js, and readable once identical readouts merge, see SimpleView's
    // readoutPlan). Open-Meteo stays hourly the whole way. The CARD layout renders
    // blocks as blocks.
    readonly property int    graphDays: Math.max(3, forecastDays)
    readonly property int    graphZoom:       Math.max(0, Math.min(3, Plasmoid.configuration.graphZoom ?? 1))
    // The Detailed view (Appearance → Detailed view): its days, its elements in order
    // (each { id, shown }, see detailedelements.js) and their font.
    readonly property int    detailedDays: forecastDays
    readonly property var    detailedElements: DetailedElements.parse(Plasmoid.configuration.detailedViewElements)
    readonly property int    detailedFontSize: Plasmoid.configuration.detailedViewFontSize || 15
    readonly property int    detailedFontWeight: Plasmoid.configuration.detailedViewFontWeight || 600
    // how the elements come in, as a percentage of the original pace; 0 none
    readonly property int    detailedEntrancePercent: Math.max(0, Plasmoid.configuration.detailedEntrancePercent ?? 60)
    // the layout buttons' text (Appearance → Common)
    readonly property int    layoutButtonFontSize: Plasmoid.configuration.layoutButtonFontSize || 14
    readonly property int    refreshMinutes: Plasmoid.configuration.refreshInterval || 15
    readonly property int    heroIconSize:   Plasmoid.configuration.heroIconSize   || 88
    readonly property int    tempFontSize:   Plasmoid.configuration.tempFontSize   || 88
    readonly property int    dailyIconSize:  Plasmoid.configuration.dailyIconSize  || 36
    readonly property int    dailyTempFontSize: Plasmoid.configuration.dailyTempFontSize || 15
    // card-layout day tab name; its date follows at 5/6 (see FullView)
    readonly property int    dailyNameFontSize: Plasmoid.configuration.dailyNameFontSize || 16
    // Pixel size of the wind-direction arrow, wherever it is drawn (hourly cards and
    // both headers' Wind element). Its own setting because the glyph reads much smaller
    // than text at the same size — the arrow sits inside a circle that eats most of it.
    readonly property int    windArrowSize:     Plasmoid.configuration.windArrowSize || 21
    readonly property bool   showDayDate:       Plasmoid.configuration.showDayDate ?? true
    // card-layout day tabs: the day's precipitation total under its high and low
    readonly property bool   showDayPrecip:     Plasmoid.configuration.showDayPrecip === true
    readonly property bool   showDaySunshine:   Plasmoid.configuration.showDaySunshine === true
    // card layout: the hourly cards above the day tabs (Appearance → Cards)
    readonly property bool   hourlyCardsFirst:  Plasmoid.configuration.hourlyCardsFirst === true
    readonly property int    hourlyIconSize:     Plasmoid.configuration.hourlyIconSize     || 38
    // Detailed hourly-card element font (time + per-hour readouts/glyphs)
    // the hourly cards' readouts and the daily tabs' precipitation, and the cards' hour,
    // which goes by them until it is picked
    readonly property int    forecastElementsFontSize: Plasmoid.configuration.hourlyCardFontSize || 13
    readonly property int    hourFontSize: Plasmoid.configuration.hourFontSize || Math.round(forecastElementsFontSize * 1.1)
    readonly property int    hourlyTempFontSize: Plasmoid.configuration.hourlyTempFontSize || 15
    // hour a non-today day opens at in the Detailed timeline (6 = 6 AM, 0 = midnight).
    // Read directly — NOT `|| 6` — since 0 (midnight) is a valid value `||` would clobber.
    readonly property int    detailDayStartHour:  Plasmoid.configuration.detailDayStartHour
    readonly property int    cardDealDurationPercent: Plasmoid.configuration.cardDealDurationPercent ?? 60
    readonly property int    cardsPerScroll:      Math.max(1, Plasmoid.configuration.cardsPerScroll || 1)
    // how long one wheel notch takes to slide the card strip (Appearance → Cards)
    readonly property int    cardSlideMs:         Math.max(0, Plasmoid.configuration.cardSlideMs ?? 150)
    readonly property int    graphScrollHoursDay:    Math.max(1, Plasmoid.configuration.graphScrollHoursDay    || 6)
    readonly property int    graphScrollHoursDetail: Math.max(1, Plasmoid.configuration.graphScrollHoursDetail || 3)
    readonly property int    graphScrollHoursWide:   Math.max(1, Plasmoid.configuration.graphScrollHoursWide   || 12)
    // How long that notch takes to slide, per zoom. `??` rather than `||`: 0 is a
    // valid setting here, meaning jump with no slide at all.
    readonly property int    graphSlideMsDetail:    Math.max(0, Plasmoid.configuration.graphSlideMsDetail ?? 350)
    readonly property int    graphSlideMsDay:       Math.max(0, Plasmoid.configuration.graphSlideMsDay    ?? 450)
    readonly property int    graphSlideMsWide:      Math.max(0, Plasmoid.configuration.graphSlideMsWide   ?? 800)
    // how long the graph curves take to rise into shape, as a % of the original pace; 0 none
    readonly property int    graphEntrancePercent:  Math.max(0, Plasmoid.configuration.graphEntrancePercent ?? 100)
    readonly property int    conditionFontSize:   Plasmoid.configuration.conditionFontSize   || 28
    readonly property int    locationFontSize:    Plasmoid.configuration.locationFontSize    || 28
    readonly property int    locationFontWeight:  Plasmoid.configuration.locationFontWeight  || 700
    readonly property int    providerFontSize:    Plasmoid.configuration.providerFontSize    || 16
    readonly property int    toolbarIconSize:     Plasmoid.configuration.toolbarIconSize     || 24
    readonly property int    simpleHourlyIconSize: Plasmoid.configuration.simpleHourlyIconSize || 34
    // Which icons animate, in every layout (Appearance → Common → Weather icon animation): 0 none,
    // 1 the header icon, 2 the header and the Daily forecast's day tabs, 3 the full
    // layout — the hourly cards and the Weather graph's hour icons too. The Detailed
    // view has only the header's to animate.
    readonly property int cardAnimation: Math.max(0, Math.min(3, Plasmoid.configuration.cardAnimation ?? 1))
    readonly property bool   fullHeaderAnim:      cardAnimation >= 1
    readonly property bool   animatedDailyIcons:  cardAnimation >= 2
    readonly property bool   animatedHourlyIcons: cardAnimation >= 3
    readonly property bool   simpleHeaderAnim:    cardAnimation >= 1
    readonly property bool   simpleAnimatedIcons: cardAnimation >= 3
    readonly property int    graphColorMode:       Plasmoid.configuration.graphColorMode       ?? 2
    readonly property int    precipBandOpacity:    Math.max(0, Math.min(90, Plasmoid.configuration.precipBandOpacity ?? 30))
    readonly property int    precipLabelMode:      Math.max(0, Math.min(3, Plasmoid.configuration.precipLabelMode ?? 3))
    readonly property bool   showDayMarkerDate:    Plasmoid.configuration.showDayMarkerDate    ?? true
    readonly property int    panelIconPercent:   Plasmoid.configuration.panelIconPercent   || 130
    readonly property int    panelFontPercent:   Plasmoid.configuration.panelFontPercent   || 48
    readonly property bool   panelColorIcon:     Plasmoid.configuration.panelColorIcon === true
    readonly property bool   panelColorText:     Plasmoid.configuration.panelColorText === true
    // What the panel shows, in order (Appearance → Panel → Panel Elements): each
    // { id, shown } (see panelelements.js). Never edited: the weather icon and the
    // temperature.
    readonly property var    panelElements: PanelElements.parse(Plasmoid.configuration.panelElements)
    // A vertical panel: the elements wrap onto lines as wide as the panel.
    readonly property bool   panelVertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
    readonly property int    panelTempFontWeight: Plasmoid.configuration.panelTempFontWeight || 400
    // The panel's secondary font — everything on it but the weather icon and the
    // temperature: the location, the condition and the readings (Appearance → Panel →
    // Secondary font, Secondary font style). Its size is a % of the panel's thickness.
    readonly property int    panelSecondaryFontWeight: Plasmoid.configuration.panelSecondLineFontWeight || 400
    readonly property int    panelSecondaryPercent:    Plasmoid.configuration.panelSecondLinePercent || 37
    // Pixels added to the space between the panel's elements (Appearance → Panel →
    // Element spacing), and what is drawn between them (Element separator): a bullet,
    // the user's own character, or "" none.
    readonly property int    panelElementSpacing:  Plasmoid.configuration.panelElementSpacing ?? 0
    readonly property string panelSeparator: {
        var mode = Plasmoid.configuration.panelElementSeparator ?? 0;
        if (mode === 1) return "•";
        if (mode === 2) return (Plasmoid.configuration.panelElementSeparatorText || "").trim();
        return "";
    }

    // Precipitation unit, and with it snowfall's (centimetres or inches). "auto" follows
    // the system locale: inches where it is US imperial, millimetres elsewhere (the UK
    // measures rain in millimetres too). "mm"/"in" pin it. (Until 2026-10 it followed
    // the temperature unit.)
    readonly property string precipUnit: Plasmoid.configuration.precipUnit || "auto"
    readonly property bool   precipImperial: precipUnit === "in"
        || (precipUnit === "auto" && localeMeasurement === Locale.ImperialUSSystem)
    // Wind speed unit. "auto" follows the system locale: mph wherever it is imperial —
    // the UK's too, which gives wind in mph though its temperatures are in °C — and
    // kmh where it is metric. "kmh"/"mph"/"ms"/"kn"/"bft" pin it instead. (Until 2026-09 "auto"
    // followed the temperature unit, which left the UK on kmh.)
    // windUnitApi is the unit wind speeds are converted to (convertUnits);
    // windUnitLabel is what the UI prints.
    readonly property string windUnit:    Plasmoid.configuration.windUnit || "auto"
    readonly property string windUnitApi: (windUnit !== "auto") ? windUnit
                                        : (localeMeasurement === Locale.MetricSystem ? "kmh" : "mph")
    readonly property string windUnitLabel: (windUnitApi === "mph") ? "mph"
                                          : (windUnitApi === "ms")  ? "m/s"
                                          : (windUnitApi === "kn")  ? "kn"
                                          : (windUnitApi === "bft") ? "bft" : "km/h"
    // Air pressure unit, the same shape as the wind one: "auto" follows the system
    // locale — inHg where it is US imperial, hPa elsewhere (the UK quotes hPa/millibars);
    // hPa, inHg or mmHg pin it.
    readonly property string pressureUnit:    Plasmoid.configuration.pressureUnit || "auto"
    readonly property string pressureUnitApi: (pressureUnit !== "auto") ? pressureUnit
                                            : (localeMeasurement === Locale.ImperialUSSystem ? "inHg" : "hPa")
    readonly property bool   pressureSurface: (Plasmoid.configuration.pressureReference || "seaLevel") === "surface"

    property real apparentTemp: NaN
    property real humidity:     NaN
    property real dewPoint:     NaN   // current dew point (user's temperature unit)
    property real uvIndex:      NaN
    property real precipRate:   NaN   // current precipitation, mm/h
    property real windSpeed:    NaN   // current wind speed (unit = windUnitApi)
    property real windGust:     NaN   // current wind gust (same unit as windSpeed)
    property real precipSumToday: NaN // today's total precipitation, mm
    property real precipChanceToday: NaN // today's max chance of precipitation, %
    property real snowSumToday:   NaN // today's total snowfall, cm
    property real sunshineToday:  NaN // today's total sunshine duration, seconds
    property real solarRad:       NaN // current shortwave solar radiation, W/m²
    property real highTemp:     NaN
    property real lowTemp:      NaN

    // ── Stale-data signal ─────────────────────────────────────────────────
    // fetchWeather keeps the last-good values on failure (so a blip doesn't blank
    // the widget), but that means an outage shows hours-old weather as if current —
    // a fast storm over a frozen "sunny" reads as WRONG, not stale. Track the last
    // success time and flag data that has aged past the threshold; the panel shows a
    // small dot so "can't refresh" is visible instead of silently misleading.
    property double lastGoodFetch: 0        // wall-clock ms of last success (0 = none yet)
    property string lastGoodFetchSource: "" // sourceId of lastGoodFetch
    property string lastGoodFetchKey: ""    // cacheKey of lastGoodFetch (ties time to current place + source)
    property double _nowMs: 0               // ticked each minute by staleClock
    // Floor 30 min, but scale with the refresh interval so a long-refresh user isn't
    // flagged mid-cycle — ~2 missed fetches before we call it stale.
    readonly property int staleThresholdMs: Math.max(30, refreshMinutes * 2) * 60000
    // Only once we HAVE data that has since gone stale — never on first load
    // (weatherCode < 0) or before the clock's first tick.
    readonly property bool weatherStale: weatherCode >= 0 && lastGoodFetch > 0
                                         && _nowMs - lastGoodFetch > staleThresholdMs
    // "Updated Xh ago" for the full/simple header stale marker (panel uses a dot —
    // no room for text). Empty until we've had a successful fetch.
    function staleAgeText() {
        if (lastGoodFetch <= 0) return "";
        var mins = Math.floor((_nowMs - lastGoodFetch) / 60000);
        if (mins < 60) return i18n("Updated %1m ago", mins);
        var hrs = Math.floor(mins / 60);
        if (hrs < 24) return i18n("Updated %1h ago", hrs);
        return i18n("Updated %1d ago", Math.floor(hrs / 24));
    }
    // Tooltip for the toolbar Refresh button: action + shortcut, plus when the
    // currently active forecast source was last refreshed for this location.
    function refreshToolTip() {
        var head = keyedTip(i18n("Refresh"), "R / F5");
        var plan = _requestPlan(sourceId);
        var ts = 0;
        if (plan) {
            if (lastGoodFetch > 0 && lastGoodFetchSource === sourceId && lastGoodFetchKey === plan.cacheKey) {
                ts = lastGoodFetch;
            } else {
                var held = _heldForecasts[sourceId];
                if (held && held.key === plan.cacheKey && held.fetched > 0) ts = held.fetched;
            }
        }
        if (ts <= 0) return head;
        var nowMs = clockMs > 0 ? clockMs : Date.now();
        var d = new Date(ts), now = new Date(nowMs);
        var sameDay = d.getFullYear() === now.getFullYear()
                   && d.getMonth() === now.getMonth()
                   && d.getDate() === now.getDate();
        var timeStr = sameDay
            ? d.toLocaleTimeString(Qt.locale(), use24Hour ? "H:mm" : "h:mm AP")
            : d.toLocaleString(Qt.locale(), use24Hour ? "ddd H:mm" : "ddd h:mm AP");
        var mins = Math.max(0, Math.floor((nowMs - ts) / 60000));
        var ageStr = mins < 1    ? i18nc("@info:tooltip refreshed less than a minute ago", "just now")
                   : mins < 60   ? i18nc("@info:tooltip refreshed N minutes ago", "%1m ago", mins)
                   : mins < 1440 ? i18nc("@info:tooltip refreshed N hours ago", "%1h ago", Math.floor(mins / 60))
                                 : i18nc("@info:tooltip refreshed N days ago", "%1d ago", Math.floor(mins / 1440));
        var srcName = source ? source.name : (provider ? provider.displayName : "");
        var line = srcName
            ? i18nc("@info:tooltip active weather source, clock time of last refresh, and relative age",
                    "%1 · Updated %2 (%3)", srcName, timeStr, ageStr)
            : i18nc("@info:tooltip clock time of last refresh and relative age",
                    "Updated %1 (%2)", timeStr, ageStr);
        return head + "\n" + line;
    }

    // ── Air quality, pollen and visibility (Weather Elements, and the Detailed view's last) ──
    // Air quality and pollen come from Open-Meteo's air quality API — the Copernicus
    // Atmosphere Monitoring Service (CAMS): in Europe hourly at about 11 km and four days
    // ahead, elsewhere about 45 km and five; pollen in Europe only, in season. It is apart
    // from the forecast, so they are there whichever forecast is in use. They are fetched
    // only while one of them is shown, after a forecast comes in and at most every half
    // hour, for the middle of the 0.1° square the location is in (_airCoord) — the data's
    // own grid in Europe, so only the square leaves the machine for them, not the point.
    // Open-Meteo combines the two, hour by hour: CAMS Europe where it has data, CAMS
    // global elsewhere and after its run ends; and a CAMS Europe forecast that came
    // without data gives way to CAMS global's (_airParse).
    // Visibility comes with Open-Meteo's forecast (MET Norway's has none).
    readonly property bool airWanted: {
        var air = function (id) { return id === "airQuality" || id === "pollen"; };
        var shown = function (list) { return list.some(function (el) { return el.shown && air(el.id); }); };
        return shown(detailedElements) || shown(panelElements)
            || headerMetrics.concat(simpleHeaderMetrics, hourlyMetrics)
                   .some(function (line) { return line.some(air); });
    }
    onAirWantedChanged: if (airWanted) fetchAir()
    // the hour ("YYYY-MM-DDTHH") → { eu, us, euBy, usBy, global }: the European and
    // the US index, each pollutant's own index on each, and whether they are CAMS
    // global's (_airParse)
    property var airByHour: ({})
    // the day ("YYYY-MM-DD") → { birch: 85, … }: each pollen type's mean over the day
    // (pollen/m³), for the types with data; {} outside Europe
    property var pollenByDay: ({})
    property int _airGen: 0
    property string _airKey: ""      // the square's middle and time zone the data is for
    property real _airFetched: 0     // when it came (ms)
    readonly property var airPollutants: ["pm2_5", "pm10", "ozone", "nitrogen_dioxide", "sulphur_dioxide", "carbon_monoxide"]
    readonly property var pollenTypes: ["alder", "birch", "grass", "mugwort", "olive", "ragweed"]
    // A coordinate as fetchAir sends it: the middle of the 0.1° square it lies in
    // ("52.25" for anything from 52.2 up to 52.3). CAMS's European grid is made of those
    // squares, from one tenth to the next, and the API answers a point with the square
    // it lies in. Rounded to the nearest tenth instead, a point in the upper half of its
    // square (52.26) was sent on the edge (52.3) and got the square above or to the
    // east: about three locations in four read a neighbour's air.
    function _airCoord(v) {
        return ((Math.floor(v * 10) + 0.5) / 10).toFixed(2);
    }
    function fetchAir() {
        if (!airWanted || !hasLocation) return;
        var lat = Plasmoid.configuration.latitude, lon = Plasmoid.configuration.longitude;
        if (lat === undefined || lon === undefined || isNaN(lat) || isNaN(lon)) return;
        var tz = locationTimezone || "auto";
        var aLat = _airCoord(lat), aLon = _airCoord(lon);
        var key = aLat + "," + aLon + "," + tz;
        if (key === _airKey && Date.now() - _airFetched < 30 * 60000) return;
        // another place's air never shows here, not even until the new one comes
        if (key !== _airKey && Object.keys(airByHour).length) { airByHour = ({}); pollenByDay = ({}); }
        var vars = ["european_aqi", "us_aqi", "dust"];
        airPollutants.forEach(function (p) {
            if (p !== "carbon_monoxide") vars.push("european_aqi_" + p);   // not in the European index
            vars.push("us_aqi_" + p);
        });
        var gen = ++_airGen;
        var url = function (hourly, global) {
            return "https://air-quality-api.open-meteo.com/v1/air-quality"
                 + "?latitude=" + aLat + "&longitude=" + aLon
                 + "&hourly=" + hourly.join(",") + "&forecast_days=5"
                 + "&timezone=" + encodeURIComponent(tz)
                 + (global ? "&domains=cams_global" : "");
        };
        var pollen = pollenTypes.map(function (t) { return t + "_pollen"; });
        _airGet(url(vars.concat(pollen), false), gen, function (d) {
            var r = root._airParse(d);
            if (!r) return;
            root.pollenByDay = r.pollen;
            root._airSet(r.air, key);
            // CAMS Europe without data for some hours: the whole index from CAMS global
            // instead, not only those hours' — the US index, a day's mean for the
            // particles, reads low for a day after them too. Meanwhile, and if that
            // fails, CAMS Europe's shows, with no data for those hours.
            if (r.empty) root._airGet(url(vars, true), gen, function (g) {
                var rg = root._airParse(g);
                if (rg) root._airSet(rg.air, key);
            });
        });
    }
    // GET an air quality answer and hand its JSON to `done`, unless a later fetchAir
    // has begun since (`gen`). A failed one does nothing: what is shown stays, as with
    // a failed forecast fetch.
    function _airGet(url, gen, done) {
        var xhr = new XMLHttpRequest();
        xhr.timeout = 8000;
        xhr.ontimeout = function () {};
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE || gen !== root._airGen) return;
            if (xhr.status !== 200) return;
            var data;
            try { data = JSON.parse(xhr.responseText); } catch (e) { return; }
            done(data);
        };
        xhr.open("GET", url);
        xhr.send();
    }
    function _airSet(air, key) {
        airByHour = air;
        _airKey = key;
        _airFetched = Date.now();
    }
    // An answer → { air: the hour → its entry in airByHour, pollen: the day → its
    // entry in pollenByDay, empty: how many hours came without data }, null without
    // hours. CAMS Europe has sent whole forecast runs of zeros for every pollutant (all
    // of Europe, from 14 December 2026 00 UTC for four days). Such an hour reads 0 on
    // the European index, which real air never does: ozone alone keeps it up, never
    // near zero but where traffic's nitrogen oxides eat it, and then those and the
    // particles do. Those hours, their pollen too, are left out as no data ("—"),
    // not shown as "0 (Good)".
    // An hour without any pollen value is CAMS global's (`global`): pollen is CAMS
    // Europe's alone, and Open-Meteo's combined answer has it for the hours CAMS Europe
    // covers (0 out of season, not empty) and for no others, so this costs no request
    // of its own. CAMS global's own answer, asked without pollen, is all global.
    function _airParse(d) {
        var h = d && d.hourly;
        if (!h || !h.time) return null;
        var at = function (name, i) {
            var a = h[name], v = a ? a[i] : null;
            return (v === null || v === undefined) ? NaN : v;
        };
        var byHour = {}, sums = {}, empty = 0, i;
        for (i = 0; i < h.time.length; ++i) {
            var day = sums[h.time[i].substring(0, 10)] || (sums[h.time[i].substring(0, 10)] = {});
            if (h.european_aqi && h.european_aqi[i] === 0) { ++empty; continue; }
            var e = { eu: at("european_aqi", i), us: at("us_aqi", i), dust: at("dust", i), euBy: {}, usBy: {},
                      global: true };
            airPollutants.forEach(function (p) {
                e.euBy[p] = at("european_aqi_" + p, i);
                e.usBy[p] = at("us_aqi_" + p, i);
            });
            byHour[h.time[i].substring(0, 13)] = e;
            pollenTypes.forEach(function (t) {
                var v = at(t + "_pollen", i);
                if (isNaN(v)) return;
                e.global = false;
                var a = day[t] || (day[t] = { sum: 0, n: 0 });
                a.sum += v;
                a.n++;
            });
        }
        // a day's mean, as pollen levels are reckoned — over half a day of hours at
        // least, which leaves out the day the forecast ends in
        var byDay = {};
        for (var date in sums) {
            var o = {};
            for (var t in sums[date]) if (sums[date][t].n >= 12) o[t] = sums[date][t].sum / sums[date][t].n;
            byDay[date] = o;
        }
        return { air: byHour, pollen: byDay, empty: empty };
    }
    // an hour's visibility (metres), now's for no hour
    function _visAt(s) {
        var h = s || currentHourSample, v = h ? h.vis : NaN;
        return (v === undefined || v === null) ? NaN : v;
    }
    // an hour's air (null without), now's for no hour
    function _airAt(s) {
        var t = s && s.time ? s.time : (currentHourSample ? currentHourSample.time : "");
        return t ? airByHour[t.substring(0, 13)] || null : null;
    }

    // The air quality index: the European one (EEA) or the US one (EPA) — "auto" the
    // US one where the locale is US imperial. Six bands each, by the index's upper edge;
    // the colours are the agencies' own, deepened where they didn't read on a light
    // theme (the European cyan and yellow, the US yellow) or lightened on a dark one.
    readonly property bool aqiUs: {
        var c = Plasmoid.configuration.airQualityIndex || "auto";
        return c === "us" || (c === "auto" && localeMeasurement === Locale.ImperialUSSystem);
    }
    readonly property var _aqiEdges: aqiUs ? [50, 100, 150, 200, 300] : [20, 40, 60, 80, 100]
    readonly property var aqiColors: aqiUs ? ["#43a047", "#a89200", "#ef6c00", "#e53935", "#a052c9", "#d81b60"]
                                           : ["#17a2b8", "#3a9d5d", "#a89200", "#e53935", "#d81b60", "#a052c9"]
    function aqiBand(v) {
        var r = Math.round(v);
        for (var i = 0; i < _aqiEdges.length; ++i) if (r <= _aqiEdges[i]) return i;
        return _aqiEdges.length;
    }
    function aqiLevel(band) {
        return aqiUs ? [i18nc("@info US air quality index level", "Good"),
                        i18nc("@info US air quality index level", "Moderate"),
                        // short for the EPA's "Unhealthy for Sensitive Groups"
                        i18nc("@info US air quality index level", "Unhealthy for some"),
                        i18nc("@info US air quality index level", "Unhealthy"),
                        i18nc("@info US air quality index level", "Very unhealthy"),
                        i18nc("@info US air quality index level", "Hazardous")][band]
                     : [i18nc("@info European air quality index level", "Good"),
                        i18nc("@info European air quality index level", "Fair"),
                        i18nc("@info European air quality index level", "Moderate"),
                        i18nc("@info European air quality index level", "Poor"),
                        i18nc("@info European air quality index level", "Very poor"),
                        i18nc("@info European air quality index level", "Extremely poor")][band];
    }
    // where the gauge's needle points (0–1): each band an equal part of the dial, the
    // value along its own band; the last ends at 120 (European) or 500 (US)
    function aqiFraction(v) {
        var edges = [0].concat(_aqiEdges, [aqiUs ? 500 : 120]), n = edges.length - 1;
        var b = Math.min(aqiBand(v), n - 1);
        var u = (v - edges[b]) / (edges[b + 1] - edges[b]);
        return Math.max(0, Math.min(1, (b + Math.max(0, Math.min(1, u))) / n));
    }
    // an hour's index on the scale in use, and the pollutant behind it: the index is
    // its pollutants' highest sub-index
    function airIndex(a) { return a ? (aqiUs ? a.us : a.eu) : NaN; }
    function airLead(a) {
        if (!a) return "";
        var by = aqiUs ? a.usBy : a.euBy, lead = "", top = -1;
        airPollutants.forEach(function (p) { if (!isNaN(by[p]) && by[p] > top) { top = by[p]; lead = p; } });
        return lead;
    }
    readonly property var _pollutantSymbols: ({ pm2_5: "PM2.5", pm10: "PM10", ozone: "O₃",
                                                nitrogen_dioxide: "NO₂", sulphur_dioxide: "SO₂", carbon_monoxide: "CO" })
    function pollutantName(p) {
        switch (p) {
        case "pm2_5":            return i18n("Fine particles (PM2.5)");
        case "pm10":             return i18n("Coarse particles (PM10)");
        case "ozone":            return i18n("Ozone (O₃)");
        case "nitrogen_dioxide": return i18n("Nitrogen dioxide (NO₂)");
        case "sulphur_dioxide":  return i18n("Sulphur dioxide (SO₂)");
        case "carbon_monoxide":  return i18n("Carbon monoxide (CO)");
        }
        return p;
    }
    // "45 (Moderate)": the index, alone in its band's colour when `colored`, and the band
    function airText(a, colored) {
        var v = airIndex(a);
        if (isNaN(v)) return "";
        var s = "" + Math.round(v), b = aqiBand(v);
        return (colored === true ? _tint(s, aqiColors[b], true) : s) + " (" + aqiLevel(b) + ")";
    }
    // The Detailed view's tooltip: the index, then each pollutant's own index on the
    // same scale and its band — the index is the highest of them, so the list shows
    // what sets it. (Their concentrations aren't shown: the indices reckon some of them
    // over a day, so this hour's µg/m³ beside a band could disagree with it.) The
    // European index leaves carbon monoxide out.
    function airDetail(s) {
        var a = _airAt(s), v = airIndex(a);
        if (isNaN(v)) return "";
        var head = (aqiUs ? i18n("US AQI: %1", airText(a, true)) : i18n("European AQI: %1", airText(a, true)));
        var by = aqiUs ? a.usBy : a.euBy, rows = "";
        airPollutants.forEach(function (p) {
            if (isNaN(by[p])) return;
            var b = aqiBand(by[p]);
            rows += "<tr><td>" + pollutantName(p) + "</td><td align=\"right\">&nbsp;&nbsp;" + Math.round(by[p])
                  + "</td><td>&nbsp;&nbsp;" + _tint(aqiLevel(b), aqiColors[b], true) + "</td></tr>";
        });
        if (!isNaN(a.dust)) {
            var db = a.dust < 20 ? 0 : a.dust < 50 ? 1 : a.dust < 100 ? 2 : 3;
            var dCols = ["#43a047", "#a89200", "#ef6c00", "#e53935"];
            var dLvls = [i18nc("@info mineral dust level", "Low"),
                         i18nc("@info mineral dust level", "Moderate"),
                         i18nc("@info mineral dust level", "High"),
                         i18nc("@info mineral dust level", "Very high")];
            rows += "<tr><td>" + i18n("Mineral dust") + "</td><td align=\"right\">&nbsp;&nbsp;"
                  + i18nc("dust concentration in micrograms per cubic metre", "%1 µg/m³", "" + Math.round(a.dust))
                  + "</td><td>&nbsp;&nbsp;" + _tint(dLvls[db], dCols[db], true) + "</td></tr>";
        }
        // the credit, and on a line of its own CAMS global when the hour is its
        return "<b>" + head + "</b><table cellspacing=\"0\" cellpadding=\"1\">" + rows + "</table>"
             + "<small>" + i18n("Copernicus Atmosphere Monitoring Service, via Open-Meteo")
             + (a.global ? "<br>" + i18n("(CAMS global)") : "") + "</small>";
    }

    // Pollen: each type's level on the day of an hour, from its mean over the day, in
    // MeteoSwiss's classes (pollen/m³: low from the first edge, then moderate, high and
    // very high from the others) and, for olive, which grows outside Switzerland, the
    // Spanish Aerobiology Network's (it has no very high).
    readonly property var _pollenEdges: ({ alder: [1, 11, 70, 250], birch: [1, 11, 70, 300],
                                           grass: [1, 20, 50, 150], mugwort: [1, 6, 15, 50],
                                           ragweed: [1, 6, 11, 40], olive: [1, 51, 201, Infinity] })
    readonly property var pollenColors: [viewTextColor, "#43a047", "#a89200", "#ef6c00", "#e53935"]
    function pollenBand(type, v) {
        var e = _pollenEdges[type], r = Math.round(v), b = 0;
        for (var i = 0; i < e.length; ++i) if (r >= e[i]) b = i + 1;
        return b;
    }
    function pollenLevel(band) {
        return [i18nc("@info pollen level", "None"), i18nc("@info pollen level", "Low"),
                i18nc("@info pollen level", "Moderate"), i18nc("@info pollen level", "High"),
                i18nc("@info pollen level", "Very high")][band];
    }
    function pollenName(type) {
        switch (type) {
        case "alder":   return i18nc("@item pollen type", "Alder");
        case "birch":   return i18nc("@item pollen type", "Birch");
        case "grass":   return i18nc("@item pollen type", "Grass");
        case "mugwort": return i18nc("@item pollen type", "Mugwort");
        case "olive":   return i18nc("@item pollen type", "Olive");
        case "ragweed": return i18nc("@item pollen type", "Ragweed");
        }
        return type;
    }
    // The day's types, the strongest first ({ type, mean, band }), those in the air at
    // all; null without data for the day (outside Europe, past the forecast's days).
    function pollenAt(s) {
        var t = s && s.time ? s.time : (currentHourSample ? currentHourSample.time : "");
        var day = t ? pollenByDay[t.substring(0, 10)] : null;
        if (!day || !Object.keys(day).length) return null;
        var list = [];
        for (var type in day) {
            var b = pollenBand(type, day[type]);
            // within a band, the one further into it (by its edges) first
            var e = _pollenEdges[type], lo = b > 0 ? e[b - 1] : 0, hi = b < e.length && isFinite(e[b]) ? e[b] : lo * 2 || 1;
            list.push({ type: type, mean: day[type], band: b, into: (day[type] - lo) / Math.max(1, hi - lo) });
        }
        list.sort(function (x, y) { return y.band - x.band || y.into - x.into; });
        return list.filter(function (x) { return x.band > 0; });
    }
    // The air quality index alone, in its band's colour when `colored`: "48" (the panel,
    // the hourly cards).
    function airNumber(a, colored) {
        var v = airIndex(a);
        if (isNaN(v)) return "";
        var s = "" + Math.round(v);
        return colored === true ? _tint(s, aqiColors[aqiBand(v)], true) : s;
    }
    // The day's strongest pollen level alone, in its colour when `colored`: "High" (the
    // panel, the hourly cards); "" with none in the air or no data, `none` given: "None".
    function pollenLevelText(list, colored, none) {
        if (!list) return "";
        if (!list.length) return none ? pollenLevel(0) : "";
        var lvl = pollenLevel(list[0].band);
        return colored === true ? _tint(lvl, pollenColors[list[0].band], true) : lvl;
    }
    // "Birch (High)", "+1" for each other type in the air; the type in its level's colour
    // when `colored`. "None" with no pollen in the air.
    function pollenText(list, colored) {
        if (!list) return "";
        if (!list.length) return pollenLevel(0);
        var top = list[0], name = pollenName(top.type);
        return (colored === true ? _tint(name, pollenColors[top.band], true) : name)
             + " (" + pollenLevel(top.band) + ")" + (list.length > 1 ? " +" + (list.length - 1) : "");
    }
    function pollenDetail(s) {
        var list = pollenAt(s);
        if (!list) return "";
        var rows = "";
        list.forEach(function (x) {
            rows += "<tr><td>" + pollenName(x.type) + "</td><td align=\"right\">&nbsp;&nbsp;"
                  + i18nc("pollen grains in a cubic metre of air", "%1 /m³", "" + Math.round(x.mean)) + "</td><td>&nbsp;&nbsp;"
                  + _tint(pollenLevel(x.band), pollenColors[x.band], true) + "</td></tr>";
        });
        return "<b>" + i18n("Pollen, the day's mean") + "</b>"
             + (rows ? "<table cellspacing=\"0\" cellpadding=\"1\">" + rows + "</table>" : "<br>" + i18n("No pollen in the air") + "<br>")
             + "<small>" + i18n("Copernicus Atmosphere Monitoring Service, via Open-Meteo") + "</small>";
    }

    // Visibility: how far one sees, in five bands — very poor under 1 km (fog, or heavy
    // snow or rain), poor under 4, moderate under 10, good under 20, excellent beyond —
    // in kilometres, or miles where the locale isn't metric (as the wind's mph), unless
    // chosen (General → Visibility unit).
    readonly property bool visibilityMiles: {
        var u = Plasmoid.configuration.visibilityUnit || "auto";
        return u === "mi" || (u === "auto" && localeMeasurement !== Locale.MetricSystem);
    }
    readonly property var visibilityColors: ["#e53935", "#ef6c00", "#a89200", "#43a047", "#1e88e5"]
    function visibilityBand(m) {
        var km = m / 1000;
        return km < 1 ? 0 : km < 4 ? 1 : km < 10 ? 2 : km < 20 ? 3 : 4;
    }
    function visibilityLevel(band) {
        return [i18nc("@info visibility level", "Very poor"), i18nc("@info visibility level", "Poor"),
                i18nc("@info visibility level", "Moderate"), i18nc("@info visibility level", "Good"),
                i18nc("@info visibility level", "Excellent")][band];
    }
    // "12 km (Good)", "0.4 km (Very poor)": a decimal under 10, the distance alone in its
    // band's colour when `colored`
    function visibilityText(m, colored) {
        if (isNaN(m)) return "";
        return visibilityDistance(m, colored) + " (" + visibilityLevel(visibilityBand(m)) + ")";
    }
    // the distance alone (the panel, the hourly cards)
    function visibilityDistance(m, colored) {
        if (isNaN(m)) return "";
        var d = visibilityMiles ? m / 1609.344 : m / 1000;
        d = d < 10 ? Math.round(d * 10) / 10 : Math.round(d);
        // (as a string: a number would take the locale's decimal comma, unlike the
        // widget's other values)
        var dist = visibilityMiles ? i18nc("a distance in miles", "%1 mi", "" + d)
                                   : i18nc("a distance in kilometres", "%1 km", "" + d);
        return colored === true ? _tint(dist, visibilityColors[visibilityBand(m)], true) : dist;
    }

    // ── Severe-weather alerts (KDE FOSS Public Alert Server, worldwide) ────
    readonly property bool showAlerts: Plasmoid.configuration.showAlerts
    property var weatherAlerts: []    // [{ id, sent, event, severity, urgency, headline, starts, ends, expires, description, instruction }]
    property int _alertGen: 0         // bumped per fetch; stale responses are dropped
    property var _alertCache: ({})    // alert id → parsed alert, or null when it is not one to show here
    property string _alertCacheKey: ""   // the point _alertCache was made for; a new point empties it
    function alertRank(sev) {
        return sev === "Extreme" ? 4 : sev === "Severe" ? 3
             : sev === "Moderate" ? 2 : sev === "Minor" ? 1 : 0;
    }
    // minimum severity to show (user-set in General settings): 1 Minor, 2 Moderate,
    // 3 Severe, 4 Extreme. Default 2 = Moderate+ (Minor/Unknown filtered). Applied
    // at DISPLAY time (see displayAlerts) so changing it re-filters instantly.
    readonly property int minAlertRank: Plasmoid.configuration.minAlertSeverity || 2
    function alertColor(sev) {
        return sev === "Extreme" ? "#d32f2f" : sev === "Severe" ? "#e53935"
             : sev === "Moderate" ? "#fb8c00" : "#fbc02d";   // Minor / Unknown → amber
    }
    // alerts at or above the user's minimum severity — the filtered view that
    // drives the banner + tooltip. weatherAlerts holds the FULL fetched set, so
    // changing minAlertRank re-filters live without waiting for the next fetch. The
    // most severe first, then by when they start (the server's list has no order).
    readonly property var displayAlerts: weatherAlerts.filter(function (a) { return root._alertShown(a); })
                                                      .sort(root._alertOrder)
    function _alertOrder(a, b) {
        function start(x) { return new Date(x.starts).getTime() || x.sent || 0; }
        return root.alertRank(b.severity) - root.alertRank(a.severity) || start(a) - start(b)
            || String(a.event).localeCompare(String(b.event));
    }
    function _alertShown(a) {
        if (alertRank(a.severity) < minAlertRank) return false;
        // CAP urgency "Past" = responsive action no longer required. GDACS never sets an
        // <expires>, so a finished cyclone would otherwise stay up for as long as the
        // server holds it.
        if (a.urgency === "Past") return false;
        // Drop alerts already past their CAP <expires> so a stale record from the
        // beta server (or one that lapses between the 15-min fetches) doesn't linger.
        // Filter on the REAL expires only (not the onset fallback `ends` uses), and
        // keep alerts with no/unparseable expiry — absent expiry means "still active".
        // On the minute's clock (_nowMs), so an alert goes the minute it expires rather
        // than at the next fetch.
        if (a.expires) {
            var exp = new Date(a.expires).getTime();
            if (!isNaN(exp) && exp < (_nowMs > 0 ? _nowMs : Date.now())) return false;
        }
        return true;
    }
    // drives the header banner: the most severe, the first in displayAlerts
    readonly property var topAlert: displayAlerts.length ? displayAlerts[0] : null
    // short text: "Heat Advisory until Fri 8:00 PM"
    function alertText(a) {
        if (!a) return "";
        var t = a.event;
        var until = alertEnds(a);
        if (until) t += " " + i18n("until %1", until);
        return t;
    }
    // when an alert ends, on the location's clock as the forecast's times are ("" if
    // it doesn't say): an alert for Los Angeles ends at its time there, not the viewer's
    function alertEnds(a) {
        var ms = a && a.ends ? new Date(a.ends).getTime() : NaN;
        return isNaN(ms) ? "" : locAt(ms).toLocaleString(Qt.locale(), use24Hour ? "ddd H:mm" : "ddd h:mm AP");
    }
    // NWS descriptions are hard-wrapped at ~65 cols; every wrap is a \n. Join those
    // continuation lines back into flowing text (the Label wraps it), but keep "*"/"-"
    // bullet lines on their own line. Other agencies' single-line text passes through.
    function _flowAlert(t) {
        var out = "", lines = t.replace(/\r/g, "").split("\n");
        for (var i = 0; i < lines.length; ++i) {
            var ln = lines[i].trim();
            if (!ln) continue;
            out += (out ? (/^[*\-]/.test(ln) ? "\n" : " ") : "") + ln;
        }
        return out;
    }
    // the areas an alert was issued for, as the hover box names them ("" without any)
    function alertAreas(a) {
        return a && a.areas && a.areas.length ? i18n("Issued for: %1", a.areas.join("; ")) : "";
    }
    // an alert's description and instruction, flowed: the body of its text in the hover
    // box, and what tells two alerts' texts apart there (NWS writes one text for all the
    // hazards of a zone: a Freeze Watch and a Frost Advisory can share it word for word)
    function alertBody(a) {
        if (!a) return "";
        var parts = [];
        if (a.description) parts.push(_flowAlert(a.description));
        if (a.instruction) parts.push(_flowAlert(a.instruction));
        return parts.join("\n\n");
    }

    // Weather Elements: up to 4 user-selected lines beside the temperature.
    // Each layout picks its own list (`headerMetrics` for the cards, the `simple*` one
    // for the graph); the font size and weight are shared (Appearance → Common).
    readonly property int headerInfoFontSize: Plasmoid.configuration.headerInfoFontSize || 14
    // Weight of the Weather Elements text: 400 Regular, 600 SemiBold (the default)
    // or 700 Bold. No fallback of our own: font matching settles on the NEAREST face
    // the family has, so a font without a SemiBold draws its Bold instead — which is
    // the order we want (SemiBold, else Bold).
    readonly property int headerInfoFontWeight: {
        var w = Plasmoid.configuration.headerInfoFontWeight;
        return (w === 400 || w === 600 || w === 700) ? w : 600;
    }
    // Simple-layout graph hour-axis label font (the "6 PM 7 PM …" row)
    readonly property int simpleHourFontSize: Plasmoid.configuration.simpleHourFontSize || 13
    // Clock format (General → Clock format): 0 follows the system default, 1 is
    // 12-hour, 2 is 24-hour. The system default is the locale's own time format —
    // LC_TIME, which Plasma's Region & Language sets — and it is 12-hour where that
    // format carries an AM/PM marker ("h:mm AP" in en_US, "HH:mm" in en_GB). Never
    // chosen (-1), the system's (start-up stores a choice, see Component.onCompleted).
    readonly property int clockFormat: Math.max(0, Math.min(2, Plasmoid.configuration.clockFormat ?? 0))
    // quoted text in a format is literal, so an "a" in it is no AM/PM marker
    readonly property bool localeUses12Hour:
        /[aA]/.test(Qt.locale().timeFormat(Locale.ShortFormat).replace(/'[^']*'/g, ""))
    readonly property bool use24Hour: clockFormat === 2 || (clockFormat === 0 && !localeUses12Hour)
    // Simple-layout graph per-point temperature label font (the "41° 40° …");
    // decoupled from the Detailed cards' hourlyTempFontSize.
    readonly property int simpleGraphTempFontSize: Plasmoid.configuration.simpleGraphTempFontSize || 16
    readonly property int simpleDayMarkerFontSize: Plasmoid.configuration.simpleDayMarkerFontSize || 12
    // the graph's precipitation labels (Appearance → Graph → Precipitation font)
    readonly property int simplePrecipFontSize: Plasmoid.configuration.simplePrecipFontSize || 13
    // the day buttons (DayPills) of the Detailed view and the Weather graph
    readonly property int dayPillFontSize: Plasmoid.configuration.dayPillFontSize || 16
    // Each a list of lines: the element a line shows, then its fallbacks (elementlines.js).
    function _olderSetting(name) { return Plasmoid.configuration[name]; }
    readonly property var headerMetrics: ElementLines.parse(
        Plasmoid.configuration.headerElements, ElementLines.olderHeader(_olderSetting), ElementLines.header)
    readonly property var simpleHeaderMetrics: ElementLines.parse(
        Plasmoid.configuration.simpleHeaderElements, ElementLines.olderSimpleHeader(_olderSetting), ElementLines.header)
    // The element a header line shows for the day and hour metricParts reads: the first in
    // it with something to show, by the hourly cards' terms (see _nothingToShow). Where
    // none has, the last with a reading at all, so a dry day's "0 mm" still shows.
    function headerLineElement(line, dayIdx, hourSample) {
        if (line.length < 2) return line.length ? line[0] : "";
        var last = line[0];
        for (var i = 0; i < line.length; ++i) {
            if (!metricParts(line[i], dayIdx, hourSample, false).length) continue;
            if (!_nothingToShow(line[i], dayIdx, hourSample)) return line[i];
            last = line[i];
        }
        return last;
    }
    // Whether a header element's reading is as good as none, for its line's fallbacks: no
    // precipitation or snowfall and no real chance of it (none within a day for the next
    // one), a clear sky, no sunshine or radiation, no pollen — where an hourly card's readout gives way too.
    function _nothingToShow(id, dayIdx, hourSample) {
        var day = (dayIdx !== undefined && dayIdx >= 0 && dayIdx < dailyData.length) ? dailyData[dayIdx] : null;
        switch (id) {
        case "precipRate": return !precipPrints(_at(hourSample, "precipAmt", precipRate))
                                  && !(_hourChance(hourSample) > precipDisplayFloor);
        case "precipSum":  return !precipPrints(day ? day.precipSum : precipSumToday);
        case "snowSum":    return !snowLabelled(day ? day.snowSum : snowSumToday);
        case "cloud":      return !(_at(hourSample, "cloud", cloudCover) >= 10);
        case "sunshine":   return !((day ? day.sunshineSec : sunshineToday) >= 60);
        case "solar":      return !(Math.round(_at(hourSample, "solar", solarRad)) > 0);
        case "pollen":     return !(pollenAt(hourSample) || []).length;
        case "precipTiming": {
            var pt = precipTiming(hourSample);
            return !pt || pt.kind === "";
        }
        }
        return false;
    }
    // The configurable readouts at the bottom of each hourly card, the lines alike: on an
    // hour a line's first element has no value for, the first fallback with one takes its
    // place (e.g. snow → precip chance → wind on a dry hour). See hourlyReadout(). The
    // cards are as tall as their lines need (FullView's hourCardH), and at least as wide
    // (its readoutWidth).
    readonly property var hourlyMetrics: ElementLines.parse(
        Plasmoid.configuration.hourlyElements, ElementLines.olderHourly(_olderSetting), ElementLines.hourly)
    // Resolve a readout line for hour `m` to { id, val }: the first element in it with a
    // value. `id` is the one that actually produced the text (so the card picks the right
    // icon/glyph); `val` is "" when nothing in the line has anything to show.
    function hourlyReadout(line, m) {
        for (var i = 0; i < line.length; ++i) {
            var v = hourlyMetricValue(line[i], m);
            if (v.length > 0) return { id: line[i], val: v };
            // An hour whose icon shows snow, but whose snowfall gives no figure (a trace in
            // a wetter hour, see snowLabelled): its amount stands in, as in the graph's
            // labels — unless another line of the card is there for the amount.
            if (line[i] === "snow" && _showsSnow(m)
                    && !hourlyMetrics.some(function (l) { return l[0] === "precipAmt"; })) {
                var amt = precipAmtStr(m.precipAmt);
                if (amt.length > 0) return { id: "precipAmt", val: amt };
            }
        }
        return { id: line[0] || "", val: "" };
    }
    // whether an hour's icon shows snow
    function _showsSnow(m) {
        if (!m) return false;
        var c = precipAwareCode(m.code, m.precip, m.precipAmt, m.snow, m.temp);
        return (c >= 71 && c <= 77) || c === 85 || c === 86;
    }
    // Per-hour card metric (id) → display value for the hour sample `m`. Returns
    // "" to hide the row. Mirrors the header metric ids but reads PER-HOUR fields.
    function hourlyMetricValue(id, m) {
        if (!m) return "";
        switch (id) {
        case "wind":      return isNaN(m.wind) ? "" : windLabel(m.wind);
        // "Wind + gust" as the header prints it, "11.2 km/h (G24)"; the plain speed when
        // no gust rounds higher than it (a steady-wind hour).
        case "windGust":  return isNaN(m.wind) ? "" : _windGustLabel(m.wind, m.gust);
        // At/under precipDisplayFloor counts as nothing-to-show on dry-coded hours
        // so a fallback can take over. But on actual precip-coded hours (WMO 51+)
        // always show the chance — suppressing it while the card shows a rain icon
        // is more confusing than a low number.
        case "precip": {
            if (isNaN(m.precip)) return "";
            var isPrecipCode = m.code >= 51;   // WMO 51-99: precipitation of every kind
            return (m.precip <= precipDisplayFloor && !isPrecipCode) ? "" : (Math.round(m.precip) + "%");
        }
        case "precipAmt":
            // precipAmtStr renders every real amount as a number (traces at extra
            // precision). A true-zero hour has no number to show, so it blanks and the
            // slot's fallback (if any) takes over.
            return precipAmtStr(m.precipAmt);
        // the graph's snow label ("" where it has none, see hourlyReadout)
        case "snow":      return snowfallStr(m.snow, true, m.precipAmt);
        case "humidity":  return isNaN(m.humidity) ? "" : (Math.round(m.humidity) + "%");
        case "uv":        return isNaN(m.uv) ? "" : uvIndexText(m.uv, false, false);
        case "feelsLike": return isNaN(m.feels) ? "" : tempStr(m.feels);
        case "dewPoint":  return isNaN(m.dew) ? "" : tempStr(m.dew);
        case "cloud":     return (isNaN(m.cloud) || m.cloud < 10) ? "" : (Math.round(m.cloud) + "%");
        case "pressure": { var pa = _displayPressure(m); return isNaN(pa) ? "" : pressureStr(pa); }
        // the air: the index alone, its icon naming it as the UV index's does; the
        // distance; and the day's pollen level — none in the air leaves the slot to its
        // fallback
        case "airQuality": return airNumber(_airAt(m), false);
        case "visibility": return visibilityDistance(_visAt(m), false);
        case "pollen":     return pollenLevelText(pollenAt(m), false, false);
        case "solar":      return (isNaN(m.solar) || Math.round(m.solar) <= 0) ? "" : solarStr(m.solar);
        }
        return "";   // "none" / unknown
    }
    // An hourly card's readout `val` (hourlyMetricValue's for `id` and the hour `m`) in
    // its weather colour, as the Weather Elements colour theirs, as styled text
    // (Appearance → Daily forecast → Weather elements style → Use weather-specific color). A
    // chance of 0% stays in the text colour; readings without a colour stay as they are.
    function hourlyValueTinted(id, m, val) {
        if (!val || !m) return val;
        switch (id) {
        case "precip":    return _tint(val, precipColor, Math.round(m.precip) > 0);
        case "precipAmt":                                    // only an amount above zero prints
        case "snow":      return _tint(val, precipColor, true);
        case "humidity":  return _tint(val, humidityColor(m.humidity), true);
        case "uv":        return uvIndexText(m.uv, true, false);
        case "airQuality": return airNumber(_airAt(m), true);
        case "visibility": return visibilityDistance(_visAt(m), true);
        case "pollen":     return pollenLevelText(pollenAt(m), true, false);
        case "feelsLike": return _tint(val, feelsColor(m.feels), true);
        case "dewPoint":  return _tint(val, dewColor(m.dew), true);
        case "solar":     return _tint(val, solarColor(m.solar), Math.round(m.solar) > 0);
        }
        return val;
    }
    // The icon before an hourly card's readout (see readingIcon): "" for none — the wind
    // has its direction arrow after it, or its gust, and "none"/unknown get nothing.
    function hourlyMetricIcon(id, m) {
        switch (id) {
        case "cloud":     return "cloudy";
        case "pressure":  return "barometer";
        case "precip":    return "umbrella";    // the chance (the amount is a raindrop)
        case "precipAmt": return "raindrop";
        case "snow":      return "snowflake";
        case "humidity":  return "humidity";
        case "uv":        return "uv-index";
        case "feelsLike": return "feels-like";
        case "dewPoint":  return "thermometer-raindrop";
        case "airQuality": return "air-quality";
        case "visibility": return "fog";
        case "pollen":    return "wind-dust";
        case "solar":     return "solar";
        }
        return "";
    }
    // Air pressure → "1013 hPa" / "29.92 inHg" / "760 mmHg". Both providers publish it at sea level
    // in hPa (the contract's unit), converted here like precipitation and snowfall are —
    // nothing plots pressure, so the model keeps the contract's unit throughout.
    // hPa is rounded whole: a tenth is below what a forecast can mean, and the extra
    // digit only makes the readout harder to scan. inHg keeps the two decimals it is
    // always quoted with (a whole inHg would be a 34 hPa step); mmHg is whole, as it is
    // quoted (a millimetre of mercury is 1.33 hPa).
    function pressureStr(hPa) {
        if (isNaN(hPa)) return "";
        if (pressureUnitApi === "inHg") return i18n("%1 inHg", (hPa * 0.02952998).toFixed(2));
        if (pressureUnitApi === "mmHg") return i18n("%1 mmHg", Math.round(hPa * 0.75006158));
        return i18n("%1 hPa", Math.round(hPa));
    }
    // A change of pressure, signed, in the unit and its translation pressureStr uses.
    function _pressureDeltaStr(deltaHpa) {
        var sign = deltaHpa > 0.04 ? "+" : deltaHpa < -0.04 ? "\u2212" : "";
        var abs = Math.abs(deltaHpa);
        if (pressureUnitApi === "inHg") return i18n("%1 inHg", sign + (abs * 0.02952998).toFixed(2));
        if (pressureUnitApi === "mmHg") return i18n("%1 mmHg", sign + (Math.round(abs * 0.75006158 * 10) / 10).toFixed(1));
        return i18n("%1 hPa", sign + (Math.round(abs * 10) / 10).toFixed(1));
    }
    // Active pressure reading (hPa) for display & trend: surface pressure when chosen
    // and available, otherwise sea-level pressure. PressureGauge in Details always uses
    // sea-level pressure directly so high-elevation cities don't pin the dial.
    function _displayPressure(hourSample) {
        if (pressureSurface) {
            var sp = _at(hourSample, "surfacePressure", surfacePressure);
            if (!isNaN(sp)) return sp;
        }
        return _at(hourSample, "pressure", pressure);
    }
    // The forecast's pressures by wall time, in time order: worked out once per
    // forecast for pressureTrend, which every Details, header and panel reading of
    // the pressure asks, and the measuring passes for each hour.
    readonly property var _pressureSeries: {
        var out = [], list = allHourly || [], surf = pressureSurface;
        for (var i = 0; i < list.length; ++i) {
            var t = Grid.wallMs(list[i].time);
            var pv = (surf && list[i].surfacePressure !== undefined && !isNaN(list[i].surfacePressure))
                   ? list[i].surfacePressure : list[i].pressure;
            if (!isNaN(t) && !isNaN(pv)) out.push({ t: t, p: pv });
        }
        out.sort(function (a, b) { return a.t - b.t; });
        return out;
    }
    // The pressure nearest wall time `target` that lies between `from` and `to`, as
    // { p, t }, or null: one of the two around `target` (a binary search), as any
    // farther one is farther from it, and outside the window if they are.
    function _pressureNear(target, from, to) {
        var list = _pressureSeries, lo = 0, hi = list.length;
        while (lo < hi) {
            var mid = (lo + hi) >> 1;
            if (list[mid].t < target) lo = mid + 1; else hi = mid;
        }
        var best = null;
        for (var i = lo - 1; i <= lo; ++i) {
            if (i < 0 || i >= list.length || list[i].t < from || list[i].t > to) continue;
            if (!best || Math.abs(list[i].t - target) < Math.abs(best.t - target)) best = list[i];
        }
        return best;
    }
    // 3-hour barometric tendency (normalized to a 3h rate so MET Norway's 6-hour
    // blocks work too). Prefers the past 3h; at the start of the series where no
    // earlier hour exists, falls back to the next 3h (isForecast).
    function pressureTrend(hourSample) {
        var ref = hourSample || currentHourSample;
        var pNow = _displayPressure(hourSample);
        if (!ref || !ref.time || isNaN(pNow) || _pressureSeries.length < 2) return null;
        var tNow = Grid.wallMs(ref.time);
        if (isNaN(tNow)) return null;
        var H = 3600000;
        var back = _pressureNear(tNow - 3 * H, tNow - 6.5 * H, tNow - 1.5 * H);
        var fwd = back ? null : _pressureNear(tNow + 3 * H, tNow + 1.5 * H, tNow + 6.5 * H);
        var bestBack = back ? { p: back.p, hrs: (tNow - back.t) / H } : null;
        var bestFwd = fwd ? { p: fwd.p, hrs: (fwd.t - tNow) / H } : null;
        var delta, isForecast = false;
        if (bestBack) {
            delta = (pNow - bestBack.p) * (3 / bestBack.hrs);
        } else if (bestFwd) {
            delta = (bestFwd.p - pNow) * (3 / bestFwd.hrs);
            isForecast = true;
        } else {
            return null;
        }
        if (delta >= 3.0)
            return { kind: "risingFast",  arrow: "\u2197", color: "#43a047", delta: delta, isForecast: isForecast,
                     label: i18nc("@info barometric pressure tendency", "Rising rapidly") };
        if (delta >= 1.0)
            return { kind: "rising",      arrow: "\u2197", color: "#43a047", delta: delta, isForecast: isForecast,
                     label: i18nc("@info barometric pressure tendency", "Rising") };
        if (delta <= -3.0)
            return { kind: "fallingFast", arrow: "\u2198", color: "#e53935", delta: delta, isForecast: isForecast,
                     label: i18nc("@info barometric pressure tendency", "Falling rapidly") };
        if (delta <= -1.0)
            return { kind: "falling",     arrow: "\u2198", color: "#ef6c00", delta: delta, isForecast: isForecast,
                     label: i18nc("@info barometric pressure tendency", "Falling") };
        return { kind: "steady", arrow: "\u2192", color: "", delta: delta, isForecast: isForecast,
                 label: i18nc("@info barometric pressure tendency", "Steady") };
    }
    // `base`: the surface's text colour, for the dimmed steady arrow (see _dim)
    function pressureWithTrend(hPa, hourSample, colored, base) {
        var s = pressureStr(hPa);
        if (!s) return "";
        var tr = pressureTrend(hourSample);
        if (!tr) return s;
        var arrow = (colored === true && tr.color) ? _tint(tr.arrow, tr.color, true)
                  : (tr.kind === "steady" ? _dim(tr.arrow, base) : tr.arrow);
        return s + "&#160;" + arrow;
    }

    // ── Sunshine duration & Solar radiation ───────────────────────────────
    function _durationHM(sec) {
        var mins = Math.max(0, Math.round(sec / 60)), h = Math.floor(mins / 60), m = mins % 60;
        if (h > 0 && m > 0) return i18nc("a duration: hours and minutes", "%1h %2m", h, m);
        if (h > 0)          return i18nc("a duration: hours", "%1h", h);
        return i18nc("a duration: minutes", "%1m", m);
    }
    function sunshineStr(sec) { return isNaN(sec) ? "" : _durationHM(sec); }
    function sunshineColor(sec, day) {
        if (isNaN(sec) || sec < 60) return viewTextColor;
        var poss = 10 * 3600;
        if (day && day.sunrise && day.sunset) {
            var span = (new Date(day.sunset).getTime() - new Date(day.sunrise).getTime()) / 1000;
            if (span > 0) poss = span;
        }
        var frac = sec / poss;
        return frac < 0.35 ? "#b8893a" : frac < 0.70 ? "#c99210" : "#e09800";
    }
    function sunshineText(sec, day, colored) {
        if (isNaN(sec)) return "";
        var s = sunshineStr(sec);
        return (colored === true && sec >= 60) ? _tint(s, sunshineColor(sec, day), true) : s;
    }
    function solarStr(wm2) {
        return isNaN(wm2) ? "" : i18nc("solar irradiance in watts per square metre", "%1 W/m²", Math.round(Math.max(0, wm2)));
    }
    function solarBand(wm2) {
        var r = Math.round(Math.max(0, wm2));
        return r <= 0 ? 0 : r < 200 ? 1 : r < 500 ? 2 : r < 800 ? 3 : 4;
    }
    readonly property var _solarColors: [viewTextColor, "#b8893a", "#c99210", "#ef6c00", "#e53935"]
    function solarColor(wm2) {
        return isNaN(wm2) ? viewTextColor : _solarColors[solarBand(wm2)];
    }
    function solarLevel(wm2) {
        return [i18nc("@info solar irradiance level", "None"),
                i18nc("@info solar irradiance level", "Low"),
                i18nc("@info solar irradiance level", "Moderate"),
                i18nc("@info solar irradiance level", "High"),
                i18nc("@info solar irradiance level", "Intense")][solarBand(wm2)];
    }
    function solarText(wm2, colored) {
        if (isNaN(wm2)) return "";
        var r = Math.round(Math.max(0, wm2)), s = solarStr(r);
        return (colored === true && r > 0) ? _tint(s, solarColor(r), true) : s;
    }

    // ── Detailed view hover tooltips ──────────────────────────────────────
    function metricHasDetail(id) {
        return id === "airQuality" || id === "pollen" || id === "pressure"
            || id === "cloud" || id === "uv" || id === "wind"
            || id === "sunshine" || id === "solar"
            || id === "snowSum";
    }
    // Cheap presence check mirroring metricDetail() without formatting HTML tables,
    // parsing RichText, or scanning allHourly unless the hour itself has no value.
    // Drives DetailedElement's InfoCue and hover handler so tooltip HTML is only
    // built when an element is actually hovered or tapped.
    function metricHasDetailAt(id, dayIdx, hourSample) {
        switch (id) {
        case "airQuality": return !isNaN(airIndex(_airAt(hourSample)));
        case "pollen": {
            var pt = hourSample && hourSample.time ? hourSample.time
                   : (currentHourSample ? currentHourSample.time : "");
            var pday = pt ? pollenByDay[pt.substring(0, 10)] : null;
            return !!pday && Object.keys(pday).length > 0;
        }
        case "pressure":   return !isNaN(_at(hourSample, "pressure", pressure))
                               || !isNaN(_at(hourSample, "surfacePressure", surfacePressure));
        case "cloud": {
            var ch = hourSample || currentHourSample;
            return !!ch && (!isNaN(ch.cloudLow) || !isNaN(ch.cloudMid) || !isNaN(ch.cloudHigh) || !isNaN(ch.fog));
        }
        case "uv": {
            if (!isNaN(_at(hourSample, "uv", uvIndex))) return true;
            var udate = _dayDate(dayIdx, hourSample);
            if (udate && allHourly) {
                for (var ui = 0; ui < allHourly.length; ++ui) {
                    var uh = allHourly[ui];
                    if (uh.date !== udate) continue;
                    if (uh.uvHours && uh.uvHours.length > 1) {
                        for (var uk = 0; uk < uh.uvHours.length; ++uk) if (!isNaN(uh.uvHours[uk])) return true;
                    } else if (!isNaN(uh.uv)) return true;
                }
            }
            return false;
        }
        case "wind": return !isNaN(_at(hourSample, "wind", windSpeed));
        case "sunshine": {
            var sday = (dayIdx !== undefined && dayIdx >= 0 && dayIdx < dailyData.length)
                     ? dailyData[dayIdx] : (dailyData.length ? dailyData[0] : null);
            return !isNaN(sday ? sday.sunshineSec : sunshineToday);
        }
        case "solar": {
            if (!isNaN(_at(hourSample, "solar", solarRad))) return true;
            var rdate = _dayDate(dayIdx, hourSample);
            if (rdate && allHourly) {
                for (var ri = 0; ri < allHourly.length; ++ri) {
                    if (allHourly[ri].date === rdate && !isNaN(allHourly[ri].solar)) return true;
                }
            }
            return false;
        }
        case "snowSum": {
            var nh = hourSample || currentHourSample;
            if (nh && nh.snowDepth !== undefined && nh.snowDepth !== null && !isNaN(nh.snowDepth)) return true;
            var hrSnow = nh && nh.snow !== undefined && nh.snow !== null ? nh.snow : NaN;
            var hrAmt = nh && nh.precipAmt !== undefined && nh.precipAmt !== null ? nh.precipAmt : NaN;
            if (!isNaN(hrSnow) && snowLabelled(hrSnow, hrAmt)) return true;
            if (providerId === "metno") return false;
            var ndate = _dayDate(dayIdx, hourSample);
            if (ndate && allHourly) {
                for (var ni = 0; ni < allHourly.length; ++ni) {
                    var ns = allHourly[ni];
                    if (ns.date === ndate && ns.snowDepth !== undefined && ns.snowDepth !== null && !isNaN(ns.snowDepth))
                        return true;
                }
            }
            return false;
        }
        }
        return false;
    }
    function metricDetail(id, dayIdx, hourSample) {
        switch (id) {
        case "airQuality": return airDetail(hourSample);
        case "pollen":     return pollenDetail(hourSample);
        case "pressure":   return pressureDetail(hourSample);
        case "cloud":      return cloudDetail(hourSample);
        case "uv":         return uvDetail(hourSample, dayIdx);
        case "wind":       return windDetail(hourSample);
        case "sunshine":   return sunshineDetail(dayIdx, hourSample);
        case "solar":      return solarDetail(hourSample, dayIdx);
        case "snowSum":    return snowDetail(dayIdx, hourSample);
        }
        return "";
    }
    // Snow depth on the ground (metres from provider) → cm or inches, following precipUnit.
    function snowDepthStr(metres) {
        if (isNaN(metres)) return "";
        var m = Math.max(0, metres);
        if (precipImperial) {
            var inch = m * 39.3700787;
            if (inch < 0.05) return i18nc("snow depth in inches", "%1 in", "0");
            var ri = inch < 10 ? ("" + (Math.round(inch * 10) / 10)) : ("" + Math.round(inch));
            return i18nc("snow depth in inches", "%1 in", ri);
        }
        var cm = m * 100;
        if (cm < 0.1) return i18nc("snow depth in centimetres", "%1 cm", "0");
        var rc = cm < 1 ? (Math.round(cm * 10) / 10).toFixed(1) : ("" + Math.round(cm));
        return i18nc("snow depth in centimetres", "%1 cm", rc);
    }
    function _snowDepthText(metres, colored) {
        if (isNaN(metres)) return "";
        return _tint(snowDepthStr(metres), precipColor, colored === true && metres >= 0.001);
    }
    // The snowfall element's tooltip: the snow depth at the hour and the day's
    // deepest (Open-Meteo forecasts depth; met.no doesn't), and the hour's own
    // snowfall, for both providers.
    function snowDetail(dayIdx, hourSample) {
        var h = hourSample || currentHourSample;
        var depth = h && h.snowDepth !== undefined && h.snowDepth !== null ? h.snowDepth : NaN;
        var date = _dayDate(dayIdx, hourSample);
        var maxDepth = NaN, maxIso = "";
        if (date && allHourly) {
            for (var i = 0; i < allHourly.length; ++i) {
                var s = allHourly[i];
                if (s.date !== date || s.snowDepth === undefined || s.snowDepth === null || isNaN(s.snowDepth)) continue;
                if (isNaN(maxDepth) || s.snowDepth > maxDepth) { maxDepth = s.snowDepth; maxIso = s.time; }
            }
        }
        var whenWord = (dayIdx !== undefined && dayIdx > 0) ? dayName(dayIdx) : i18n("Today");
        var showPeak = !isNaN(maxDepth) && (isNaN(depth) || snowDepthStr(maxDepth) !== snowDepthStr(depth));
        var col3 = showPeak && maxIso ? "<td></td>" : "";
        var rows = "";
        if (!isNaN(depth)) {
            rows += "<tr><td>" + i18n("Snow depth") + "</td><td align=\"right\">&nbsp;&nbsp;"
                  + _snowDepthText(depth, true) + "</td>" + col3 + "</tr>";
        }
        if (showPeak) {
            rows += "<tr><td>" + i18n("Day's peak") + "</td><td align=\"right\">&nbsp;&nbsp;"
                  + _snowDepthText(maxDepth, true) + "</td>"
                  + (maxIso ? "<td>&nbsp;&nbsp;" + i18nc("at a clock time", "at %1", formatHour(maxIso)) + "</td>" : "") + "</tr>";
        }
        var hrSnow = h && h.snow !== undefined && h.snow !== null ? h.snow : NaN;
        var hrAmt = h && h.precipAmt !== undefined && h.precipAmt !== null ? h.precipAmt : NaN;
        if (!isNaN(hrSnow) && snowLabelled(hrSnow, hrAmt)) {
            rows += "<tr><td>" + (isCurrentSample(hourSample) ? i18n("Current") : i18n("This hour"))
                  + "</td><td align=\"right\">&nbsp;&nbsp;" + _snowAmount(hrSnow, true, hrAmt) + "</td>" + col3 + "</tr>";
        }
        // nothing to show: no depth (met.no forecasts none) and no snow this hour
        if (!rows) return "";
        return "<b>" + i18n("Snowfall (%1)", whenWord) + "</b><table cellspacing=\"0\" cellpadding=\"1\">"
             + rows + "</table>";
    }
    function _elevationNote(metres) {
        if (isNaN(metres)) return "";
        if (visibilityMiles) return i18nc("elevation above sea level in feet", "at %1 ft", Math.round(metres * 3.28084));
        return i18nc("elevation above sea level in metres", "at %1 m", Math.round(metres));
    }
    function pressureDetail(hourSample) {
        var paMsl = _at(hourSample, "pressure", pressure);
        var paSurf = _at(hourSample, "surfacePressure", surfacePressure);
        if (isNaN(paMsl) && isNaN(paSurf)) return "";
        var mslRow = "";
        if (!isNaN(paMsl)) {
            var diff = paMsl - 1013.25;
            var normNote = Math.abs(diff) < 1.0
                ? i18nc("@info barometric pressure relative to standard atmosphere", "Normal")
                : i18nc("@info barometric pressure deviation from standard", "%1 vs. standard", _pressureDeltaStr(diff));
            mslRow = "<tr><td>" + i18n("Sea-level") + "</td><td align=\"right\">&nbsp;&nbsp;" + pressureStr(paMsl)
                   + "</td><td>&nbsp;&nbsp;" + normNote + "</td></tr>";
        }
        var surfRow = "";
        if (!isNaN(paSurf)) {
            var elevNote = _elevationNote(locationElevation);
            surfRow = "<tr><td>" + i18n("Surface") + "</td><td align=\"right\">&nbsp;&nbsp;" + pressureStr(paSurf)
                    + "</td><td>" + (elevNote ? "&nbsp;&nbsp;" + elevNote : "") + "</td></tr>";
        }
        // Put the chosen reference first so row 1 explains the primary reading.
        var rows = pressureSurface ? (surfRow + mslRow) : (mslRow + surfRow);
        var tr = pressureTrend(hourSample);
        if (tr) {
            var tLabel = tr.isForecast ? i18n("Next 3h") : i18n("3h trend");
            var tVal = tr.arrow + " " + tr.label;
            var tCol = tr.color ? _tint(tVal, tr.color, true) : tVal;
            rows += "<tr><td>" + tLabel + "</td><td align=\"right\">&nbsp;&nbsp;" + _pressureDeltaStr(tr.delta)
                  + "</td><td>&nbsp;&nbsp;" + tCol + "</td></tr>";
        }
        var foot = (providerId === "metno" && !isNaN(paSurf) && locationElevation !== 0)
            ? "<small>" + i18n("Surface pressure estimated from sea-level pressure and elevation") + "</small>" : "";
        return "<b>" + i18n("Barometric pressure") + "</b><table cellspacing=\"0\" cellpadding=\"1\">" + rows + "</table>" + foot;
    }
    // HTML-escape plain/translated strings interpolated into RichText tooltips so
    // characters like "<" in "Low (< 2 km)" aren't parsed as HTML tags.
    function _escHtml(s) {
        return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }
    // The heights (km) the providers part their cloud layers at: MET Norway's low
    // clouds are below 2000 m above the ground, its medium 2000–5000 m and its high
    // above 5000 m (docs.api.met.no/doc/locationforecast/datamodel); Open-Meteo's low
    // clouds and fog reach 3 km, its mid 3–8 km and its high are above 8 km
    // (open-meteo.com/en/docs).
    readonly property var cloudLayerKm: providerId === "metno" ? [2, 5] : [3, 8]
    function cloudDetail(hourSample) {
        var h = hourSample || currentHourSample;
        if (!h) return "";
        var low = h.cloudLow, mid = h.cloudMid, high = h.cloudHigh, fog = h.fog;
        if (isNaN(low) && isNaN(mid) && isNaN(high) && isNaN(fog)) return "";
        var total = _at(hourSample, "cloud", cloudCover), rows = "";
        if (!isNaN(total))
            rows += "<tr><td>" + _escHtml(i18n("Total")) + "</td><td align=\"right\">&nbsp;&nbsp;" + Math.round(total) + "%</td></tr>";
        if (!isNaN(low))
            rows += "<tr><td>" + _escHtml(i18nc("@label low clouds, below a height in kilometres", "Low (< %1 km)", cloudLayerKm[0])) + "</td><td align=\"right\">&nbsp;&nbsp;" + Math.round(low) + "%</td></tr>";
        if (!isNaN(mid))
            rows += "<tr><td>" + _escHtml(i18nc("@label mid-level clouds, between two heights in kilometres", "Mid (%1–%2 km)", cloudLayerKm[0], cloudLayerKm[1])) + "</td><td align=\"right\">&nbsp;&nbsp;" + Math.round(mid) + "%</td></tr>";
        if (!isNaN(high))
            rows += "<tr><td>" + _escHtml(i18nc("@label high clouds, above a height in kilometres", "High (> %1 km)", cloudLayerKm[1])) + "</td><td align=\"right\">&nbsp;&nbsp;" + Math.round(high) + "%</td></tr>";
        if (!isNaN(fog))
            rows += "<tr><td>" + _escHtml(i18n("Fog")) + "</td><td align=\"right\">&nbsp;&nbsp;" + Math.round(fog) + "%</td></tr>";
        return "<b>" + _escHtml(i18n("Cloud layers")) + "</b><table cellspacing=\"0\" cellpadding=\"1\">" + rows + "</table>";
    }
    function _dayDate(dayIdx, hourSample) {
        if (dayIdx !== undefined && dayIdx >= 0 && dayIdx < dailyData.length) return dailyData[dayIdx].date;
        var h = hourSample || currentHourSample;
        return h ? h.date : "";
    }
    function uvDetail(hourSample, dayIdx) {
        var uv = _at(hourSample, "uv", uvIndex);
        var date = _dayDate(dayIdx, hourSample);
        var peak = NaN, peakIso = "", protStart = "", protEnd = "";
        if (date && allHourly) {
            for (var i = 0; i < allHourly.length; ++i) {
                var h = allHourly[i];
                if (h.date !== date) continue;
                var t0 = Grid.wallMs(h.time);
                if (h.uvHours && h.uvHours.length > 1) {
                    for (var k = 0; k < h.uvHours.length; ++k) {
                        var sub = h.uvHours[k];
                        if (isNaN(sub)) continue;
                        var subIso = Grid.wallIso(t0 + k * 3600000);
                        if (isNaN(peak) || sub > peak) { peak = sub; peakIso = subIso; }
                        if (sub >= 3) {
                            if (!protStart) protStart = subIso;
                            protEnd = Grid.wallIso(t0 + (k + 1) * 3600000);
                        }
                    }
                } else if (!isNaN(h.uv)) {
                    var sp = h.spanHours > 0 ? h.spanHours : 1;
                    if (isNaN(peak) || h.uv > peak) { peak = h.uv; peakIso = h.time; }
                    if (h.uv >= 3) {
                        if (!protStart) protStart = h.time;
                        protEnd = Grid.wallIso(t0 + sp * 3600000);
                    }
                }
            }
        }
        if (isNaN(uv) && isNaN(peak)) return "";
        var rows = "";
        if (!isNaN(uv)) {
            rows += "<tr><td>" + (isCurrentSample(hourSample) ? i18n("Current") : i18n("This hour"))
                  + "</td><td>&nbsp;&nbsp;" + uvIndexText(uv, true) + "</td></tr>";
        }
        if (!isNaN(peak)) {
            var peakNote = (peak >= 0.5 && peakIso) ? " (" + formatHour(peakIso) + ")" : "";
            rows += "<tr><td>" + i18n("Day's peak") + "</td><td>&nbsp;&nbsp;"
                  + uvIndexText(peak, true) + peakNote + "</td></tr>";
            rows += "<tr><td>" + i18n("Sun protection") + "</td><td>&nbsp;&nbsp;"
                  + (protStart && protEnd
                     ? i18nc("UV sun protection time window", "%1–%2 (UV ≥ 3)", formatHour(protStart), formatHour(protEnd))
                     : i18n("Not needed"))
                  + "</td></tr>";
        }
        return "<b>" + i18n("UV Index") + "</b><table cellspacing=\"0\" cellpadding=\"1\">" + rows + "</table>";
    }
    function _windToKmh(v) {
        if (isNaN(v)) return NaN;
        if (windUnitApi === "mph") return v * 1.609344;
        if (windUnitApi === "ms")  return v * 3.6;
        if (windUnitApi === "kn")  return v * 1.852;
        return v;
    }
    function beaufortName(b) {
        return [i18nc("@info Beaufort wind scale", "Calm"),
                i18nc("@info Beaufort wind scale", "Light air"),
                i18nc("@info Beaufort wind scale", "Light breeze"),
                i18nc("@info Beaufort wind scale", "Gentle breeze"),
                i18nc("@info Beaufort wind scale", "Moderate breeze"),
                i18nc("@info Beaufort wind scale", "Fresh breeze"),
                i18nc("@info Beaufort wind scale", "Strong breeze"),
                i18nc("@info Beaufort wind scale", "Near gale"),
                i18nc("@info Beaufort wind scale", "Gale"),
                i18nc("@info Beaufort wind scale", "Strong gale"),
                i18nc("@info Beaufort wind scale", "Storm"),
                i18nc("@info Beaufort wind scale", "Violent storm"),
                i18nc("@info Beaufort wind scale", "Hurricane")][Math.max(0, Math.min(12, b))];
    }
    function compassDir(deg) {
        var pts = [i18nc("@info compass direction", "N"),   i18nc("@info compass direction", "NNE"),
                   i18nc("@info compass direction", "NE"),  i18nc("@info compass direction", "ENE"),
                   i18nc("@info compass direction", "E"),   i18nc("@info compass direction", "ESE"),
                   i18nc("@info compass direction", "SE"),  i18nc("@info compass direction", "SSE"),
                   i18nc("@info compass direction", "S"),   i18nc("@info compass direction", "SSW"),
                   i18nc("@info compass direction", "SW"),  i18nc("@info compass direction", "WSW"),
                   i18nc("@info compass direction", "W"),   i18nc("@info compass direction", "WNW"),
                   i18nc("@info compass direction", "NW"),  i18nc("@info compass direction", "NNW")];
        return pts[Math.round(((deg % 360) + 360) % 360 / 22.5) % 16];
    }
    function windDetail(hourSample) {
        var ws = _at(hourSample, "wind", windSpeed);
        if (isNaN(ws)) return "";
        var gs = _at(hourSample, "gust", windGust);
        var h = hourSample || currentHourSample;
        var dir = h && h.windDir !== undefined && h.windDir !== null ? h.windDir : NaN;
        var bft = windUnitApi === "bft" ? Math.max(0, Math.min(12, Math.round(ws))) : _beaufort(_windToKmh(ws));
        var rows = "<tr><td>" + i18n("Sustained") + "</td><td align=\"right\">&nbsp;&nbsp;" + windLabel(ws) + "</td></tr>";
        if (!isNaN(gs))
            rows += "<tr><td>" + i18n("Gusts") + "</td><td align=\"right\">&nbsp;&nbsp;" + windLabel(gs) + "</td></tr>";
        if (!isNaN(dir) && windNum(ws) > 0)
            rows += "<tr><td>" + i18n("Direction") + "</td><td align=\"right\">&nbsp;&nbsp;"
                  + i18nc("wind direction from compass point and bearing", "From %1 (%2°)",
                          compassDir(dir), Math.round(((dir % 360) + 360) % 360))
                  + "</td></tr>";
        return "<b>" + i18nc("Beaufort scale force and description", "Beaufort %1 · %2", bft, beaufortName(bft))
             + "</b><table cellspacing=\"0\" cellpadding=\"1\">" + rows + "</table>";
    }
    function sunshineDetail(dayIdx, hourSample) {
        var day = (dayIdx !== undefined && dayIdx >= 0 && dayIdx < dailyData.length)
                ? dailyData[dayIdx] : (dailyData.length ? dailyData[0] : null);
        var ss = day ? day.sunshineSec : sunshineToday;
        if (isNaN(ss)) return "";
        var whenWord = (dayIdx !== undefined && dayIdx > 0) ? dayName(dayIdx) : i18n("Today");
        var possSec = NaN;
        if (day && day.sunrise && day.sunset) {
            var span = (new Date(day.sunset).getTime() - new Date(day.sunrise).getTime()) / 1000;
            if (span > 0) possSec = span;
        }
        var pctNote = !isNaN(possSec)
            ? i18nc("percentage of possible daylight that is sunny", "%1% of daylight",
                    Math.min(100, Math.round(ss / possSec * 100)))
            : "";
        var rows = "<tr><td>" + i18n("Bright sunshine") + "</td><td align=\"right\">&nbsp;&nbsp;"
                 + sunshineText(ss, day, true) + "</td>"
                 + (pctNote ? "<td>&nbsp;&nbsp;" + pctNote + "</td>" : "") + "</tr>";
        if (!isNaN(possSec))
            rows += "<tr><td>" + i18n("Possible daylight") + "</td><td align=\"right\">&nbsp;&nbsp;"
                  + _durationHM(possSec) + "</td>" + (pctNote ? "<td></td>" : "") + "</tr>";
        var sr = _at(hourSample, "solar", solarRad);
        if (!isNaN(sr))
            rows += "<tr><td>" + i18n("Solar irradiance") + "</td><td align=\"right\">&nbsp;&nbsp;"
                  + solarText(sr, true) + "</td>" + (pctNote ? "<td></td>" : "") + "</tr>";
        var foot = providerId === "metno"
            ? i18n("Estimated from solar elevation and cloud cover")
            : i18n("Time with direct irradiance ≥ 120 W/m²");
        return "<b>" + i18n("Sunshine (%1)", whenWord) + "</b><table cellspacing=\"0\" cellpadding=\"1\">"
             + rows + "</table><small>" + foot + "</small>";
    }
    function solarDetail(hourSample, dayIdx) {
        var sr = _at(hourSample, "solar", solarRad);
        var date = _dayDate(dayIdx, hourSample);
        var peak = NaN, peakIso = "", energyWh = 0, hasEnergy = false;
        if (date && allHourly) {
            for (var i = 0; i < allHourly.length; ++i) {
                var h = allHourly[i];
                if (h.date !== date || isNaN(h.solar)) continue;
                var sp = h.spanHours > 0 ? h.spanHours : 1;
                energyWh += Math.max(0, h.solar) * sp;
                hasEnergy = true;
                if (isNaN(peak) || h.solar > peak) { peak = h.solar; peakIso = h.time; }
            }
        }
        if (isNaN(sr) && isNaN(peak)) return "";
        var rows = "";
        if (!isNaN(sr)) {
            rows += "<tr><td>" + (isCurrentSample(hourSample) ? i18n("Current") : i18n("This hour"))
                  + "</td><td align=\"right\">&nbsp;&nbsp;" + solarText(sr, true)
                  + "</td><td>&nbsp;&nbsp;" + _tint(solarLevel(sr), solarColor(sr), Math.round(sr) > 0) + "</td></tr>";
        }
        if (!isNaN(peak) && Math.round(peak) > 0) {
            rows += "<tr><td>" + i18n("Day's peak") + "</td><td align=\"right\">&nbsp;&nbsp;"
                  + solarText(peak, true) + "</td><td>&nbsp;&nbsp;"
                  + (peakIso ? i18nc("at a clock time", "at %1", formatHour(peakIso)) : "") + "</td></tr>";
        }
        if (hasEnergy && energyWh > 0) {
            rows += "<tr><td>" + i18n("Daily energy") + "</td><td align=\"right\">&nbsp;&nbsp;"
                  + i18nc("solar energy per square metre", "%1 kWh/m²", (energyWh / 1000).toFixed(2))
                  + "</td><td></td></tr>";
        }
        var foot = providerId === "metno"
            ? "<small>" + i18n("Estimated from solar elevation and cloud cover") + "</small>" : "";
        return "<b>" + i18n("Solar radiation") + "</b><table cellspacing=\"0\" cellpadding=\"1\">"
             + rows + "</table>" + foot;
    }
    function sunDetail(dayIdx, day) {
        var lat = Plasmoid.configuration.latitude, lon = Plasmoid.configuration.longitude;
        if (!day || !day.date || lat === undefined || lon === undefined || isNaN(lat) || isNaN(lon)) return "";
        var off = !isNaN(utcOffsetSeconds) ? utcOffsetSeconds : -new Date().getTimezoneOffset() * 60;
        var tw = Solar.twilightTimes(lat, lon, day.date, off);
        var clk = function (ms) { return isNaN(ms) ? "" : _sunClock(Solar.toLocalIso(ms + 30000, off)); };
        var rows = "";
        var dawn = clk(tw.dawnMs), dusk = clk(tw.duskMs);
        if (dawn && dusk)
            rows += "<tr><td>" + i18n("Civil twilight") + "</td><td align=\"right\">&nbsp;&nbsp;"
                  + dawn + " \u2013 " + dusk + "</td></tr>";
        var rise = day.sunrise ? _sunClock(day.sunrise) : "", set = day.sunset ? _sunClock(day.sunset) : "";
        var gEnd = clk(tw.goldenEndMs), gStart = clk(tw.goldenStartMs);
        if (rise && gEnd)
            rows += "<tr><td>" + i18n("Morning golden hour") + "</td><td align=\"right\">&nbsp;&nbsp;"
                  + rise + " \u2013 " + gEnd + "</td></tr>";
        var noon = clk(tw.transitMs);
        if (noon)
            rows += "<tr><td>" + i18n("Solar noon") + "</td><td align=\"right\">&nbsp;&nbsp;" + noon + "</td></tr>";
        if (gStart && set)
            rows += "<tr><td>" + i18n("Evening golden hour") + "</td><td align=\"right\">&nbsp;&nbsp;"
                  + gStart + " \u2013 " + set + "</td></tr>";
        if (!isNaN(tw.daylightDeltaMs)) {
            var dSec = Math.round(tw.daylightDeltaMs / 1000);
            var deltaText;
            if (Math.abs(dSec) < 1) {
                deltaText = i18n("Same as yesterday");
            } else {
                var sign = dSec > 0 ? "+" : "\u2212", abs = Math.abs(dSec);
                var dm = Math.floor(abs / 60), ds = abs % 60;
                var dur = dm > 0 && ds > 0 ? i18nc("a duration: minutes and seconds", "%1m %2s", dm, ds)
                        : dm > 0           ? i18nc("a duration: minutes", "%1m", dm)
                                           : i18nc("a duration: seconds", "%1s", ds);
                deltaText = _tint(sign + dur, dSec > 0 ? "#43a047" : "#42a5f5", true);
            }
            rows += "<tr><td>" + i18n("vs. yesterday") + "</td><td align=\"right\">&nbsp;&nbsp;" + deltaText + "</td></tr>";
        }
        return rows ? "<b>" + i18n("Solar schedule") + "</b><table cellspacing=\"0\" cellpadding=\"1\">" + rows + "</table>" : "";
    }
    function moonDetail(refUtcMs, utcOffset) {
        if (isNaN(refUtcMs)) return "";
        var d = Moon.phaseDetails(refUtcMs);
        var off = !isNaN(utcOffset) ? utcOffset : -new Date().getTimezoneOffset() * 60;
        var fmtDate = function (ms) {
            var iso = Solar.toLocalIso(ms, off);
            return iso ? weekdayDateText(iso.substring(0, 10)) : "—";
        };
        var rows = "<tr><td>" + i18n("Illumination") + "</td><td align=\"right\">&nbsp;&nbsp;" + d.litPct + "%</td></tr>"
                 + "<tr><td>" + i18n("Lunar age") + "</td><td align=\"right\">&nbsp;&nbsp;"
                 + i18nc("age of the moon in days", "%1 days", d.ageDays.toFixed(1)) + "</td></tr>"
                 + "<tr><td>" + i18n("Next full moon") + "</td><td align=\"right\">&nbsp;&nbsp;" + fmtDate(d.nextFullMs) + "</td></tr>"
                 + "<tr><td>" + i18n("Next new moon") + "</td><td align=\"right\">&nbsp;&nbsp;" + fmtDate(d.nextNewMs) + "</td></tr>";
        return "<b>" + moonPhaseNames[d.index] + "</b><table cellspacing=\"0\" cellpadding=\"1\">" + rows + "</table>";
    }
    // per-hour precipitation amount → "1.2 mm" / "0.05 in" (see precipUnit).
    // A real-but-sub-display amount (would round to "0.00 in" / "0.0 mm" at the normal
    // precision) is shown at EXTRA precision instead, so a trace reads as a real small
    // number (e.g. "0.004 in") rather than a meaningless zero. Only a TRUE zero
    // (mm <= 0) — or a value that rounds away even at the extra precision — blanks.
    // Every non-empty return is a positive number, so callers gate visibility on `!== ""`.
    // Formats the value precipAmtQ rounds to, rather than rounding again in toFixed:
    // one rounding rule for every precipitation amount the widget prints. toFixed
    // on its own rounds the BINARY value, so an hour of a 0.9 mm six-hour block —
    // 0.15, stored as 0.1499… — printed "0.1 mm" while anything using precipAmtQ
    // printed "0.2 mm", and the graph could label two different readings alike.
    // Now both halves round the decimal value half-up, and agree by construction.
    function precipAmtStr(mm) {
        var q = precipAmtQ(mm);
        if (q <= 0) return "";                                   // rounds away → blank
        if (precipImperial) {
            var inch = q / 25.4;
            return (inch >= 0.005 ? inch.toFixed(2)              // normal: 2 dp
                                  : inch.toFixed(3)) + " in";    // trace: 3 dp so it isn't "0.00 in"
        }
        return (q >= 0.05 ? q.toFixed(1)                         // normal: 1 dp
                          : q.toFixed(2)) + " mm";               // trace: 2 dp
    }
    // Is there an amount for precipAmtStr to print? The same answer, without building
    // the string to compare it against "". The graph asks this per column per frame
    // while it scrolls, so the string was pure waste there. Thresholds mirror the
    // blanking rules above: metric rounds away below 0.005 mm, imperial below
    // 0.0005 in.
    function hasPrecipAmt(mm) {
        if (isNaN(mm) || mm <= 0) return false;
        return precipImperial ? (mm / 25.4 >= 0.0005) : (mm >= 0.005);
    }
    // The amount precipAmtStr will actually PRINT, rounded half-up to the step it
    // prints at — and clamped inside its own branch, so rounding can never promote a
    // trace reading into a normal one. precipAmtStr formats exactly this value, and
    // it is idempotent, so binding a label to precipAmtStr(precipAmtQ(v)) prints the
    // same string as precipAmtStr(v) while only CHANGING when that string would —
    // the formatting stops running on every frame of a value morphing between two
    // hours.
    function precipAmtQ(mm) {
        if (isNaN(mm) || mm <= 0) return 0;
        if (precipImperial) {
            var inch = mm / 25.4;
            return 25.4 * (inch >= 0.005 ? Math.round(inch * 100) / 100
                                         : Math.min(0.00499, Math.round(inch * 1000) / 1000));
        }
        return mm >= 0.05 ? Math.round(mm * 10) / 10
                          : Math.min(0.0499, Math.round(mm * 100) / 100);
    }
    // header precipitation amount (mm) → display string in the active unit: inches
    // (2 dp) or mm (1 dp), see precipUnit. `perHour` adds "/h" for a rate. Unlike
    // precipAmtStr (card readouts, which blank a 0), this keeps 0 visible so the
    // header reads "0 in" / "0 mm" rather than going empty.
    function precipUnitStr(mm, perHour) {
        if (isNaN(mm)) return "";
        var imperial = precipImperial;
        var v = imperial ? (mm / 25.4) : mm;
        var num = imperial ? v.toFixed(2) : ("" + (Math.round(v * 10) / 10));
        return num + (imperial ? " in" : " mm") + (perHour ? "/h" : "");
    }
    // Snowfall (cm) → a label no finer than the figure can bear. Snow depth is a
    // ballpark: it's derived from water with a FIXED snow:liquid ratio while real
    // ratios swing 5:1–20:1 (see DEVELOPMENT). Under half a unit it is
    // given to the nearest tenth (0.1–0.4 cm, or 0.1–0.4 in with the precipitation
    // unit): before, everything under a quarter read "light", so an hour of 0.14 cm
    // and one of 0.21 cm looked alike and the graph merged runs of them into one
    // label. From half a unit up, the nearest half-unit ("0.5 cm", "1.5 cm"; ½-inch
    // buckets, "½ in", "1½ in"). Under snowLabelFloor → "0", unless `mm`, the hour's
    // amount, is given and the trace is most of it (snowLabelled): then "0.1 cm".
    function snowfallStr(cm, blankZero, mm) {
        if (isNaN(cm)) return "";
        var imperial = precipImperial;
        var unit = imperial ? " in" : " cm";
        // Below snowLabelFloor (the same floor the graph's snow labels start at)
        // there's effectively no snow, but for a trace that is most of the hour it
        // came in (snowLabelled). The header shows "0"; the graph passes
        // blankZero=true so a column morphing through ~0 as it fades out blanks
        // instead of flashing "0 in".
        if (!snowLabelled(cm, mm)) return blankZero ? "" : ("0" + unit);
        var v = imperial ? (cm / 2.54) : cm;          // value in display units
        var tenth = Math.max(0.1, Math.round(v * 10) / 10);   // the nearest tenth
        if (tenth < 0.5) return tenth.toFixed(1) + unit;
        var r = Math.round(v * 2) / 2;                // nearest 0.5
        if (imperial) {                               // ½-inch buckets: "½ in", "1½ in"
            var whole = Math.floor(r);
            var half  = (r - whole) >= 0.5;
            return (whole > 0 ? whole : "") + (half ? "½" : "") + unit;
        }
        return (r % 1 === 0 ? r.toFixed(0) : r.toFixed(1)) + unit;  // metric: "1 cm", "1.5 cm"
    }
    // The least snowfall labels give as a figure, and from which the graph's readout
    // gives an hour's snow rather than its amount: 0.1 cm, the snowfall from which the
    // icons show snow even over a rain code (snowIconThreshold), so a snow label sits
    // under a snow icon. With inches, what rounds to a tenth of one (0.05 in): 0.1 cm
    // is only 0.04 in.
    readonly property real snowLabelFloor: precipImperial ? 0.05 * 2.54 : snowIconThreshold
    // The least snowfall that gives a figure at all: what rounds to the first tenth
    // (0.05 cm → "0.1 cm"). With inches, snowLabelFloor itself.
    readonly property real snowTraceFloor: precipImperial ? snowLabelFloor : 0.05
    // Is snow most of an hour's precipitation? Compared as water (snowfall ÷
    // snowCmPerMm against the hour's amount in mm): more than half of it. With no
    // amount to compare, any snowfall is. (0.001 mm of slack: 0.07 / 0.7 comes out a
    // hair over 0.1, so an exact half would otherwise count as more.) precipAwareCode
    // asks it for the icon and snowLabelled for the labels, so both split an hour the
    // same way.
    function snowIsMost(cm, mm) {
        var water = Math.max(0, cm) / snowCmPerMm;
        if (!(water >= 0.005)) return false;          // no snow, or none given
        return isNaN(mm) || water * 2 > mm + 0.001;
    }
    // Does an hour's snowfall get a label of its own, rather than its amount? From
    // snowLabelFloor up, and under it a trace that is most of the hour: Open-Meteo
    // gives snowfall in steps of 0.07 cm (0.1 mm of water), and met.no's derived snow
    // comes out the same, so a light-snow hour of 0.1 mm, all of it snow, read
    // "0.1 mm" in the rain style under a snow icon, between hours labelled in cm. It
    // reads "0.1 cm" now. A trace in a wetter hour (0.07 cm in 0.6 mm) still gives
    // the amount: most of that hour is rain. `mm` is the hour's amount; leave it out
    // for a day's sum or a reading with no hour to weigh it against (then from
    // snowLabelFloor only).
    function snowLabelled(cm, mm) {
        if (cm >= snowLabelFloor) return true;
        return mm !== undefined && cm >= snowTraceFloor && snowIsMost(cm, mm);
    }
    // The header's Weather Elements in their text style: the name dimmed, as the
    // Detailed view prints its names (DetailedElement), and the value in the text
    // colour — or its own, coloured — over it. Styled text.
    readonly property color _nameColor: Qt.rgba(viewTextColor.r, viewTextColor.g,
                                                viewTextColor.b, 0.7)
    // `base`, optional: the text colour of the surface the text is drawn on, when that
    // isn't the popup's. The panel bar and its hover tooltip keep the panel's colours
    // while the popup switches to light text (fadedLightText), so the popup's dimmed
    // colour drew their steady pressure arrow light on a light panel.
    function _dim(t, base) {
        if (_steady.on) return t;
        var c = base === undefined ? _nameColor : Qt.rgba(base.r, base.g, base.b, 0.7);
        return "<font color=\"" + c + "\">" + t + "</font>";
    }
    function _value(t) { return _steady.on ? t : "<font color=\"" + viewTextColor + "\">" + t + "</font>"; }
    // rich-text "Label: value" for a metric id (or "" when unavailable / none).
    // dayIdx (optional) selects the day for the daily-total metrics (snowSum /
    // precipSum) so a scrolling view shows the day in focus. hourSample (optional)
    // is the focused hour's data, letting an instantaneous metric (humidity) sync
    // to the scrolled hour, and only that hour's (see _at); without it, current
    // conditions. Defaults to today / now. The rise and set times have no text of their
    // own: they are icons in either style (elementIconsOnly).
    function metricText(id, dayIdx, hourSample) {
        var colored = !_steady.on && weatherSpecificColors;
        var day = (dayIdx !== undefined && dayIdx >= 0 && dayIdx < dailyData.length) ? dailyData[dayIdx] : null;
        // word for the daily-total labels: "today" for day 0 / unset, else the
        // focused day's name (so a scrolled view reads e.g. "Snowfall (Sun): …")
        var whenWord = (dayIdx !== undefined && dayIdx > 0) ? dayName(dayIdx) : i18n("Today");
        if (id === "feelsLike") {
            var ft = _at(hourSample, "feels", apparentTemp);
            return isNaN(ft) ? "" : _dim(i18n("Feels like: %1",
                _value(colored ? _tint(tempStr(ft), feelsColor(ft), true) : tempStr(ft))));
        }
        if (id === "humidity") {
            var hum = _at(hourSample, "humidity", humidity);
            return isNaN(hum) ? "" : _dim(i18n("Humidity: %1", _value(humidityText(hum, colored))));
        }
        if (id === "uv") {
            var uv = _at(hourSample, "uv", uvIndex);
            return isNaN(uv) ? "" : _dim(i18n("UV Index: %1", _value(uvIndexText(uv, colored))));
        }
        if (id === "dewPoint") {
            var dp = _at(hourSample, "dew", dewPoint);
            return isNaN(dp) ? "" : _dim(i18n("Dew point: %1", _value(dewPointText(dp, colored))));
        }
        // the day's high and low, high first: "H/L: ↑ 18°  ↓ 9°"
        if (id === "hiLo") {
            var dh = day ? day : (dailyData.length ? dailyData[0] : null);
            if (!dh || isNaN(dh.hi) || isNaN(dh.lo)) return "";
            return _dim(i18n("H/L: %1", _value(_hiLoText(dh.hi, dh.lo, colored))));
        }
        // the hour's amount, and its chance after a slash: "Precip.: 0.2 mm / 40%"
        if (id === "precipRate") {
            var pr = _at(hourSample, "precipAmt", precipRate);
            if (isNaN(pr)) return "";
            var pc = _hourChance(hourSample);
            var amt = _value(_precipAmount(pr, colored));
            return _dim(isNaN(pc) ? i18n("Precip.: %1", amt)
                                    : i18n("Precip.: %1 / %2", amt,
                                           _value(_precipChance(pc, colored))));
        }
        // the day's total, the day in brackets: "Precip. (Tue): 1.7 mm"
        if (id === "precipSum") {
            var ps = day ? day.precipSum : precipSumToday;
            return isNaN(ps) ? "" : _dim(i18n("Precip. (%1): %2", whenWord,
                _value(_precipAmount(ps, colored))));
        }
        if (id === "wind") {
            var ws = _at(hourSample, "wind", windSpeed);
            if (isNaN(ws)) return "";
            var gs = _at(hourSample, "gust", windGust);
            return _dim(i18n("Wind: %1", _value(_windGustLabel(ws, gs))));
        }
        if (id === "cloud") {
            var cc = _at(hourSample, "cloud", cloudCover);
            return isNaN(cc) ? "" : _dim(i18n("Cloud cover: %1", _value(Math.round(cc) + "%")));
        }
        if (id === "pressure") {
            var pr = _displayPressure(hourSample);
            return isNaN(pr) ? "" : _dim(i18n("Pressure: %1", _value(pressureWithTrend(pr, hourSample, colored))));
        }
        if (id === "snowSum") {
            var ss = day ? day.snowSum : snowSumToday;
            return isNaN(ss) ? "" : _dim(i18n("Snowfall (%1): %2", whenWord,
                _value(_snowAmount(ss, colored))));
        }
        if (id === "sunshine") {
            var ds = day ? day : (dailyData.length ? dailyData[0] : null);
            var sd = ds ? ds.sunshineSec : sunshineToday;
            return isNaN(sd) ? "" : _dim(i18n("Sunshine (%1): %2", whenWord,
                _value(sunshineText(sd, ds, colored))));
        }
        if (id === "solar") {
            var sr = _at(hourSample, "solar", solarRad);
            return isNaN(sr) ? "" : _dim(i18n("Solar radiation: %1",
                _value(solarText(sr, colored))));
        }
        if (id === "date") return _dim(i18n("Date: %1", _value(dateText(hourSample))));
        if (id === "airQuality") {
            var aqt = airText(_airAt(hourSample), colored);
            return aqt ? _dim(i18n("Air quality: %1", _value(aqt))) : "";
        }
        if (id === "visibility") {
            var vt = visibilityText(_visAt(hourSample), colored);
            return vt ? _dim(i18n("Visibility: %1", _value(vt))) : "";
        }
        if (id === "pollen") {
            var pt = pollenText(pollenAt(hourSample), colored);
            return pt ? _dim(i18n("Pollen: %1", _value(pt))) : "";
        }
        if (id === "moon") return _dim(i18n("Moon: %1", _value(moonPhaseName(hourSample))));
        if (id === "precipTiming") {   // "Rain: 15:00–18:00", "Dry: until Sun"
            var nt = precipTiming(hourSample);
            return nt ? _dim(i18nc("@info a Weather Element's name, then its value: 'Rain: until 18:00'", "%1: %2",
                                   nt.name, _value(_tint(nt.when, precipColor, colored && nt.kind !== "")))) : "";
        }
        if (id === "vsYesterday") {   // "Vs. yesterday: 3° warmer"
            var vy = dayBefore(hourSample);
            return vy ? _dim(i18nc("@info a Weather Element's name, then its value: 'Rain: until 18:00'", "%1: %2",
                                   _capitalized(vy.name), _value(_tint(vy.words, vy.color, colored)))) : "";
        }
        if (id === "weather") {   // "Weather: 3° Overcast"
            var wt = _weatherText(_weatherOf(hourSample));
            return wt ? _dim(i18n("Weather: %1", _value(wt))) : "";
        }
        return "";
    }
    // ── The clock, for the Date element ──
    // The time to the minute, as a true instant: it ticks on each minute's turn —
    // not every so many seconds, which left the minutes up to a minute late — and
    // again whenever the popup opens, after a sleep may have held the timer back.
    property double clockMs: Date.now()
    function tickClock() {
        clockMs = Date.now();
        _steady.ms = clockMs;
        clockTimer.interval = 60000 - (clockMs % 60000) + 20;
        clockTimer.restart();
    }
    // Steady mode for width measurements (HeaderHero.elementsSteadyWidths,
    // DetailedView.textWidths), which scan every hour of the forecast:
    //  1) The Date, Moon and weather elements read the clock (isCurrentSample), so
    //     reading clockMs would re-run them every minute; _clock() reads plain `_steady.ms`
    //     instead, which tickClock keeps current without registering a binding.
    //  2) Colours do not change glyph widths, so _dim/_value and metricText/metricParts/
    //     metricValue skip colour markup and colour-table reads while `_steady.on` is true.
    //     That keeps width bindings off viewTextColor and weatherSpecificColors — avoiding
    //     redundant full-forecast scans on the first open (the popup's colours settle in
    //     steps), colour-scheme switches and transparency threshold crossings.
    readonly property var _steady: ({ on: false, ms: Date.now() })
    function _clock() { return _steady.on ? _steady.ms : clockMs; }
    function measureSteady(fn) {
        _steady.on = true;
        try { return fn(); } finally { _steady.on = false; }
    }
    Timer {
        id: clockTimer
        interval: 1000
        running: true
        onTriggered: root.tickClock()
    }
    // `ms` (a true instant) as new Date() reads the forecast's own times: the
    // location's clock (see locNow).
    function locAt(ms) {
        if (isNaN(utcOffsetSeconds)) return new Date(ms);
        return new Date(ms + utcOffsetSeconds * 1000 + new Date(ms).getTimezoneOffset() * 60000);
    }
    // Is `s` the hour we're in — does its span hold the clock? No hour is now too.
    function isCurrentSample(s) {
        if (!s) return true;
        var t = new Date(s.time).getTime(), now = locAt(_clock()).getTime();
        return now >= t && now < t + (s.spanHours > 0 ? s.spanHours : 1) * 3600000;
    }
    // An hour as a true instant: the clock for the hour we're in.
    function sampleUtcMs(s) {
        if (isCurrentSample(s)) return _clock();
        var p = s.time.split(/[-T:]/);
        var off = !isNaN(utcOffsetSeconds) ? utcOffsetSeconds : -new Date().getTimezoneOffset() * 60;
        return Date.UTC(+p[0], +p[1] - 1, +p[2], +p[3], +p[4] || 0) - off * 1000;
    }
    // The Date element: "14:00 Fri, 16/10" — an hour, its weekday and its date as the
    // layouts write them, by the Clock format; the hour we're in to the minute.
    function dateText(s) {
        var now = isCurrentSample(s), d = now ? locAt(_clock()) : new Date(s.time);
        function pad(v) { return (v < 10 ? "0" : "") + v; }
        var date = now ? d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) : s.date;
        return d.toLocaleTimeString(Qt.locale(), use24Hour ? "H:mm" : "h:mm AP") + " " + weekdayDateText(date);
    }
    // its icon: the time of day of that hour
    function dateIcon(s) {
        return timeOfDayIcon((isCurrentSample(s) ? locAt(_clock()) : new Date(s.time)).getHours());
    }
    // The Moon phase element: the moon's phase at an hour (see moon.js), its name
    // and its Meteocons icon.
    readonly property var moonPhaseNames: [i18n("New moon"), i18n("Waxing crescent"), i18n("First quarter"),
                                           i18n("Waxing gibbous"), i18n("Full moon"), i18n("Waning gibbous"),
                                           i18n("Last quarter"), i18n("Waning crescent")]
    function moonPhase(s) { return Moon.phase(sampleUtcMs(s)); }
    function moonPhaseName(s) { return moonPhaseNames[moonPhase(s).index]; }
    function moonPhaseIcon(s) { return Moon.PHASES[moonPhase(s).index]; }
    // The Moonrise / moonset element: the moon's pass across the sky at an hour, as the
    // Detailed view's Moon draws it, so the two always agree — while the moon is up, when
    // it rose and when it sets; while it is down, its next rise and the set after that.
    // { rise, set } as clock times, "—" for one that doesn't come within a day and a
    // half; null when neither does (near the poles), or without a location.
    function moonTimes(s) {
        if (!hasLocation) return null;
        var p = Moon.pass(sampleUtcMs(s), Plasmoid.configuration.latitude, Plasmoid.configuration.longitude);
        var rise = utcClock(p.riseMs), set = utcClock(p.setMs);
        return rise || set ? { rise: rise || "—", set: set || "—" } : null;
    }
    // A true instant on the location's clock, to the nearest minute; "" for NaN.
    function utcClock(ms) {
        var off = !isNaN(utcOffsetSeconds) ? utcOffsetSeconds : -new Date().getTimezoneOffset() * 60;
        return isNaN(ms) ? "" : _sunClock(Solar.toLocalIso(ms + 30000, off));
    }
    // a rise and a set as text, "↑ 5:23a  ↓ 8:23p", the arrows in `color` when `colored`
    function _riseSetText(rise, set, color, colored) {
        return _tint("↑", color, colored) + " " + rise + "&#160;&#160;"
             + _tint("↓", color, colored) + " " + set;
    }

    // The Detailed view's elements: each one's name and its value, apart, as the
    // Weather Elements' text style prints them (metricText) — the value in its
    // weather colour when `colored`.
    function metricLabel(id, dayIdx, hourSample) {
        var whenWord = (dayIdx !== undefined && dayIdx > 0) ? dayName(dayIdx) : i18n("Today");
        switch (id) {
        // past its best band, the pollutant behind the index: "Air quality · O₃"
        case "airQuality": {
            var a = _airAt(hourSample), lead = airLead(a), v = airIndex(a);
            return !isNaN(v) && aqiBand(v) > 0 && lead
                ? i18nc("@title an element's name, then the pollutant behind its value", "%1 · %2",
                        i18n("Air quality"), _pollutantSymbols[lead])
                : i18n("Air quality");
        }
        case "visibility": return i18n("Visibility");
        case "pollen":     return i18n("Pollen");
        case "feelsLike":  return i18n("Feels like");
        case "humidity":   return i18n("Humidity");
        case "uv":         return i18n("UV Index");
        case "dewPoint":   return i18n("Dew point");
        case "hiLo":       return i18n("H/L");
        case "precipRate": return i18n("Precip.");
        case "precipSum":  return i18n("Precip. (%1)", whenWord);
        case "wind":       return i18n("Wind");
        case "cloud":      return i18n("Cloud cover");
        case "pressure":   return i18n("Pressure");
        case "snowSum":    return i18n("Snowfall (%1)", whenWord);
        case "sunshine":   return i18n("Sunshine (%1)", whenWord);
        case "solar":      return i18n("Solar radiation");
        case "date":       return i18n("Date");
        case "moon":
        case "moonTimes":  return i18n("Moon");
        // these two are named by what they say: "Rain", "Dry"; "Vs. yesterday", "Vs. Thu"
        case "precipTiming": {
            var nt = precipTiming(hourSample);
            return nt ? nt.name : i18n("Rain");
        }
        case "vsYesterday":  return _capitalized(_dayBeforeName(hourSample || currentHourSample));
        }
        return "";
    }
    // `base`, optional: the text colour of a surface other than the popup (see _dim)
    function metricValue(id, dayIdx, hourSample, colored, base) {
        if (_steady.on) colored = false;
        var day = (dayIdx !== undefined && dayIdx >= 0 && dayIdx < dailyData.length) ? dailyData[dayIdx] : null;
        function hourly(field, fallback) { return _at(hourSample, field, fallback); }
        switch (id) {
        case "feelsLike": {
            var ft = hourly("feels", apparentTemp);
            return isNaN(ft) ? "" : (colored ? _tint(tempStr(ft), feelsColor(ft), true) : tempStr(ft));
        }
        case "humidity": {
            var hum = hourly("humidity", humidity);
            return isNaN(hum) ? "" : humidityText(hum, colored);
        }
        case "uv": {
            var uv = hourly("uv", uvIndex);
            return isNaN(uv) ? "" : uvIndexText(uv, colored);
        }
        case "dewPoint": {
            var dp = hourly("dew", dewPoint);
            return isNaN(dp) ? "" : dewPointText(dp, colored);
        }
        case "hiLo": {
            var dh = day ? day : (dailyData.length ? dailyData[0] : null);
            return (!dh || isNaN(dh.hi) || isNaN(dh.lo)) ? "" : _hiLoText(dh.hi, dh.lo, colored);
        }
        case "precipRate": {
            var pr = hourly("precipAmt", precipRate);
            if (isNaN(pr)) return "";
            var pc = _hourChance(hourSample), amt = _precipAmount(pr, colored);
            return isNaN(pc) ? amt : amt + " / " + _precipChance(pc, colored);
        }
        case "precipSum": {
            var ps = day ? day.precipSum : precipSumToday;
            return isNaN(ps) ? "" : _precipAmount(ps, colored);
        }
        case "wind": {
            var ws = hourly("wind", windSpeed);
            if (isNaN(ws)) return "";
            var gs = hourly("gust", windGust);
            return _windGustLabel(ws, gs);
        }
        case "cloud": {
            var cc = hourly("cloud", cloudCover);
            return isNaN(cc) ? "" : Math.round(cc) + "%";
        }
        case "pressure": {
            var pa = _displayPressure(hourSample);
            return isNaN(pa) ? "" : pressureWithTrend(pa, hourSample, colored, base);
        }
        case "snowSum": {
            var ss = day ? day.snowSum : snowSumToday;
            return isNaN(ss) ? "" : _snowAmount(ss, colored);
        }
        case "sunshine": {
            var ds = day ? day : (dailyData.length ? dailyData[0] : null);
            var sd = ds ? ds.sunshineSec : sunshineToday;
            return isNaN(sd) ? "" : sunshineText(sd, ds, colored);
        }
        case "solar": {
            var sr = hourly("solar", solarRad);
            return isNaN(sr) ? "" : solarText(sr, colored);
        }
        case "date": return dateText(hourSample);
        case "moon": return moonPhaseName(hourSample);
        case "moonTimes": {
            var mt = moonTimes(hourSample);
            return mt ? _riseSetText(mt.rise, mt.set, moonColor, colored) : "";
        }
        case "airQuality": return airText(_airAt(hourSample), colored);
        case "visibility": return visibilityText(hourly("vis", NaN), colored);
        case "pollen":     return pollenText(pollenAt(hourSample), colored);
        case "precipTiming": {
            var nt = precipTiming(hourSample);
            return nt ? _tint(nt.when, precipColor, colored && nt.kind !== "") : "";
        }
        case "vsYesterday": {
            var vy = dayBefore(hourSample);
            return vy ? _tint(vy.words, vy.color, colored) : "";
        }
        }
        return "";
    }
    // The icon for a Detailed view element at an hour: the Date's is that hour's time
    // of day, the Moon phase's its phase, and the next rain's or snow's what falls.
    function metricIconAt(id, s) {
        if (id === "date") return dateIcon(s);
        if (id === "moon") return moonPhaseIcon(s);
        if (id === "precipTiming") return _precipTimingIcon(precipTiming(s));
        return metricIcons[id] || "";
    }
    // The Meteocons icon for an element of the Detailed view (the same one before it
    // in the Weather Elements' icon style).
    readonly property var metricIcons: ({
        feelsLike: "feels-like", humidity: "humidity", uv: "uv-index", dewPoint: "thermometer-raindrop",
        hiLo: "thermometer", precipRate: "umbrella", precipSum: "raindrops", wind: "wind",
        cloud: "cloudy", pressure: "barometer", snowSum: "snowflake", sun: "sunrise", moon: "moon-full",
        moonTimes: "moonrise",
        visibility: "fog", pollen: "wind-dust", sunshine: "sunshine", solar: "solar",
        vsYesterday: "thermometer"
    })
    // The time-of-day icon for an hour (0–23), Meteocons' own split of the day.
    function timeOfDayIcon(hour) {
        return ["time-night", "time-late-night", "time-morning", "time-late-morning", "time-afternoon",
                "time-late-afternoon", "time-evening", "time-late-evening"][Math.max(0, Math.min(7, Math.floor(hour / 3)))];
    }
    readonly property string precipColor: "#42a5f5"
    readonly property string sunColor:    "#ffb74d"
    readonly property string moonColor:   "#72b9d5"   // of Meteocons' flat moon

    // ── Readings as icons ─────────────────────────────────────────────────────
    // The Weather Elements in their icon style (Appearance → Common), the panel's
    // readings, the hourly cards' readouts and the graph's sunrise and sunset:
    // each value after an icon — Meteocons' static reading icons, bundled in
    // contents/icons/meteocons/readings (tools/icon-pipeline/meteocons_packs.py).
    // The header's has a style for each layout with Weather Elements in it: the graph's is
    // the Forecast's until it is picked (-1).
    readonly property bool headerAsIcons: (Plasmoid.configuration.headerElementsStyle ?? 1) === 1
    readonly property bool simpleHeaderAsIcons: {
        var s = Plasmoid.configuration.simpleHeaderElementsStyle ?? -1;
        return s < 0 ? headerAsIcons : s === 1;
    }
    // The elements the header shows as icons in the text style too: a rise and a set say
    // more with theirs than with an arrow and a name.
    function elementIconsOnly(id) {
        return id === "sun" || id === "sunrise" || id === "sunset" || id === "moonTimes";
    }
    // "Weather Elements icon color" (Appearance → Common): the flat, coloured icons
    // before the header's Weather Elements instead of the monochrome ones in the text
    // colour. The other views, the panel and the graph's markers have their own.
    readonly property bool readingIconsColored: Plasmoid.configuration.readingIconsColored === true
    // "Weather Elements font color" (Appearance → Common): the header's Weather Elements'
    // values in their weather colours (blue precipitation, the UV scale's green to red,
    // …), else in the theme's text colour.
    readonly property bool weatherSpecificColors: Plasmoid.configuration.weatherSpecificColors ?? true
    // The same for the other views, each its own (Appearance → Daily forecast → Weather
    // elements style, Detailed view): the daily tabs' high and low in their colours; the
    // icons and values of the hourly cards' readouts and the daily tabs' precipitation
    // and sunshine; and the Detailed view's element icons and values.
    readonly property bool dailyHiLoColored:      Plasmoid.configuration.dailyHiLoColored ?? true
    readonly property bool hourlyIconsColored:    Plasmoid.configuration.hourlyIconsColored === true
    readonly property bool hourlyValuesColored:   Plasmoid.configuration.hourlyValuesColored === true
    // the font weight of those readouts and the tabs' two: 400 Regular (the default),
    // 600 SemiBold or 700 Bold (see headerInfoFontWeight)
    readonly property int forecastElementsFontWeight: {
        var w = Plasmoid.configuration.forecastElementsFontWeight;
        return (w === 400 || w === 600 || w === 700) ? w : 400;
    }
    // the hourly cards' precipitation wash (FullView's "corner split")
    readonly property bool hourlyPrecipGradient:  Plasmoid.configuration.hourlyPrecipGradient ?? true
    readonly property bool detailedIconsColored:  Plasmoid.configuration.detailedIconsColored === true
    readonly property bool detailedValuesColored: Plasmoid.configuration.detailedValuesColored ?? true
    // The graph's markers — the new-day icons and sunrise / sunset — in colour
    // (Appearance → Graph → Day markers), else monochrome in the text colour.
    readonly property bool dayMarkerIconColored: Plasmoid.configuration.dayMarkerIconColored ?? true
    // "Element icon pack" (Appearance → Common): the icons a reading has in colour —
    // Meteocons' flat or line style, or the user's own folder (readingIconDir), its SVGs
    // named as the bundled ones. Monochrome they are always Meteocons'.
    readonly property var _readingIconPacks: ["meteocons-flat", "meteocons-line", "custom"]
    readonly property string readingIconPack: {
        var p = Plasmoid.configuration.readingIconPack || "";
        return _readingIconPacks.indexOf(p) >= 0 ? p : "meteocons-flat";
    }
    readonly property string readingIconDir: (Plasmoid.configuration.readingIconDir || "").replace(/\/+$/, "")
    // The Detailed view's own (Appearance → Detailed view → Element icon pack), or that one
    // ("common").
    readonly property bool _detailedHasPack: _readingIconPacks.indexOf(Plasmoid.configuration.detailedIconPack || "") >= 0
    readonly property string detailedIconPack: _detailedHasPack ? Plasmoid.configuration.detailedIconPack : readingIconPack
    readonly property string detailedIconDir: _detailedHasPack
        ? (Plasmoid.configuration.detailedIconDir || "").replace(/\/+$/, "") : readingIconDir
    // Meteocons' flat icon `name`, its neutral lines (the horizons, "UV", the wind, …)
    // in `tint` — drawn as they are, nearly black or nearly white, one theme or the
    // other lost them — and its near-white cloud outlined where `tint` is dark (see
    // flat.js and _tintedIcon); else the file as drawn.
    function readingIconFlat(name, tint) {
        // Meteocons' or, where it has none (the air quality, feels like, …), the widget's own
        // (OwnReadings)
        var flat = FlatReadings.svg[name] || OwnReadings.flat[name];
        if (flat)
            return _tintedIcon("flat|" + name + "|", flat, tint || viewTextColor);
        return Qt.resolvedUrl("../icons/meteocons/readings/flat/" + name + ".svg");
    }
    // The icon `name` as an Image source (ReadingImage): in colour the Element icon
    // pack's — a file, or Meteocons' flat or line style with its greys in `tint` — else
    // the monochrome one drawn in `tint`. The tinted ones are their SVG with the colour
    // swapped in, as a data URL, so every copy at a size shares one rendering (Qt's
    // pixmap cache keys on the URL), built once per icon, size and colour. `detailed`:
    // the Detailed view's, from its own pack, and larger than the rest, so its line and
    // monochrome icons are drawn less bold (iconweights.js `detailed`, else `small`).
    property var _monoUrls: ({})
    // `svg` as a data URL: drawn in `tint`, at `weight` when given (iconweights.js),
    // cached under `key` (which names the icon and its weight) and the tint
    function _tintedIcon(key, svg, tint, weight) {
        var hex = "" + tint, url = _monoUrls[key + hex];
        if (!url) {
            var drawn = (weight === undefined ? svg : IconWeights.weighted(svg, weight))
                        .replace(/currentColor/g, hex);
            // the flat clouds' outline (flat.js "cloudOutline"): shown with dark text — a
            // light theme, where the white cloud fades into the background — as the
            // weather icons' light sets show theirs; on a dark theme the cloud shows
            if (drawn.indexOf("cloudOutline") >= 0)
                drawn = drawn.replace(/cloudOutline/g, _isDark(tint) ? lightCloudOutline : "none");
            // the line clouds and wind (line.js and weather.js "lineWhite") and fog lines
            // (weather.js "lineFog"), as the line weather icons draw them: their white on
            // a dark theme, grey on a light one
            if (drawn.indexOf("lineWhite") >= 0)
                drawn = drawn.replace(/lineWhite/g, _isDark(tint) ? lightLineColor : "#E6EFFC");
            if (drawn.indexOf("lineFog") >= 0)
                drawn = drawn.replace(/lineFog/g, _isDark(tint) ? lightLineColor : "#E2E8F0");
            // the line raindrops (weather.js "lineDrop"), as the line weather icons draw
            // them: Meteocons' deep blue on a light theme, a lighter one on a dark theme,
            // where the deep one all but vanished
            if (drawn.indexOf("lineDrop") >= 0)
                drawn = drawn.replace(/lineDrop/g, _isDark(tint) ? "#0A5AD4" : "#3B82F6");
            // the reading icons' drops (line.js "readingDropLine", flat.js "readingDropFlat"):
            // each style's deep blue on a light theme, the weather icons' lighter one on
            // a dark theme
            if (drawn.indexOf("readingDrop") >= 0)
                drawn = drawn.replace(/readingDropLine/g, _isDark(tint) ? "#1D4ED8" : "#3B82F6")
                             .replace(/readingDropFlat/g, _isDark(tint) ? "#2563EB" : "#3B82F6");
            // the pollen's dust (line.js and flat.js "lineDust"): Meteocons' pale yellow
            // on a dark theme, a darker one on a light theme, where the pale one all but
            // vanished
            if (drawn.indexOf("lineDust") >= 0)
                drawn = drawn.replace(/lineDust/g, _isDark(tint) ? "#CA8A04" : "#FCD966");
            // feels like's waves (klime/readings.js "feelsWave"): bright sky blue on a
            // dark theme, deeper sky blue on a light theme
            if (drawn.indexOf("feelsWave") >= 0)
                drawn = drawn.replace(/feelsWave/g, _isDark(tint) ? "#0284C7" : "#38BDF8");
            url = "data:image/svg+xml;utf8," + encodeURIComponent(drawn);
            _monoUrls[key + hex] = url;
        }
        return url;
    }
    function readingIcon(name, colored, tint, detailed) {
        if (!name) return "";
        var size = detailed ? "detailed" : "small";
        if (colored) {
            var pack = detailed ? detailedIconPack : readingIconPack;
            var dir = detailed ? detailedIconDir : readingIconDir;
            if (pack === "custom")
                return dir ? dir + "/" + name + ".svg" : readingIconFlat(name, tint);
            // (Meteocons' icons, or the widget's own where it has none: the air quality…)
            var line = LineReadings.svg[name] || OwnReadings.line[name];
            if (pack === "meteocons-line" && line)
                return _tintedIcon("line-" + size + "|" + name + "|", line, tint, IconWeights.weight.line[size]);
            return readingIconFlat(name, tint);
        }
        var svg = MonoReadings.svg[name] || OwnReadings.monochrome[name];
        return svg ? _tintedIcon("mono-" + size + "|" + name + "|", svg, tint, IconWeights.weight.monochrome[size])
                   : "";
    }
    // The still weather icon `stem` in Meteocons' line or monochrome `style` as the
    // panel draws it (weather.js): bolder than the files (iconweights.js `panel`), the
    // monochrome one in `tint`, line's clouds and fog grey where `tint` is dark (a light
    // theme), as its light set draws them. "" for a stem it lacks.
    function boldWeatherIcon(style, stem, tint) {
        var set = style === "line" ? WeatherIcons.line : WeatherIcons.monochrome;
        if (!set[stem]) return "";
        return _tintedIcon("weather-" + style + "|" + stem + "|", set[stem], tint, IconWeights.weight[style].panel);
    }
    // How wide each icon's artwork is across its box (the value follows the artwork,
    // not the box's empty sides), and a size correction for those that fill their box
    // more than the rest — measured from the artwork.
    readonly property var _readingArt: ({
        "thermometer": [0.22, 1],    "humidity": [0.30, 1],   "uv-index": [0.75, 0.72],
        "raindrop":    [0.30, 1],    "raindrops": [0.47, 1],  "umbrella": [0.56, 0.95],
        "snowflake":   [0.42, 1],    "cloudy": [0.62, 1.05],  "barometer": [0.62, 0.82],
        "wind":        [0.66, 1],    "sunrise": [0.75, 1],    "sunset": [0.75, 1],
        "thermometer-raindrop": [0.31, 1], "feels-like": [0.38, 1],
        "fog":         [0.51, 1],    "wind-dust": [0.66, 1],  "air-quality": [0.6, 1],
        "sunshine":    [0.74, 0.72], "solar":     [0.70, 0.82],
        "moon-new": [0.52, 1], "moon-waxing-crescent": [0.52, 1], "moon-first-quarter": [0.52, 1],
        "moon-waxing-gibbous": [0.52, 1], "moon-full": [0.52, 1], "moon-waning-gibbous": [0.52, 1],
        "moon-last-quarter": [0.52, 1], "moon-waning-crescent": [0.52, 1],
        "moonrise": [0.52, 1], "moonset": [0.52, 1],
        "time-night": [0.40, 1], "time-late-night": [0.38, 1], "time-morning": [0.50, 1],
        "time-late-morning": [0.52, 1], "time-afternoon": [0.55, 1], "time-late-afternoon": [0.52, 1],
        "time-evening": [0.50, 1], "time-late-evening": [0.38, 1]
    })
    function readingIconSpan(name)  { var a = _readingArt[name]; return a ? a[0] : 1; }
    function readingIconScale(name) { var a = _readingArt[name]; return a ? a[1] : 1; }
    // a reading icon's box before text of `fontPx`, and the width its artwork takes in it
    // (ReadingIcon)
    function readingIconBox(name, fontPx) { return Math.round(fontPx * 2.2 * readingIconScale(name)); }
    function readingIconWidth(name, fontPx) {
        return Math.ceil(readingIconBox(name, fontPx) * readingIconSpan(name));
    }
    function _part(icon, text) {
        return { icon: icon, text: text };
    }
    // a day's high and low, high first, as the sunrise and sunset: "↑ 18°  ↓ 9°" —
    // the temperatures in their colours when `colored`, the arrows never (styled text)
    function _hiLoText(hi, lo, colored) {
        return "↑ " + _tint(tempStr(hi), "#ff6e40", colored)
             + "&#160;&#160;↓ " + _tint(tempStr(lo), "#42a5f5", colored);
    }
    // A precipitation amount ("1.7 mm") and chance ("40%") as the Weather Elements and
    // the panel print them: in the precipitation blue when `colored`, but only when
    // they print above zero — a "0 mm" or "0%" stays in the text colour. The icons
    // before them keep their own colour setting.
    function _precipAmount(mm, colored) {
        return _tint(precipUnitStr(mm, false), precipColor, colored && precipPrints(mm));
    }
    // whether an amount prints above zero there
    function precipPrints(mm) {
        return (precipImperial ? Math.round(mm / 25.4 * 100) : Math.round(mm * 10)) > 0;
    }
    // A day tab's precipitation total ("1.7 mm"; "" without one), in its colour as the
    // hourly cards' readouts are.
    function dayPrecipText(mm) {
        return isNaN(mm) ? "" : _precipAmount(mm, hourlyValuesColored);
    }
    // a day tab's hours of sunshine ("5h 12m"), the same way
    function daySunshineText(day) {
        return day ? sunshineText(day.sunshineSec, day, hourlyValuesColored) : "";
    }
    // A snowfall total ("2 cm") the same way: blue only once it prints above zero
    // (snowfallStr prints "0" below snowLabelFloor).
    function _snowAmount(cm, colored, mm) {
        return _tint(snowfallStr(cm, false, mm), precipColor, colored && snowLabelled(cm, mm));
    }
    function _precipChance(pct, colored) {
        return _tint(Math.round(pct) + "%", precipColor, colored && Math.round(pct) > 0);
    }
    // the chance of precipitation for `hourSample`, or for the current hour
    function _hourChance(hourSample) {
        return _at(hourSample, "precip", currentHourSample ? currentHourSample.precip : NaN);
    }
    // A Weather Element's reading `field` for the chosen hour, or `now` (the current
    // conditions) when no hour is chosen. A chosen hour shows only its own: one it
    // lacks shows nothing rather than now's — met.no's 6-hour blocks have no gust,
    // and outside the Nordic countries no chance of precipitation.
    function _at(hourSample, field, now) {
        if (!hourSample) return now;
        var v = hourSample[field];
        return (v === undefined || v === null) ? NaN : v;
    }
    // a value in its colour when `colored` and it has one, plain otherwise (styled text)
    // Skip wrapping neutral viewTextColor so panelMetricParts never stamps the
    // popup's light-text colour onto a light panel bar.
    function _tint(text, color, colored) {
        if (!colored || !color || Qt.colorEqual(color, viewTextColor)) return text;
        return "<font color=\"" + color + "\">" + text + "</font>";
    }
    // Weather Element `id` (the ids of metricText) as icon parts: [{ icon, text }] —
    // usually one, two for a rise and a set, none when there is no value. Reads the same
    // hour and day metricText does, with the values coloured when `colored`. A day's
    // total is followed by the day it is for: "1.7 mm (Today)", "(Tue)".
    // `base`, optional: the text colour of a surface other than the popup (see _dim)
    function metricParts(id, dayIdx, hourSample, colored, base) {
        if (_steady.on) colored = false;
        var day = (dayIdx !== undefined && dayIdx >= 0 && dayIdx < dailyData.length) ? dailyData[dayIdx] : null;
        var whenWord = (dayIdx !== undefined && dayIdx > 0) ? dayName(dayIdx) : i18n("Today");
        switch (id) {
        case "feelsLike": {
            var ft = _at(hourSample, "feels", apparentTemp);
            return isNaN(ft) ? [] : [_part("feels-like", colored ? _tint(tempStr(ft), feelsColor(ft), true) : tempStr(ft))];
        }
        case "humidity": {
            var hum = _at(hourSample, "humidity", humidity);
            return isNaN(hum) ? [] : [_part("humidity", humidityText(hum, colored))];
        }
        case "uv": {
            var uv = _at(hourSample, "uv", uvIndex);
            return isNaN(uv) ? [] : [_part("uv-index", uvIndexText(uv, colored))];
        }
        case "dewPoint": {
            var dp = _at(hourSample, "dew", dewPoint);
            return isNaN(dp) ? [] : [_part("thermometer-raindrop", dewPointText(dp, colored))];
        }
        case "hiLo": {
            var dh = day ? day : (dailyData.length ? dailyData[0] : null);
            if (!dh || isNaN(dh.hi) || isNaN(dh.lo)) return [];
            return [_part("thermometer", _hiLoText(dh.hi, dh.lo, colored))];
        }
        // the hour's amount, then its chance: "0.2 mm  40%" (no chance from MET Norway)
        case "precipRate": {
            var pr = _at(hourSample, "precipAmt", precipRate);
            if (isNaN(pr)) return [];
            var parts = [_part("raindrop", _precipAmount(pr, colored))];
            var pc = _hourChance(hourSample);
            if (!isNaN(pc)) parts.push(_part("umbrella", _precipChance(pc, colored)));
            return parts;
        }
        case "precipSum": {
            var ps = day ? day.precipSum : precipSumToday;
            return isNaN(ps) ? [] : [_part("raindrops", _precipAmount(ps, colored)
                                                         + " (" + whenWord + ")")];
        }
        case "snowSum": {
            var ss = day ? day.snowSum : snowSumToday;
            return isNaN(ss) ? [] : [_part("snowflake", _snowAmount(ss, colored)
                                                          + " (" + whenWord + ")")];
        }
        case "wind": {
            var ws = _at(hourSample, "wind", windSpeed);
            if (isNaN(ws)) return [];
            var gs = _at(hourSample, "gust", windGust);
            return [_part("wind", _windGustLabel(ws, gs))];
        }
        case "cloud": {
            var cc = _at(hourSample, "cloud", cloudCover);
            return isNaN(cc) ? [] : [_part("cloudy", Math.round(cc) + "%")];
        }
        case "pressure": {
            var pa = _displayPressure(hourSample);
            return isNaN(pa) ? [] : [_part("barometer", pressureWithTrend(pa, hourSample, colored, base))];
        }
        case "sunshine": {
            var ds = day ? day : (dailyData.length ? dailyData[0] : null);
            var sd = ds ? ds.sunshineSec : sunshineToday;
            return isNaN(sd) ? [] : [_part("sunshine", sunshineText(sd, ds, colored) + " (" + whenWord + ")")];
        }
        case "solar": {
            var sr = _at(hourSample, "solar", solarRad);
            return isNaN(sr) ? [] : [_part("solar", solarText(sr, colored))];
        }
        case "airQuality": {
            var aqt = airText(_airAt(hourSample), colored);
            return aqt ? [_part("air-quality", aqt)] : [];
        }
        case "visibility": {
            var vt = visibilityText(_visAt(hourSample), colored);
            return vt ? [_part("fog", vt)] : [];
        }
        case "pollen": {
            var pt = pollenText(pollenAt(hourSample), colored);
            return pt ? [_part("wind-dust", pt)] : [];
        }
        case "sun": case "sunrise": case "sunset": {
            var d0 = day ? day : (dailyData.length ? dailyData[0] : null);
            if (!d0 || !d0.sunrise || !d0.sunset) return [];
            var rise = _sunClock(d0.sunrise), set = _sunClock(d0.sunset);
            if (!rise || !set) return [];
            return [_part("sunrise", rise), _part("sunset", set)];
        }
        case "date": return [_part(dateIcon(hourSample), dateText(hourSample))];
        case "moon": return [_part(moonPhaseIcon(hourSample), moonPhaseName(hourSample))];
        case "moonTimes": {
            var mt = moonTimes(hourSample);
            return mt ? [_part("moonrise", mt.rise), _part("moonset", mt.set)] : [];
        }
        // the icon stands for rain or snow, and anything else is named: "15:00–18:00",
        // "Thunderstorm until 18:00", "Dry until Sun"
        case "precipTiming": {
            var nt = precipTiming(hourSample);
            if (!nt) return [];
            var when = _tint(nt.when, precipColor, colored && nt.kind !== "");
            return [_part(_precipTimingIcon(nt), nt.kind === "rain" || nt.kind === "snow" ? when
                : i18nc("@info what the weather does, then when: 'Dry until Sunday', 'Thunderstorm 15:00–18:00'",
                        "%1 %2", nt.name, when))];
        }
        case "vsYesterday": {   // "+3° vs. yesterday"
            var vy = dayBefore(hourSample);
            return vy ? [_part("thermometer",
                i18nc("@info a difference in temperature, then the day it is from: '+3° vs. yesterday'",
                      "%1 %2", _tint(vy.signed, vy.color, colored), vy.name))] : [];
        }
        // the condition's own icon (ElementReading), not a reading icon
        case "weather": {
            var w = _weatherOf(hourSample), wt = _weatherText(w);
            return wt ? [{ icon: "", weather: w, text: wt }] : [];
        }
        }
        return [];
    }
    // ── The "Next rain or snow" element ──
    // The forecast's spells of precipitation (precipspells.js). An hour counts as wet when
    // its icon shows it (precipAwareCode), so the times always agree with the cards.
    readonly property var _precipRuns: PrecipSpells.runs((allHourly || []).map(function (s) {
        var start = Grid.wallMs(s.time);
        return { start: start, end: start + (s.spanHours > 0 ? s.spanHours : 1) * 3600000,
                 kind: PrecipSpells.kindOf(precipAwareCode(s.code, s.precip, s.precipAmt, s.snow, s.temp)) };
    }))
    readonly property real _forecastEndMs: {
        var last = allHourly && allHourly.length ? allHourly[allHourly.length - 1] : null;
        return last ? Grid.wallMs(last.time) + (last.spanHours > 0 ? last.spanHours : 1) * 3600000 : NaN;
    }
    // When it next rains or snows, or stops, as seen from an hour (the current one without
    // one): { kind, name, when } — what falls ("" for nothing within a day), its name and
    // the time in words:
    //   Rain 15:00–18:00    to come within a day; "Sat 15:00–18:00" where the day could be
    //                       mistaken, "from 15:00" when it goes on for a day or more
    //   Snow until 21:00    under way; "until Sun" when it ends more than a day later
    //   Dry until Sun       none for a day at least; "until Sat 23:00" for tomorrow's
    //   Dry for 6+ days     none in the rest of the forecast
    // null without a forecast.
    function precipTiming(hourSample) {
        var s = hourSample || currentHourSample;
        var ref = s ? Grid.wallMs(s.time) : NaN;
        if (isNaN(ref) || !(ref < _forecastEndMs)) return null;
        var spell = PrecipSpells.at(_precipRuns, ref), day = 24 * 3600000;
        if (!spell || spell.start - ref >= day)
            return { kind: "", name: i18nc("@label no rain or snow", "Dry"),
                     when: spell ? _untilText(_spellDay(spell.start, ref, false)) : _atLeastText(_forecastEndMs - ref) };
        // a spell that reaches the forecast's end may go on past it
        var open = spell.end >= _forecastEndMs, when;
        if (spell.start <= ref)
            when = open ? _atLeastText(spell.end - ref)
                 : _untilText(spell.end - ref > day ? _spellDay(spell.end, ref, true) : _spellClock(spell.end, ref, true));
        else if (open || spell.end - spell.start >= day)
            when = i18nc("@info when rain or snow starts: 'from 15:00'", "from %1", _spellClock(spell.start, ref, false));
        else
            when = i18nc("@info when it rains or snows: '15:00–18:00'", "%1–%2",
                         _spellClock(spell.start, ref, false), formatHour(Grid.wallIso(spell.end)));
        return { kind: spell.kind, name: _precipKindName(spell.kind), when: when };
    }
    function _precipKindName(kind) {
        switch (kind) {
        case "snow":     return i18n("Snow");
        case "sleet":    return i18n("Sleet");
        case "freezing": return i18n("Freezing rain");
        case "storm":    return i18n("Thunderstorm");
        case "mixed":    return i18n("Rain and snow");
        }
        return i18n("Rain");
    }
    function _precipTimingIcon(t) { return t && t.kind === "snow" ? "snowflake" : "raindrop"; }
    function _untilText(t) {
        return i18nc("@info when rain, snow or dry weather ends: 'until 18:00', 'until Sun'", "until %1", t);
    }
    // for as long as the forecast reaches
    function _atLeastText(ms) {
        var days = Math.floor(ms / (24 * 3600000));
        return days > 0 ? i18ncp("@info how long it stays dry or wet, at least", "for %1+ day", "for %1+ days", days)
                        : i18nc("@info how long it stays dry or wet, at least: 'for 8+ h'", "for %1+ h",
                                Math.floor(ms / 3600000));
    }
    // A spell's start or end on the clock, with its weekday where the hour alone could be
    // taken for the same day's: on another day and more than half a day off. Midnight, as
    // an end, is the day before's.
    function _spellClock(ms, ref, isEnd) {
        var iso = Grid.wallIso(ms), date = Grid.wallIso(isEnd ? ms - 1 : ms).substring(0, 10);
        var t = formatHour(iso);
        return ms - ref > 12 * 3600000 && date !== Grid.wallIso(ref).substring(0, 10)
            ? weekdayText(date) + " " + t : t;
    }
    // One more than a day off: its weekday, with the time for tomorrow's ("until Sat" said
    // on a Friday evening sounds like in an hour or two), and its date from the sixth day
    // on, before the weekdays come round again.
    function _spellDay(ms, ref, isEnd) {
        var date = Grid.wallIso(isEnd ? ms - 1 : ms).substring(0, 10), day = 24 * 3600000;
        if (date === Grid.wallIso(ref + day).substring(0, 10)) return _spellClock(ms, ref, isEnd);
        return ms - ref < 6 * day ? weekdayText(date) : monthDayText(date);
    }
    // ── The "Compared with yesterday" element ──
    // An hour's temperature against the same hour the day before: { name, words, signed,
    // color } — "vs. yesterday" ("vs. today", "vs. Thu" for the days to come), "3° warmer"
    // and "+3°". The hours rather than the days' highs: MET Norway's high today is only of
    // the hours left. The difference is between the two as they are shown, whole degrees.
    // null without the hour before: today's with MET Norway, which has no past hours.
    function dayBefore(hourSample) {
        var s = hourSample || currentHourSample;
        if (!s || isNaN(s.temp)) return null;
        var before = _tempAt(Grid.wallMs(s.time) - 24 * 3600000);
        if (isNaN(before)) return null;
        var d = Math.round(s.temp) - Math.round(before), n = Math.abs(d);
        return {
            name: _dayBeforeName(s),
            words: d > 0 ? i18nc("@info degrees more than the day before", "%1° warmer", n)
                 : d < 0 ? i18nc("@info degrees less than the day before", "%1° colder", n)
                 : i18nc("@info the temperature, compared with the day before", "Same"),
            signed: (d > 0 ? "+" : d < 0 ? "\u2212" : "") + n + "°",
            color: d > 0 ? "#ff6e40" : d < 0 ? "#42a5f5" : ""   // the text's own
        };
    }
    // the day before an hour's, by name
    function _dayBeforeName(s) {
        var i = s ? dailyData.findIndex(function (d) { return d.date === s.date; }) : 0;
        if (i === 0) return i18n("vs. yesterday");
        if (i === 1) return i18n("vs. today");
        return i18nc("@label compared with another day: 'vs. Thu'", "vs. %1",
                     weekdayText(Grid.wallIso(Grid.wallMs(s.time) - 24 * 3600000).substring(0, 10)));
    }
    // a name that starts a line, as the other elements' names do
    function _capitalized(t) { return t.charAt(0).toUpperCase() + t.slice(1); }
    // The forecast's temperature at a time (ms as Grid.wallMs), yesterday's hours among
    // them; between two readings (MET Norway's 6-hour blocks) on the line from one to the
    // other. NaN outside them.
    function _tempAt(ms) {
        var hours = _tempTimes, lo = 0, hi = hours.length - 1;
        if (hi < 0 || ms < hours[0].ms || ms > hours[hi].ms) return NaN;
        while (hi - lo > 1) {
            var mid = (lo + hi) >> 1;
            if (hours[mid].ms <= ms) lo = mid; else hi = mid;
        }
        if (hours[lo].ms === ms) return hours[lo].temp;
        if (hours[hi].ms === ms) return hours[hi].temp;
        return hours[lo].temp + (hours[hi].temp - hours[lo].temp) * (ms - hours[lo].ms) / (hours[hi].ms - hours[lo].ms);
    }
    readonly property var _tempTimes: (yesterdayHourly || []).concat(allHourly || []).map(function (s) {
        return { ms: Grid.wallMs(s.time), temp: s.temp };
    })
    // The "Weather and temperature" element (the Detailed view's "weather"): an hour's
    // condition and temperature. The hour we're in shows the header's own — the current
    // temperature, not the hour's forecast a degree off it — as the Detailed view does;
    // another hour its own, its condition as the hourly cards read it (likely rain is rain).
    function _weatherOf(s) {
        if (isCurrentSample(s)) return { code: heroCode, day: heroDay, cloud: heroCloud, temp: temperatureText };
        return { code: precipAwareCode(s.code, s.precip, s.precipAmt, s.snow, s.temp),
                 day: s.day, cloud: s.cloud, temp: tempStr(s.temp) };
    }
    // as the Weather Elements print it: "3° Overcast"
    function _weatherText(w) {
        return w.code < 0 ? "" : i18nc("@info a temperature, then a weather condition", "%1 %2",
                                       w.temp, conditionText(w.code, w.day));
    }
    // The panel reading `id` (an element of panelElements, see panelelements.js) as
    // icon parts, for now and today; none when it has no data. Value text is coloured
    // like the popup when the panel's weather-specific font color is on (independent of
    // panelColorIcon, which colours the icons only). The Extended tooltip (PanelTooltip)
    // goes by both too.
    // `base`: the panel's text colour (see _dim).
    function panelMetricParts(id, base) {
        var c = panelColorText;
        switch (id) {
        case "hiLo": {   // today's high and low: "↑ 18°  ↓ 9°"
            if (isNaN(lowTemp) || isNaN(highTemp)) return [];
            return [_part("thermometer", _hiLoText(highTemp, lowTemp, c))];
        }
        case "precipRate": return metricParts("precipRate", -1, null, c);   // this hour's amount and chance
        case "wind": {   // wind, whole numbers: "34 km/h (G12)"
            if (isNaN(windSpeed)) return [];
            var gust = (!isNaN(windGust) && Math.round(windGust) > Math.round(windSpeed))
                ? " (G" + Math.round(windGust) + ")" : "";
            return [_part("wind", Math.round(windSpeed) + " " + windUnitLabel + gust)];
        }
        case "feelsLike": return metricParts("feelsLike", 0, null, c);
        case "humidity": {
            if (isNaN(humidity)) return [];
            return [_part("humidity", humidityText(humidity, c))];
        }
        case "precipSum": {   // today's precipitation sum: no "(Today)", the panel is always today
            if (isNaN(precipSumToday)) return [];
            return [_part("raindrops", _precipAmount(precipSumToday, c))];
        }
        case "uv": {   // the UV index without its category, the panel is short of room
            if (isNaN(uvIndex)) return [];
            return [_part("uv-index", uvIndexText(uvIndex, c, false))];
        }
        case "pressure": return metricParts("pressure", 0, null, c, base);
        case "sun":      return metricParts("sun", 0, null, c);
        case "dewPoint": {   // without its level, as the UV index: the panel is short of room
            if (isNaN(dewPoint)) return [];
            return [_part("thermometer-raindrop", dewPointText(dewPoint, c, false))];
        }
        case "snowSum": {  // today's snowfall: no "(Today)", as for the precipitation sum
            if (isNaN(snowSumToday)) return [];
            return [_part("snowflake", _snowAmount(snowSumToday, c))];
        }
        case "cloud": return metricParts("cloud", 0, null, c);
        // the air now, its values alone as the UV index's: the panel is short of room
        case "airQuality": {
            var aq = airNumber(_airAt(null), c);
            return aq ? [_part("air-quality", aq)] : [];
        }
        case "visibility": {
            var vd = visibilityDistance(_visAt(null), c);
            return vd ? [_part("fog", vd)] : [];
        }
        case "pollen": {
            var pl = pollenLevelText(pollenAt(null), c, true);
            return pl ? [_part("wind-dust", pl)] : [];
        }
        case "date":  return metricParts("date", 0, null, c);   // now, to the minute
        case "moon":  return metricParts("moon", 0, null, c);
        case "moonTimes": return metricParts("moonTimes", 0, null, c);
        case "sunshine": {
            var d0s = dailyData.length ? dailyData[0] : null;
            return isNaN(sunshineToday) ? [] : [_part("sunshine", sunshineText(sunshineToday, d0s, c))];
        }
        case "solar": return metricParts("solar", 0, null, c);
        case "precipTiming": return metricParts("precipTiming", 0, null, c);
        case "vsYesterday": {   // the difference alone: the panel is short of room
            var vy = dayBefore(null);
            return vy ? [_part("thermometer", _tint(vy.signed, vy.color, c))] : [];
        }
        }
        return [];
    }
    property int  isDay:        1
    property var  dailyData:    []   // [{ date, code, hi, lo }] — up to 7 days
    property var  allHourly:    []   // [{ time, date, temp, code, day, precip }] — all hours
    property var  yesterdayHourly: []   // [{ time, temp }] — the day before its first, if the provider has it

    readonly property string temperatureText: tempStr(temperature)

    function tempStr(t) { return isNaN(t) ? "—" : (Math.round(t) + "°"); }

    // ISO local time string → "9PM" (12h) or "19:00" (24h)
    function formatHour(iso) { return new Date(iso).toLocaleTimeString(Qt.locale(), use24Hour ? "H:mm" : "hAP"); }
    // Card heading for one hourly sample. Past roughly hour 54 met.no stops
    // publishing hourly data and only 6-hour blocks remain, so a card there covers
    // a RANGE — label it as one ("20–02") instead of a single hour, which would
    // claim a precision the forecast no longer has. Hourly samples are unchanged.
    function formatSlot(sample) {
        if (!sample) return "";
        var span = sample.spanHours > 0 ? sample.spanHours : 1;
        if (span <= 1) return formatHour(sample.time);
        var end = new Date(new Date(sample.time).getTime() + span * 3600000);
        // 24h: bare hours read cleanly as a range ("20–02"). 12h: keep the AM/PM
        // marker on each end, since "8–2" would be ambiguous.
        if (use24Hour)
            return new Date(sample.time).toLocaleTimeString(Qt.locale(), "HH")
                 + "\u2013" + end.toLocaleTimeString(Qt.locale(), "HH");
        return formatHour(sample.time) + "\u2013" + end.toLocaleTimeString(Qt.locale(), "hAP");
    }
    // compact clock for the combined sun line: "5:23a" / "8:23p" (12h) or "5:23" / "20:23" (24h)
    function _sunClock(iso) {
        var d = new Date(iso);
        if (isNaN(d.getTime())) return "";
        if (use24Hour) return d.toLocaleTimeString(Qt.locale(), "H:mm");
        return d.toLocaleTimeString(Qt.locale(), "h:mm AP").replace(/\s*AM/, "a").replace(/\s*PM/, "p");
    }

    // Wind speed → "6.0 mph" / "12.3 km/h" / "3.4 m/s" / "6.6 kn" / "4 bft" (see windUnit).
    // One decimal, everywhere a wind speed is spelled out. Shared so the sustained
    // value can't change precision depending on whether a gust is shown next to it —
    // the header used to print "11.2 km/h" on its own but "11 G20 km/h" the moment a
    // gust appeared, which reads as the number losing accuracy for no reason.
    // (Beaufort is whole numbers; the graph's hours between two 6-hour blocks are not)
    function windNum(v) { return windUnitApi === "bft" ? Math.round(v) : Math.round(v * 10) / 10; }
    function windLabel(speed) {
        if (isNaN(speed)) return "";
        return windNum(speed) + " " + windUnitLabel;
    }
    // Sustained wind with its unit, then the gust in brackets: "11.2 km/h (G24)" (the
    // header, the hourly cards). The gust is a peak, so it is rounded; keeping it outside
    // the unit also stops it reading as a second measurement of the same thing. Whether to
    // show it is still decided on rounded values, so a steady hour doesn't get a redundant
    // "(G11)" after "11.2 km/h".
    function _windGustLabel(speed, gust) {
        return (!isNaN(gust) && Math.round(gust) > Math.round(speed))
            ? windLabel(speed) + " (G" + Math.round(gust) + ")" : windLabel(speed);
    }

    // How far to turn contents/icons/wind-direction.svg (which points UP) for a wind
    // direction. Providers report where the wind comes FROM, and the arrow shows where it
    // BLOWS, so it is turned the other way round: a northerly (0°) points south, down the
    // screen. The angle is used as it comes, rather than snapped to the 16 compass points
    // the old font glyphs offered.
    function windArrowRotation(deg) {
        return isNaN(deg) ? 0 : (deg + 180) % 360;
    }

    // Day label for a daily index: index 0 is "Today" — Open-Meteo returns
    // days in the LOCATION's timezone, so day 0 is the location's current day (which
    // may differ from the viewer's calendar day if the location is in another tz).
    // "Today" stays in the fixed first slot; the midnight refresh re-rolls the array
    // so a new day simply becomes day 0. Other days show the short weekday (Mon…).
    // Pass absolute=true to get the weekday for day 0 too (graph-layout pills).
    function dayName(idx, absolute) {
        if (idx < 0 || idx >= dailyData.length) return idx === 0 ? i18n("Today") : "";
        if (idx === 0 && !absolute) return i18n("Today");
        return new Date(dailyData[idx].date + "T12:00").toLocaleDateString(Qt.locale(), "ddd");
    }
    // Calendar date for a daily index — day and month only, in the order and style of
    // the system's date format: en_US "9/17", en_GB "17/09", Polish "17.09", Swedish
    // "09-17", Hungarian "09. 17.". The format follows the system's DATE locale, which
    // can differ from the language (Qt.locale() already reports LC_TIME's formats).
    function dailyDate(idx) {
        if (idx < 0 || idx >= dailyData.length) return "";
        return monthDayText(dailyData[idx].date);
    }
    // Day and month of a "YYYY-MM-DD" date in that format, its short weekday, and the
    // two together ("Fri, 18/09") for the Date element. The graph's new-day marker
    // shows the two apart, the date dimmed (SimpleView).
    function monthDayText(date) {
        return new Date(date + "T12:00").toLocaleDateString(Qt.locale(), monthDayFormat);
    }
    function weekdayText(date) {
        return new Date(date + "T12:00").toLocaleDateString(Qt.locale(), "ddd");
    }
    function weekdayDateText(date) {
        return weekdayText(date) + ", " + monthDayText(date);
    }
    readonly property string monthDayFormat: withoutYear(Qt.locale().dateFormat(Locale.ShortFormat))
    // Qt has no "day and month" format of its own, so the year is taken out of the
    // locale's short date format. The format is read as fields (a run of one pattern
    // letter: d, M, y…) and literals (separators, and quoted text such as the
    // Bulgarian "'г'." year suffix), and the year leaves together with what ties it to
    // the rest: at the end (dd/MM/yyyy, d.MM.yy 'г'.) the separator before it; at the
    // start (yyyy-MM-dd, yy. M. d.) the separator after it.
    function withoutYear(fmt) {
        var parts = [];
        function addLiteral(t) {
            var last = parts[parts.length - 1];
            if (last && !last.field) last.text += t;
            else parts.push({ field: "", text: t });
        }
        for (var i = 0; i < fmt.length; ) {
            var c = fmt[i];
            if (c === "'") {
                var close = fmt.indexOf("'", i + 1);
                if (close < 0) close = fmt.length - 1;
                addLiteral(fmt.substring(i, close + 1));
                i = close + 1;
            } else if (/[A-Za-z]/.test(c)) {
                var k = i;
                while (k < fmt.length && fmt[k] === c) ++k;
                parts.push({ field: c, text: fmt.substring(i, k) });
                i = k;
            } else {
                addLiteral(c);
                ++i;
            }
        }
        var y = -1;
        for (var p = 0; p < parts.length; ++p) if (parts[p].field === "y") { y = p; break; }
        if (y < 0) return fmt;
        var fieldAfter = false;
        for (var q = y + 1; q < parts.length; ++q) if (parts[q].field) fieldAfter = true;
        if (!fieldAfter) {
            // Punctuation after a final year stays (Croatian "dd. MM. yyyy." → "dd. MM."),
            // a word does not (Bulgarian "'г'.", "year").
            var tail = parts.slice(y + 1).map(function (x) { return x.text; }).join("");
            parts.splice(y > 0 && !parts[y - 1].field ? y - 1 : y);
            if (tail && !/['A-Za-z\u00C0-\uFFFF]/.test(tail)) addLiteral(tail);
        } else
            parts.splice(y, y + 1 < parts.length && !parts[y + 1].field ? 2 : 1);
        return parts.map(function (x) { return x.text; }).join("");
    }
    function dayIndexForDate(date) {
        for (var i = 0; i < dailyData.length; ++i)
            if (dailyData[i].date === date) return i;
        return 0;
    }

    // utc offset (seconds) of the WEATHER LOCATION, from Open-Meteo's response. Lets
    // "now" be evaluated in the location's wall clock, so the day/hour logic lines up
    // with the forecast (which is in the location's tz) even when the viewer sits in
    // a different timezone.
    property real utcOffsetSeconds: NaN
    // "Now" in the location's wall clock, in the SAME frame as new Date(h.time):
    // Open-Meteo times are location-local naive strings, which new Date() would parse
    // in the VIEWER's tz. Shifting by (locationOffset + viewerOffset) re-aligns them.
    // No-op when the location's tz equals the viewer's (the common case).
    function locNow() {
        if (isNaN(utcOffsetSeconds)) return new Date();
        return new Date(Date.now() + utcOffsetSeconds * 1000 + new Date().getTimezoneOffset() * 60000);
    }

    // The location's hour, as a count that turns over with it: the minute clock
    // (clockMs) on the location's offset, so half- and quarter-hour zones turn on
    // time too. What shows the hour we are in reads it (timeline, hourlyGrid,
    // currentHourSample): worked out only with each new forecast, the hourly cards,
    // the graph and the header's icon stayed on the hour of the last one between
    // fetches. That was up to the refresh interval (three hours at most), longer
    // offline, and with MET Norway until it had a new forecast, since its "not
    // modified" answers bring nothing to work them out from.
    readonly property int localHour: {
        var off = !isNaN(utcOffsetSeconds) ? utcOffsetSeconds : -new Date(clockMs).getTimezoneOffset() * 60;
        return Math.floor((clockMs + off * 1000) / 3600000);
    }
    // The hour the current conditions were last applied in (applyWeather).
    property int _appliedHour: -1
    // As the hour turns, the current conditions follow it where they are a forecast
    // hour themselves or have grown old: MET Norway's are its forecast for the hour it
    // was fetched in, and a reading half an hour old or more (fetches failing, or a
    // long refresh interval) says less about this hour than the forecast for it, as
    // for a forecast restored from the cache (see _currentFromForecast).
    onLocalHourChanged: Qt.callLater(_hourTurned)
    function _hourTurned() {
        var raw = _rawWeather;
        if (!raw || localHour === _appliedHour) return;
        if (providerId !== "metno" && Date.now() - lastGoodFetch < 30 * 60000) return;
        if (_currentFromForecast(raw)) applyWeather(convertUnits(raw));
    }

    // Continuous hourly timeline from now forward, with a day-break marker
    // ({ dayBreak: true, date, label }) inserted whenever the date rolls over: the
    // card layout's days, or `days` of them.
    function timeline(days) {
        var _turn = localHour;   // worked out again as the hour turns (see localHour)
        var out = [];
        var now = locNow();
        var lastDate = "";
        var n = Math.min(days > 0 ? days : dailyDays, dailyData.length);
        var cutoff = n > 0 ? dailyData[n - 1].date : "";   // last day to include
        for (var i = 0; i < allHourly.length; ++i) {
            var h = allHourly[i];
            if (cutoff !== "" && h.date > cutoff) break;    // dates sort lexically
            // a sample is current until its whole span has elapsed — 1 h for an
            // hourly forecast, 6 for one of met.no's blocks
            var span = h.spanHours > 0 ? h.spanHours : 1;
            if (new Date(h.time).getTime() + span * 3600000 < now.getTime()) continue;
            if (lastDate !== "" && h.date !== lastDate)
                out.push({ dayBreak: true, date: h.date,
                           label: new Date(h.date + "T12:00").toLocaleDateString(Qt.locale(), "ddd") });
            lastDate = h.date;
            out.push(h);
        }
        return out;
    }

    // The hourly sample for the hour containing "now" (location tz) — the first hour
    // timeline() keeps. Lets the Detailed header fall back to the CURRENT HOUR's forecast
    // (so it matches the hourly cards) instead of the live `current` block when nothing's hovered.
    readonly property var currentHourSample: {
        if (!allHourly || !allHourly.length) return null;
        var _turn = localHour;   // the next sample as the hour turns (see localHour)
        var hnow = locNow().getTime();
        // to the END of its sample: an hour, or a MET Norway block of six
        for (var ci = 0; ci < allHourly.length; ++ci) {
            var cs = allHourly[ci], cspan = cs.spanHours > 0 ? cs.spanHours : 1;
            if (new Date(cs.time).getTime() + cspan * 3600000 >= hnow) return cs;
        }
        return null;
    }

    // Current-condition icon inputs for the header hero. Open-Meteo's live
    // `current.weather_code` is a nowcast that can read "overcast" while the current
    // HOUR's forecast (and so the first hourly card) already shows rain — they
    // disagree hour-marginally. Drive the hero off the current-hour sample through
    // precipAwareCode, exactly like the cards, so the header glyph can never
    // contradict the first card. The header metric row already falls back to
    // currentHourSample; this puts the icon on the same source. Falls back to the
    // live `current` block before the hourly array exists.
    readonly property int heroCode: currentHourSample
        ? precipAwareCode(currentHourSample.code, currentHourSample.precip,
                          currentHourSample.precipAmt, currentHourSample.snow, currentHourSample.temp)
        : weatherCode
    readonly property int  heroDay:   currentHourSample ? currentHourSample.day   : isDay
    readonly property real heroCloud: currentHourSample ? currentHourSample.cloud : cloudCover

    // ── Uniform hourly grid (the graph's source) ──────────────────────────
    // Expands met.no's 6-hour blocks onto a 1-hour grid so the graph has the even
    // spacing its curve and sun-marker mapping need. The whole rule set lives in
    // providers/grid.js as a pure function — see its header for why temperature
    // interpolates while everything categorical is held.
    function hourlyGrid(days) {
        var _turn = localHour;   // worked out again as the hour turns (see localHour)
        return Grid.build(allHourly, dailyData, days, locNow().getTime());
    }

    // Privacy: weather is computed on multi-km grids, so we only ever send ~1
    // km-precise coordinates to the weather providers (2 decimals). The full
    // precision stays in the config for saved locations. (Alerts don't use this —
    // they send a fixed grid cell, see fetchAlerts.)
    readonly property int coordPrecision: 2
    function coarseCoord(v) {
        var p = Math.pow(10, coordPrecision);
        return Math.round(v * p) / p;
    }

    // ── Weather providers ─────────────────────────────────────────────────
    // Each provider is an adapter that turns one HTTP GET into the normalized
    // model below — see providers/OpenMeteo.qml for the full contract. Adding a
    // provider = one file there plus one line in the registry; no view file, and
    // none of the icon/condition machinery, knows a provider exists.
    OpenMeteo {
        id: openMeteoProvider
        // the model of the forecast in use (Best match while it is MET Norway's own)
        forecastModel: root.providerId === "openmeteo" ? root.sourceId : "best_match"
    }
    MetNo     { id: metNoProvider }

    readonly property var providers: ({ "openmeteo": openMeteoProvider, "metno": metNoProvider })

    // ── The forecast in use ──
    // General settings choose two forecasts, the default and an alternative, each one
    // of Open-Meteo's models or MET Norway's own forecast (sources.js); the header's
    // source button switches between them (alternativeActive). An unknown default
    // (a hand-edited config) is Best match; an unknown alternative, or the default
    // again, is none, and the button then doesn't switch.
    readonly property var sourceList: Sources.list(openMeteoProvider.models, metNoProvider.source)
    readonly property string defaultSourceId: Sources.find(sourceList, Plasmoid.configuration.forecastSource)
                                              ? Plasmoid.configuration.forecastSource : "best_match"
    readonly property string alternativeSourceId: {
        var a = Plasmoid.configuration.alternativeSource;
        return a !== defaultSourceId && Sources.find(sourceList, a) ? a : "";
    }
    readonly property bool hasAlternative: alternativeSourceId !== ""
    // The user's chosen forecast (default vs manually toggled alternative).
    readonly property string preferredSourceId: hasAlternative && Plasmoid.configuration.alternativeActive
                                                ? alternativeSourceId : defaultSourceId
    // Transient in-memory fallback when preferredSourceId fails and an alternative is
    // configured. Never writes to Plasmoid.configuration.alternativeActive, so the next
    // refresh always retries the preferred source first and recovers automatically.
    property string _failoverSourceId: ""
    readonly property bool inFailover: hasAlternative && _failoverSourceId !== ""
                                       && _failoverSourceId !== preferredSourceId
                                       && (_failoverSourceId === defaultSourceId || _failoverSourceId === alternativeSourceId)
    readonly property string sourceId: inFailover ? _failoverSourceId : preferredSourceId
    readonly property var source: Sources.find(sourceList, sourceId)
    // the forecast the button switches to, null when it doesn't
    readonly property var otherSource: hasAlternative
        ? Sources.find(sourceList, sourceId === defaultSourceId ? alternativeSourceId : defaultSourceId)
        : null
    // the provider that fetches it
    readonly property string providerId: source && providers[source.provider] ? source.provider : "openmeteo"
    readonly property var provider: providers[providerId]
    function _fallbackSourceId(fromSourceId) {
        if (!hasAlternative) return "";
        return fromSourceId === defaultSourceId ? alternativeSourceId : defaultSourceId;
    }
    function toggleProvider() {
        if (!hasAlternative) return;
        if (inFailover) {
            // Already displaying the fallback; clicking retries the preferred source.
            // The fallback stays in use (and named) until the retry lands: its success
            // clears _failoverSourceId, and a failure falls back again.
            fetchWeather();
            return;
        }
        Plasmoid.configuration.alternativeActive = !Plasmoid.configuration.alternativeActive;
    }
    // A new default forecast, chosen in the settings, is the one to show; and with no
    // alternative left, none is in use, so a new one doesn't come in already switched to.
    onDefaultSourceIdChanged: {
        _failoverSourceId = "";
        if (Plasmoid.configuration.alternativeActive) Plasmoid.configuration.alternativeActive = false;
    }
    onAlternativeSourceIdChanged: _failoverSourceId = ""
    onHasAlternativeChanged: if (!hasAlternative && Plasmoid.configuration.alternativeActive)
                                 Plasmoid.configuration.alternativeActive = false
    // Another forecast chosen by the user: show the one it had last at once, then fetch.
    // (Later, so the provider and its model have followed it.)
    onPreferredSourceIdChanged: {
        _failoverSourceId = "";
        Qt.callLater(root._sourceChanged);
    }
    // The header's location button. Location is the first settings page, which is
    // where the dialog opens.
    function openLocationSettings() { Plasmoid.internalAction("configure").trigger(); }

    // Saved locations from General/Location settings, for the header quick-switcher menu.
    readonly property var savedLocations: {
        try {
            var locs = JSON.parse(Plasmoid.configuration.savedLocations || "[]");
            return Array.isArray(locs) ? locs : [];
        } catch (e) { return []; }
    }
    function isCurrentLocation(loc) {
        if (!loc || !hasLocation) return false;
        var lat = Plasmoid.configuration.latitude, lon = Plasmoid.configuration.longitude;
        return Math.abs(Number(loc.lat) - lat) < 0.01 && Math.abs(Number(loc.lon) - lon) < 0.01;
    }
    property bool _switchingLocation: false
    function selectSavedLocation(loc) {
        if (!loc) return;
        var lat = Number(loc.lat), lon = Number(loc.lon);
        if (isNaN(lat) || isNaN(lon)) return;
        if (isCurrentLocation(loc) && (loc.name || "") === (Plasmoid.configuration.locationName || ""))
            return;
        _switchingLocation = true;
        try {
            Plasmoid.configuration.locationName = loc.name || "";
            Plasmoid.configuration.latitude = lat;
            Plasmoid.configuration.longitude = lon;
            Plasmoid.configuration.locationTimezone = loc.tz || "";
            Plasmoid.configuration.locationConfigured = true;
        } finally {
            _switchingLocation = false;
        }
        _failoverSourceId = "";
        weatherAlerts = [];
        Qt.callLater(fetchWeather);
        alertsDebounce.restart();
    }

    // ── The location's UTC offset ─────────────────────────────────────────
    // Open-Meteo reports it in every response; met.no has no notion of timezone
    // at all. Rather than ship a timezone database (or spend a request on a
    // lookup), resolve the IANA zone the geocoder already gave us through
    // Plasma's time dataengine — DST-correct, offline, and no new dependency
    // beyond a module that ships with the workspace.
    // Falls back to the VIEWER's own offset, which is right for the overwhelmingly
    // common case (your own city) and the best guess for a location saved before
    // the zone was recorded.
    readonly property string locationTimezone: Plasmoid.configuration.locationTimezone || ""
    P5Support.DataSource {
        id: tzSource
        engine: "time"
        connectedSources: root.locationTimezone ? [root.locationTimezone] : []
        interval: 60000   // only needs to be fresh enough to catch a DST change
    }
    readonly property real resolvedOffsetSeconds: {
        var tz = locationTimezone;
        if (tz && tzSource.data[tz] && tzSource.data[tz]["Offset"] !== undefined)
            return tzSource.data[tz]["Offset"];
        return -(new Date().getTimezoneOffset()) * 60;
    }

    // ── Units ─────────────────────────────────────────────────────────────
    // Every provider delivers the SAME units — °C, km/h, mm, cm (see the contract in
    // providers/OpenMeteo.qml) — and they are converted to the user's choice here,
    // once, for all of them. Each provider used to convert on its own (met.no in
    // code, Open-Meteo by asking its API for the user's units): two paths to keep in
    // step, and a network fetch just to switch °C/°F. The unconverted model is kept,
    // so a unit change now re-applies it on the spot.
    // Wind is based on km/h rather than m/s because that is Open-Meteo's native
    // precision (0.1 km/h): the default unit shows exactly what the API sent.
    // Precipitation (mm) and snowfall (cm) are left alone — their display functions
    // already convert for imperial users.
    property var _rawWeather: null
    function _userTemp(c) { return units === "fahrenheit" ? c * 9 / 5 + 32 : c; }   // NaN stays NaN
    function _userWind(kmh) {
        if (windUnitApi === "mph") return kmh / 1.609344;
        if (windUnitApi === "ms")  return kmh / 3.6;
        if (windUnitApi === "kn")  return kmh / 1.852;
        if (windUnitApi === "bft") return _beaufort(kmh);
        return kmh;
    }
    // Beaufort force, 0 (calm) to 12 (hurricane), by the WMO table: the lowest speed
    // of each force from 1 up, in m/s. A whole number, so every place that rounds a
    // wind speed prints it unchanged ("4 bft", gusts "(G7)").
    readonly property var _beaufortFrom: [0.3, 1.6, 3.4, 5.5, 8.0, 10.8, 13.9, 17.2, 20.8, 24.5, 28.5, 32.7]
    function _beaufort(kmh) {
        if (isNaN(kmh)) return NaN;
        var ms = kmh / 3.6, b = 0;
        while (b < 12 && ms >= _beaufortFrom[b]) ++b;
        return b;
    }
    // Returns a converted COPY: the raw model must stay in °C / km/h to be converted
    // again later, never converted twice.
    function convertUnits(raw) {
        var out = { utcOffsetSeconds: raw.utcOffsetSeconds, elevation: raw.elevation, current: null, daily: [], hourly: [], yesterday: [] };
        var i, x;
        if (raw.current) {
            x = Object.assign({}, raw.current);
            x.temperature  = _userTemp(x.temperature);
            x.apparentTemp = _userTemp(x.apparentTemp);
            x.dewPoint     = _userTemp(x.dewPoint);
            x.windSpeed    = _userWind(x.windSpeed);
            x.windGust     = _userWind(x.windGust);
            out.current = x;
        }
        for (i = 0; i < (raw.daily || []).length; ++i) {
            x = Object.assign({}, raw.daily[i]);
            x.hi = _userTemp(x.hi);
            x.lo = _userTemp(x.lo);
            out.daily.push(x);
        }
        for (i = 0; i < (raw.hourly || []).length; ++i) {
            x = Object.assign({}, raw.hourly[i]);
            x.temp  = _userTemp(x.temp);
            x.feels = _userTemp(x.feels);
            x.dew   = _userTemp(x.dew);
            x.wind  = _userWind(x.wind);
            x.gust  = _userWind(x.gust);
            out.hourly.push(x);
        }
        for (i = 0; i < (raw.yesterday || []).length; ++i)
            out.yesterday.push({ time: raw.yesterday[i].time, temp: _userTemp(raw.yesterday[i].temp) });
        return out;
    }
    // A unit setting changed: re-apply what we already have. Only fetch when there
    // is nothing yet (e.g. the setting changed before the first load finished).
    function reapplyUnits() {
        if (_rawWeather) applyWeather(convertUnits(_rawWeather));
        else fetchWeather();
    }

    // Apply a provider's normalized model to the live state the views bind to.
    // Every field the widget shows is set HERE, from that one shape — so two
    // providers can never leave the widget in half-updated states, and a field a
    // provider can't supply just stays NaN and reads as "—" everywhere.
    // True while applyWeather writes a forecast's values one by one. The passes that
    // measure every hour's readings (DetailedView.textWidths, HeaderHero
    // .elementsSteadyWidths) read nearly all of them, so each value written ran them
    // again: 15 to 19 passes for one switch of forecast, most of a second with every
    // Details element shown. They hold their last result until it is false again.
    property bool applyingWeather: false
    function applyWeather(res) {
        applyingWeather = true;
        try { _applyWeather(res); } finally { applyingWeather = false; }
    }
    function _applyWeather(res) {
        root.utcOffsetSeconds = res.utcOffsetSeconds;
        root.locationElevation = (res.elevation !== undefined) ? res.elevation : NaN;
        var c = res.current;
        if (c) {
            root.temperature     = c.temperature;
            root.weatherCode     = c.weatherCode;
            root.apparentTemp    = c.apparentTemp;
            root.humidity        = c.humidity;
            root.dewPoint        = c.dewPoint;
            root.isDay           = c.isDay;
            root.uvIndex         = c.uvIndex;
            root.precipRate      = c.precipRate;
            root.windSpeed       = c.windSpeed;
            root.windGust        = c.windGust;
            root.cloudCover      = c.cloudCover;
            root.pressure        = c.pressure;
            root.surfacePressure = c.surfacePressure !== undefined ? c.surfacePressure : NaN;
            root.solarRad        = c.solarRad !== undefined ? c.solarRad : NaN;
        }
        if (res.daily && res.daily.length) {
            root.dailyData = res.daily;
            var d0 = res.daily[0];
            root.highTemp          = d0.hi;
            root.lowTemp           = d0.lo;
            root.precipSumToday    = d0.precipSum;
            root.precipChanceToday = d0.precipChanceMax;
            root.snowSumToday      = d0.snowSum;
            root.sunshineToday     = d0.sunshineSec !== undefined ? d0.sunshineSec : NaN;
        }
        if (res.hourly && res.hourly.length) {
            root.yesterdayHourly = res.yesterday || [];   // none with MET Norway
            root.allHourly = res.hourly;
        }
        root._appliedHour = root.localHour;   // on the location's clock, set above
        Qt.callLater(root.fetchAir);
    }

    // ── Data fetch ────────────────────────────────────────────────────────
    // The request LIFECYCLE lives here, not in the provider: abort-in-flight,
    // fast-fail, watchdog and the boot probe below are hard-won boot-resilience
    // behaviour, and every provider gets it identically by construction.
    // What a request for the current provider and location looks like: the provider,
    // the ctx it parses with, its URL, and the key that names its data. Shared by the
    // fetch and the offline cache, so a cached copy is only ever used for the exact
    // request it answered. null when there is no usable location.
    function _requestPlan(overrideSourceId) {
        if (!root.hasLocation) return null;
        var lat = Plasmoid.configuration.latitude;
        var lon = Plasmoid.configuration.longitude;
        if (lat === undefined || lon === undefined || isNaN(lat) || isNaN(lon))
            return null;
        var sid = overrideSourceId || root.preferredSourceId;
        var src = Sources.find(sourceList, sid);
        var pid = src && providers[src.provider] ? src.provider : "openmeteo";
        var p = providers[pid];
        // Privacy: the provider only ever sees the COARSENED coordinate (see
        // coarseCoord) — it builds the URL, so this is the one place that choice
        // can be enforced for all of them.
        var ctx = {
            lat: coarseCoord(lat),
            lon: coarseCoord(lon),
            // the days shown and the day after (see fetchDays)
            forecastDays: root.fetchDays,
            // Providers that report their own offset ignore this; the ones that
            // can't (met.no) render everything in the location's clock with it.
            utcOffsetSeconds: resolvedOffsetSeconds,
            model: pid === "openmeteo" ? sid : undefined
        };
        var url = p.buildUrl(ctx);
        // The days are in the key even where the URL lacks them (met.no's): parsed
        // for another count, the data held is not this request's, so it must not be
        // revalidated into a 304 that keeps it.
        return { provider: p, ctx: ctx, url: url, source: sid,
                 cacheKey: p.providerId + "|" + url + "|" + ctx.forecastDays + "d" };
    }

    // The forecast each source had last, by source id: { key, raw, fetched }, its
    // request's cacheKey, the unconverted model and when it was fetched (or last
    // confirmed by a 304). Switching to a source shows its own at once rather than the
    // other one's under its name while it loads — the offline cache holds only the
    // last response. Kept for this session only.
    property var _heldForecasts: ({})
    property int _heldChanges: 0   // counts up with them, for bindings (see `second`)
    function _holdForecast(plan, raw, fetchedMs) {
        _heldForecasts[plan.source] = { key: plan.cacheKey, source: plan.source, raw: raw, fetched: fetchedMs };
        ++_heldChanges;
    }
    // Another forecast is in use (the source button, or the settings): show what it had
    // last, if that was for this same request and isn't too old to be any use, then
    // fetch it. A copy older than the refresh interval shows the forecast for the hour
    // it is now, as a restored one does, and is marked as old as it is.
    function _sourceChanged() {
        var plan = _requestPlan();
        if (!plan) return;
        // the fetch at startup may already be on its way for it
        if (root._wxhr && root._wxhr.readyState !== XMLHttpRequest.DONE && root._fetchingKey === plan.cacheKey)
            return;
        var held = _heldForecasts[plan.source];
        var age = held ? Date.now() - held.fetched : Infinity;
        if (held && held.key === plan.cacheKey && age < cacheMaxAgeMs
                && (age < root.refreshMinutes * 60000 || _currentFromForecast(held.raw))) {
            root._rawWeather = held.raw;
            root.applyWeather(root.convertUnits(held.raw));
            root.lastGoodFetch = held.fetched;
            root.lastGoodFetchSource = plan.source;
            root.lastGoodFetchKey = plan.cacheKey;
            root._loadedKey = plan.cacheKey;   // what the model holds now (see _loadedKey)
        }
        fetchWeather();
    }

    function fetchWeather(failoverSourceId) {
        if (!root.hasLocation) { root.loading = false; return; }
        var isFailover = typeof failoverSourceId === "string" && failoverSourceId.length > 0;
        var plan = _requestPlan(isFailover ? failoverSourceId : undefined);
        if (!plan) return;
        loading = true;
        var p = plan.provider, ctx = plan.ctx, url = plan.url;
        // Abandon any still-in-flight request first. At boot the free-running
        // boot probe (below) re-fires on its OWN schedule whether or not the
        // previous attempt's callbacks ever returned, so without this an attempt
        // hung on a half-up route would leak one socket per probe tick.
        // Quietly: its abort ends it with HTTP 0, which it would take for a failure,
        // and clear `loading` while this one is still on its way.
        if (root._wxhr) {
            root._wxhr.onreadystatechange = null;
            root._wxhr.ontimeout = null;
            try { root._wxhr.abort(); } catch (e) {}
        }
        var xhr = new XMLHttpRequest();
        root._wxhr = xhr;
        // Belt-and-suspenders fast-fail. At login the interface can be up while
        // the route isn't ready (e.g. a VPN tunnel mid-handshake): the connect
        // then HANGS instead of returning HTTP 0. We set a timeout, but a connect
        // stuck in the SYN/black-hole phase doesn't reliably honour xhr.timeout —
        // so requestTimeout (below) fails it on its own clock, which also lets the
        // failover run, and the boot probe keeps retrying regardless of whether
        // this request ever calls back.
        var done = false;
        function failWeather(why) {
            if (done) return;
            done = true;
            requestTimeout.stop();
            // Transparent automatic failover to the configured alternative source
            // when the primary request fails (HTTP error, timeout, or parse error).
            if (!isFailover && root.hasAlternative) {
                var fb = root._fallbackSourceId(plan.source);
                if (fb) {
                    console.log("Weather:", why, "— falling back to", fb);
                    if (bootProbe.running) bootProbe.restart();
                    root.fetchWeather(fb);
                    return;
                }
            }
            root.loading = false;
            root.fetchFailing = true;
            loadingWatchdog.stop();
            console.log("Weather:", why);   // probe re-fires on its own timer
        }
        xhr.timeout = 8000;
        xhr.ontimeout = function () { failWeather("timeout"); };
        // The same deadline on our own clock, for the connect xhr.timeout misses.
        // Only the latest request's: one abandoned above never fails over.
        root._failPending = failWeather;
        requestTimeout.restart();
        var cacheKey = plan.cacheKey;
        root._fetchingKey = cacheKey;
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE || done) return;
            // 304: our copy is still the current forecast. Nothing to parse — just
            // stamp the success so the staleness marker clears, exactly as a 200 would.
            if (xhr.status === 304) {
                done = true;
                root.loading = false;
                root.fetchFailing = false;
                loadingWatchdog.stop();
                requestTimeout.stop();
                root._probeUntilOk = false;
                root._failoverSourceId = isFailover ? plan.source : "";
                root.lastGoodFetch = Date.now();
                root.lastGoodFetchSource = plan.source;
                root.lastGoodFetchKey = cacheKey;
                root._touchCache(cacheKey, root.lastGoodFetch);
                var held = root._heldForecasts[plan.source];
                if (held && held.key === cacheKey) held.fetched = root.lastGoodFetch;
                root._fetchSecond();
                return;
            }
            if (xhr.status !== 200) {
                failWeather("HTTP " + xhr.status);   // network likely not up yet (boot)
                return;
            }
            var parsed;
            try {
                parsed = p.parse(xhr.responseText, ctx);
            } catch (e) {
                failWeather("parse error: " + e);
                return;
            }
            done = true;
            root.loading = false;
            loadingWatchdog.stop();
            requestTimeout.stop();
            root._probeUntilOk = false;   // a resume-armed retry has landed
            root._failoverSourceId = isFailover ? plan.source : "";
            root._rawWeather = parsed;
            root.applyWeather(root.convertUnits(root._rawWeather));
            root.lastGoodFetch = Date.now();   // stamp success → clears the stale marker
            root.lastGoodFetchSource = plan.source;
            root.lastGoodFetchKey = cacheKey;
            root.fetchFailing = false;
            root._loadedKey = cacheKey;        // the model now holds THIS source's data
            var lm = "";
            if (p.conditional) {
                lm = xhr.getResponseHeader("Last-Modified") || "";
                // Only remember it once the body PARSED — caching a validator for
                // data we failed to read would lock us into 304s forever.
                if (lm) root._lastModified[cacheKey] = lm;
            }
            root._saveCache(cacheKey, xhr.responseText, root.lastGoodFetch, lm);
            root._holdForecast(plan, root._rawWeather, root.lastGoodFetch);
            root._fetchSecond();
            // good data — weatherCode is now ≥ 0, so the boot probe stops
        };
        // Only revalidate when the model still holds THIS source's data — see _loadedKey.
        _sendRequest(xhr, plan, root._loadedKey === cacheKey);
        loadingWatchdog.restart();   // see the watchdog — this request may never call back
    }
    // Sends a plan's request (_requestPlan) as its provider asks for it. `holding`: what it
    // answered last is still here, so a 304 will do.
    function _sendRequest(xhr, plan, holding) {
        xhr.open("GET", plan.url);
        // Provider-required headers (met.no's terms demand an identifying
        // User-Agent; Qt 6's XHR does allow overriding it). Must come AFTER
        // open() — setRequestHeader on an unopened request is a no-op.
        var hdrs = plan.provider.requestHeaders || [];
        for (var i = 0; i < hdrs.length; ++i) {
            try { xhr.setRequestHeader(hdrs[i][0], hdrs[i][1]); } catch (e) {}
        }
        if (plan.provider.conditional && holding && root._lastModified[plan.cacheKey]) {
            try { xhr.setRequestHeader("If-Modified-Since", root._lastModified[plan.cacheKey]); } catch (e) {}
        }
        xhr.send();
    }

    // ── The graph's second forecast ───────────────────────────────────────
    // The forecast the source button would switch to, drawn by the Weather graph as a faint
    // line behind its curve when that is switched on (GraphReadingButton): where the two
    // part, the weather is uncertain. It is fetched after the one in use, and only while
    // the graph is the layout in use; whatever comes of it, the forecast in use is not
    // touched. It is held with the others (_heldForecasts), so a click on the source
    // button swaps the two at once.
    readonly property bool secondWanted: graphSecondSource && otherSource !== null && popupLayout === "graph"
    onSecondWantedChanged: if (secondWanted) {
        _secondFailedKey = "";   // (switched on again: another try, not what came of the last)
        Qt.callLater(root._fetchSecond);
    }
    // what its request answers for: another source, or another place, makes it another one
    readonly property string secondKey: {
        var plan = otherSource ? _requestPlan(otherSource.id) : null;
        return plan ? plan.cacheKey : "";
    }
    onSecondKeyChanged: if (secondWanted) Qt.callLater(root._fetchSecond)
    // Dropped once this old: compared with a fresh one, it would part from it by its age.
    readonly property int secondMaxAgeMs: 6 * 3600 * 1000
    readonly property bool _secondOutdated: {
        var _changes = _heldChanges, held = otherSource ? _heldForecasts[otherSource.id] : null;
        return !!held && _nowMs - held.fetched > secondMaxAgeMs;
    }
    // the forecast itself, as _holdForecast keeps it; null while there is none, or the
    // forecast in use is not here yet (a location just picked)
    readonly property var second: {
        var _changes = _heldChanges, held = otherSource ? _heldForecasts[otherSource.id] : null;
        var plan = held ? _requestPlan(sourceId) : null;
        return plan && plan.cacheKey === _loadedKey && held.key === secondKey && !_secondOutdated ? held : null;
    }
    property string _secondFailedKey: ""
    readonly property bool secondFailed: second === null && secondKey !== "" && (inFailover || _secondFailedKey === secondKey)
    property var _secondXhr: null
    property string _secondFetchingKey: ""
    function _fetchSecond() {
        // Not before the forecast in use is here for this same place (its fetch ends by
        // calling this): should that one fail, this source is asked in its stead, and once
        // is enough. And not when the other source is the one that has just failed.
        if (!secondWanted || inFailover) return;
        var inUse = _requestPlan(sourceId), plan = _requestPlan(otherSource.id);
        if (!inUse || inUse.cacheKey !== _loadedKey || !plan) return;
        var key = plan.cacheKey, held = _heldForecasts[plan.source];
        var holding = !!held && held.key === key;
        // a refresh fetches it again, but not the clicks that switch between the two
        if (holding && Date.now() - held.fetched < Math.min(5, root.refreshMinutes * 0.9) * 60000) return;
        if (_secondXhr) {
            if (_secondFetchingKey === key) return;
            _dropSecondRequest();
        }
        var xhr = new XMLHttpRequest();
        root._secondXhr = xhr;
        root._secondFetchingKey = key;
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            root._secondXhr = null;
            secondTimeout.stop();
            var why = "HTTP " + xhr.status;
            try {
                if (xhr.status === 304 && holding) {
                    held.fetched = Date.now();
                    ++root._heldChanges;
                    why = "";
                } else if (xhr.status === 200) {
                    root._holdForecast(plan, plan.provider.parse(xhr.responseText, plan.ctx), Date.now());
                    var lm = plan.provider.conditional ? xhr.getResponseHeader("Last-Modified") || "" : "";
                    if (lm) root._lastModified[key] = lm;
                    why = "";
                }
            } catch (e) { why = "parse error: " + e; }
            root._secondFailedKey = why ? key : "";
            if (why) console.log("Weather: second forecast,", plan.source + ":", why);
        };
        _sendRequest(xhr, plan, holding);
        secondTimeout.restart();
    }
    function _dropSecondRequest() {
        secondTimeout.stop();
        if (!_secondXhr) return;
        _secondXhr.onreadystatechange = null;   // its abort isn't an answer
        try { _secondXhr.abort(); } catch (e) {}
        _secondXhr = null;
    }
    Timer {
        id: secondTimeout
        interval: 8500   // as requestTimeout's
        onTriggered: { root._dropSecondRequest(); root._secondFailedKey = root._secondFetchingKey; }
    }

    // Its hours on the clock of the forecast in use (compare.js), in the user's units. The
    // providers' clocks differ where a location has no time zone saved (resolvedOffsetSeconds).
    function secondHours() {
        if (!second || !_rawWeather) return [];
        var shift = _secondShift();
        var raw = Object.assign({}, second.raw, {
            hourly: Compare.markSame(second.raw.hourly, _rawWeather.hourly, shift,
                                     ["temp", "feels", "wind", "pressure", "uv"])
        });
        var model = convertUnits(raw);
        return Compare.everyHour(model.hourly, model.daily, shift);
    }
    function _secondShift() {
        var d = (_rawWeather.utcOffsetSeconds - second.raw.utcOffsetSeconds) * 1000;
        return isNaN(d) ? 0 : d;
    }
    // What it says for the graph's hours (`hours` from secondHours), and for the
    // overview's days: see compare.js.
    function secondAlong(samples, hours, reading) {
        return Compare.along(samples, hours, reading, function (s, hour) {
            if (reading !== "pressure") return root.graphReadingValue(reading, s);
            // The surface pressure from its sea-level one, as the forecast in use works it
            // out: each puts the ground at a height of its own, which would set the two
            // apart whatever the weather.
            var share = root.pressureSurface ? hour.surfacePressure / hour.pressure : 1;
            return root.graphPressure(s.pressure * (share > 0 ? share : 1));
        });
    }
    function secondAlongDays(days, hours) {
        return Compare.alongDays(days, allHourly, hours,
                                 second && _rawWeather && _secondShift() === 0 ? convertUnits(second.raw).daily : null);
    }

    // ── Offline cache ─────────────────────────────────────────────────────
    // The last good response is kept per widget in QML's LocalStorage (an SQLite file
    // under ~/.local/share/plasmashell/QML/OfflineStorage). Right after a reboot the
    // network is often not up for a minute or two; instead of an empty panel and
    // popup, the widget starts from that copy — marked "Updated … ago" once it is old
    // enough to count as stale — and the boot probe keeps retrying until a live fetch
    // replaces it. The raw response is stored and parsed again on restore, so the
    // cache needs nothing from the model's format (whose NaNs JSON would not keep).
    // A copy older than cacheMaxAgeMs is ignored: by then it misleads more than helps.
    readonly property double cacheMaxAgeMs: 48 * 3600 * 1000
    function _cacheDb() {
        try {
            var db = LocalStorage.openDatabaseSync("KlimeWeather", "", "KlimeWeather forecast cache", 4000000);
            db.transaction(function (tx) {
                tx.executeSql("CREATE TABLE IF NOT EXISTS forecast(applet TEXT PRIMARY KEY, request TEXT, "
                              + "fetched REAL, lastModified TEXT, body TEXT)");
            });
            return db;
        } catch (e) {
            console.log("Weather: cache unavailable", e);
            return null;
        }
    }
    function _saveCache(key, body, fetchedMs, lastModified) {
        var db = _cacheDb();
        if (!db) return;
        try {
            db.transaction(function (tx) {
                tx.executeSql("INSERT OR REPLACE INTO forecast VALUES (?, ?, ?, ?, ?)",
                              [String(Plasmoid.id), key, fetchedMs, lastModified || "", body]);
            });
        } catch (e) { console.log("Weather: cache write failed", e); }
    }
    // A 304 confirmed the cached copy is still current: move its timestamp only.
    function _touchCache(key, fetchedMs) {
        var db = _cacheDb();
        if (!db) return;
        try {
            db.transaction(function (tx) {
                tx.executeSql("UPDATE forecast SET fetched = ? WHERE applet = ? AND request = ?",
                              [fetchedMs, String(Plasmoid.id), key]);
            });
        } catch (e) { console.log("Weather: cache write failed", e); }
    }
    // The cached copy's "current" block is a reading from when it was fetched, which
    // may be hours ago. Replace it with the forecast for the hour we are in now.
    // Returns false when the forecast no longer covers now (nothing sensible to show).
    function _currentFromForecast(raw) {
        var off = raw.utcOffsetSeconds;
        var now = isNaN(off) ? Date.now()
                             : Date.now() + off * 1000 + new Date().getTimezoneOffset() * 60000;
        var hs = raw.hourly || [];
        for (var i = 0; i < hs.length; ++i) {
            var s = hs[i];
            var span = Math.max(1, s.spanHours || 1);
            var start = new Date(s.time).getTime();
            if (now >= start && now < start + span * 3600000) {
                raw.current = {
                    temperature: s.temp, weatherCode: s.code, apparentTemp: s.feels,
                    humidity: s.humidity, dewPoint: s.dew, isDay: s.day, uvIndex: s.uv,
                    precipRate: isNaN(s.precipAmt) ? NaN : s.precipAmt / span,
                    windSpeed: s.wind, windGust: s.gust, cloudCover: s.cloud,
                    pressure: s.pressure, surfacePressure: s.surfacePressure, solarRad: s.solar
                };
                return true;
            }
        }
        return false;
    }
    function restoreCache() {
        var plan = _requestPlan();
        if (!plan || root.weatherCode >= 0) return;   // never over live data
        var db = _cacheDb();
        if (!db) return;
        var row = null;
        try {
            db.readTransaction(function (tx) {
                var rs = tx.executeSql("SELECT request, fetched, lastModified, body FROM forecast WHERE applet = ?",
                                       [String(Plasmoid.id)]);
                if (rs.rows.length) row = rs.rows.item(0);
            });
        } catch (e) { return; }
        // only the exact request it answered: same provider, same place
        if (!row || row.request !== plan.cacheKey || Date.now() - row.fetched > cacheMaxAgeMs) return;
        try {
            var raw = plan.provider.parse(row.body, plan.ctx);
            if (!_currentFromForecast(raw)) return;
            root._rawWeather = raw;
            root.applyWeather(root.convertUnits(raw));
            root.lastGoodFetch = row.fetched;
            root.lastGoodFetchSource = plan.source;
            root.lastGoodFetchKey = plan.cacheKey;
            // A conditional request can now confirm this copy with a 304 instead of
            // downloading it again (see _loadedKey).
            root._loadedKey = plan.cacheKey;
            if (row.lastModified) root._lastModified[plan.cacheKey] = row.lastModified;
            // Restored data has weatherCode >= 0, which would stop the boot probe; keep
            // it retrying until a live fetch lands, as after a resume.
            root._probeUntilOk = true;
        } catch (e) {
            console.log("Weather: cached forecast unreadable", e);
        }
    }

    // ── Severe-weather alerts (KDE FOSS Public Alert Server) ──────────────
    // Global, FOSS, privacy-focused (alerts.kde.org). Two steps: query a
    // deliberately COARSE grid cell (alertCellDeg) so the server learns only a
    // rough region — not the point — then pull each matching CAP 1.2 alert.
    // Anything but a clean result → no banner.
    readonly property real alertCellDeg: 0.6   // grid cell edge (~66 km); every point inside sends the same cell
    readonly property int  alertCap: 120       // most alerts read per refresh
    readonly property int  alertParallel: 20   // downloads in flight at once (see _fetchAlertDetails)
    function fetchAlerts() {
        if (!showAlerts || !hasLocation) { weatherAlerts = []; _alertCache = {}; return; }
        var lat = Plasmoid.configuration.latitude;
        var lon = Plasmoid.configuration.longitude;
        if (lat === undefined || lon === undefined || isNaN(lat) || isNaN(lon)) return;
        // cached results hold the point-in-polygon verdict for ONE point
        var ck = lat + "," + lon;
        if (ck !== _alertCacheKey) { _alertCache = {}; _alertCacheKey = ck; }
        // Snap to a FIXED grid, not a box centred on the point: a centred box's
        // (min+max)/2 hands the server the point itself (to whatever precision it is
        // rounded to). A grid cell is the same for every point inside it, so only the
        // cell leaves the machine; the exact point stays local (point-in-polygon). The
        // cell always holds the point, so every alert covering it still comes back.
        var c = alertCellDeg;
        var latMin = Math.floor(lat / c) * c;
        var lonMin = Math.floor(lon / c) * c;
        var gen = ++root._alertGen;   // this fetch's id; a newer one supersedes it
        var url = "https://alerts.kde.org/alert/area"
                + "?min_lat=" + Math.max(-90,  latMin).toFixed(3)
                + "&max_lat=" + Math.min(90,   latMin + c).toFixed(3)
                + "&min_lon=" + Math.max(-180, lonMin).toFixed(3)
                + "&max_lon=" + Math.min(180,  lonMin + c).toFixed(3);
        var xhr = new XMLHttpRequest();
        xhr.timeout = 8000;   // don't hang on a half-up route at boot (see fetchWeather)
        // A failed fetch keeps the alerts shown, as a failed weather fetch keeps the
        // forecast: clearing them took a warning off the header for a network blip,
        // e.g. while Wi-Fi came back after a resume, until the next fetch. Only an
        // answer from the server (or a new location, or alerts turned off) clears them.
        xhr.ontimeout = function () {};
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (gen !== root._alertGen) return;   // a later fetch already started → drop this
            if (xhr.status !== 200) return;
            var ids;
            try { ids = JSON.parse(xhr.responseText) || []; }
            catch (e) { return; }
            if (!ids.length) { root.weatherAlerts = []; root._alertCache = {}; return; }
            // The list is in no particular order (not by date), so a cap cuts alerts at
            // random — it was 12, and one storm can put dozens in a cell: Bare Weather
            // counted 41 in one over Brussels (KMI sends one per province per update).
            ids = ids.slice(0, root.alertCap);
            var keep = {};
            ids.forEach(function (id) { keep[id] = true; });
            for (var id in root._alertCache) if (!keep[id]) delete root._alertCache[id];   // gone from the list
            root._fetchAlertDetails(ids, gen);
        };
        xhr.open("GET", url);
        xhr.send();
    }
    // Pull each CAP alert by id, parse, and publish once the whole batch is in. An alert
    // never changes under its id (an update or cancel arrives as a NEW alert), so one
    // already read is answered from _alertCache and a refresh downloads only the new
    // ids. Downloads run alertParallel at a time: all at once, the 8 s timeout (which
    // starts at send) also counted the wait in line, and a big batch on a slow link
    // lost its last alerts silently.
    function _fetchAlertDetails(ids, gen) {
        var results = [], todo = [];
        ids.forEach(function (id) {
            if (id in root._alertCache) { var hit = root._alertCache[id]; if (hit) results.push(hit); }
            else todo.push(id);
        });
        function publish() {
            var shown = root._newestVersions(results);
            root.weatherAlerts = shown;
            root._notifyNewAlerts(shown);
        }
        var pending = todo.length, next = 0;
        if (!pending) { publish(); return; }
        function start() {
            if (gen !== root._alertGen || next >= todo.length) return;
            var id = todo[next++], x = new XMLHttpRequest(), fin = false;
            // a hung detail would never decrement `pending`, so results never
            // publish — time it out and count it as a skipped (failed) detail.
            function settle(use) {
                if (fin || gen !== root._alertGen) return;   // superseded/done → drop
                fin = true;
                if (use && x.status === 200) {
                    var a = root._parseCapAlert(x.responseText);
                    if (a) a.id = id;
                    // null too: "not one to show here" is worth remembering. Failures
                    // are not cached, so they retry on the next refresh.
                    root._alertCache[id] = a;
                    // store the FULL set; the minimum-severity filter is applied at
                    // display time (displayAlerts) so the level can change live
                    if (a) results.push(a);
                }
                if (--pending === 0) publish();
                else start();
            }
            x.timeout = 8000;
            x.ontimeout = function () { settle(false); };
            x.onreadystatechange = function () {
                if (x.readyState !== XMLHttpRequest.DONE) return;
                settle(true);
            };
            // no trailing slash: /alert/{id} 301-redirects to the raw CAP file
            // (QML XHR follows the same-origin redirect automatically)
            x.open("GET", "https://alerts.kde.org/alert/" + encodeURIComponent(id));
            x.send();
        }
        for (var k = 0; k < Math.min(root.alertParallel, todo.length); ++k) start();
    }
    // Agencies re-send a warning on every update, and the copies linger until they
    // expire (KMI/Belgium: 7 of one rain warning). So of the alerts with the same event
    // and headline whose times overlap, only the newest <sent> stays. Overlapping only:
    // DWD's headline doesn't name the place or the night ("Amtliche WARNUNG vor
    // FROST"), and tonight's frost must not hide behind tomorrow night's. A copy that
    // goes gives the one kept its area names: NWS sends one copy per forecast zone
    // (seven of one Wind Advisory around Los Angeles), and the box names them all.
    function _newestVersions(list) {
        // an alert's time: from its onset (else when it was sent) until the event ends
        // (else the message expires; open-ended without either). One that would end
        // before it starts (a NWS watch sent days ahead expires at the next update) is
        // its onset alone, which still meets a span around it, or its own twin.
        function from(a)  { return new Date(a.starts).getTime() || a.sent; }
        function until(a) {
            return Math.max(new Date(a.eventEnd).getTime() || new Date(a.expires).getTime() || Infinity, from(a));
        }
        function overlap(a, b) {
            var af = from(a), au = until(a), bf = from(b), bu = until(b);
            if (af === au || bf === bu) return af <= bu && bf <= au;
            return af < bu && bf < au;
        }
        // newest first; copies sent together in id order, so a refresh keeps the same one
        var byNewest = list.slice().sort(function (a, b) {
            return b.sent - a.sent || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
        });
        var kept = [];
        byNewest.forEach(function (a) {
            for (var i = 0; i < kept.length; ++i) {
                var k = kept[i];
                if (k.event === a.event && k.headline === a.headline && overlap(a, k)) {
                    (a.areas || []).forEach(function (n) { if (k.areas.indexOf(n) < 0) k.areas.push(n); });
                    return;
                }
            }
            // a copy, so the merged names stay out of _alertCache's parsed alerts
            kept.push(Object.assign({}, a, { areas: (a.areas || []).slice() }));
        });
        return kept;
    }
    // ── Alert notifications ───────────────────────────────────────────────
    // "Notify about new alerts" (General): every alert the widget shows goes to
    // Plasma's notifications once, as it first comes in. The ones already announced
    // are remembered in LocalStorage — across restarts, and shared by every
    // KlimeWeather on the desktop, so two widgets for one place don't both announce
    // it — for as long as they keep being fetched, and alertMemoryMs after, so a
    // failed fetch doesn't make an alert new again. An update from the agency is a
    // new alert (CAP gives it a new identifier), and is announced as one.
    readonly property bool alertNotifications: Plasmoid.configuration.alertNotifications ?? true
    readonly property double alertMemoryMs: 3 * 24 * 3600 * 1000
    function _notifyNewAlerts(alerts) {
        if (!alertNotifications || !showAlerts) return;
        var shown = alerts.filter(function (a) { return !!a.id && root._alertShown(a); });
        var db = _cacheDb(), fresh = [], now = Date.now();
        if (!db) return;   // nothing remembered → nothing announced, rather than every fetch
        try {
            db.transaction(function (tx) {
                tx.executeSql("CREATE TABLE IF NOT EXISTS notifiedAlerts(id TEXT PRIMARY KEY, seen REAL)");
                for (var i = 0; i < shown.length; ++i) {
                    if (tx.executeSql("SELECT id FROM notifiedAlerts WHERE id = ?", [shown[i].id]).rows.length === 0)
                        fresh.push(shown[i]);
                    tx.executeSql("INSERT OR REPLACE INTO notifiedAlerts VALUES (?, ?)", [shown[i].id, now]);
                }
                tx.executeSql("DELETE FROM notifiedAlerts WHERE seen < ?", [now - root.alertMemoryMs]);
            });
        } catch (e) {
            console.log("Weather: alert notifications unavailable", e);
            return;
        }
        // the most severe last, so it lands on top of the others
        fresh.sort(function (a, b) { return root.alertRank(a.severity) - root.alertRank(b.severity); });
        fresh.forEach(function (a) { root._sendAlertNotification(a); });
    }
    // Plain text for the notification's body, which takes a little HTML.
    function _notifyEscape(s) {
        return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }
    function _sendAlertNotification(a) {
        // the headline, where it says more than the event's name; where and until when;
        // and the start of the description, the rest a click away in the popup
        var lines = [];
        if (a.headline && a.headline !== a.event) lines.push(a.headline);
        var until = alertEnds(a);
        lines.push(until ? i18n("%1, until %2", locationShortName, until) : locationShortName);
        var desc = a.description ? _flowAlert(a.description) : "";
        if (desc.length > 300) desc = desc.substring(0, 300).replace(/\s+\S*$/, "") + "…";
        if (desc) lines.push(desc);
        var n = alertNotificationComponent.createObject(root, {
            title: a.event || i18n("Weather alert"),
            text: lines.map(root._notifyEscape).join("\n"),
            // an extreme alert stays until dismissed, and shows through Do Not Disturb
            urgency: a.severity === "Extreme" ? Notification.CriticalUrgency
                   : a.severity === "Severe" ? Notification.HighUrgency : Notification.NormalUrgency
        });
        if (!n) return;
        // shown as from KlimeWeather, not from Plasma's own notifications
        n.setHint("x-kde-display-appname", "KlimeWeather");
        n.sendEvent();
    }
    Component {
        id: alertNotificationComponent
        Notification {
            componentName: "plasma_workspace"
            eventId: "notification"
            iconName: "dialog-warning"
            autoDelete: true
            // a click opens the popup, where the alert's whole text is
            defaultAction: NotificationAction {
                label: i18n("Show")
                onActivated: root.expanded = true
            }
        }
    }

    // CAP 1.2 XML → our alert object. CAP carries one <info> per language; pick
    // the UI language, else English, else the first. (Lightweight regex parse —
    // CAP's structure is regular and QML's XML DOM is awkward with namespaces.)
    function _xmlUnescape(s) {
        return s.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"")
                .replace(/&#39;/g, "'").replace(/&apos;/g, "'").replace(/&amp;/g, "&");
    }
    function _capTag(s, tag) {
        var m = s.match(new RegExp("<" + tag + "\\b[^>]*>([\\s\\S]*?)<\\/" + tag + ">"));
        return m ? root._xmlUnescape(m[1].trim()) : "";
    }
    // value of a CAP <parameter> by name ("" if absent)
    function _capParam(s, name) {
        var m = s.match(new RegExp("<valueName>" + name + "</valueName>\\s*<value>([\\s\\S]*?)</value>", "i"));
        return m ? root._xmlUnescape(m[1].trim()) : "";
    }
    // ray-cast point-in-polygon. polyStr is a CAP <polygon> ("lat,lon lat,lon …").
    // Runs locally on our exact config coords — nothing is sent.
    function _pointInRing(lon, lat, polyStr) {
        var pts = polyStr.replace(/<\/?polygon>/g, "").trim().split(/\s+/);
        var c = false, n = pts.length;
        for (var i = 0, j = n - 1; i < n; j = i++) {
            var pi = pts[i].split(","), pj = pts[j].split(",");   // CAP order = lat,lon
            var yi = +pi[0], xi = +pi[1], yj = +pj[0], xj = +pj[1];
            if (((yi > lat) !== (yj > lat)) && (lon < (xj - xi) * (lat - yi) / (yj - yi) + xi)) c = !c;
        }
        return c;
    }
    function _parseCapAlert(xml) {
        // Only real warnings: not a test or an exercise (<status>), and not a
        // cancellation — the server keeps a Cancel message as an alert of its own
        // (DWD sends them), which shown would read as the warning it calls off.
        var status = root._capTag(xml, "status");
        if (status && status !== "Actual") return null;
        var msgType = root._capTag(xml, "msgType");
        if (msgType && msgType !== "Alert" && msgType !== "Update") return null;
        var infos = xml.match(/<info\b[\s\S]*?<\/info>/g);
        if (!infos || !infos.length) return null;
        var want = Qt.locale().name.substring(0, 2).toLowerCase();
        var chosen = null, english = null;
        for (var i = 0; i < infos.length; ++i) {
            var lang = (root._capTag(infos[i], "language") || "").substring(0, 2).toLowerCase();
            if (lang === want) { chosen = infos[i]; break; }
            if (lang === "en" && !english) english = infos[i];
        }
        var blk = chosen || english || infos[0];
        // Local point-in-polygon filter, area by area: if the block carries polygon
        // geometry, drop the alert unless our EXACT point is inside one. Kills
        // neighbour-area false positives (a watch clipping the coarse query box).
        // Geocode-only areas have no polygon to test → they stay (box behaviour,
        // can't do better). The names of the areas that count are kept for the hover
        // box: the server gives NWS alerts their whole county's outline (from the SAME
        // code), not their zone's, so in Los Angeles every zone of the county passes,
        // and only the name tells which part of it an alert is for.
        var plat = Plasmoid.configuration.latitude;
        var plon = Plasmoid.configuration.longitude;
        var areas = blk.match(/<area\b[\s\S]*?<\/area>/g) || [blk];
        var hit = [], open = [], polygons = false, inAny = false, hasOpen = false;
        function addAreaNames(dst, raw) {
            if (!raw) return;
            var parts = raw.split(/\s*;\s*/);
            for (var k = 0; k < parts.length; ++k) {
                var s = parts[k].trim();
                if (s && dst.indexOf(s) < 0) dst.push(s);
            }
        }
        for (var r = 0; r < areas.length; ++r) {
            var name = root._capTag(areas[r], "areaDesc");
            var polys = areas[r].match(/<polygon>[\s\S]*?<\/polygon>/g);
            if (!polys || !polys.length) { hasOpen = true; addAreaNames(open, name); continue; }
            polygons = true;
            for (var p = 0; p < polys.length; ++p)
                if (root._pointInRing(plon, plat, polys[p])) { inAny = true; addAreaNames(hit, name); break; }
        }
        if (polygons && !inAny && !hasOpen) return null;
        var names = inAny ? hit : open;
        var ev = root._capTag(blk, "event");
        var onset = root._capTag(blk, "onset");
        var expires = root._capTag(blk, "expires");
        // when the event itself ends: <expires> is when the MESSAGE runs out, and NWS
        // sets it to the next update, so a watch sent days ahead even expires before its
        // onset. NWS says the event's end in this parameter; other senders mean both.
        var rawEventEnd = root._capParam(blk, "eventEndingTime");
        var eventEnd = rawEventEnd && !isNaN(new Date(rawEventEnd).getTime()) ? rawEventEnd : "";
        // Some senders tag their lowest "green / no action" level Moderate in <severity>
        // (KMI Belgium's awareness_level "1; Green; Minor", GDACS's alertlevel "Green"),
        // which would headline it as a real warning. Trust the colour: green → Minor.
        var green = /^(1;|green\b)/i.test(root._capParam(blk, "awareness_level") || root._capParam(blk, "alertlevel"));
        return {
            sent:        new Date(root._capTag(xml, "sent")).getTime() || 0,   // top-level; ms, for _newestVersions
            event:       ev,
            severity:    green ? "Minor" : (root._capTag(blk, "severity") || "Unknown"),
            urgency:     root._capTag(blk, "urgency"),
            headline:    root._capTag(blk, "headline") || ev,
            areas:       names,   // the <areaDesc>s around us (or all, without polygons)
            starts:      onset || root._capTag(blk, "effective") || "",   // for _newestVersions and the order
            eventEnd:    eventEnd,   // NWS's end of the event ("" elsewhere), for _newestVersions
            ends:        eventEnd || expires || onset || "",   // the "until" shown
            expires:     expires || "",   // real CAP <expires>, for the expiry filter (ends may fall back to onset)
            description: root._capTag(blk, "description") || "",
            instruction: root._capTag(blk, "instruction") || ""
        };
    }

    // Rain and snow mixed (WMO 68/69), or in showers (83/84): sleet. Neither provider
    // sends these: Met Norway's sleet symbols are mapped to them, and precipAwareCode
    // turns rain in the few degrees above freezing into them. Freezing rain (56/57,
    // 66/67) is another thing: rain that freezes as it lands.
    function isSleetCode(code) {
        return code === 68 || code === 69 || code === 83 || code === 84;
    }

    // ── WMO weather code → human text ─────────────────────────────────────
    function conditionText(code, day) {
        if (code === 0 || code === 1)      return (day === 0) ? i18n("Clear night") : i18n("Clear sky");
        if (code === 2)                    return i18n("Partly cloudy");
        if (code === 3)                    return i18n("Overcast");
        if (code === 45 || code === 48)    return i18n("Fog");
        if (code === 56 || code === 57 || code === 66 || code === 67) return i18n("Freezing rain");
        if (code === 68 || code === 69)    return i18n("Sleet");
        if (code === 83 || code === 84)    return i18n("Sleet showers");
        if (code >= 51 && code <= 67)      return i18n("Rain");
        if (code >= 71 && code <= 77)      return i18n("Snow");
        if (code >= 80 && code <= 82)      return i18n("Showers");
        if (code === 85 || code === 86)    return i18n("Snow showers");
        if (code >= 95)                    return i18n("Thunderstorm");
        return "—";
    }

    // ── Icon packs (registry) ─────────────────────────────────────────────
    // Each entry says how to turn a WMO code into an icon source:
    //   dir        → a bundled Meteocons style, with the wi-* stem names below
    //                in <dir>static/ and their SMIL-animated twins in <dir>animated/
    //   light:true → the same again in <dir>light/ for a light theme (lightTheme):
    //                the near-white clouds and fog outlined, or in line's case drawn
    //                grey, else all but lost on a light background (meteocons_packs.py)
    //   mask:true  → one-colour artwork, drawn in the theme's text colour
    //   theme:true → freedesktop "weather-*" names from the user's icon theme
    //                (no bundled files; follows the desktop theme)
    //   custom     → the user's own folder of wi-*.svg files
    // Adding a pack = one entry here (+ its files under contents/icons/).
    readonly property var iconPacks: ({
        "meteocons-fill":       { dir: "../icons/meteocons/fill/",       animated: true, light: true },
        "meteocons-flat":       { dir: "../icons/meteocons/flat/",       animated: true, light: true },
        "meteocons-line":       { dir: "../icons/meteocons/line/",       animated: true, light: true },
        "meteocons-monochrome": { dir: "../icons/meteocons/monochrome/", animated: true, mask: true },
        "system":               { theme: true, animated: false },
        "custom":               { custom: true, ext: ".svg", animated: false }
    })
    // "basmilius", the pack these replaced (Meteocons too: flat stills, and fill
    // animations baked to WebP), and anything unknown fall back to the fill style.
    readonly property string iconPackId: iconPacks[Plasmoid.configuration.iconPack]
                                         ? Plasmoid.configuration.iconPack : "meteocons-fill"
    readonly property var _pack: iconPacks[iconPackId]
    // A light theme: dark text in the full view. The colour packs show their light sets
    // (iconPacks), and the flat Element icons' cloud its outline (_tintedIcon).
    readonly property bool lightTheme: _isDark(viewTextColor)
    function _isDark(c) {
        return Kirigami.ColorUtils.brightnessForColor(c) === Kirigami.ColorUtils.Dark;
    }
    // the outline round a white cloud on a light theme: Meteocons' own edge of a grey
    // cloud (LIGHT_OUTLINE in tools/icon-pipeline/meteocons_packs.py)
    readonly property color lightCloudOutline: "#94A3B8"
    // the line style's white clouds and fog on a light theme (LIGHT_LINE, ibid.)
    readonly property color lightLineColor: "#7C8BA1"
    // A bundled pack's folder, its light set's on a light theme (or an explicit
    // local-surface override, so the panel bar and hover tooltip keep their own
    // light-theme outlines when fadedLightText turns the popup dark).
    function _packDir(pack, isLight) {
        var light = (isLight !== undefined) ? isLight : lightTheme;
        return Qt.resolvedUrl(pack.dir) + (pack.light && light ? "light/" : "");
    }
    // true when the active pack uses theme names (needs Kirigami.Icon, not Image)
    readonly property bool iconPackIsTheme: _pack.theme === true
    // one of the bundled Meteocons styles (their proportions drive iconZoom & co.)
    readonly property bool iconPackIsMeteocons: _pack.dir !== undefined
    // one-colour artwork that views tint with the theme's text colour
    readonly property bool iconPackIsMask: _pack.mask === true
    // The weather as a Weather Element shows it — the "Weather and temperature" element
    // — chosen by that place's "Use colored icons": in colour the Element icon pack's
    // own style (Meteocons' flat or line weather icons, or the custom Element folder's
    // wi-*.svg), without it Meteocons' monochrome icons in the text colour. The pack to
    // draw from, or null for the custom Element folder, whose missing icons — and a
    // custom pack with no folder — show the Weather icon pack's instead (conditionIcon).
    // The panel's weather icon takes it only where the Weather icon pack is monochrome
    // (PanelElement). `detailed`: as the Detailed view shows it, from its own pack.
    function elementWeatherPack(colored, detailed) {
        if (!colored) return iconPacks["meteocons-monochrome"];
        var pack = detailed ? detailedIconPack : readingIconPack;
        if (pack === "meteocons-line") return iconPacks["meteocons-line"];
        if (pack === "custom") return null;
        return iconPacks["meteocons-flat"];
    }
    function elementWeatherIcon(code, day, cloudCover, colored, stemOverride, isLight, detailed) {
        if (code < 0) return "weather-none-available";
        var stem = stemOverride || conditionStem(code, day, cloudCover);
        var pack = elementWeatherPack(colored, detailed), dir = detailed ? detailedIconDir : readingIconDir;
        if (pack) return _packDir(pack, isLight) + "static/" + stem + ".svg";
        if (!dir) return conditionIcon(code, day, cloudCover, stemOverride, isLight);
        // a file URL (the settings store one; a hand-written path becomes one), which
        // ConditionIcon tells from an icon-theme name
        return (dir.charAt(0) === "/" ? "file://" : "") + dir + "/" + stem + ".svg";
    }
    // its animated twin, "" for the custom Element folder (no animations)
    function elementWeatherIconAnimated(code, day, cloudCover, colored, isLight, detailed) {
        var pack = elementWeatherPack(colored, detailed);
        if (code < 0 || !pack) return "";
        return _packDir(pack, isLight) + "animated/" + conditionStem(code, day, cloudCover) + ".svg";
    }
    // The popup's shared animated icons (AnimatedIconCache), set by the full
    // representation it lives in; null until then, and in the panel.
    property var iconCache: null

    // Probability-aware icon code: when an hour's chance of precipitation is high
    // (≥ rainIconThreshold) but its weather_code is only clear/cloudy, show a rain
    // icon. Open-Meteo's deterministic code can read "cloudy" through a likely-rain
    // stretch (it even alternates drizzle/overcast hour-to-hour) while the chance
    // stays high — the chance is the steadier signal, so the icon follows it.
    readonly property int  rainIconThreshold: 60     // chance% — NWS "likely" line
    readonly property real rainAmountThreshold: 0.1  // mm — any predicted precip counts
    // chance% at/under which a card shows NO precip — both the blue rain wash
    // (FullView's rainTideFloor reads this) and the per-hour precip% readout. One
    // source so the tint and the number can never disagree about "is it raining".
    // 20 = NWS "Slight Chance" line (its first firm precip wording); pairs with
    // rainIconThreshold's 60 = NWS "Likely". See DEVELOPMENT for the PoP table.
    readonly property real precipDisplayFloor: 20

    // ── Precipitation chance vs. amount ──────────────────────────────────
    // Not every provider publishes a CHANCE of precipitation. met.no only does for
    // the Nordic region — anywhere else every sample carries an amount but no
    // probability at all. Both helpers below decide from the SAMPLE, never from the
    // provider's name, so any provider (or any individual hour) that lacks a chance
    // gets the same treatment automatically.
    //
    // Does this sample carry a real chance of precipitation? Where it doesn't, a
    // missing value must not be read as 0% and printed.
    function hasPrecipChance(s) { return !!s && !isNaN(s.precip); }
    // Amount (mm) that paints the rain wash as heavily as a 100% chance would.
    readonly property real precipWashFullMm: 2.5
    // The rain WASH intensity for a sample, on the same 0-100 scale as a chance, so
    // the graph band and the card background keep one pipeline for both kinds of
    // provider. A real chance is used exactly as before. Without one, the amount
    // stands in, linearly: 2.5 mm or more is full intensity, 1.25 mm is half.
    // Amount and chance are different quantities — this is purely so a location
    // without a chance still shows its rain, not a claim that one implies the other.
    // An hour the graph stretched out of a 6-hour block carries a smooth shape for the
    // curve (precipCurve / precipAmtCurve, see grid.js); the wash follows that, while
    // the printed readouts keep the block's own figures.
    function precipWashPct(s) {
        if (!s) return 0;
        if (!isNaN(s.precip))
            return (s.precipCurve !== undefined && !isNaN(s.precipCurve)) ? s.precipCurve : s.precip;
        var amt = (s.precipAmtCurve !== undefined && !isNaN(s.precipAmtCurve)) ? s.precipAmtCurve : s.precipAmt;
        if (!isNaN(amt))
            return Math.min(100, Math.max(0, amt) / precipWashFullMm * 100);
        return 0;
    }
    // Real precipitation — at least rainAmountThreshold (0.1 mm), the same line the
    // icons use for "it rains" — on a sample with no chance to show for it. Such an
    // hour is raining and says so in its amount, but its amount-derived wash can still
    // fall under a view's display floor (up to 0.5 mm maps to 20% or less). Views use
    // this to give it at least their faintest rain treatment rather than none.
    function precipWithoutChance(s) {
        return !!s && isNaN(s.precip) && !isNaN(s.precipAmt) && s.precipAmt >= rainAmountThreshold;
    }
    readonly property real snowIconThreshold: 0.1    // cm/hr — at/above this it's snowing; show snow even over a RAIN code (marginal-temp mismatch)
    // cloud% at/above which DAYTIME snow drops the sun-and-cloud glyph for the
    // sun-free "overcast snow" icon — 85 = the METAR/WMO "overcast" (8/8) cutoff.
    readonly property real overcastCloudCover: 85
    // True only for daytime snow under (near-)full overcast — conditionStem gates
    // on it (→ wi-overcast-snow), and the static and animated icons share that
    // stem, so they can never disagree. Night snow is untouched.
    function isOvercastDaySnow(code, day, cloudCover) {
        return day !== 0
            && ((code >= 71 && code <= 77) || code === 85 || code === 86)
            && !isNaN(cloudCover) && cloudCover >= overcastCloudCover;
    }
    // Does the forecast's provider tell sleet from rain itself? met.no's symbols do
    // (lightsleet, sleetshowers, …), so its rain is rain; Open-Meteo's codes never
    // carry sleet, so its rain just above freezing is the one precipAwareCode turns
    // into sleet. A capability each provider declares (reportsSleet).
    readonly property bool providerReportsSleet: !!provider && provider.reportsSleet === true
    // Centimetres of snow per millimetre of water: Open-Meteo's snowfall is its snow's
    // water × 0.7 (its docs: 7 cm of snow = 10 mm of water), and MetNo.qml derives
    // met.no's snow at the same ratio (its own snowCmPerMm). precipAwareCode reads a
    // snowfall back as water with it.
    readonly property real snowCmPerMm: 0.7
    function precipAwareCode(code, precip, precipAmt, snow, temp) {
        var snowing = !isNaN(snow) && snow >= snowIconThreshold;
        var freezing = (units === "fahrenheit") ? 32 : 0;
        // Does this hour show precip at all? Either a precip weather_code, OR a
        // clear/cloudy code that a high chance / real amount upgrades to precip
        // (same test the chance-upgrade rule below uses). Both the sub-freezing
        // and mix-band rules need to fire on EITHER, else a cloudy-but-likely hour
        // slips past them and gets rain-upgraded.
        var precipCode = (code >= 51 && code <= 69) || (code >= 71 && code <= 86);
        var chanceUp   = code <= 3 && ((!isNaN(precip) && precip >= rainIconThreshold)
                                    || (!isNaN(precipAmt) && precipAmt >= rainAmountThreshold));
        var hasPrecip  = precipCode || chanceUp;
        var freezingRain = (code === 56 || code === 57 || code === 66 || code === 67);
        // a liquid code: rain, drizzle or rain showers (not freezing rain/drizzle)
        var liquid = !freezingRain && ((code >= 51 && code <= 65) || (code >= 80 && code <= 82));
        // At or below freezing, a liquid code with no snowfall to go with it is
        // FREEZING rain or drizzle: rain falling through a warm layer aloft onto
        // sub-zero ground, and the provider saying the precipitation is liquid. Open-
        // Meteo flags it with its own codes (56/57/66/67) only where the model has a
        // freezing-rain field (GFS has one, GEM and others not), and gives it as plain
        // rain or drizzle elsewhere. This used to force snow ("sub-freezing air can't
        // produce liquid rain"): Open-Meteo's archived forecast for the Montreal ice
        // storm of 5 April 2023 came out as hours of snow and no freezing rain at all.
        // Drizzle → 56 (57 when dense), rain and showers → 66 (67 when moderate or
        // heavy); conditionText reads all four "Freezing rain".
        // A liquid code that comes with snowfall goes by the snow's share of the
        // hour, as water (snowIsMost): freezing while the snow is at most half of it,
        // snow once it is more. So a 0.1 mm hour that is all snow (0.07
        // cm) reads snow, while 2 mm of freezing rain with that 0.07 cm in it stays
        // freezing rain — the hazard. Neither the 0.1 cm floor (a trace of snow in
        // real freezing rain read snow) nor "any snowfall" (a snow trace read freezing
        // rain) gets both. Without an amount to compare, only no snow at all is liquid.
        // Any other precipitation there is snow, as before: a snow code, or a cloudy
        // hour the chance upgrades (no phase given). Explicit freezing codes and sleet
        // (isSleetCode, met.no's) stay as they are: forecasts made as such.
        if (!isNaN(temp) && temp <= freezing && hasPrecip && !freezingRain && !isSleetCode(code)) {
            if (liquid && !isNaN(snow) && !snowIsMost(snow, precipAmt)) {
                if (code <= 55) return code === 55 ? 57 : 56;
                return (code === 61 || code === 80) ? 66 : 67;
            }
            return 71;                                // → snow icon (71–77 all map to snow)
        }
        // Just above freezing (~33–39 °F / 0–4 °C), a RAIN code is the dubious one:
        // liquid rain at near-freezing amid cold air is really wintry MIX (verified
        // across GFS/ECMWF/ICON/wttr/met.no — they split, two independents said
        // sleet). So a rain/drizzle/shower hour (or a cloudy hour chance-upgraded to
        // rain) in that band → sleet: 68, or 83 for showers (wi-sleet, "Sleet"). It was
        // 66 once, whose text is "Freezing rain": rain freezing as it lands, which this
        // guess never meant; an explicit freezing-rain code stays as it is. A SNOW code
        // here is left ALONE — it's a confident snow forecast, so consistent snow runs at 35–38 °F stay
        // snow instead of being blanket-converted to sleet. See DEVELOPMENT.
        // Only for a provider that doesn't tell sleet from rain itself (Open-Meteo):
        // met.no picks sleet with its own temperature thresholds, so its rain here
        // stays rain (providerReportsSleet).
        // Forecast snowfall wins over that guess, though not over an explicit freezing-
        // rain code: the snow rule below was written for just this band, and never
        // fired while this one came first.
        var mixCeil = (units === "fahrenheit") ? 39 : 4;
        var rainType = (code >= 51 && code <= 67) || (code >= 80 && code <= 82) || chanceUp;
        if (!providerReportsSleet && !isNaN(temp) && temp > freezing && temp <= mixCeil && rainType
                && (!snowing || freezingRain))
            return freezingRain ? code : (code >= 80 && code <= 82) ? 83 : 68;
        // Near freezing, Open-Meteo can return a RAIN weather_code while still
        // forecasting snowfall (cm). The amount is the honest signal, so trust it
        // over a rain/drizzle/showers code and show snow — keeping the icon in
        // step with the snow band tint, the snow labels, and the daily total. Not
        // over an explicit freezing-rain code, at any temperature: snow reported with
        // it is a mixed hour, and freezing rain is the part to warn of (it used to
        // turn the Montreal storm's two freezing-rain hours into snow).
        if (snowing && liquid)
            return 71;
        // only override a clear/cloudy code; a high CHANCE or a non-trivial
        // predicted AMOUNT both mean "show precip" (the amount catches hours where
        // Open-Meteo predicts real precip but leaves the chance/code understated).
        if (code <= 3 && ((!isNaN(precip) && precip >= rainIconThreshold)
                       || (!isNaN(precipAmt) && precipAmt >= rainAmountThreshold)))
            // if that precip is falling as snow, show snow — not rain
            return snowing ? 71 : 61;
        return code;
    }

    // ── WMO weather code → wi-* condition stem (night-aware) ──────────────
    // cloudCover (optional %) lets daytime snow swap the sun-and-cloud glyph for
    // the sun-free overcast-snow icon when the sky is (near-)fully overcast.
    function conditionStem(code, day, cloudCover) {
        var night = (day === 0);
        if (code === 0 || code === 1)      return night ? "wi-night-clear" : "wi-day-sunny";
        if (code === 2)                    return night ? "wi-night-alt-partly-cloudy" : "wi-day-cloudy";
        if (code === 3)                    return night ? "wi-night-cloudy" : "wi-cloudy";
        if (code === 45 || code === 48)    return night ? "wi-night-fog" : "wi-day-fog";
        // Daytime precip uses SUN-FREE stems (wi-rain/snow/sleet/thunderstorm) so a
        // 100%-overcast rain hour doesn't show a sun. Night keeps wi-night-alt-*, with
        // the moon.
        // freezing drizzle/rain (56/57/66/67) and sleet (isSleetCode) — the sleet glyph
        // (rain + snowflakes)
        if (code === 56 || code === 57 || code === 66 || code === 67 || isSleetCode(code))
            return night ? "wi-night-alt-sleet" : "wi-sleet";
        if (code >= 51 && code <= 67)      return night ? "wi-night-alt-rain" : "wi-rain";
        if (code >= 80 && code <= 82)      return night ? "wi-night-alt-rain" : "wi-rain";
        // overcast daytime snow drops the sun
        if ((code >= 71 && code <= 77) || code === 85 || code === 86)
            return night ? "wi-night-alt-snow"
                         : (isOvercastDaySnow(code, day, cloudCover) ? "wi-overcast-snow" : "wi-snow");
        if (code >= 95)                    return night ? "wi-night-alt-thunderstorm" : "wi-thunderstorm";
        return "wi-cloudy";
    }
    // ── WMO weather code → freedesktop "weather-*" name (System theme pack) ─
    function conditionStemFreedesktop(code, day) {
        var night = (day === 0);
        if (code === 0 || code === 1)   return night ? "weather-clear-night" : "weather-clear";
        if (code === 2)                 return night ? "weather-few-clouds-night" : "weather-few-clouds";
        if (code === 3)                 return "weather-many-clouds";
        if (code === 45 || code === 48) return "weather-fog";
        if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "weather-snow";
        if (code >= 95)                 return "weather-storm";
        // Breeze extension (not in the freedesktop standard set); sparse themes
        // without it fall back to their generic icon — acceptable for the rarer code.
        if (code === 56 || code === 57 || code === 66 || code === 67) return "weather-freezing-rain";
        if (isSleetCode(code))          return "weather-snow-rain";
        if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) return "weather-showers";
        return "weather-many-clouds";
    }
    // cloudCover (optional %) → daytime overcast snow gets the sun-free glyph.
    // stemOverride (optional) forces a specific wi-* stem for the bundled/custom
    // packs (e.g. the panel substituting its own overcast-night artwork); theme
    // packs ignore both since they use freedesktop names.
    function conditionIcon(code, day, cloudCover, stemOverride, isLight) {
        if (code < 0) return "weather-none-available";
        if (_pack.theme) return conditionStemFreedesktop(code, day);
        var stem = stemOverride || conditionStem(code, day, cloudCover);
        if (_pack.custom && Plasmoid.configuration.customIconDir)
            return Plasmoid.configuration.customIconDir + "/" + stem + _pack.ext;
        // bundled pack (or custom with no folder chosen → fall back to the fill style)
        return _packDir(_pack.dir ? _pack : iconPacks["meteocons-fill"], isLight) + "static/" + stem + ".svg";
    }
    // The animated twin of conditionIcon, or "" when the pack has none. Only
    // ConditionIcon asks for it, and only where a view animates icons.
    function conditionIconAnimated(code, day, cloudCover, isLight) {
        if (code < 0 || !_pack.animated) return "";
        return _packDir(_pack, isLight) + "animated/" + conditionStem(code, day, cloudCover) + ".svg";
    }
    // One-colour variant — the graph's day markers without their colours, which tint
    // it to the text colour: Meteocons' monochrome icon, or the system theme's or the
    // custom folder's own.
    function conditionIconMono(code, day, cloudCover, stemOverride) {
        if (code < 0) return "weather-none-available";
        if (_pack.theme) return conditionStemFreedesktop(code, day);
        var stem = stemOverride || conditionStem(code, day, cloudCover);
        if (_pack.custom && Plasmoid.configuration.customIconDir)
            return Plasmoid.configuration.customIconDir + "/" + stem + _pack.ext;
        return Qt.resolvedUrl(iconPacks["meteocons-monochrome"].dir) + "static/" + stem + ".svg";
    }

    // The clear-night moon artwork (wi-night-clear) packs more visual mass into its
    // box than other condition icons, so it reads oversized at the same pixel size.
    // Scale the HERO down for that condition only (both layouts multiply their hero
    // size by this); everything else stays 1.0.
    function heroScale(code, day) {
        // Other packs (system theme, custom folder) have their own proportions, so
        // render them at the plain configured size rather than leaking these factors.
        if (!iconPackIsMeteocons) return 1.0;
        var night = (day === 0);
        if (night && (code === 0 || code === 1)) return 0.90;   // tame the heavy clear-night moon
        return 1.10;                                            // all other conditions a touch larger
    }

    // Zoom that makes a Meteocons icon fill its box. The artwork covers only about
    // half of its 128-unit canvas, so it is drawn ~1.45× larger and centred (the
    // empty margins overflow harmlessly). Static and animated icons share their
    // geometry, so both take the same factor. Meteocons-only: theme and custom
    // packs fill their own boxes, so they stay 1.0.
    // Per-condition because the glyphs fill their box by very different amounts: the
    // clear-DAY sun already fills ~75 % (rays spread wide), so the full 1.45× makes it
    // overflow and read large — it needs much less zoom than the ~50 %-fill moon.
    function iconZoom(code, day, meteocons) {
        // the active pack's proportions, or the Meteocons icon shown regardless (`meteocons`)
        if (!(meteocons === undefined ? iconPackIsMeteocons : meteocons)) return 1.0;
        if (day !== 0 && (code === 0 || code === 1)) return 1.20;   // sunny: lands at ~0.90 of the box
        if (code === 45 || code === 48) return (232 / 160) * 1.15;  // fog: a touch larger (sun/moon cut at the fog bank reads small)
        return 232 / 160;                                           // others: ~1.45× to fill the empty box
    }

    // ── UV index and dew point → text with their level ───────────────────
    // The UV index's WHO category, and how muggy the air feels at a dew point — in the
    // bands of their colours (uvColor, dewBand), so the word changes with the colour.
    function uvLevel(uv) {
        var v = Math.round(uv * 10) / 10;
        return v <= 2  ? i18n("Low")
             : v <= 5  ? i18n("Moderate")
             : v <= 7  ? i18n("High")
             : v <= 10 ? i18n("Very High") : i18n("Extreme");
    }
    function dewLevel(d) {
        return [i18nc("@info how the air feels at a dew point", "Dry"),
                i18nc("@info how the air feels at a dew point", "Comfortable"),
                i18nc("@info how the air feels at a dew point", "Muggy"),
                i18nc("@info how the air feels at a dew point", "Oppressive")][dewBand(d)];
    }
    // "2.5 (Moderate)", "14° (Comfortable)": the value, alone in its colour when
    // `colored`, and its level after it (styled text). Without `withLevel` (the
    // panel's reading) just the value.
    function uvIndexText(uv, colored, withLevel) {
        if (isNaN(uv)) return "—";
        var s = "" + Math.round(uv * 10) / 10;
        var num = colored === true ? _tint(s, uvColor(uv), true) : s;
        return withLevel === false ? num : num + " (" + uvLevel(uv) + ")";
    }
    function dewPointText(d, colored, withLevel) {
        if (isNaN(d)) return "—";
        var s = tempStr(d);
        var num = colored === true ? _tint(s, dewColor(d), true) : s;
        return withLevel === false ? num : num + " (" + dewLevel(d) + ")";
    }
    // humidity, "75%": alone in its colour when `colored`
    function humidityText(h, colored) {
        if (isNaN(h)) return "—";
        var s = Math.round(h) + "%";
        return colored === true ? _tint(s, humidityColor(h), true) : s;
    }

    // ── Value colors ──────────────────────────────────────────────────────
    // Absolute cold-to-hot temperature ramp for the panel temperature label when
    // Appearance → Panel → Font color (Use weather-specific color) is enabled.
    // Dark and light panel palettes are selected from the panel's own textColor
    // so mixed desktop/panel themes (e.g. Breeze Twilight) always stay legible.
    readonly property var _panelTempRampDark: [
        [-10, [100, 181, 246]],   // icy blue
        [  0, [ 66, 165, 245]],   // cold blue
        [ 10, [ 77, 198, 200]],   // cool teal
        [ 18, [129, 199, 132]],   // mild green
        [ 26, [255, 183,  77]],   // warm amber
        [ 34, [255, 110,  64]],   // hot coral-orange
        [ 40, [239,  83,  80]]    // extreme heat red
    ]
    readonly property var _panelTempRampLight: [
        [-10, [ 25, 118, 210]],
        [  0, [ 30, 136, 229]],
        [ 10, [  0, 131, 143]],
        [ 18, [ 46, 125,  50]],
        [ 26, [198, 127,   0]],
        [ 34, [230,  81,   0]],
        [ 40, [198,  40,  40]]
    ]
    function panelTempColor(textColor, tempVal) {
        var fallback = (textColor !== undefined) ? textColor : Kirigami.Theme.textColor;
        var t = (tempVal !== undefined) ? tempVal : temperature;
        if (isNaN(t)) return fallback;
        var c = (units === "fahrenheit") ? (t - 32) * 5 / 9 : t;
        var ramp = _isDark(fallback) ? _panelTempRampLight : _panelTempRampDark;
        if (c <= ramp[0][0]) {
            var lo0 = ramp[0][1];
            return Qt.rgba(lo0[0] / 255, lo0[1] / 255, lo0[2] / 255, 1);
        }
        var last = ramp[ramp.length - 1];
        if (c >= last[0]) {
            var hi0 = last[1];
            return Qt.rgba(hi0[0] / 255, hi0[1] / 255, hi0[2] / 255, 1);
        }
        for (var i = 0; i < ramp.length - 1; ++i) {
            if (c >= ramp[i][0] && c <= ramp[i + 1][0]) {
                var f = (c - ramp[i][0]) / (ramp[i + 1][0] - ramp[i][0]);
                var a = ramp[i][1], b = ramp[i + 1][1];
                return Qt.rgba((a[0] + (b[0] - a[0]) * f) / 255,
                               (a[1] + (b[1] - a[1]) * f) / 255,
                               (a[2] + (b[2] - a[2]) * f) / 255, 1);
            }
        }
        return fallback;
    }
    // Feels-like: warm when apparent sits in the top half of today's range,
    // blue below — ratio-based, so it works in °C or °F without a fixed window.
    function feelsColor(val) {
        var ft = (val === undefined) ? apparentTemp : val;
        if (isNaN(ft) || isNaN(highTemp) || isNaN(lowTemp) || highTemp === lowTemp)
            return viewTextColor;
        var t = (ft - lowTemp) / (highTemp - lowTemp);
        return t >= 0.5 ? "#ff6e40" : "#42a5f5";
    }
    // Humidity: a "moisture" scale in four bands of the value as printed — low (under
    // 30%) sand, moderate (to 60%) teal, high blue, and very high (from 90%, near
    // saturation: mist, fog, rain) indigo. The colours read on a light theme as on a
    // dark one.
    readonly property var _humidityColors: ["#b8893a", "#1e9e8e", "#1e88e5", "#6673c6"]
    function humidityBand(h) {
        var r = Math.round(h);
        return r < 30 ? 0 : r <= 60 ? 1 : r < 90 ? 2 : 3;
    }
    function humidityColor(val) {
        var h = (val === undefined) ? humidity : val;
        return isNaN(h) ? viewTextColor : _humidityColors[humidityBand(h)];
    }
    // Dew point: how muggy the air feels, in the usual comfort bands of the value as
    // printed — dry (under 10 °C) sand, comfortable teal, muggy (from 16 °C) orange and
    // oppressive (from 21 °C) red. Each band has its name (dewLevel).
    readonly property var _dewColors: ["#b8893a", "#1e9e8e", "#ef6c00", "#e53935"]
    function dewBand(d) {
        var r = Math.round(d), c = (units === "fahrenheit") ? (r - 32) * 5 / 9 : r;
        return c < 10 ? 0 : c < 16 ? 1 : c < 21 ? 2 : 3;
    }
    function dewColor(val) {
        var d = (val === undefined) ? dewPoint : val;
        return isNaN(d) ? viewTextColor : _dewColors[dewBand(d)];
    }
    // UV: official WHO exposure-category colors (and uvLevel's categories).
    function uvColor(val) {
        var uv = (val === undefined) ? uvIndex : val;
        if (isNaN(uv)) return viewTextColor;
        uv = Math.round(uv * 10) / 10;   // as printed, so the colour and the level agree
        if (uv <= 2)  return "#43a047";
        if (uv <= 5)  return "#eab308";
        if (uv <= 7)  return "#fb8c00";
        if (uv <= 10) return "#e53935";
        return "#8e24aa";
    }

    // Location auto-detection is on-demand only — the config page's "Detect now"
    // button (Mullvad, no-logging). No startup detection: boot uses the stored
    // coordinates, so the widget never pings a geolocation service unprompted.
    Component.onCompleted: {
        // Re-check System Tray hosting in case containment wasn't attached at property init.
        if (!inSystemTray && _detectInSystemTray()) inSystemTray = true;
        _syncExtendedTooltip(false);
        _keepHiddenBackground();
        // The forecast settings that replaced older ones, carried over once from what
        // those held, which are then cleared so this happens only once (see main.xml).
        // Remove this, with the older settings, a release or two on.
        var c = Plasmoid.configuration;
        // The Open-Meteo model becomes the default forecast, and MET Norway, which the
        // source button used to switch to, stays the alternative — in use if it was.
        // Neither older setting shipped with another default, so here the default
        // means never chosen. (The default forecast first: a new one makes it the
        // forecast in use, see onDefaultSourceIdChanged.)
        if (c.openMeteoModel !== c.openMeteoModelDefault) {
            if (c.forecastSource === c.forecastSourceDefault)
                c.forecastSource = c.openMeteoModel;
            c.openMeteoModel = c.openMeteoModelDefault;
        }
        if (c.weatherProvider !== c.weatherProviderDefault) {
            if (c.weatherProvider === "metno")
                c.alternativeActive = true;
            c.weatherProvider = c.weatherProviderDefault;
        }
        // Air quality, visibility and pollen, new elements: those of them the view starts
        // with (not in defaultHidden) at the end of an edited Detailed view list too, once.
        // Taken off again, they stay off.
        if (!c.detailedAirElementsAdded) {
            if (c.detailedViewElements) {
                var dl = DetailedElements.parse(c.detailedViewElements), has = {};
                dl.forEach(function (el) { has[el.id] = true; });
                ["airQuality", "visibility", "pollen"].forEach(function (id) {
                    if (!has[id] && DetailedElements.defaultHidden.indexOf(id) < 0)
                        dl.push({ id: id, shown: true });
                });
                c.detailedViewElements = DetailedElements.stringify(dl);
            }
            c.detailedAirElementsAdded = true;
        }
        // Sunshine duration (and solar radiation, left in "Add to view" via defaultHidden):
        // appended once to an edited Detailed view list (a default list includes sunshine already).
        if (!c.detailedSolarElementsAdded) {
            if (c.detailedViewElements) {
                var sl = DetailedElements.parse(c.detailedViewElements), hasS = {};
                sl.forEach(function (el) { hasS[el.id] = true; });
                ["sunshine", "solar"].forEach(function (id) {
                    if (!hasS[id] && DetailedElements.defaultHidden.indexOf(id) < 0)
                        sl.push({ id: id, shown: true });
                });
                c.detailedViewElements = DetailedElements.stringify(sl);
            }
            c.detailedSolarElementsAdded = true;
        }
        restoreCache();
        fetchWeather();
        fetchAlerts();
    }

    Timer {
        interval: Math.max(1, root.refreshMinutes) * 60 * 1000
        running: true
        repeat: true
        onTriggered: { root.fetchWeather(); root.fetchAlerts(); }
    }

    // Staleness clock: 60s granularity is plenty for a 30-min threshold.
    // It doubles as the resume-from-suspend detector. Qt timers run on the
    // MONOTONIC clock, which is frozen while the machine sleeps, so the periodic
    // refresh above wakes up still believing it has most of its interval left —
    // after an 8-hour suspend the widget shows last night's weather until the
    // remainder plays out (or the user refreshes by hand). Date.now() is the wall
    // clock and DOES jump, so a gap far larger than our interval means we were
    // asleep (or the clock was stepped): refetch immediately.
    Timer {
        interval: 60000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            var now = Date.now();
            if (root._nowMs > 0 && now - root._nowMs > 150000) {   // 2+ missed ticks
                // arm the free-running retry too: right after resume the route is
                // usually still coming up, so this first attempt often black-holes
                root._bootProbes = 0;
                root._probeUntilOk = true;
                root.fetchWeather();
                root.fetchAlerts();
            }
            root._nowMs = now;
        }
    }

    // Day-boundary refresh: re-fetch just after local midnight so the daily array
    // rolls over (Open-Meteo returns days from the current local day). Without it,
    // "Today" keeps pointing at yesterday until the next periodic refresh — up to
    // refreshInterval minutes. One-shot, rescheduled for the next midnight each time.
    function _msToNextDay() {
        // Roll over at the LOCATION's midnight (locNow), matching the timezone-aware
        // "today"/timeline — not the viewer's. locNow() advances 1:1 with real time
        // (just shifted to the location's wall clock), so the field-difference below
        // is the real elapsed ms to the location's next midnight. Falls back to the
        // viewer's clock when the location offset is unknown, so it's correct either way.
        var now = locNow();
        var next = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 0, 0, 20);
        return Math.max(1000, next.getTime() - now.getTime());
    }
    Timer {
        id: dayRollover
        interval: root._msToNextDay()
        running: true
        repeat: false
        onTriggered: {
            root.fetchWeather(); root.fetchAlerts();
            interval = root._msToNextDay();   // reschedule for the following midnight
            restart();
        }
    }

    // Boot resilience. At login the network is often not up when the first fetch
    // fires, so the widget would sit in the "?" state until the next periodic
    // refresh (refreshMinutes — up to 15 min). We retry until the first success,
    // but the retry MUST be driven by a free-running timer, NOT chained off the
    // request's error/timeout callback: a connect black-holed by a half-up route
    // (VPN tunnel mid-handshake) can hang without ever calling back — QML's
    // xhr.timeout doesn't reliably abort a connect stuck in that phase — and a
    // chain kicked only from that dead callback then stalls for the whole ~minute
    // until the OS connect timeout. This timer doesn't wait on the dead socket:
    // each tick aborts the prior attempt (see fetchWeather) and fires a fresh one,
    // so we load within one interval of the route coming up. It stops the instant
    // we have data (weatherCode ≥ 0) and after ~3 min hands off to periodic refresh.
    property var _wxhr: null         // current in-flight weather request (abortable)
    // Last-Modified per provider+url, for conditional re-fetches. met.no's terms
    // ask us not to re-request unchanged data; If-Modified-Since is the sanctioned
    // way to keep refreshing on schedule without pulling the payload every time.
    property var _lastModified: ({})
    // Which provider+url the data CURRENTLY on screen was parsed from. A 304 means
    // "unchanged since you last asked ME" — it says nothing about whether the model
    // still holds that provider's data. After switching away and back, the validator
    // is still cached but the model belongs to the other provider, so revalidating
    // would answer 304 and leave the widget showing the wrong source's forecast
    // under the new name. Only send If-Modified-Since when this matches.
    property string _loadedKey: ""
    // the request _wxhr is for (see _sourceChanged)
    property string _fetchingKey: ""
    property int _bootProbes: 0
    // Armed by the resume-from-suspend detector. Waking up is the boot case all over
    // again — the wifi is still reassociating, so the refetch hits the same half-up
    // route — except we already HAVE (stale) data, so `weatherCode < 0` is false and
    // the probe below would never run. Without it the widget sat on pre-sleep weather
    // until the next periodic refresh, up to 15 min later.
    property bool _probeUntilOk: false
    Timer {
        id: bootProbe
        interval: 10000              // worst-case wait after the route is up
        repeat: true
        running: (root.weatherCode < 0 || root._probeUntilOk) && _bootProbes < 18   // ~3 min, then leave it to periodic refresh
        onTriggered: { _bootProbes++; root.fetchWeather(); root.fetchAlerts(); }
    }
    // `loading` greys out the Refresh button, so anything that can leave it stuck true
    // takes the button with it — permanently, since the user's own escape hatch is the
    // button. A connect black-holed by a half-up route (see fetchWeather) hangs without
    // ever calling back, and xhr.timeout doesn't reliably fire in that phase, so this
    // clears the flag a beat after xhr.timeout should have. The request itself is left
    // alone; the next fetch aborts it.
    Timer {
        id: loadingWatchdog
        interval: 12000              // > xhr.timeout (8 s): only catches the never-called-back case
        onTriggered: root.loading = false
    }
    // The latest request's deadline, kept by us rather than by xhr.timeout, which a
    // black-holed connect (see fetchWeather) never reaches: past it the request counts
    // as failed (so the failover still runs) and the next fetch aborts it. Shorter
    // than the boot probe's 10 s, which would otherwise replace the request first.
    property var _failPending: null
    Timer {
        id: requestTimeout
        interval: 8500               // a beat after xhr.timeout, which goes first when it works
        onTriggered: if (root._failPending) root._failPending("no response");
    }

    Connections {
        target: Plasmoid.configuration
        // The settings page and a profile write a location one value after the other: one
        // fetch, once all of them are in (the first went out with half of the new one).
        function onLatitudeChanged()        { if (root._switchingLocation) return; Qt.callLater(root.fetchWeather); root.weatherAlerts = []; alertsDebounce.restart(); }
        function onLongitudeChanged()       { if (root._switchingLocation) return; Qt.callLater(root.fetchWeather); root.weatherAlerts = []; alertsDebounce.restart(); }
        // the offset feeds straight into a met.no request — a new zone means the
        // forecast has to be rebuilt on the new clock
        function onLocationTimezoneChanged() { if (root._switchingLocation) return; Qt.callLater(root.fetchWeather); }
        function onTemperatureUnitChanged() { Qt.callLater(root.reapplyUnits); }
        function onWindUnitChanged()        { Qt.callLater(root.reapplyUnits); }
        function onShowAlertsChanged()      { root.fetchAlerts(); }
        // On first-time setup, lat/lon and locationConfigured commit together on
        // Apply in an unspecified order — fetch on the flag too so weather always
        // loads even if the coordinates happened to write first (while gated off).
        function onLocationConfiguredChanged() { if (root._switchingLocation) return; Qt.callLater(root.fetchWeather); root.fetchAlerts(); }
        // (Later: the settings are in place, and the view's minimum has followed them.)
        function onSettingsReplacedChanged() { Qt.callLater(root._desktopSettingsReplaced); }
    }
    // A location switch updates latitude AND longitude as two separate writes;
    // debounce so alerts are fetched once with the FINAL point, not on the first
    // half-changed (stale-longitude) write — which would land on the wrong place.
    Timer {
        id: alertsDebounce
        interval: 400
        onTriggered: { root.fetchAlerts(); root.fetchAir(); }
    }

    compactRepresentation: CompactView { weatherRoot: root }

    // Full popup: the Detailed view, the card layout or the graph layout, per
    // popupLayout. The wrapper forwards the inner view's implicit/minimum sizing so
    // the popup sizes correctly for each layout.
    fullRepresentation: Item {
        id: fullRep
        // Keyboard shortcuts while the popup has the keyboard (it takes it when it
        // opens and after a layout switch; see the Connections below), without Ctrl,
        // Alt or Meta held:
        //   1 / 2 / 3            Forecast / Graph / Details
        //   R, F5                refresh
        //   Left / Right         earlier / later hours (Forecast, Graph), the previous /
        //                        next hour (Details), a day in the Graph's overview
        //   Up / Down, PgUp / PgDn   the previous / next day
        //   + / -                the Graph's shorter / longer range
        //   G                    the next reading on the Graph's curve
        //   Enter                the overview's selected day, in hours
        //   Home, 0              back to the current hour (every layout; the overview: today)
        focus: true
        Keys.onPressed: (e) => handleKey(e)
        // For a screen reader: the popup's name as it takes the keyboard, and once a
        // key's change has settled, what the view shows now (its `spoken`): the day, the
        // hour, or what the graph shows. (Qt reads out from 6.8 on.)
        Accessible.role: Accessible.Pane
        Accessible.name: !root.hasLocation || root.weatherCode < 0 ? Plasmoid.title
            : i18nc("@info:tooltip location and current temperature", "%1 · %2", root.locationShortName, root.temperatureText)
              + " · " + root.conditionText(root.heroCode, root.heroDay)
        Timer {
            id: speakTimer
            property string kind: ""
            interval: 700   // the longest a key's move takes (the graph's to a day)
            onTriggered: {
                var v = fullRep.view, text = v && v.spoken ? v.spoken(kind) : "";
                if (kind === "layout")
                    text = [fullRep.shownLayout === "graph" ? i18nc("the Weather graph layout's button", "Graph")
                            : fullRep.shownLayout === "details" ? i18nc("the Detailed view layout's button", "Details")
                            : i18nc("the Daily forecast layout's button", "Forecast"), text].filter(Boolean).join(". ");
                if (text && fullRep.Accessible.announce) fullRep.Accessible.announce(text);
            }
        }
        // The popup's keyboard to the shortcuts, in the panel popup only (a desktop
        // widget would take the keyboard from whatever else has it).
        function takeKeys() {
            if (root.expanded && !root.planar) forceActiveFocus();
        }
        function handleKey(e) {
            if (e.key === Qt.Key_Escape) { root.escapePressed(); return; }
            if (!root.hasLocation) return;
            var mod = e.modifiers & ~(Qt.ShiftModifier | Qt.KeypadModifier);
            if (mod !== Qt.NoModifier) return;
            var k = e.key, v = fullRep.view;
            // `says`: what to read out of the change (speakTimer)
            function done(says) {
                e.accepted = true;
                if (says) { speakTimer.kind = says; speakTimer.restart(); }
            }
            if (k === Qt.Key_1) { root.setLayout("cards"); return done("layout"); }
            if (k === Qt.Key_2) { root.setLayout("graph"); return done("layout"); }
            if (k === Qt.Key_3) { root.setLayout("details"); return done("layout"); }
            if (k === Qt.Key_R || k === Qt.Key_F5) {
                if (!root.loading) root.fetchWeather();
                return done();
            }
            if (!v) return;
            var dayBack = k === Qt.Key_Up || k === Qt.Key_PageUp;
            var dayOn = k === Qt.Key_Down || k === Qt.Key_PageDown;
            if (shownLayout === "graph") {
                if (k === Qt.Key_Plus || k === Qt.Key_Equal) { root.zoomGraphIn(); return done("graph"); }
                if (k === Qt.Key_Minus || k === Qt.Key_Underscore) { root.zoomGraphOut(); return done("graph"); }
                if (k === Qt.Key_G)     { root.stepGraphReading(1, true); return done("graph"); }
                if (k === Qt.Key_Left)  { v.stepGraph(-1); return done("hour"); }
                if (k === Qt.Key_Right) { v.stepGraph(1); return done("hour"); }
                if (k === Qt.Key_Return || k === Qt.Key_Enter) { v.activateSelectedDay(); return done("day"); }
            } else if (shownLayout === "cards") {
                if (k === Qt.Key_Left)  { v.scrollNotch(-1); return done("hour"); }
                if (k === Qt.Key_Right) { v.scrollNotch(1); return done("hour"); }
            } else if (shownLayout === "details") {
                if (k === Qt.Key_Left)  { v.selectIndex(v.index - 1); return done("hour"); }
                if (k === Qt.Key_Right) { v.selectIndex(v.index + 1); return done("hour"); }
            }
            if (k === Qt.Key_Home || k === Qt.Key_0) { v.goNow(); return done("hour"); }
            if (dayBack) { v.stepDay(-1); return done("day"); }
            if (dayOn)   { v.stepDay(1); return done("day"); }
        }
        AnimatedIconCache {
            id: iconCacheItem
            Component.onCompleted: root.iconCache = iconCacheItem
            Component.onDestruction: if (root.iconCache === iconCacheItem) root.iconCache = null
        }
        // The layout on screen. It follows popupLayout in showLayout, which resizes the
        // popup in the same step; everything here that depends on the layout reads it
        // (and not popupLayout, simpleLayout or detailedLayout, which bindings update in
        // no set order: a switch from the graph to the Detailed view once passed through
        // the card layout's view and size).
        property string shownLayout: root.popupLayout
        readonly property var view: !root.hasLocation ? null
                                  : shownLayout === "graph" ? simpleLoader.item
                                  : shownLayout === "details" ? detailedLoader.item : detailLoader.item
        // Pin the WIDTH to the saved size once set. We drive the popup window
        // directly (below), but Plasma still follows this implicit size — and the
        // metric readouts change the view's implicit WIDTH on every scroll/pan, so
        // Plasma kept resizing the popup back to fit (the "resets when I scroll"
        // bug). A stable implicit width = saved width stops it. HEIGHT is NOT pinned:
        // it's stable during scroll (single-line readouts), and pinning it to savedH
        // fed capture → implicitHeight → resize → capture into a runaway vertical
        // grow. First run (unpinned width) tracks the view so the popup opens at its
        // natural size, then self-pins on first capture.
        // While the user drags the popup's edge, the width is pinned to where the drag
        // is rather than to the saved width, which only catches up once the drag
        // settles (captureSize). Plasma re-applies this implicit size whenever the
        // content's implicit height changes: with the stale saved width, a height change
        // mid-drag snapped the popup back to its old width — the graph's day pills
        // moving under the header and back did it on every step, and the popup blinked.
        property real _dragW: 0
        property real _dragH: 0
        function _followDrag() {
            if (Date.now() - _lastDragMs >= 1000) return;
            // both read first: each assignment makes Plasma re-apply the preferred size,
            // which would put the other dimension back where it was before the drag
            var w = Math.round(width), h = Math.round(height);
            _dragH = h;
            _dragW = w;
        }
        implicitWidth:  _dragW > 0 ? _dragW
                      : (savedW > 0 ? savedW : (view ? view.implicitWidth : Kirigami.Units.gridUnit * 32))
        implicitHeight: view ? view.implicitHeight : Kirigami.Units.gridUnit * 20
        // On the panel the popup keeps its own sizing. On the DESKTOP a widget has ONE
        // stored geometry that Plasma only ever grows (never shrinks). We pin the
        // minimum to the content size so the box is always big enough for the active
        // layout (no graph/pills spilling past the edge, toolbar stays in the corner);
        // each layout's own size comes back on a switch from root's _restoreDesktopSize.
        // Size is driven by content (Appearance settings). Panel popup keeps its own
        // implicit sizing.
        // Never under the view's own minimum, which the popup keeps to as well: the
        // Forecast view's content alone asks for less width than its header needs, and
        // a desktop box squeezed to that ran the layout buttons into the header.
        readonly property real _deskW: view ? Math.max(view.implicitWidth, view.Layout.minimumWidth)
                                            : Kirigami.Units.gridUnit * 32
        readonly property real _deskH: view ? Math.max(view.implicitHeight, view.Layout.minimumHeight)
                                            : Kirigami.Units.gridUnit * 20
        // Not during a switch (_sizedLayout): Plasma grows the popup to a new minimum at
        // once, and the new view showed for a frame at that size before applySize's.
        // In the System Tray, leave minimum size at 0 so the shared tray container isn't forced wide.
        Layout.minimumWidth:  root.planar ? _deskW : root.inSystemTray ? 0 : (view && _sizedLayout === shownLayout ? view.Layout.minimumWidth  : 0)
        Layout.minimumHeight: root.planar ? _deskH : root.inSystemTray ? 0 : (view && _sizedLayout === shownLayout ? view.Layout.minimumHeight : 0)
        Layout.preferredWidth:  root.planar ? _deskW : (_holdW > 0 ? _holdW : implicitWidth)
        // The height Plasma sizes the popup to, where it does (see showLayout): the
        // layout's saved one (or where a drag is), like the width — with the view's
        // implicit height there, the new view showed for a few frames at that height and
        // its content jumped. The implicit height itself stays unpinned (see above).
        // During a switch both stay at the popup's size (_holdW, _holdH).
        Layout.preferredHeight: root.planar ? _deskH : _holdH > 0 ? _holdH
                              : (_dragH > 0 ? _dragH : (savedH > 0 ? savedH : implicitHeight))

        // fullRep itself ALWAYS holds the Plasma style's unmodified Window palette
        // (never custom-overridden) for two reasons:
        //  1) root._fullWindowLight / _fullWindowText read live colours from this
        //     visible item inside the desktop or popup window (not root, which is
        //     hidden on a panel so KirigamiPlasmaStyle skips syncing probes there);
        //  2) child `viewTheme` always has a real parent PlatformTheme to inherit back
        //     from when `fadedLightText` turns off — inside AppletPopup, fullRep has
        //     no ancestor PlatformTheme, so overriding fullRep directly left custom
        //     colours stuck when transparency dropped back below 70%.
        Kirigami.Theme.inherit: !root.fadesOwnBackground
        Kirigami.Theme.colorSet: Kirigami.Theme.Window

        // Plasma styles whose metadata names no X-Plasma-API of 5 or later count as
        // made for Plasma 4, and libplasma answers every colour set but Window with
        // the Button colours for them, so on a light colour scheme Complementary text
        // comes out dark. complementaryProbe lives inside fullRep so Plasma actually
        // syncs its colours whenever fullRep is visible; if its text isn't light on a
        // dark background, fall back to Breeze's dark complementary colours.
        Item {
            id: complementaryProbe
            visible: root.fadesOwnBackground
            Kirigami.Theme.inherit: false
            Kirigami.Theme.colorSet: Kirigami.Theme.Complementary
        }
        readonly property bool _styleHasComplementary:
            !root._isDark(complementaryProbe.Kirigami.Theme.textColor)
            && root._isDark(complementaryProbe.Kirigami.Theme.backgroundColor)
        readonly property var _probeTheme: complementaryProbe.Kirigami.Theme
        readonly property color _fadedTextColor: _styleHasComplementary ? _probeTheme.textColor : "#fcfcfc"
        readonly property color _fadedDisabledTextColor: _styleHasComplementary ? _probeTheme.disabledTextColor : "#a1a9b1"
        readonly property color _fadedBackgroundColor: _styleHasComplementary ? _probeTheme.backgroundColor : "#2a2e32"
        readonly property color _fadedAlternateBackgroundColor: _styleHasComplementary ? _probeTheme.alternateBackgroundColor : "#1b1e20"
        readonly property color _fadedActiveTextColor: _styleHasComplementary ? _probeTheme.activeTextColor : "#3daee9"
        readonly property color _fadedLinkColor: _styleHasComplementary ? _probeTheme.linkColor : "#1d99f3"
        readonly property color _fadedNegativeTextColor: _styleHasComplementary ? _probeTheme.negativeTextColor : "#da4453"
        readonly property color _fadedNeutralTextColor: _styleHasComplementary ? _probeTheme.neutralTextColor : "#f67400"
        readonly property color _fadedPositiveTextColor: _styleHasComplementary ? _probeTheme.positiveTextColor : "#27ae60"

        // Push fullRep's live Window & Complementary colours up to root. Requiring
        // BOTH dark text AND a light background makes _fullWindowLight immune to
        // unsynced #000000 probes (before a popup first opens) and to dark themes
        // with dim or saturated text colours.
        Binding {
            target: root
            property: "_fullWindowLight"
            value: root._isDark(fullRep.Kirigami.Theme.textColor)
                   && !root._isDark(fullRep.Kirigami.Theme.backgroundColor)
        }
        Binding {
            target: root
            when: !Qt.colorEqual(fullRep.Kirigami.Theme.textColor, fullRep.Kirigami.Theme.backgroundColor)
            property: "_fullWindowText"
            value: fullRep.Kirigami.Theme.textColor
        }
        Binding {
            target: root
            property: "_fullFadedText"
            value: fullRep._fadedTextColor
        }

        // With the frame faded (Background transparency), the widget floats over the
        // wallpaper or behind-window blur, so its light text can wash out on bright/busy
        // backgrounds. Drop a soft shadow behind the whole view (text + icons) for
        // contrast on both desktop and open standalone panel popups (not the System Tray,
        // whose shared background is not faded, and off while a panel popup is closed).
        // Dark text gets none: a light halo round it blurred every glyph, and a light
        // theme's text turns light once the frame is mostly faded (see fadedLightText).
        // ponytail: one layer effect instead of a shadow on every label; the layer
        // re-rasterises with the hero animation, fine for one visible view.
        layer.enabled: root.fadesOwnBackground && (root.planar || root.expanded)
                       && root.backgroundOpacity < 1 && !root.lightTheme
        layer.effect: MultiEffect {
            shadowEnabled: true
            // As strong as the frame is see-through on a dark theme, whose dark frame
            // helps the light text along; at full strength on a light theme's light
            // frame, which doesn't.
            shadowColor: Qt.rgba(0, 0, 0, 0.9 * (root.fadedLightText ? 1 : 1 - root.backgroundOpacity))
            shadowBlur: 0.55
            shadowVerticalOffset: 1
            shadowHorizontalOffset: 0
        }

        // ── Per-layout remembered popup size ──────────────────────────────
        // Plasma's AppletPopup owns the window size: it keeps ONE shared
        // popupWidth/popupHeight (saved on close, restored once on creation)
        // and ignores our Layout hints once a size is set. To give each
        // layout its own size we drive the popup window directly — restore
        // the active layout's saved size on open and on layout switch, and
        // capture user drags back into that layout's keys. We store the
        // CONTENT size (this Item's width/height); the window chrome delta is
        // measured live and re-added when applying, so 0 means "use the view's
        // implicit size" (first run).
        readonly property int savedW: shownLayout === "graph" ? Plasmoid.configuration.simplePopupWidth
                                    : shownLayout === "details" ? Plasmoid.configuration.detailedViewPopupWidth
                                    : Plasmoid.configuration.detailPopupWidth
        readonly property int savedH: shownLayout === "graph" ? Plasmoid.configuration.simplePopupHeight
                                    : shownLayout === "details" ? Plasmoid.configuration.detailedViewPopupHeight
                                    : Plasmoid.configuration.detailPopupHeight
        // The layout the popup was last sized for. Until it catches up with
        // shownLayout, a switch is under way and the size is applySize's to set.
        property string _sizedLayout: root.popupLayout
        property bool _applying: false

        // The popup's size, width and height in ONE step. Each size Qt is given, the
        // popup draws a frame at — the width and the height set one after the other
        // reached the compositor as two frames, the popup moving with each.
        function _resizeWindow(win, w, h) {
            if (win.width === w && win.height === h) return;
            // The last frame first. A resize tells the compositor at once to show the
            // popup's picture at the new size, and only then is one of that size drawn.
            // While anything in the popup moves, one more frame of the old size is still
            // on its way to the screen: it went out in between, and the old layout was
            // shown stretched (or squeezed) to the new one's size for a moment, the
            // header swelling and snapping back. releaseResources() is the one call QML
            // has that waits for the render thread to finish that frame, one screen
            // refresh at most. (What it is named for, dropping cached drawing data,
            // costs little: the next frame makes it again.)
            if (win.visible) win.releaseResources();
            if (win.width !== w && win.height !== h) win.setGeometry(win.x, win.y, w, h);
            else if (win.width !== w) win.width = w;
            else win.height = h;
        }

        // A switch of layouts: show the new view and size the popup for it in the same
        // step, before a frame is drawn. Plasma doesn't resize the popup itself once it
        // has a size of its own saved (popupWidth/popupHeight, from the first close):
        // when this waited for the view to paint first, the new view showed for a few
        // frames at the old layout's size, and a size capture due then stored that size
        // as the new layout's (the views took one another's size).
        // Without that size saved, Plasma follows the preferred size instead, the width
        // and the height one after the other, a frame each: the preferred size is held
        // at the popup's (_holdW/_holdH) until applySize has resized it in one step.
        property int _holdW: 0
        property int _holdH: 0
        function showLayout() {
            if (shownLayout === root.popupLayout) return;
            // a drag that just ended is still the old layout's to store
            if (captureTimer.running) { captureTimer.stop(); captureSize(); }
            _syncLastWinGeom();
            _layoutSwitchMs = Date.now();
            _applying = true;   // the size changes from here on are no user's
            _holdW = Math.round(width);
            _holdH = Math.round(height);
            shownLayout = root.popupLayout;
            applySize();
            _holdW = 0;
            _holdH = 0;
            Qt.callLater(function () { fullRep._applying = false; });
            armFit();
        }

        // On the desktop (Planar form factor) the full rep is embedded directly
        // in the containment view — its Window IS the desktop, not a popup. The
        // size-driving below would then resize the desktop window itself, which
        // a user reads as "it resizes the wallpaper" / "zooms in on layout switch"
        // (KDE Neon / Plasma 6.7 bug report). Return null off-panel so every
        // driver here no-ops; the embedded widget just sizes from its Layout hints.
        function _win() {
            if (Plasmoid.formFactor === PlasmaCore.Types.Planar || root.inSystemTray) return null;
            var win = fullRep.Window.window;
            if (!win || win.appletInterface !== root) return null;
            return win;
        }

        // The popup window made specifically for this widget (standalone panel popup,
        // or a compact-on-desktop widget's popup — not embedded desktop or the shared
        // System Tray popup).
        readonly property var _popupOwnerWin: {
            var win = fullRep.Window.window;
            return (win && win.appletInterface === root) ? win : null;
        }
        // Plasma (6.8's CompactApplet) disables a popup's whole content while the popup is
        // closed. A disabled item gets the greyed-out palette, so every close and every
        // open recoloured each label, icon and canvas of all three layouts and measured
        // the text columns again, only to end on the colours it started from: 50-70 ms
        // of the click, before the popup showed at all. Kept enabled, it opens in under
        // 10 ms. Plasma does it for QTBUG-146992: a closed popup can count as the active
        // window, and a keyboard shortcut in it then clashes with the same one in the
        // popup that is open. The only ones here are the Alt+letter shortcuts of buttons
        // with a text, the notices' below, which go off with popupShown instead (as any
        // button with a text added to the popup has to). handleKey's keys are no
        // shortcuts and need the focus. Not in the System Tray, whose popup is shared
        // with other widgets.
        readonly property bool popupShown: _popupOwnerWin === null || _popupOwnerWin.visible
        readonly property Item _popupMainItem: _popupOwnerWin ? (_popupOwnerWin.mainItem || null) : null
        Binding {
            target: fullRep._popupMainItem
            when: fullRep._popupMainItem !== null
            property: "enabled"
            value: true
            restoreMode: Binding.RestoreBindingOrValue
        }
        // The popup's background, faded by Background transparency (the desktop's
        // frame is root.desktopFrame). Plasma's popup window draws it as an item of its
        // own beside the popup's content (mainItem) — the only other child of the
        // window's content. It stays Plasma's standard popup frame (Breeze's is a little
        // see-through, with the blur behind it), as every other panel popup has, and the
        // setting fades that: a solid frame instead (backgroundHints SolidBackground)
        // made the popup opaque at the default 0%, unlike the popups beside it.
        readonly property Item _popupBackground: {
            var win = fullRep._popupOwnerWin;
            if (!win || !win.mainItem) return null;
            var kids = win.contentItem.children;
            for (var i = 0; i < kids.length; ++i)
                if (kids[i] !== win.mainItem) return kids[i];
            return null;
        }
        Binding {
            target: fullRep._popupBackground
            when: fullRep._popupBackground !== null
            property: "opacity"
            value: root.backgroundOpacity
            restoreMode: Binding.RestoreBindingOrValue
        }

        // The Forecast's rows got taller or shorter: a readout chosen for the hourly cards
        // or taken off them, the day tabs' precipitation shown, another font size. Its saved
        // popup height goes along by as much, so the popup fits them as it did before, where
        // fewer readouts would otherwise leave the cards' old room empty between the rows.
        // The height those rows had is stored beside it (detailPopupRowsHeight), which also
        // carries over a popup saved while every card was as tall as two readouts. With
        // none stored, a popup at its default height is a new one or was just reset, and
        // that height is for the rows as they are: only a height of the user's own is
        // from before the rows' was stored.
        readonly property real _forecastRowsH: detailLoader.item ? detailLoader.item.rowsHeight : 0
        on_ForecastRowsHChanged: Qt.callLater(followForecastRows)
        // A reset (configGeneral.qml) clears it, with the rows changing or not: once all
        // the settings are back, the rows' height is stored anew and an open popup sized.
        readonly property int _storedRowsH: Plasmoid.configuration.detailPopupRowsHeight
        on_StoredRowsHChanged: if (_storedRowsH <= 0) Qt.callLater(followForecastRows)
        function followForecastRows() {
            var c = Plasmoid.configuration, now = Math.round(_forecastRowsH);
            if (now <= 0 || root.planar || root.inSystemTray || now === c.detailPopupRowsHeight) return;
            var stored = c.detailPopupRowsHeight > 0;
            var was = stored ? c.detailPopupRowsHeight
                    : c.detailPopupHeight === c.detailPopupHeightDefault ? now
                    : root.hourlyIconSize + Math.round(Kirigami.Units.gridUnit * 8);
            c.detailPopupRowsHeight = now;
            if (c.detailPopupHeight <= 0 || (stored && now === was)) return;
            var shown = shownLayout === "cards" && root.expanded;
            // Plasma answers a new preferred height with a pixel's change of its own. Taken
            // for a drag, it kept _reflow from sizing the popup once the view's minimum had
            // followed the rows too, a moment later, and the old height was saved again.
            if (shown) _applying = true;
            c.detailPopupHeight = Math.max(1, c.detailPopupHeight + now - was);
            if (!shown) return;
            // Nor was a size Plasma gave the popup while the settings changed one by one:
            // held at the old rows' minimum on a reset, it kept _reflow away in the same way.
            _lastDragMs = 0;
            applySize();
            // applySize clears it too, but not when it returns early
            Qt.callLater(function () { fullRep._applying = false; });
        }

        // The view's minimum size. A saved size can be under it — the Detailed view
        // grows when its elements are rearranged (two rows with the sun and the moon in
        // them are taller than one) — and the popup is never sized below it: Plasma
        // grows a popup to a new minimum only while it is open, and a saved size applied
        // on the next opening cut the view's last rows off.
        function _minW() { return view ? Math.ceil(view.Layout.minimumWidth) : 0; }
        function _minH() { return view ? Math.ceil(view.Layout.minimumHeight) : 0; }

        function applySize() {
            var win = _win();
            if (!win || fullRep.width <= 0) { _sizedLayout = shownLayout; return; }
            var chromeW = win.width  - fullRep.width;
            var chromeH = win.height - fullRep.height;
            _dragW = 0;   // the saved size is the one to apply now
            _dragH = 0;
            var w = Math.max(savedW > 0 ? savedW : Math.round(implicitWidth), _minW())  + chromeW;
            var h = Math.max(savedH > 0 ? savedH : Math.round(implicitHeight), _minH()) + chromeH;
            _applying = true;
            _resizeWindow(win, w, h);
            _sizedLayout = shownLayout;
            Qt.callLater(function () { fullRep._applying = false; });
        }

        // Only a user can resize the popup, and only while it is open. Size changes
        // while it is hidden, or in the moment after it opens, come from Plasma itself:
        // it restores ONE shared popup size — whichever layout was last closed — onto
        // the preloaded popup at login. Taking that for a drag stored the graph
        // layout's size as the card layout's, which then opened too short, cards cut off.
        property double _openedMs: 0
        function _userCanResize() {
            return !root.planar && !root.inSystemTray && root.expanded && Date.now() - _openedMs > 600;
        }

        // Plasma's echo of the size asked for. Until Plasma reads back a popup size of
        // its own (it saves one on every close, but reads it only when plasmashell
        // starts, so all through the first session after the widget is added), it
        // sizes the popup to Layout.preferredWidth/Height: the content plus its frame's
        // margins as they are with the border on the panel's side, which it then takes
        // off, so the content comes back a pixel larger than asked for. Taken for a
        // drag, followed (_followDrag) and saved (captureSize), that size was asked
        // for in turn and came back a pixel larger again: the popup grew without end,
        // about 40 px a second, until it reached the screen's edge. So a size within
        // _echoSlack of the one asked for is Plasma's: no drag, and the size asked for
        // is the one to save. A drag still moving the edge by less than that is
        // followed as soon as it moves it further.
        readonly property int _echoSlack: 2
        function _near(a, b) { return b > 0 && Math.abs(a - b) <= _echoSlack; }
        function _isEcho() {
            return _near(width, Layout.preferredWidth) && _near(height, Layout.preferredHeight);
        }

        function captureSize() {
            if (_applying || fullRep.width <= 0 || fullRep.height <= 0) return;
            if (root.planar || root.inSystemTray) return;   // desktop & system tray own their own size
            if (!_userCanResize()) return;
            // the size asked for, where Plasma gave back its echo of it (see _echoSlack)
            var w = Math.round(fullRep.width), h = Math.round(fullRep.height);
            if (_near(w, Layout.preferredWidth))  w = Math.round(Layout.preferredWidth);
            if (_near(h, Layout.preferredHeight)) h = Math.round(Layout.preferredHeight);
            if (w !== savedW || h !== savedH) {
                if (shownLayout === "graph") {
                    Plasmoid.configuration.simplePopupWidth  = w;
                    Plasmoid.configuration.simplePopupHeight = h;
                } else if (shownLayout === "details") {
                    Plasmoid.configuration.detailedViewPopupWidth  = w;
                    Plasmoid.configuration.detailedViewPopupHeight = h;
                } else {
                    Plasmoid.configuration.detailPopupWidth  = w;
                    Plasmoid.configuration.detailPopupHeight = h;
                }
            }
            _dragW = 0;   // the saved size has caught up with the drag
            _dragH = 0;
        }

        // User drags resize this Item; debounce, then store under the active
        // layout. Skipped while we're applying a size ourselves. Stamp the time of
        // a real (non-self) size change so _reflow can tell a drag from a content
        // reflow and not fight an in-progress resize.
        property double _lastDragMs: 0
        // A non-self WIDTH change is a user drag → latch "manual" so auto-fit-to-tabs
        // stops overriding their chosen width (Simple layout only; cleared on a day-
        // count change). Height drags don't disable width auto-fit. Neither is
        // Plasma's echo of the size asked for (see _echoSlack).
        onWidthChanged:  {
            if (!_applying && _userCanResize() && !_isEcho()) {
                _lastDragMs = Date.now();
                // a moment later: Plasma resizes the popup as the implicit width
                // changes, and taking the width from inside that resize re-entered it
                Qt.callLater(fullRep._followDrag);
                if (shownLayout === "graph") Plasmoid.configuration.simplePopupManual = true;
            }
            captureTimer.restart();
        }
        onHeightChanged: {
            if (!_applying && _userCanResize() && !_isEcho()) {
                _lastDragMs = Date.now();
                Qt.callLater(fullRep._followDrag);
            }
            captureTimer.restart();
        }
        Timer { id: captureTimer; interval: 250; onTriggered: fullRep.captureSize() }

        // A font/metric change alters the view's implicit (and minimum) size, so
        // Plasma would resize the popup to fit and the capture above would overwrite
        // the user's saved drag. On such a reflow, re-assert the PINNED dimension(s)
        // and drop the pending capture. Two musts, learned the hard way:
        //  • Only PINNED dims — re-applying an UNPINNED dim snaps it to the implicit
        //    size, which the live readouts nudge on every scroll → window jitter.
        //  • Skip if a real resize just happened (_lastDragMs): a drag's size change
        //    fires FIRST, so a drag-induced reflow must not fight the drag. A font
        //    change has no preceding size change, so it still re-asserts.
        // While a fit is "armed" (just opened / switched to Simple / changed the day
        // count), the view is still laying out its tabs — its implicit width keeps
        // changing for a few frames. Re-run the fit on each of those changes so we
        // measure the SETTLED width, not a half-laid-out one (the fresh-widget "didn't
        // auto-fit on first open" bug). Outside the armed window this does nothing, so
        // scroll-time readout nudges never trigger a resize. fitToTabs disarms once the
        // width converges.
        property double _fitArmedUntil: 0
        function armFit() {
            if (shownLayout !== "graph") return;
            _fitArmedUntil = Date.now() + 1200;
            fitTimer.restart();
        }
        onImplicitWidthChanged:  {
            _reflow();
            if (shownLayout === "graph" && !Plasmoid.configuration.simplePopupManual
                && Date.now() < _fitArmedUntil) fitTimer.restart();
        }
        onImplicitHeightChanged: _reflow()
        function _reflow() {
            if (savedW <= 0 && savedH <= 0) return;      // nothing pinned → let implicit drive
            if (Date.now() - _lastDragMs < 200) return;  // a resize is in progress → don't fight it
            if (_sizedLayout !== shownLayout) return;   // a switch: applySize sizes the popup
            var win = _win();
            if (!win || fullRep.width <= 0) return;
            captureTimer.stop();
            _applying = true;
            var chromeW = win.width  - fullRep.width;
            var chromeH = win.height - fullRep.height;
            // The Detailed view's height follows its content until a drag sets one: its
            // rows grow when the header does (the layout buttons wrapping in a narrow
            // popup), and Plasma left the popup at the height it had.
            var w = savedW > 0 ? savedW + chromeW : win.width;
            var h = savedH > 0 ? savedH + chromeH
                  : shownLayout === "details" ? Math.round(implicitHeight) + chromeH : win.height;
            _resizeWindow(win, Math.max(w, _minW() + chromeW), Math.max(h, _minH() + chromeH));
            Qt.callLater(function () { fullRep._applying = false; });
        }

        // Auto-fit the Simple popup to the day tabs — for ANY day count, growing OR
        // shrinking to an exact fit (the pills live in the header row, so the count
        // drives the view's implicit width; SimpleView floors it at gridUnit*34 so
        // few days don't shrink it absurdly). Runs only on the discrete count-change
        // event (popup open) — never on scroll, where the
        // live metric readouts also nudge the implicit width. A manual width resize
        // latches simplePopupManual, which suppresses this so the user's size sticks.
        // The timer lets the new pills lay out before we measure.
        function fitToTabs() {
            if (shownLayout !== "graph" || !view) return;
            if (Plasmoid.configuration.simplePopupManual) return;   // manual size wins
            var win = _win();
            if (!win || fullRep.width <= 0) return;
            // implicitWidth is an EXACT fit — SimpleView's header runs edge-to-edge
            // with negative margins, so it leaves no slack and a wide readout (e.g.
            // "UV index … Very High") spills the last day tab past the right edge.
            // Add headroom so the header spacer keeps breathing room and a changing
            // readout is absorbed there instead of clipping the tabs.
            var need = Math.round(view.implicitWidth) + Kirigami.Units.gridUnit * 2;
            if (Math.abs(fullRep.width - need) < 2) { _fitArmedUntil = 0; return; }  // converged → disarm
            Plasmoid.configuration.simplePopupWidth = need;    // persist the fitted width…
            Qt.callLater(applySize);                           // …and apply it now
        }
        Timer { id: fitTimer; interval: 60; onTriggered: fullRep.fitToTabs() }

        // All the settings replaced at once, by a profile or a reset: an open popup takes
        // the size that came with them, where a closed one does as it opens. (Later, once
        // the settings are in place and the Forecast's height has followed its rows.)
        readonly property string _settingsReplaced: Plasmoid.configuration.settingsReplaced || ""
        on_SettingsReplacedChanged: if (root.expanded) Qt.callLater(applySize)

        // Apply the saved size on open and on layout switch. ⚠️ NOT on savedW/H
        // change — capture writes those on every drag, and re-applying then both
        // fought the drag and yanked the unpinned dimension to its implicit size.
        Component.onCompleted: {
            // from here on set only by showLayout (the assignments end the bindings)
            shownLayout = root.popupLayout;
            _sizedLayout = root.popupLayout;
            _syncLastWinGeom();
            Qt.callLater(applySize);
            armFit();
        }
        Component.onDestruction: _cancelPointerResync()

        Connections {
            target: root
            function onExpandedChanged()    {
                if (root.expanded) {
                    fullRep._openedMs = Date.now();
                    fullRep._syncLastWinGeom();
                    Qt.callLater(fullRep.applySize);
                    fullRep.armFit();
                    // the keyboard shortcuts (handleKey), once the popup is up
                    if (!root.planar) Qt.callLater(fullRep.takeKeys);
                } else {
                    fullRep._cancelPointerResync();
                }
            }
            // The views stay warm (loaders below), so a switch just flips which is
            // visible — no rebuild, no blank frame.
            function onPopupLayoutChanged() {
                fullRep.showLayout();
                fullRep.takeKeys();
            }
        }

        // The layouts stay instantiated once built, toggling visibility instead of
        // swapping a single Loader's sourceComponent: destroying and recreating the view
        // on every switch left an empty frame (the "flash"), while a warm view paints
        // the instant it's shown. active:false until hasLocation keeps the lazy-until-
        // located behaviour and lets the empty-state notice below stand in.
        //
        // But only the layout on SCREEN is built up front, synchronously, so the popup
        // opens with content. Building them all at once made every first open pay for
        // the layouts you weren't looking at too — the card layout alone is most of the
        // cost. The hidden ones are built shortly after the visible one is ready,
        // asynchronously (in small slices, so they never stall a frame). `asynchronous`
        // is bound to "hidden": switch to one before it has finished, and Qt completes
        // it on the spot.
        //
        // The *Built latches keep a view alive once it exists. Without them, switching
        // before the warm-up began would drop the layout you just left (its `active`
        // would fall back to false) and build it again later.
        //
        // In a panel, the hidden ones wait for the popup's first opening: Plasma builds
        // the popup's content at login, and building every layout then cost memory and
        // startup work in every session, even those where the popup never opened.
        // Stagger warm-up until after the active view's entrance animation (700 ms)
        // and animated-icon build (750 ms) have finished so cold-start opens never
        // stall mid-animation compiling hidden views on the GUI thread.
        property int warmStage: 0
        property bool detailBuilt: false
        property bool simpleBuilt: false
        property bool detailedBuilt: false
        readonly property var shownLoader: shownLayout === "graph" ? simpleLoader
                                         : shownLayout === "details" ? detailedLoader : detailLoader
        Timer {
            repeat: true
            interval: fullRep.warmStage === 0 ? 1100 : 500
            running: root.hasLocation && fullRep.warmStage < 2 && fullRep.shownLoader.status === Loader.Ready
                     && (root.expanded || root.planar)
            onTriggered: fullRep.warmStage += 1
        }
        // Theme wrapper for the view content and its inline notices/menus/tooltips.
        // Switches to Complementary light text only on light themes at 70–100%
        // transparency; turning fadedLightText off restores inherit:true against
        // fullRep's untouched Window PlatformTheme, cleanly dropping custom colours
        // in both desktop widgets and standalone panel popups.
        Item {
            id: viewTheme
            anchors.fill: parent
            Kirigami.Theme.inherit: !root.fadedLightText
            Kirigami.Theme.colorSet: root.fadedLightText ? Kirigami.Theme.Complementary : Kirigami.Theme.Window
            Kirigami.Theme.textColor: !root.fadedLightText ? undefined : fullRep._fadedTextColor
            Kirigami.Theme.disabledTextColor: !root.fadedLightText ? undefined : fullRep._fadedDisabledTextColor
            Kirigami.Theme.backgroundColor: !root.fadedLightText ? undefined : fullRep._fadedBackgroundColor
            Kirigami.Theme.alternateBackgroundColor: !root.fadedLightText ? undefined : fullRep._fadedAlternateBackgroundColor
            Kirigami.Theme.activeTextColor: !root.fadedLightText ? undefined : fullRep._fadedActiveTextColor
            Kirigami.Theme.linkColor: !root.fadedLightText ? undefined : fullRep._fadedLinkColor
            Kirigami.Theme.negativeTextColor: !root.fadedLightText ? undefined : fullRep._fadedNegativeTextColor
            Kirigami.Theme.neutralTextColor: !root.fadedLightText ? undefined : fullRep._fadedNeutralTextColor
            Kirigami.Theme.positiveTextColor: !root.fadedLightText ? undefined : fullRep._fadedPositiveTextColor

            Loader {
                id: detailLoader
                readonly property bool shown: fullRep.shownLayout === "cards"
                anchors.fill: parent
                active: root.hasLocation && (shown || fullRep.warmStage >= 2 || fullRep.detailBuilt)
                asynchronous: !shown
                onLoaded: fullRep.detailBuilt = true
                visible: shown
                sourceComponent: detailComp
            }
            Loader {
                id: simpleLoader
                readonly property bool shown: fullRep.shownLayout === "graph"
                anchors.fill: parent
                active: root.hasLocation && (shown || fullRep.warmStage >= 1 || fullRep.simpleBuilt)
                asynchronous: !shown
                onLoaded: fullRep.simpleBuilt = true
                visible: shown
                sourceComponent: simpleComp
            }
            Loader {
                id: detailedLoader
                readonly property bool shown: fullRep.shownLayout === "details"
                anchors.fill: parent
                active: root.hasLocation && (shown || fullRep.warmStage >= 1 || fullRep.detailedBuilt)
                asynchronous: !shown
                onLoaded: fullRep.detailedBuilt = true
                visible: shown
                sourceComponent: detailedComp
            }

            // Out of the box there is no default city, so this stands in for the weather
            // view (null above). hasLocation flips in configLocation's _setLocation and
            // the manual lat/lon fields.
            Kirigami.InlineMessage {
                id: locationHint
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Kirigami.Units.largeSpacing
                z: 100
                visible: !root.hasLocation
                enabled: fullRep.popupShown   // its button's shortcut (see popupShown)
                type: Kirigami.MessageType.Information
                text: i18n("No location set. Open settings to choose where to show the weather.")
                actions: [
                    Kirigami.Action {
                        text: i18n("Open settings")
                        icon.name: "configure"
                        onTriggered: Plasmoid.internalAction("configure").trigger()
                    }
                ]
            }

            // No forecast at all (nothing cached either) and the requests are failing —
            // typically the network is not up yet after login. Say so instead of leaving
            // an empty popup; the boot probe keeps retrying on its own.
            Kirigami.InlineMessage {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Kirigami.Units.largeSpacing
                z: 100
                visible: root.hasLocation && root.weatherCode < 0 && root.fetchFailing
                enabled: fullRep.popupShown   // its button's shortcut (see popupShown)
                type: Kirigami.MessageType.Warning
                text: i18n("Can't reach %1 yet. Retrying automatically.", root.provider ? root.provider.displayName : "")
                actions: [
                    Kirigami.Action {
                        text: i18n("Retry now")
                        icon.name: "view-refresh"
                        enabled: !root.loading
                        onTriggered: root.fetchWeather()
                    }
                ]
            }
        }
        Component { id: detailComp;   FullView     { weatherRoot: root } }
        Component { id: simpleComp;   SimpleView   { weatherRoot: root } }
        Component { id: detailedComp; DetailedView { weatherRoot: root } }

        // The wheel over the layout buttons, kept switching layouts while the pointer
        // stays put. Layouts of different widths resize the popup, which moves its
        // content under a still pointer; on Wayland the popup only learns where the
        // pointer is from the pointer's own moves, so the next notch went to where the
        // pointer had been in the old size — past the layout buttons, and nothing
        // switched until the mouse moved. From a notch over the buttons until the
        // pointer really moves (root.layoutWheelHeld), this takes the wheel over the
        // whole popup first, and nothing else: clicks and hovers pass through. In a
        // popup it reaches far past the popup's edges, as where the popup thinks the
        // pointer is can be outside it once it has narrowed under the pointer.
        // A MouseArea rather than a WheelHandler: a pointer handler turns down any
        // event from outside the window. And the pointer's moves are watched from the
        // popup's own item (fullRepHover), not from here: a HoverHandler on an item
        // over the others takes the hover from every button under it, and their hover
        // backgrounds went.
        // Switched on and off as an Item: a MouseArea's own `enabled` only turns its
        // mouse handling off and leaves the item in place, and every MouseArea has an
        // arrow cursor from the start, so the idle catcher put the arrow over the whole
        // popup, over the alert box's links and the graph's drag hand alike. A disabled Item
        // has no say in the cursor. (The MouseArea keeps its arrow while it catches: in
        // Qt 6.12 a cursor is also what makes its reach past the popup count.)
        Item {
            anchors.fill: parent
            anchors.margins: (root.planar || root.inSystemTray) ? 0 : -Kirigami.Units.gridUnit * 200
            z: 1000
            enabled: root.layoutWheelHeld
            MouseArea {
                id: layoutWheelCatcher
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                property real acc: 0   // the notch in progress (see wheel.js)
                onWheel: (wheel) => {
                    wheel.accepted = true;
                    var ad = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                    var dir = Wheel.step(layoutWheelCatcher, ad);
                    if (dir !== 0) root.stepLayout(dir);
                }
            }
        }
        // Lets go of layoutWheelHeld once the pointer moves. Only a move does: hover
        // events the popup repeats at the same spot (after a resize) don't, nor does
        // the pointer seeming to leave, as the popup narrowing past where it thinks
        // the pointer is makes it seem to. An ancestor of every button, so it shares
        // the hover with them rather than taking it.
        HoverHandler {
            id: fullRepHover
            property point lastAt: Qt.point(-1, -1)
            onPointChanged: {
                var p = point.scenePosition;
                if (Math.abs(p.x - lastAt.x) > 0.5 || Math.abs(p.y - lastAt.y) > 0.5) {
                    lastAt = Qt.point(p.x, p.y);
                    // Absorb the single coordinate jump delivered when pointerResyncProbe
                    // forces KWin to re-send wl_pointer.enter with the true position.
                    if (fullRep._resyncAbsorbOne && Date.now() - fullRep._resyncEndedMs < 150) {
                        fullRep._resyncAbsorbOne = false;
                    } else {
                        root.layoutWheelHeld = false;
                    }
                }
            }
        }

        // Wayland pointer re-sync after layout resizes. KWin updates a focused window's
        // input transformation silently without sending wl_pointer.motion, leaving Qt
        // with a stale surface-local pointer position (which libplasma's
        // EdgeEventForwarder then drops wheel events on when it falls outside the
        // shrunk window). Briefly mapping and immediately hiding a transparent,
        // non-activating Qt.ToolTip xdg_popup over the resized popup switches KWin's
        // pointer focus away and back, causing KWin to emit wl_pointer.enter with the
        // true surface-local coordinates — restoring hover, clicks and wheel delivery.
        readonly property bool _isWayland: Qt.platform.pluginName.indexOf("wayland") === 0
        readonly property var _popupWin: (root.planar || root.inSystemTray) ? null : fullRep.Window.window
        property double _layoutSwitchMs: 0
        property double _resyncEndedMs: 0
        property bool _resyncAbsorbOne: false
        property int _lastWinX: 0
        property int _lastWinY: 0
        property int _lastWinW: 0
        property int _lastWinH: 0

        function _syncLastWinGeom() {
            var win = _popupWin;
            if (!win) return;
            _lastWinX = Math.round(win.x);
            _lastWinY = Math.round(win.y);
            _lastWinW = Math.round(win.width);
            _lastWinH = Math.round(win.height);
        }

        function _onWinGeomChanged() {
            var win = _popupWin;
            if (!win) return;
            var nx = Math.round(win.x), ny = Math.round(win.y);
            var nw = Math.round(win.width), nh = Math.round(win.height);
            var movedOrShrank = _lastWinW > 0 && (
                nx !== _lastWinX || ny !== _lastWinY
                || nw < _lastWinW || nh < _lastWinH
            );
            _lastWinX = nx;
            _lastWinY = ny;
            _lastWinW = nw;
            _lastWinH = nh;
            if (!movedOrShrank) return;
            if (!root.expanded || !win.visible) return;
            if (Date.now() - _lastDragMs < 300) return;
            if (!root.layoutWheelHeld && Date.now() - _layoutSwitchMs > 1500) return;
            pointerResyncDelay.restart();
        }

        function _runPointerResync() {
            var win = _popupWin;
            if (!win || !win.visible || !root.expanded) return;
            var w = Math.round(win.width);
            var h = Math.round(win.height);
            if (w <= 0 || h <= 0) return;
            if (pointerResyncProbe.visible) {
                pointerResyncProbe.visible = false;
            }
            probeWheel.acc = 0;
            pointerResyncProbe.transientParent = win;
            pointerResyncProbe.x = Math.round(win.x);
            pointerResyncProbe.y = Math.round(win.y);
            pointerResyncProbe.width = w;
            pointerResyncProbe.height = h;
            pointerResyncProbe.visible = true;
            pointerResyncHide.restart();
        }

        function _hidePointerResync() {
            pointerResyncHide.stop();
            probeWheel.acc = 0;
            if (!pointerResyncProbe.visible) return;
            _resyncEndedMs = Date.now();
            _resyncAbsorbOne = true;
            pointerResyncProbe.visible = false;
        }

        function _cancelPointerResync() {
            pointerResyncDelay.stop();
            pointerResyncHide.stop();
            _resyncAbsorbOne = false;
            probeWheel.acc = 0;
            if (pointerResyncProbe.visible) pointerResyncProbe.visible = false;
        }

        Connections {
            target: fullRep._popupWin
            enabled: fullRep._isWayland && fullRep._popupWin !== null
            function onXChanged()      { fullRep._onWinGeomChanged(); }
            function onYChanged()      { fullRep._onWinGeomChanged(); }
            function onWidthChanged()  { fullRep._onWinGeomChanged(); }
            function onHeightChanged() { fullRep._onWinGeomChanged(); }
        }

        // Coalesce resize + PopupPlasmaWindow reposition + buffer commit before bouncing
        // pointer focus. Restarts automatically if fitToTabs() adjusts the width 60 ms later.
        Timer {
            id: pointerResyncDelay
            interval: 25
            onTriggered: fullRep._runPointerResync()
        }
        // Safety cap so the invisible probe can never linger if the pointer is outside
        // the popup (e.g. switched via keyboard or already moved away).
        Timer {
            id: pointerResyncHide
            interval: 60
            onTriggered: fullRep._hidePointerResync()
        }

        Window {
            id: pointerResyncProbe
            visible: false
            flags: Qt.ToolTip | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
            color: "transparent"

            Item {
                anchors.fill: parent
                HoverHandler {
                    onHoveredChanged: {
                        // Defer hiding by one event-loop turn so we don't tear down
                        // the QWaylandWindow re-entrantly inside its own enter event.
                        if (hovered && pointerResyncProbe.visible)
                            Qt.callLater(fullRep._hidePointerResync);
                    }
                }
                // Forward any fast wheel notch that lands during the single frame the
                // probe is mapped, so rapid scrolling never loses a step.
                WheelHandler {
                    id: probeWheel
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    property real acc: 0
                    onWheel: (wheel) => {
                        wheel.accepted = true;
                        var ad = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                        var dir = Wheel.step(probeWheel, ad);
                        if (dir !== 0) {
                            root.layoutWheelHeld = true;
                            root.stepLayout(dir);
                        }
                    }
                }
            }
        }
    }
}
