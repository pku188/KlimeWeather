/*
 * Severe-weather alert indicator — a severity-coloured warning mark (its own SVG,
 * contents/icons/alert.svg) shown left of the location in the header when the alert
 * feed has an active alert, as large as the toolbar's icons (Appearance → Common →
 * Toolbar icon size). Hover shows the most severe alert's whole text (headline, the
 * areas it was issued for, description and instruction), then every other active
 * alert as a link: a click on one shows its whole text in place of the first, until
 * the box closes. The text is selectable (and copied as it is selected, for a
 * middle-click paste), its web addresses links that open in the browser.
 *
 * That tooltip is an item drawn in the view's WeatherToolbar, placed under the mark,
 * not a QQC2 ToolTip: those rely on Qt flipping them below a control in the popup's
 * top row, which fails when Qt's idea of the window size goes wrong, and the tooltip
 * then lands on the top row's buttons and takes their clicks (see TopRowTooltip). It
 * keeps the look of the ToolTip it was, declared here: the desktop style's
 * (org/kde/desktop/ToolTip.qml), as the Detailed view's element tooltips have. Like a
 * popup, it keeps the presses, wheel turns and hover over it from what is under it.
 * Copyright 2026  pku188, bvlthvzvr — SPDX-License-Identifier: GPL-2.0-or-later
 */
// the tooltip's Component reaches this file's ids
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Window
import org.kde.kirigami as Kirigami

Kirigami.Icon {
    id: indicator

    property var weatherRoot
    // the view's WeatherToolbar, which the tooltip is drawn in, above the rest of the view
    property Item toolbar: null
    readonly property var alert: weatherRoot ? weatherRoot.topAlert : null
    // the toolbar glyphs' size
    property int size: weatherRoot ? weatherRoot.toolbarIconSize : 24

    visible: weatherRoot && weatherRoot.showAlerts && alert !== null
    source: Qt.resolvedUrl("../icons/alert.svg")
    isMask: true
    color: alert ? weatherRoot.alertColor(alert.severity) : "transparent"
    roundToIconSize: false   // the exact toolbar size, not snapped to 16/22/32
    implicitWidth: size
    implicitHeight: size

    Accessible.role: Accessible.AlertMessage
    Accessible.name: alert ? String(alert.headline || alert.event || "") : ""

    HoverHandler { id: hov }

    // Hovering the icon OR the tooltip keeps it up (so a tooltip that lands over
    // the small icon doesn't steal the hover and flicker). Visibility is driven
    // imperatively with two timers: a short SHOW delay, and a small HIDE grace so
    // the instant with neither hovered — crossing the gap from the icon onto the
    // tooltip — doesn't blink it off. The tooltip is only built on the first hover.
    property bool _tipHovered: false
    property bool _tipShown: false
    readonly property bool _wantTip: (hov.hovered || _tipHovered) && indicator.alert !== null
    on_WantTipChanged: {
        if (_wantTip) { tipLoader.active = true; hideTimer.stop(); showTimer.restart(); }
        else          { showTimer.stop(); hideTimer.restart(); }
    }
    Timer { id: showTimer; interval: 150; onTriggered: indicator._tipShown = true }
    Timer { id: hideTimer; interval: 130; onTriggered: indicator._tipShown = false }
    // a box that opens again starts at the most severe alert
    on_TipShownChanged: if (!_tipShown) pickedId = ""

    // At once, with the popup closing or the layout switching away, and on Escape.
    function _hideTip() {
        showTimer.stop();
        hideTimer.stop();
        _tipShown = false;
        // a hidden item's hover handler may not hear the pointer leave
        _tipHovered = false;
    }
    readonly property bool _onScreen: Window.visibility !== Window.Hidden
    on_OnScreenChanged: if (!_onScreen) _hideTip()
    onVisibleChanged: if (!visible) _hideTip()
    Connections {
        target: indicator.weatherRoot
        function onEscapePressed() { indicator._hideTip(); }
    }

    // The alerts in the box, the most severe first, and the one whose whole text shows:
    // the one picked from the list under it, else the first. Picked by id, as a refresh
    // brings new alert objects.
    readonly property var _alerts: weatherRoot ? weatherRoot.displayAlerts : []
    property string pickedId: ""
    readonly property var shownAlert: {
        for (var i = 0; i < _alerts.length; ++i)
            if (_alerts[i].id && _alerts[i].id === pickedId) return _alerts[i];
        return _alerts.length ? _alerts[0] : null;
    }
    // the links that pick an alert, told apart from the web addresses in the text
    readonly property string _pickScheme: "klimeweather-alert:"

    function _escape(t) {
        return String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }
    // Text as rich text: the rest escaped, the line breaks kept, and each web address a
    // link in `linkColor` (the punctuation that ends a sentence after one left out).
    function _richText(t, linkColor) {
        return _escape(t).replace(/(https?:\/\/[^\s<>"]*[^\s<>".,;:!?)\]'])/g,
                                  '<a href="$1" style="color:' + linkColor + '">$1</a>')
                         .replace(/\n/g, "<br>");
    }
    // The box's rich text: the shown alert's headline, its areas (dimmed), description
    // and instruction; then the others, each a link (with its "until") and under it a
    // dimmed line, set in by the bullet: its areas, and whether its text is the one above.
    function _richDetail(linkColor, dimColor, bulletWidth) {
        var a = shownAlert, w = weatherRoot;
        if (!a || !w) return "";
        var dim = '<span style="color:' + dimColor + '">';
        var s = _richText(a.headline, linkColor);
        var areas = w.alertAreas(a);
        if (areas) s += "<br>" + dim + _escape(areas) + "</span>";
        var body = w.alertBody(a);
        if (body) s += "<br><br>" + _richText(body, linkColor);
        if (_alerts.length > 1) {
            s += "<br><br>" + _escape(i18n("Also active:"));
            for (var i = 0; i < _alerts.length; ++i) {
                var o = _alerts[i];
                if (o === a) continue;
                s += '<div style="margin-top:' + Kirigami.Units.smallSpacing + 'px">'
                   + '<span style="color:' + w.alertColor(o.severity) + '">•</span> <a href="'
                   + _pickScheme + encodeURIComponent(o.id) + '" style="color:' + linkColor
                   + '; text-decoration:none">' + _escape(w.alertText(o)) + "</a></div>";
                var note = (o.areas || []).join("; ");
                if (body && w.alertBody(o) === body)
                    note = note ? i18n("%1 · same text as above", note) : i18n("Same text as above");
                if (note)
                    s += '<div style="margin-left:' + Math.round(bulletWidth) + 'px">' + dim + _escape(note) + "</span></div>";
            }
        }
        return s;
    }
    // Every alert's text, one line each, which the box measures its width on: the
    // widest of them all, so it keeps its width as another alert is picked.
    readonly property string _measureText: {
        var w = weatherRoot, lines = [];
        if (!w) return "";
        for (var i = 0; i < _alerts.length; ++i) {
            var o = _alerts[i];
            lines.push(o.headline, w.alertAreas(o), w.alertBody(o), "• " + w.alertText(o), (o.areas || []).join("; "));
        }
        return lines.join("\n");
    }

    Loader {
        id: tipLoader
        parent: indicator.toolbar ? indicator.toolbar : indicator
        z: 101   // over the top-row tooltip's (100)
        active: false
        sourceComponent: Item {
            id: tip
            // the desktop style's ToolTip: 6 px inside the window, 6 px padding, 3 px
            // under the mark
            readonly property int margin: 6
            readonly property int pad: 6
            readonly property int gap: 3
            // the window's size, and its top left here (set by place(); no clip between
            // the view and the window): the room the ToolTip was kept in
            readonly property real windowWidth: indicator.Window.width > 0 ? indicator.Window.width : Kirigami.Units.gridUnit * 40
            readonly property real windowHeight: indicator.Window.height > 0 ? indicator.Window.height : Kirigami.Units.gridUnit * 40
            property point windowOrigin: Qt.point(0, 0)
            // the room that leaves the text, across the window and under the mark
            readonly property real roomWidth: windowWidth - (margin + pad) * 2
            readonly property real roomHeight: windowOrigin.y + windowHeight - y - margin - pad * 2
            // its colours: the tooltip's, or the complementary ones on a complementary view
            Kirigami.Theme.colorSet: indicator.Kirigami.Theme.colorSet === Kirigami.Theme.Complementary
                                     ? Kirigami.Theme.Complementary : Kirigami.Theme.Tooltip
            Kirigami.Theme.inherit: false

            visible: indicator._tipShown
            // Hold the tallest content height reached while open so switching from a
            // tall alert to a shorter one doesn't shrink the box out from under the
            // pointer that just clicked the link at the bottom; resets on close.
            property real _peakH: 0
            width: Math.ceil(content.width) + pad * 2
            height: Math.ceil(content.height) + pad * 2

            // Under the mark, 3 px from it, centred on it but kept 6 px inside the
            // window, where Qt put the ToolTip when it flipped it below.
            function place() {
                windowOrigin = tipLoader.mapFromItem(null, 0, 0);
                var p = indicator.mapToItem(tipLoader, 0, 0);
                var cx = Math.round(p.x + (indicator.width - width) / 2);
                x = Math.max(windowOrigin.x + margin, Math.min(windowOrigin.x + windowWidth - margin - width, cx));
                y = Math.round(p.y + indicator.height + gap);
            }
            onVisibleChanged: {
                if (visible) {
                    _peakH = Math.max(_peakH, tipText.implicitHeight);
                    place();
                } else {
                    _peakH = 0;
                }
            }
            onWidthChanged: if (visible) place()
            MoveWatcher {
                item: tip.visible ? indicator : null
                frame: tipLoader
                onMoved: tip.place()
            }

            // blocking: items under the tooltip don't take the hover too
            HoverHandler {
                blocking: true
                onHoveredChanged: indicator._tipHovered = hovered
            }
            // the presses and wheel turns the text leaves, kept from what is under the box
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onWheel: (wheel) => { wheel.accepted = true; }
            }

            Kirigami.ShadowedRectangle {
                anchors.fill: parent
                radius: Kirigami.Units.cornerRadius
                color: Kirigami.Theme.backgroundColor
                shadow.xOffset: 0
                shadow.yOffset: 4
                shadow.size: 16
                shadow.color: Qt.rgba(0, 0, 0, 0.2)
                border.width: 1
                border.color: Kirigami.ColorUtils.linearInterpolation(color, Kirigami.Theme.textColor, Kirigami.Theme.frameContrast)
            }

            // Capped: width caps the wrap, height caps the box — a long alert scrolls
            // inside the ScrollView instead of running out of the window.
            Item {
                id: content
                x: tip.pad
                y: tip.pad
                width: Math.max(Kirigami.Units.gridUnit,
                                Math.min(measure.implicitWidth, Kirigami.Units.gridUnit * 19, tip.roomWidth))
                height: Math.max(Kirigami.Units.gridUnit,
                                 Math.min(Math.max(tipText.implicitHeight, tip._peakH), Kirigami.Units.gridUnit * 22, tip.roomHeight))
                // the text's width on one line, which the wrapped text below can't tell
                Text {
                    id: measure
                    visible: false
                    text: indicator._measureText
                    textFormat: Text.PlainText
                    font: tipText.font
                }
                // the bullet's width, which sets the line under each listed alert in
                TextMetrics {
                    id: bullet
                    font: tipText.font
                    text: "• "
                }
                ScrollView {
                    id: tipScroll
                    anchors.fill: parent
                    contentWidth: availableWidth   // vertical scroll only
                    // Selectable, unlike a Label. Long addresses break anywhere rather than
                    // run out of the box.
                    TextEdit {
                        id: tipText
                        width: tipScroll.availableWidth
                        readOnly: true
                        selectByMouse: true
                        textFormat: TextEdit.RichText
                        wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                        text: indicator._richDetail(Kirigami.Theme.linkColor, Kirigami.Theme.disabledTextColor,
                                                    bullet.advanceWidth)
                        onImplicitHeightChanged: if (tip.visible && implicitHeight > tip._peakH) tip._peakH = implicitHeight
                        font: Kirigami.Theme.defaultFont
                        color: Kirigami.Theme.textColor
                        selectionColor: Kirigami.Theme.highlightColor
                        selectedTextColor: Kirigami.Theme.highlightedTextColor
                        onLinkActivated: (link) => {
                            if (link.indexOf(indicator._pickScheme) !== 0) { Qt.openUrlExternally(link); return; }
                            indicator.pickedId = decodeURIComponent(link.substring(indicator._pickScheme.length));
                            // the picked alert's text starts at the top
                            tipScroll.contentItem.contentY = 0;
                        }
                        HoverHandler { cursorShape: tipText.hoveredLink ? Qt.PointingHandCursor : Qt.IBeamCursor }
                    }
                }
            }
        }
    }
}
