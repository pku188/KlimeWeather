/*
 * One element of the Detailed view (see DetailedView), for the hour the view shows:
 *  - a reading: its icon, and beside it its name over its value — the name level
 *    with the icon's top, the value with its bottom. Pressure and wind draw an
 *    instrument in the icon's place: a gauge whose needle points at the hour's
 *    pressure, and a compass whose arrow shows where the wind comes from and blows to;
 *  - the sun: the day's length over sunrise and sunset, an arc between them with
 *    the sun where it is at that hour, and how long until it next rises or sets;
 *  - the moon: its phase's name over an arc like the sun's, between the rise and the
 *    set of the pass across the sky the hour falls in, with the moon on it drawn in its
 *    phase, and how long until it next sets or rises;
 *  - the hour's weather: its condition icon (as the header's Weather Elements draw it), and
 *    beside it the condition over the temperature, as a reading's name and value.
 * The date is a reading too: the hour's time of day, the hour and its date.
 * Names and values read as the Weather Elements' text style prints them; the icons and
 * values have colour settings of their own (Appearance → Detailed view).
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import "moon.js" as Moon

Item {
    id: el
    property var weatherRoot: null
    property string elementId: ""
    property var sample: null        // the hour the view shows
    property bool isNow: false       // the current one, which the Date reads to the minute
    property int dayIdx: 0           // its day
    // That hour — now, for the first one — as new Date() reads the forecast's own times
    // (the location's clock), and as a true instant.
    property var refDate: new Date()
    property real refUtcMs: Date.now()
    property int fontPx: 15
    property int fontWeight: Font.DemiBold
    // the width a reading's text is laid out in, which holds while the hour changes
    property real textWidth: 0
    // For the sun and the moon, the width their column leaves them (0: as wide as they
    // are): the arc gives way first, then the title's end. And whether the line under
    // them is on two, the time on the second, where captionWidest wouldn't fit on one:
    // that is the line at its longest, so it holds while the hour changes.
    property real room: 0
    property bool captionSplit: false
    readonly property real captionWidest: loader.item && loader.item.captionWidest ? loader.item.captionWidest : 0
    // between a reading's icon and its text
    property int iconGap: Kirigami.Units.largeSpacing
    // the view's go-ahead to build the weather's animated icon, and to let it move
    // (see ConditionIcon)
    property bool iconCanBuild: true
    property bool iconPlaying: true

    // An icon a little taller than the name and value on top of each other.
    readonly property int iconSize: Math.round(fontPx * 2.6)
    // Appearance → Detailed view → Element icon color and Element font color
    readonly property bool coloredIcons: !!weatherRoot && weatherRoot.detailedIconsColored
    readonly property bool coloredValues: !weatherRoot || weatherRoot.detailedValuesColored
    readonly property var day: weatherRoot && dayIdx >= 0 && dayIdx < weatherRoot.dailyData.length
                               ? weatherRoot.dailyData[dayIdx] : null

    implicitWidth: loader.item ? loader.item.implicitWidth : 0
    implicitHeight: loader.item ? loader.item.implicitHeight : 0

    // Extra breakdown shown in a rich-text hover tooltip for elements that expose one.
    readonly property bool hasDetail: !!(loader.item && loader.item.hasDetail)
    // The tooltip shows on hover after the usual delay, and a click shows it at once
    // or hides it. One hidden by a click stays hidden while the pointer stays (hover
    // alone would bring it back after the delay); leaving the element hides it and
    // resets both. On a touch screen a tap shows it, and it goes with a second tap or
    // a tap anywhere else (the tooltip's own close policy, see onClosed).
    property bool tipPinned: false      // shown by a click
    property bool tipDismissed: false   // hidden by a click while hovered
    // the hover highlight and the info cues, lit while hovered or shown by a tap
    readonly property bool tipLit: elHover.hovered || tipPinned
    readonly property bool _tipWanted: hasDetail && !tipDismissed && (tipPinned || elHover.hovered)
    function toggleTip() {
        if (tipLoader.item && tipLoader.item.visible) {
            tipPinned = false;
            tipDismissed = true;
        } else {
            tipDismissed = false;
            tipPinned = true;   // its delay drops to 0 with this, and activates tipLoader
            // A hover's delay may be running already, which a new delay doesn't
            // restart: opening now shows it without waiting for that.
            if (tipLoader.item && tipLoader.item.liveHtml.length > 0)
                tipLoader.item.open();
        }
    }
    Accessible.role: hasDetail ? Accessible.Button : Accessible.StaticText
    Accessible.name: {
        if (!weatherRoot) return "";
        var hour = isNow && elementId === "date" ? null : sample;
        var said = weatherRoot.spokenElement(elementId === "moon" ? "moonTimes" : elementId, dayIdx, hour);
        if (elementId === "moon") said = [weatherRoot.spokenElement("moon", dayIdx, hour), said].filter(Boolean).join(", ");
        return said || i18nc("@info:whatsthis spoken by a screen reader: an element the hour has no value for",
                             "%1: no data", weatherRoot.metricLabel(elementId, dayIdx, hour));
    }
    Accessible.onPressAction: if (hasDetail) toggleTip()
    HoverHandler {
        id: elHover
        enabled: el.hasDetail
        onHoveredChanged: if (!hovered) { el.tipPinned = false; el.tipDismissed = false; }
    }
    TapHandler {
        enabled: el.hasDetail
        onTapped: el.toggleTip()
    }
    Rectangle {
        z: -1
        anchors.fill: parent
        anchors.margins: -Kirigami.Units.smallSpacing
        radius: Kirigami.Units.cornerRadius * 1.5
        color: el.tipLit && el.hasDetail
               ? Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                         Kirigami.Theme.textColor.b, 0.06)
               : "transparent"
        Behavior on color { ColorAnimation { duration: 150 } }
    }
    // ToolTip and its rich-text detail HTML are built only on first hover/tap,
    // saving 18+ popup instances, QTextDocument parses, and astronomy/peak scans
    // when DetailedView opens or updates in the background.
    Loader {
        id: tipLoader
        property bool _built: false
        active: el._tipWanted || _built
        onLoaded: _built = true
        sourceComponent: detailTipComp
    }
    Component {
        id: detailTipComp
        ToolTip {
            id: detailTip
            parent: el
            // Evaluated only while wanted so closed/unhovered data updates and
            // hour scrolling do zero HTML formatting or astronomy work.
            readonly property string liveHtml: (el._tipWanted && loader.item && loader.item.detailHtml)
                                               ? loader.item.detailHtml() : ""
            // Keep the last non-empty HTML during fade-out so the closing tooltip
            // doesn't flash blank before its exit transition finishes.
            property string cachedHtml: ""
            onLiveHtmlChanged: if (liveHtml.length > 0) cachedHtml = liveHtml
            // Created at the moment it is wanted, so `visible` would be true during
            // creation; bindings run in declaration order there, and one evaluated
            // before `delay` opened the first hover at once. Turning visible only
            // once complete opens it as a change, with `delay` already in place.
            property bool _complete: false
            Component.onCompleted: {
                if (liveHtml.length > 0) cachedHtml = liveHtml;
                _complete = true;
            }
            visible: _complete && el._tipWanted && liveHtml.length > 0
            delay: el.tipPinned ? 0 : Kirigami.Units.toolTipDelay
            // closed by the tooltip itself (Escape, or a press elsewhere): no longer pinned
            onClosed: el.tipPinned = false
            contentItem: Label {
                // the tooltip's own colours (see AlertIndicator)
                Kirigami.Theme.colorSet: detailTip.Kirigami.Theme.colorSet
                Kirigami.Theme.inherit: false
                color: Kirigami.Theme.textColor
                textFormat: Text.RichText
                text: detailTip.liveHtml.length > 0 ? detailTip.liveHtml : detailTip.cachedHtml
                font: detailTip.font
            }
        }
    }

    // Subtle visual cue beside elements that contain extra information in their tooltip.
    component InfoCue: Item {
        id: cue
        property bool hovered: false
        property int size: Math.max(10, Math.round(el.fontPx * 0.78))
        implicitWidth: size
        implicitHeight: size
        opacity: hovered ? 0.88 : 0.34
        Behavior on opacity { NumberAnimation { duration: 140 } }
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: Kirigami.Theme.textColor
            Rectangle {
                width: Math.max(1.5, Math.round(parent.width * 0.15))
                height: width
                radius: width / 2
                color: Kirigami.Theme.textColor
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.round(parent.height * 0.21)
            }
            Rectangle {
                width: Math.max(1.5, Math.round(parent.width * 0.15))
                height: Math.max(3, Math.round(parent.height * 0.33))
                radius: width / 2
                color: Kirigami.Theme.textColor
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.round(parent.height * 0.46)
            }
        }
    }

    Loader {
        id: loader
        sourceComponent: el.elementId === "sun" ? sunComponent
                       : el.elementId === "moon" ? moonComponent
                       : el.elementId === "weather" ? weatherComponent : readingComponent
    }

    // ── Coming in (DetailedView's entrance) ──
    // After `delay` ms the element rises into place, grows to its size and fades in, as
    // the Daily forecast deals its cards; the sun and the moon cross their arcs to where
    // they are.
    property real arcSweep: 1   // how far along their way to where they are they show
    readonly property var _enterEasing: [0.2, 0.7, 0.25, 1, 1, 1]
    transform: [
        Translate { id: enterShift },
        Scale {
            id: enterScale
            origin.x: el.width / 2
            origin.y: el.height / 2
            yScale: xScale
        }
    ]
    SequentialAnimation {
        id: enterAnim
        property int duration: 0
        PauseAnimation { id: enterPause }
        ParallelAnimation {
            NumberAnimation {
                target: el; property: "opacity"; from: 0; to: 1; duration: enterAnim.duration
                easing.type: Easing.BezierSpline; easing.bezierCurve: el._enterEasing
            }
            NumberAnimation {
                target: enterShift; property: "y"; from: Math.round(el.fontPx * 1.2); to: 0
                duration: enterAnim.duration
                easing.type: Easing.BezierSpline; easing.bezierCurve: el._enterEasing
            }
            NumberAnimation {
                target: enterScale; property: "xScale"; from: 0.85; to: 1; duration: enterAnim.duration
                easing.type: Easing.BezierSpline; easing.bezierCurve: el._enterEasing
            }
            NumberAnimation {
                target: el; property: "arcSweep"; from: 0; to: 1
                duration: Math.round(enterAnim.duration * 2.4); easing.type: Easing.InOutCubic
            }
        }
    }
    function enter(delay, duration) {
        enterAnim.stop();
        if (duration <= 0) {
            opacity = 1;
            enterShift.y = 0;
            enterScale.xScale = 1;
            arcSweep = 1;
            return;
        }
        // hidden from the first frame on, not only once its turn comes
        opacity = 0;
        arcSweep = 0;
        enterPause.duration = Math.max(0, delay);
        enterAnim.duration = duration;
        enterAnim.start();
    }

    // ── What the sun and the moon share ──
    // the time in the line under them, on a line of its own where that is split
    function captionTime(ms) { return (captionSplit ? "\n" : "") + duration(ms); }
    readonly property real _longestMs: (23 * 60 + 59) * 60000
    // how far the artwork of a rise or a set reaches past its slot, on either side
    readonly property int skySpill: Math.round(iconSize * 0.2)
    component SkyCaption: Label {
        // split, it is two lines high whatever it says ("—" too), so the sun and the moon
        // stay level
        property string line: ""
        text: el.captionSplit && line.indexOf("\n") < 0 ? line + "\n" : line
        Layout.alignment: Qt.AlignHCenter
        // (one line is centred by the layout, on whole pixels)
        horizontalAlignment: el.captionSplit ? Text.AlignHCenter : Text.AlignLeft
        font.pixelSize: el.fontPx
        opacity: 0.7
    }
    component SkyTitle: RowLayout {
        id: title
        property alias text: titleLabel.text
        Layout.alignment: Qt.AlignHCenter
        spacing: 5
        Label {
            id: titleLabel
            Accessible.ignored: true
            Layout.maximumWidth: el.room > 0
                ? Math.max(0, el.room - (titleCue.visible ? titleCue.implicitWidth + title.spacing : 0))
                : Number.POSITIVE_INFINITY
            elide: Text.ElideRight
            font.pixelSize: el.fontPx
            font.weight: el.fontWeight
        }
        InfoCue {
            id: titleCue
            visible: el.hasDetail
            hovered: el.tipLit
            Layout.alignment: Qt.AlignVCenter
        }
    }

    // A Meteocons reading icon `size` tall: the box is larger, its artwork's empty
    // edges spilling past the slot. Monochrome, its lines are drawn less bold than the
    // smaller icons elsewhere (readingIcon's `detailed`).
    component ElementIcon: Item {
        id: icon
        property string name: ""
        property int size: el.iconSize
        implicitWidth: size
        implicitHeight: size
        ReadingImage {
            anchors.centerIn: parent
            width: Math.round(icon.size * 1.9 * (el.weatherRoot ? el.weatherRoot.readingIconScale(icon.name) : 1))
            height: width
            weatherRoot: el.weatherRoot
            name: icon.name
            colored: el.coloredIcons
            detailed: true
        }
    }

    // "5h 12m", or "12m" under an hour
    function duration(ms) {
        var mins = Math.max(0, Math.round(ms / 60000)), h = Math.floor(mins / 60), m = mins % 60;
        return h > 0 ? i18nc("a duration: hours and minutes", "%1h %2m", h, m)
                     : i18nc("a duration: minutes", "%1m", m);
    }
    // The location's offset from UTC, in seconds; the viewer's own while it isn't known.
    readonly property real utcOffset: weatherRoot && !isNaN(weatherRoot.utcOffsetSeconds)
                                      ? weatherRoot.utcOffsetSeconds : -new Date().getTimezoneOffset() * 60

    // ── a reading ──
    Component {
        id: readingComponent
        RowLayout {
            id: reading
            spacing: el.iconGap
            // the hour itself, or now (no hour) for the Date of the current one
            readonly property var hour: el.isNow && el.elementId === "date" ? null : el.sample
            readonly property string value: el.weatherRoot
                ? el.weatherRoot.metricValue(el.elementId, el.dayIdx, hour, el.coloredValues) : ""
            // the icon, or one drawn in its place: the pressure's gauge and the wind's
            // compass — which also takes over the wind's direction arrow after its
            // value — and the air quality's gauge
            Loader {
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: el.elementId === "pressure" ? gaugeIcon
                               : el.elementId === "wind" ? compassIcon
                               : el.elementId === "airQuality" ? airIcon : plainIcon
            }
            Component {
                id: plainIcon
                ElementIcon { name: el.weatherRoot ? el.weatherRoot.metricIconAt(el.elementId, reading.hour) : "" }
            }
            Component {
                id: gaugeIcon
                PressureGauge {
                    hPa: el.weatherRoot ? el.weatherRoot._at(reading.hour, "pressure", el.weatherRoot.pressure) : NaN
                }
            }
            Component {
                id: compassIcon
                WindCompass {
                    from: reading.hour && reading.hour.windDir !== undefined && reading.hour.windDir !== null
                          ? reading.hour.windDir : NaN
                    // as still as the value says: "0 km/h"
                    calm: {
                        var ws = el.weatherRoot ? el.weatherRoot._at(reading.hour, "wind", el.weatherRoot.windSpeed) : NaN;
                        return !isNaN(ws) && el.weatherRoot.windNum(ws) === 0;
                    }
                }
            }
            Component {
                id: airIcon
                AirGauge { aqi: el.weatherRoot ? el.weatherRoot.airIndex(el.weatherRoot._airAt(reading.hour)) : NaN }
            }
            // Rich-text breakdown shown on hover (pressure trend, cloud layers, UV peak,
            // wind Beaufort, sunshine/solar stats, air pollutants + dust, pollen, snowfall).
            readonly property bool hasDetail: !!el.weatherRoot
                && el.weatherRoot.metricHasDetailAt(el.elementId, el.dayIdx, hour)
            function detailHtml() {
                return el.weatherRoot ? el.weatherRoot.metricDetail(el.elementId, el.dayIdx, hour) : "";
            }
            ColumnLayout {
                spacing: 0
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: el.textWidth > 0 ? el.textWidth : -1
                RowLayout {
                    id: labelRow
                    Layout.fillWidth: true
                    spacing: 4
                    Label {
                        Accessible.ignored: true
                        Layout.maximumWidth: el.textWidth > 0
                            ? Math.max(0, el.textWidth - (readingCue.visible ? readingCue.implicitWidth + labelRow.spacing : 0))
                            : Number.POSITIVE_INFINITY
                        elide: Text.ElideRight
                        text: el.weatherRoot ? el.weatherRoot.metricLabel(el.elementId, el.dayIdx, reading.hour) : ""
                        font.pixelSize: el.fontPx
                        opacity: 0.7
                    }
                    InfoCue {
                        id: readingCue
                        visible: el.hasDetail
                        hovered: el.tipLit
                        Layout.alignment: Qt.AlignVCenter
                    }
                    Item { Layout.fillWidth: true }
                }
                Label {
                    Accessible.ignored: true
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    textFormat: Text.StyledText
                    text: reading.value.length ? reading.value : "—"
                    font.pixelSize: el.fontPx
                    font.weight: el.fontWeight
                }
            }
        }
    }

    // ── the hour's weather and temperature ──
    Component {
        id: weatherComponent
        RowLayout {
            id: weatherBlock
            spacing: el.iconGap
            readonly property bool hasDetail: false
            function detailHtml() { return ""; }
            readonly property var hour: el.sample
            // The current hour shows what the header does — the current temperature
            // rather than the hour's forecast, which can round a degree apart. Another
            // hour, as the hourly cards: one likely to rain shows rain, whatever its code.
            readonly property bool now: el.isNow && !!el.weatherRoot
            readonly property int code: now ? el.weatherRoot.heroCode
                : hour && el.weatherRoot
                ? el.weatherRoot.precipAwareCode(hour.code, hour.precip, hour.precipAmt, hour.snow, hour.temp) : -1
            readonly property int dayFlag: now ? el.weatherRoot.heroDay : hour ? hour.day : 1
            readonly property string tempText: now ? el.weatherRoot.temperatureText
                : hour && el.weatherRoot ? el.weatherRoot.tempStr(hour.temp) : "—"
            // a reading icon's slot, the condition icon a little larger in it: it shows
            // the weather of the whole element
            Item {
                Layout.preferredWidth: el.iconSize
                Layout.preferredHeight: el.iconSize
                Layout.alignment: Qt.AlignVCenter
                ConditionIcon {
                    anchors.centerIn: parent
                    width: Math.round(el.iconSize * 1.25)
                    height: width
                    weatherRoot: el.weatherRoot
                    code: weatherBlock.code
                    day: weatherBlock.dayFlag
                    cloud: weatherBlock.now ? el.weatherRoot.heroCloud : weatherBlock.hour ? weatherBlock.hour.cloud : NaN
                    // this view's Element icon pack's in colour, else monochrome (see
                    // ConditionIcon)
                    elementColored: el.coloredIcons
                    elementDetailed: true
                    // it moves with the hourly cards (Appearance → Common → Weather icon animation)
                    animate: el.weatherRoot ? el.weatherRoot.animatedHourlyIcons : false
                    canBuild: el.iconCanBuild
                    playing: el.iconPlaying
                }
            }
            ColumnLayout {
                spacing: 0
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: el.textWidth > 0 ? el.textWidth : -1
                Label {
                    Accessible.ignored: true
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: el.weatherRoot && weatherBlock.code >= 0
                          ? el.weatherRoot.conditionText(weatherBlock.code, weatherBlock.dayFlag) : "—"
                    font.pixelSize: el.fontPx
                    opacity: 0.7
                }
                Label {
                    Accessible.ignored: true
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: weatherBlock.tempText
                    font.pixelSize: el.fontPx
                    font.weight: el.fontWeight
                }
            }
        }
    }

    // ── the sun ──
    Component {
        id: sunComponent
        ColumnLayout {
            id: sunBlock
            spacing: Kirigami.Units.smallSpacing
            readonly property var rise: el.day && el.day.sunrise ? new Date(el.day.sunrise) : null
            readonly property var set: el.day && el.day.sunset ? new Date(el.day.sunset) : null
            readonly property bool known: !!rise && !!set && !isNaN(rise.getTime()) && !isNaN(set.getTime())
            readonly property real t: el.refDate ? el.refDate.getTime() : 0
            // the next sunrise after the sun has set: the next day's, else a day on
            readonly property real nextRise: {
                if (!known) return NaN;
                var next = el.weatherRoot && el.dayIdx + 1 < el.weatherRoot.dailyData.length
                           ? el.weatherRoot.dailyData[el.dayIdx + 1].sunrise : "";
                var d = next ? new Date(next) : null;
                return d && !isNaN(d.getTime()) ? d.getTime() : rise.getTime() + 86400000;
            }
            readonly property bool up: known && t >= rise.getTime() && t < set.getTime()
            // how far along its arc the sun is: 0 at sunrise, 1 at sunset
            readonly property real along: !known ? 0 : up ? (t - rise.getTime()) / (set.getTime() - rise.getTime())
                                        : (t < rise.getTime() ? 0 : 1)
            readonly property bool hasDetail: !!el.weatherRoot && !!el.day && !!el.day.date
                && !!Plasmoid.configuration
                && Plasmoid.configuration.latitude !== undefined
                && Plasmoid.configuration.longitude !== undefined
                && !isNaN(Plasmoid.configuration.latitude)
                && !isNaN(Plasmoid.configuration.longitude)
            function detailHtml() {
                return el.weatherRoot ? el.weatherRoot.sunDetail(el.dayIdx, el.day) : "";
            }
            function toSet(time) { return i18n("To sunset: %1", time); }
            function toRise(time) { return i18n("To sunrise: %1", time); }
            FontMetrics { id: sunCaptionFont; font.family: Kirigami.Theme.defaultFont.family; font.pixelSize: el.fontPx }
            readonly property real captionWidest: {
                var _font = sunCaptionFont.font, time = el.duration(el._longestMs);   // (advanceWidth() isn't watched)
                return Math.ceil(Math.max(sunCaptionFont.advanceWidth(toSet(time)), sunCaptionFont.advanceWidth(toRise(time))));
            }

            SkyTitle { text: sunBlock.known ? el.duration(sunBlock.set.getTime() - sunBlock.rise.getTime()) : "—" }
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: sunArc.visible ? Kirigami.Units.smallSpacing : 2 * el.skySpill + Kirigami.Units.largeSpacing
                ColumnLayout {
                    id: sunriseSide
                    spacing: 0
                    ElementIcon { name: "sunrise"; Layout.alignment: Qt.AlignHCenter }
                    Label {
                        Accessible.ignored: true
                        Layout.alignment: Qt.AlignHCenter
                        text: el.day && el.weatherRoot ? el.weatherRoot._sunClock(el.day.sunrise) || "—" : "—"
                        font.pixelSize: el.fontPx
                        font.weight: el.fontWeight
                    }
                }
                SkyArc {
                    id: sunArc
                    sides: sunriseSide.implicitWidth + sunsetSide.implicitWidth
                    along: sunBlock.along * el.arcSweep
                    up: sunBlock.up
                    bodyColor: el.coloredIcons ? (el.weatherRoot ? el.weatherRoot.sunColor : "#ffb74d")
                                               : Kirigami.Theme.textColor
                }
                ColumnLayout {
                    id: sunsetSide
                    spacing: 0
                    ElementIcon { name: "sunset"; Layout.alignment: Qt.AlignHCenter }
                    Label {
                        Accessible.ignored: true
                        Layout.alignment: Qt.AlignHCenter
                        text: el.day && el.weatherRoot ? el.weatherRoot._sunClock(el.day.sunset) || "—" : "—"
                        font.pixelSize: el.fontPx
                        font.weight: el.fontWeight
                    }
                }
            }
            // always there, as the moon's
            SkyCaption {
                line: !sunBlock.known ? ""
                    : sunBlock.up ? sunBlock.toSet(el.captionTime(sunBlock.set.getTime() - sunBlock.t))
                    : sunBlock.toRise(el.captionTime((sunBlock.t < sunBlock.rise.getTime()
                                                      ? sunBlock.rise.getTime() : sunBlock.nextRise) - sunBlock.t))
            }
        }
    }

    // ── the sky's arc, for the sun and the moon ──
    // A faint half circle from rising (left) to setting (right), the part already
    // crossed in the body's colour, and the body where it is (`along`: 0 just risen, 1
    // set), fainter while it is down. The moon is a disc in its phase (`phase` and `lit`
    // as moon.js gives them), larger than the sun's dot: the arc keeps the sun's size,
    // and the moon reaches up into the room above the canvas.
    component SkyArc: Canvas {
        id: arc
        property real along: 0
        property bool up: false
        property color bodyColor: Kirigami.Theme.textColor
        property bool moon: false
        property real phase: 0
        property real lit: 0
        readonly property color lineColor: Kirigami.Theme.textColor
        readonly property color backColor: Kirigami.Theme.backgroundColor
        // the sun's dot, which sets the arc's size, and the body drawn
        readonly property int sunDot: Math.max(3, Math.round(el.fontPx * 0.35))
        readonly property int bodyR: moon ? Math.max(5, Math.round(el.fontPx * 0.55)) : sunDot
        readonly property int headroom: Math.max(0, bodyR - sunDot)
        // south of the equator the moon is lit from the other side
        readonly property bool mirrored: Plasmoid.configuration.latitude < 0
        // the rise and the set beside it: in a narrow column the arc takes what they leave,
        // and goes where it would be narrower than an icon
        property real sides: 0
        readonly property int fullWidth: Math.round(el.iconSize * 2.3)
        readonly property int fitWidth: el.room > 0
            ? Math.min(fullWidth, Math.floor(el.room - sides - 2 * (Kirigami.Units.smallSpacing + el.skySpill))) : fullWidth
        visible: fitWidth >= el.iconSize
        Layout.preferredWidth: fitWidth
        Layout.preferredHeight: el.iconSize + headroom
        Layout.topMargin: -headroom
        Layout.alignment: Qt.AlignTop
        onAlongChanged: requestPaint()
        onUpChanged: requestPaint()
        onBodyColorChanged: requestPaint()
        onPhaseChanged: requestPaint()
        onLitChanged: requestPaint()
        onLineColorChanged: requestPaint()
        onBackColorChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var r = Math.min(width / 2, el.iconSize) - sunDot - 1, cx = width / 2, cy = height - 1;
            if (r <= 0) return;
            var b = bodyColor;
            ctx.lineWidth = 1.5;
            ctx.lineCap = "round";
            // the whole way faintly, the part crossed fully
            ctx.strokeStyle = Qt.rgba(lineColor.r, lineColor.g, lineColor.b, 0.3);
            ctx.beginPath();
            ctx.arc(cx, cy, r, Math.PI, 2 * Math.PI, false);
            ctx.stroke();
            if (along > 0) {
                ctx.strokeStyle = Qt.rgba(b.r, b.g, b.b, 0.85);
                ctx.beginPath();
                ctx.arc(cx, cy, r, Math.PI, Math.PI + Math.PI * along, false);
                ctx.stroke();
            }
            var a = Math.PI + Math.PI * along, x = cx + r * Math.cos(a), y = cy + r * Math.sin(a);
            if (!moon) {
                ctx.fillStyle = Qt.rgba(b.r, b.g, b.b, up ? 1 : 0.45);
                ctx.beginPath();
                ctx.arc(x, y, sunDot, 0, 2 * Math.PI, false);
                ctx.fill();
                return;
            }
            var R = bodyR, k = up ? 1 : 0.45;
            // the disc covers the arc behind it; its dark side faint, its rim a little
            // clearer, so a new moon still shows
            ctx.beginPath();
            ctx.arc(x, y, R, 0, 2 * Math.PI, false);
            ctx.fillStyle = backColor;
            ctx.fill();
            ctx.fillStyle = Qt.rgba(b.r, b.g, b.b, 0.16 * k);
            ctx.fill();
            ctx.lineWidth = 1;
            ctx.strokeStyle = Qt.rgba(b.r, b.g, b.b, 0.5 * k);
            ctx.stroke();
            // The lit part: down the lit limb from top to bottom, and back up along the
            // terminator, half an ellipse R·c wide (c = 1 − 2·lit: 1 new, 0 at the
            // quarters, −1 full) — on the limb's side while a crescent, past the middle
            // once gibbous. Waxing, the right limb is lit (seen from the north).
            var side = (phase < 0.5 ? 1 : -1) * (mirrored ? -1 : 1), c = 1 - 2 * lit, n = 24, i, t;
            ctx.beginPath();
            for (i = 0; i <= n; ++i) {
                t = -Math.PI / 2 + Math.PI * i / n;
                if (i === 0) ctx.moveTo(x + side * R * Math.cos(t), y + R * Math.sin(t));
                else ctx.lineTo(x + side * R * Math.cos(t), y + R * Math.sin(t));
            }
            for (i = n; i >= 0; --i) {
                t = -Math.PI / 2 + Math.PI * i / n;
                ctx.lineTo(x + side * R * c * Math.cos(t), y + R * Math.sin(t));
            }
            ctx.closePath();
            ctx.fillStyle = Qt.rgba(b.r, b.g, b.b, k);
            ctx.fill();
        }
    }

    // ── the pressure gauge ──
    // In the barometer icon's place: a dial three quarters round, low pressure at its
    // left end and high at its right, its needle at the hour's pressure (at sea level,
    // as both providers give it). The scale runs from 963 to 1063 hPa with the standard
    // 1013 at the top, marked by a gap in the ring; beyond its ends the needle rests on
    // them. In colour the ring is the scale itself — purple for a deep low, blue for
    // rain, green about normal, amber for fair weather and orange for a strong high —
    // else it is faint, and bright from the top to the needle: how far the pressure is
    // below or above normal. The needle swings to a new hour's pressure, and up from the
    // low end as the element comes in.
    component PressureGauge: Item {
        id: gauge
        property real hPa: NaN
        readonly property real low: 963
        readonly property real high: 1063
        // how far along the scale the needle points: 0 at the low end, 1 at the high
        property real at: isNaN(hPa) ? 0.5 : Math.max(0, Math.min(1, (hPa - low) / (high - low)))
        Behavior on at {
            NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
        }
        readonly property real sweep: el.arcSweep
        readonly property bool colored: el.coloredIcons
        readonly property color lineColor: Kirigami.Theme.textColor
        // the scale's colours, low to high, pre-parsed so the ring doesn't re-parse
        // hex strings on every segment
        readonly property var stops: [[0, Qt.color("#7e57c2")], [0.25, Qt.color("#42a5f5")],
                                      [0.5, Qt.color("#66bb6a")], [0.75, Qt.color("#ffb300")],
                                      [1, Qt.color("#f4511e")]]
        function scaleColor(t) {
            for (var i = 1; i < stops.length; ++i) {
                if (t > stops[i][0] && i < stops.length - 1) continue;
                var a = stops[i - 1][1], b = stops[i][1];
                var u = Math.max(0, Math.min(1, (t - stops[i - 1][0]) / (stops[i][0] - stops[i - 1][0])));
                return Qt.rgba(a.r + (b.r - a.r) * u, a.g + (b.g - a.g) * u, a.b + (b.b - a.b) * u, 1);
            }
            return lineColor;
        }
        implicitWidth: el.iconSize
        implicitHeight: el.iconSize

        // Static ring layer: paints the 48-segment colour scale (or faint monochrome
        // track) once, and only repaints on colour/theme/size changes — never during
        // the entrance sweep or hour scrolling.
        Canvas {
            id: ringCanvas
            anchors.fill: parent
            readonly property bool colored: gauge.colored
            readonly property color lineColor: gauge.lineColor
            onColoredChanged: requestPaint()
            onLineColorChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d");
                ctx.reset();
                var size = Math.min(width, height), cx = width / 2, cy = height / 2;
                var lw = Math.max(2, size * 0.065), R = size / 2 - lw / 2 - 0.5;
                if (R <= 0) return;
                // the ring from its low end (bottom left) round over the top to its high
                // end (bottom right); `gap`: half the opening at the top, as an angle
                var start = 0.75 * Math.PI, span = 1.5 * Math.PI, top = 1.5 * Math.PI, gap = lw * 0.6 / R;
                ctx.lineWidth = lw;
                ctx.lineCap = "butt";
                if (colored) {
                    // short pieces, each in the colour of its place on the scale, a hair
                    // over their neighbours so no seam shows between them
                    var halves = [[start, top - gap], [top + gap, start + span]], n = 24, over = 0.01;
                    for (var h = 0; h < 2; ++h) {
                        var a0 = halves[h][0], a1 = halves[h][1];
                        for (var i = 0; i < n; ++i) {
                            var s0 = a0 + (a1 - a0) * i / n, s1 = a0 + (a1 - a0) * (i + 1) / n;
                            ctx.strokeStyle = gauge.scaleColor(((s0 + s1) / 2 - start) / span);
                            ctx.beginPath();
                            ctx.arc(cx, cy, R, s0 - (i > 0 ? over : 0), s1 + (i < n - 1 ? over : 0), false);
                            ctx.stroke();
                        }
                    }
                } else {
                    var c = lineColor;
                    ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, 0.3);
                    ctx.beginPath();
                    ctx.arc(cx, cy, R, start, top - gap, false);
                    ctx.stroke();
                    ctx.beginPath();
                    ctx.arc(cx, cy, R, top + gap, start + span, false);
                    ctx.stroke();
                }
            }
        }

        // Dynamic needle layer (plus the monochrome active arc from top to needle):
        // only 2–3 primitives per animation frame.
        Canvas {
            id: needleCanvas
            anchors.fill: parent
            readonly property real at: gauge.at
            readonly property real hPa: gauge.hPa
            readonly property real sweep: gauge.sweep
            readonly property bool colored: gauge.colored
            readonly property color lineColor: gauge.lineColor
            onAtChanged: requestPaint()
            onHPaChanged: requestPaint()
            onSweepChanged: requestPaint()
            onColoredChanged: requestPaint()
            onLineColorChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d");
                ctx.reset();
                var known = !isNaN(hPa);
                if (!known) return;
                var size = Math.min(width, height), cx = width / 2, cy = height / 2;
                var lw = Math.max(2, size * 0.065), R = size / 2 - lw / 2 - 0.5;
                if (R <= 0) return;
                var start = 0.75 * Math.PI, span = 1.5 * Math.PI, top = 1.5 * Math.PI, gap = lw * 0.6 / R;
                var c = lineColor, needle = start + span * at * sweep;
                if (!colored && (needle < top - gap || needle > top + gap)) {
                    ctx.lineWidth = lw;
                    ctx.lineCap = "butt";
                    ctx.strokeStyle = c;
                    ctx.beginPath();
                    if (needle < top) ctx.arc(cx, cy, R, needle, top - gap, false);
                    else ctx.arc(cx, cy, R, top + gap, needle, false);
                    ctx.stroke();
                }
                // the needle, from a short tail past the hub to just inside the ring
                var reach = R - lw * 1.5, tail = size * 0.1, dx = Math.cos(needle), dy = Math.sin(needle);
                ctx.strokeStyle = c;
                ctx.lineWidth = Math.max(1.5, size * 0.055);
                ctx.lineCap = "round";
                ctx.beginPath();
                ctx.moveTo(cx - tail * dx, cy - tail * dy);
                ctx.lineTo(cx + reach * dx, cy + reach * dy);
                ctx.stroke();
                ctx.fillStyle = c;
                ctx.beginPath();
                ctx.arc(cx, cy, Math.max(2, size * 0.085), 0, 2 * Math.PI, false);
                ctx.fill();
            }
        }
    }

    // ── the wind compass ──
    // In the wind icon's place: a compass with north up (its longest mark), a dot on its
    // rim where the wind comes from and an arrow through the middle the way it blows,
    // trailing a thin line back to the dot — read from the dot along the arrow. A calm
    // hour (one the value shows as 0) has a small ring in the middle, as a weather map
    // marks calm, and no arrow. In colour the dot and the arrow are blue, a darker one on
    // a light theme to stand out from it; else in the text colour. The arrow turns the
    // short way round to a new hour's wind, and in from north as the element comes in.
    component WindCompass: Canvas {
        id: compass
        property real from: NaN     // degrees, where the wind comes from: 0 north, 90 east
        property bool calm: false
        property real bearing: isNaN(from) ? 0 : from
        Behavior on bearing {
            RotationAnimation {
                duration: Kirigami.Units.longDuration
                direction: RotationAnimation.Shortest
                easing.type: Easing.OutCubic
            }
        }
        readonly property real sweep: el.arcSweep
        readonly property color lineColor: Kirigami.Theme.textColor
        readonly property color accent: !el.coloredIcons ? lineColor
            : el.weatherRoot && el.weatherRoot.lightTheme ? "#0288d1" : "#4fc3f7"
        implicitWidth: el.iconSize
        implicitHeight: el.iconSize
        onBearingChanged: requestPaint()
        onFromChanged: requestPaint()
        onCalmChanged: requestPaint()
        onSweepChanged: requestPaint()
        onAccentChanged: requestPaint()
        onLineColorChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var size = Math.min(width, height), cx = width / 2, cy = height / 2, c = lineColor, k;
            var lw = Math.max(1.5, size * 0.045), R = size / 2 - lw / 2 - 0.5;
            if (R <= 0) return;
            var shown = !calm && !isNaN(from);
            // the dot's place on the canvas (0 is east there, and north up): turned in
            // from north the short way round as the element comes in
            var turn = (((bearing % 360) + 540) % 360 - 180) * sweep;
            var src = turn * Math.PI / 180 - Math.PI / 2;
            var dotR = Math.max(2, size * 0.085), gap = shown ? (dotR + lw) / R : 0;
            // the rim, open round the dot
            ctx.lineWidth = lw;
            ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, 0.45);
            ctx.beginPath();
            ctx.arc(cx, cy, R, src + gap, src + 2 * Math.PI - gap, false);
            ctx.stroke();
            // the marks of north, east, south and west
            ctx.lineCap = "round";
            for (k = 0; k < 4; ++k) {
                var m = -Math.PI / 2 + k * Math.PI / 2, r0 = R - lw * 1.2, r1 = R - lw * (k === 0 ? 3 : 2.2);
                ctx.lineWidth = lw * (k === 0 ? 1.1 : 0.8);
                ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, k === 0 ? 1 : 0.55);
                ctx.beginPath();
                ctx.moveTo(cx + r0 * Math.cos(m), cy + r0 * Math.sin(m));
                ctx.lineTo(cx + r1 * Math.cos(m), cy + r1 * Math.sin(m));
                ctx.stroke();
            }
            if (calm) {
                ctx.strokeStyle = accent;
                ctx.lineWidth = lw;
                ctx.beginPath();
                ctx.arc(cx, cy, size * 0.12, 0, 2 * Math.PI, false);
                ctx.stroke();
                return;
            }
            if (!shown) return;
            // along (u) and across (p) the way the wind blows
            var ux = -Math.cos(src), uy = -Math.sin(src), px = -uy, py = ux;
            function at(along, across) { return [cx + ux * along + px * across, cy + uy * along + py * across]; }
            // the arrow: the shape of the Weather Elements' wind arrow, its tip ahead of
            // the middle, its notched back behind it
            var tipD = R * 0.58, backD = R * 0.42, halfW = R * 0.44, notch = R * 0.165;
            var back = at(-(backD - notch), 0), toDot = at(-(R - dotR), 0);
            ctx.strokeStyle = accent;
            ctx.lineWidth = lw * 0.9;
            ctx.beginPath();
            ctx.moveTo(back[0], back[1]);
            ctx.lineTo(toDot[0], toDot[1]);
            ctx.stroke();
            var tip = at(tipD, 0), right = at(-backD, halfW), left = at(-backD, -halfW);
            ctx.fillStyle = accent;
            ctx.beginPath();
            ctx.moveTo(tip[0], tip[1]);
            ctx.lineTo(right[0], right[1]);
            ctx.lineTo(back[0], back[1]);
            ctx.lineTo(left[0], left[1]);
            ctx.closePath();
            ctx.fill();
            ctx.beginPath();
            ctx.arc(cx - ux * R, cy - uy * R, dotR, 0, 2 * Math.PI, false);
            ctx.fill();
        }
    }

    // ── the air quality gauge ──
    // In the Air quality element: a dial three quarters round as the pressure's, in
    // six equal parts, one per band of the index in use (main.qml aqiColors), its
    // needle at the hour's index — along its band, so each band reads as wide whatever
    // its span. Monochrome, the ring is faint and bright from its start to the needle.
    // The needle swings to a new hour's index, and up from the start as the element
    // comes in.
    component AirGauge: Canvas {
        id: airGauge
        property real aqi: NaN
        property real at: !isNaN(aqi) && el.weatherRoot ? el.weatherRoot.aqiFraction(aqi) : 0
        Behavior on at {
            NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
        }
        readonly property real sweep: el.arcSweep
        readonly property bool colored: el.coloredIcons
        readonly property var colors: el.weatherRoot ? el.weatherRoot.aqiColors : []
        readonly property color lineColor: Kirigami.Theme.textColor
        implicitWidth: el.iconSize
        implicitHeight: el.iconSize
        onAtChanged: requestPaint()
        onAqiChanged: requestPaint()
        onSweepChanged: requestPaint()
        onColoredChanged: requestPaint()
        onColorsChanged: requestPaint()
        onLineColorChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var size = Math.min(width, height), cx = width / 2, cy = height / 2;
            var lw = Math.max(2, size * 0.065), R = size / 2 - lw / 2 - 0.5;
            if (R <= 0 || !colors.length) return;
            var start = 0.75 * Math.PI, span = 1.5 * Math.PI, n = colors.length, gap = lw * 0.35 / R;
            var c = lineColor, known = !isNaN(aqi), needle = start + span * at * sweep, i;
            ctx.lineWidth = lw;
            ctx.lineCap = "butt";
            for (i = 0; i < n; ++i) {
                // each band its part of the ring, a hair of gap between them
                var a0 = start + span * i / n + (i > 0 ? gap : 0), a1 = start + span * (i + 1) / n - (i < n - 1 ? gap : 0);
                if (colored) {
                    ctx.strokeStyle = colors[i];
                } else {
                    ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, 0.3);
                }
                ctx.beginPath();
                ctx.arc(cx, cy, R, a0, a1, false);
                ctx.stroke();
                if (!colored && known && needle > a0) {
                    ctx.strokeStyle = c;
                    ctx.beginPath();
                    ctx.arc(cx, cy, R, a0, Math.min(a1, needle), false);
                    ctx.stroke();
                }
            }
            if (!known) return;
            var reach = R - lw * 1.5, tail = size * 0.1, dx = Math.cos(needle), dy = Math.sin(needle);
            ctx.strokeStyle = c;
            ctx.lineWidth = Math.max(1.5, size * 0.055);
            ctx.lineCap = "round";
            ctx.beginPath();
            ctx.moveTo(cx - tail * dx, cy - tail * dy);
            ctx.lineTo(cx + reach * dx, cy + reach * dy);
            ctx.stroke();
            ctx.fillStyle = c;
            ctx.beginPath();
            ctx.arc(cx, cy, Math.max(2, size * 0.085), 0, 2 * Math.PI, false);
            ctx.fill();
        }
    }

    // ── the moon ──
    // As the sun: the phase's name above, the moon's pass across the sky — the one the
    // hour falls in, or the next while it is down — and how long until it sets or rises.
    Component {
        id: moonComponent
        ColumnLayout {
            id: moonBlock
            spacing: Kirigami.Units.smallSpacing
            readonly property var phase: Moon.phase(el.refUtcMs)
            readonly property var pass: Moon.pass(el.refUtcMs, Plasmoid.configuration.latitude,
                                                  Plasmoid.configuration.longitude)
            readonly property bool rises: !isNaN(pass.riseMs)
            readonly property bool sets: !isNaN(pass.setMs)
            // how far along its pass the moon is: 0 just risen, 1 set (and still to rise
            // while it is down); halfway while up all the time it is reckoned over
            readonly property real along: !pass.up ? 0
                : rises && sets ? Math.max(0, Math.min(1, (el.refUtcMs - pass.riseMs) / (pass.setMs - pass.riseMs)))
                : 0.5
            function clock(ms) { return (el.weatherRoot && el.weatherRoot.utcClock(ms)) || "—"; }
            readonly property bool hasDetail: !!el.weatherRoot && !isNaN(el.refUtcMs)
            function detailHtml() {
                return el.weatherRoot ? el.weatherRoot.moonDetail(el.refUtcMs, el.utcOffset) : "";
            }
            function toSet(time) { return i18n("To moonset: %1", time); }
            function toRise(time) { return i18n("To moonrise: %1", time); }
            FontMetrics { id: moonCaptionFont; font.family: Kirigami.Theme.defaultFont.family; font.pixelSize: el.fontPx }
            readonly property real captionWidest: {
                var _font = moonCaptionFont.font, time = el.duration(el._longestMs);   // (advanceWidth() isn't watched)
                return Math.ceil(Math.max(moonCaptionFont.advanceWidth(toSet(time)), moonCaptionFont.advanceWidth(toRise(time))));
            }

            SkyTitle { text: el.weatherRoot ? el.weatherRoot.moonPhaseNames[moonBlock.phase.index] : "" }
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: moonArc.visible ? Kirigami.Units.smallSpacing : 2 * el.skySpill + Kirigami.Units.largeSpacing
                ColumnLayout {
                    id: moonriseSide
                    spacing: 0
                    ElementIcon { name: "moonrise"; Layout.alignment: Qt.AlignHCenter }
                    Label {
                        Accessible.ignored: true
                        Layout.alignment: Qt.AlignHCenter
                        text: moonBlock.clock(moonBlock.pass.riseMs)
                        font.pixelSize: el.fontPx
                        font.weight: el.fontWeight
                    }
                }
                SkyArc {
                    id: moonArc
                    moon: true
                    sides: moonriseSide.implicitWidth + moonsetSide.implicitWidth
                    along: moonBlock.along * el.arcSweep
                    up: moonBlock.pass.up
                    phase: moonBlock.phase.phase
                    lit: moonBlock.phase.lit
                    bodyColor: el.coloredIcons && el.weatherRoot ? el.weatherRoot.moonColor : Kirigami.Theme.textColor
                }
                ColumnLayout {
                    id: moonsetSide
                    spacing: 0
                    ElementIcon { name: "moonset"; Layout.alignment: Qt.AlignHCenter }
                    Label {
                        Accessible.ignored: true
                        Layout.alignment: Qt.AlignHCenter
                        text: moonBlock.clock(moonBlock.pass.setMs)
                        font.pixelSize: el.fontPx
                        font.weight: el.fontWeight
                    }
                }
            }
            // always there, so the last lines of the sun and the moon stay level
            SkyCaption {
                line: moonBlock.pass.up
                    ? (moonBlock.sets ? moonBlock.toSet(el.captionTime(moonBlock.pass.setMs - el.refUtcMs)) : "—")
                    : (moonBlock.rises ? moonBlock.toRise(el.captionTime(moonBlock.pass.riseMs - el.refUtcMs)) : "—")
            }
        }
    }
}
