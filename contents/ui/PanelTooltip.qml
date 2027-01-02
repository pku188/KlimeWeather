/*
 * Extended hover tooltip for the panel and System Tray (Appearance → Panel →
 * Hover tooltip → Extended). Reuses the widget's own ConditionIcon, ReadingIcon,
 * metricLabel/metricValue, and alert helpers so icons, units, and weather colors
 * stay consistent with the popup without duplicating formatting logic. The readings'
 * icons and values are coloured as the panel's (Appearance → Panel → Icon color, Font
 * color).
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

Item {
    id: tip

    property var weatherRoot: null

    // Match Plasma's DefaultToolTip theme scope and RTL mirroring so the card
    // stays legible on mixed desktop/panel themes (e.g. Breeze Twilight).
    Kirigami.Theme.colorSet: Kirigami.Theme.Window
    Kirigami.Theme.inherit: false
    LayoutMirroring.enabled: Application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    readonly property int pad: Kirigami.Units.largeSpacing
    readonly property int preferredMaxWidth: Kirigami.Units.gridUnit * 24

    implicitWidth: content.implicitWidth + pad * 2
    implicitHeight: content.implicitHeight + pad * 2

    // Curated glanceable readings for the current conditions, skipping absent or
    // uninteresting values (e.g. nighttime UV 0 or 0 cm snowfall).
    readonly property var rows: {
        var r = weatherRoot;
        if (!r || !r.hasLocation || r.weatherCode < 0) return [];
        var list = [];
        function add(id) {
            // in the tooltip's own text colour, not the popup's (see main.qml _dim)
            var val = r.metricValue(id, 0, null, r.panelColorText, Kirigami.Theme.textColor);
            if (!val) return;
            list.push({
                id: id,
                icon: r.metricIconAt(id, null),
                label: r.metricLabel(id, 0, null),
                value: val
            });
        }
        add("feelsLike");
        add("hiLo");
        add("wind");
        add("humidity");
        var curAmt = r.precipRate;
        var curCh = r.currentHourSample ? r.currentHourSample.precip : NaN;
        if ((!isNaN(curAmt) && curAmt >= 0.05) || (!isNaN(curCh) && curCh > r.precipDisplayFloor))
            add("precipRate");
        else if (!isNaN(r.precipSumToday) && r.precipSumToday >= 0.1)
            add("precipSum");
        if (!isNaN(r.snowSumToday) && r.snowSumToday >= r.snowLabelFloor)
            add("snowSum");
        // when it starts or stops, with any on its way within a day
        if (!r._nothingToShow("precipTiming", 0, null))
            add("precipTiming");
        if (!isNaN(r.uvIndex) && r.uvIndex >= 1)
            add("uv");
        add("pressure");
        return list;
    }

    readonly property var topAlert: weatherRoot ? weatherRoot.topAlert : null
    readonly property int extraAlerts: weatherRoot && weatherRoot.displayAlerts
        ? Math.max(0, weatherRoot.displayAlerts.length - 1) : 0
    readonly property string statusLine: {
        var r = weatherRoot;
        if (!r) return "";
        var parts = [];
        if (r.weatherStale) {
            var age = r.staleAgeText();
            if (age) parts.push(age);
        }
        if (r.inFailover && r.source && r.source.name)
            parts.push(i18nc("@info:tooltip active fallback forecast source", "Fallback: %1", r.source.name));
        return parts.join(" · ");
    }

    ColumnLayout {
        id: content
        anchors.centerIn: parent
        spacing: Kirigami.Units.smallSpacing * 1.5

        // ── Header: icon + city · temperature + condition ──────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing

            ConditionIcon {
                weatherRoot: tip.weatherRoot
                code: tip.weatherRoot ? tip.weatherRoot.heroCode : -1
                day: tip.weatherRoot ? tip.weatherRoot.heroDay : 1
                cloud: tip.weatherRoot ? tip.weatherRoot.heroCloud : NaN
                animate: false
                Layout.preferredWidth: Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing * 2
                Layout.preferredHeight: Layout.preferredWidth
                Layout.alignment: Qt.AlignVCenter
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.maximumWidth: tip.preferredMaxWidth - Kirigami.Units.iconSizes.medium - Kirigami.Units.largeSpacing * 2
                spacing: 0

                Kirigami.Heading {
                    level: 3
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: tip.weatherRoot
                        ? i18nc("@info:tooltip location and current temperature", "%1 · %2",
                                tip.weatherRoot.locationShortName, tip.weatherRoot.temperatureText)
                        : ""
                    textFormat: Text.PlainText
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    opacity: 0.75
                    text: tip.weatherRoot
                        ? tip.weatherRoot.conditionText(tip.weatherRoot.heroCode, tip.weatherRoot.heroDay)
                        : ""
                    textFormat: Text.PlainText
                }
            }
        }

        // ── Curated readings grid (2 columns) ──────────────────────────────
        Rectangle {
            visible: tip.rows.length > 0
            Layout.fillWidth: true
            implicitHeight: 1
            color: Kirigami.Theme.textColor
            opacity: 0.14
        }

        GridLayout {
            visible: tip.rows.length > 0
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Kirigami.Units.gridUnit * 1.25
            rowSpacing: Kirigami.Units.smallSpacing

            Repeater {
                model: tip.rows
                delegate: RowLayout {
                    required property var modelData
                    spacing: Kirigami.Units.smallSpacing
                    Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter

                    ReadingIcon {
                        weatherRoot: tip.weatherRoot
                        name: modelData.icon
                        colored: !!tip.weatherRoot && tip.weatherRoot.panelColorIcon
                        tint: Kirigami.Theme.textColor
                        fontPx: Kirigami.Theme.defaultFont.pixelSize
                        slotWidth: Math.round(Kirigami.Theme.defaultFont.pixelSize * 1.35)
                        Layout.alignment: Qt.AlignVCenter
                    }
                    PlasmaComponents.Label {
                        text: modelData.label
                        textFormat: Text.PlainText
                        opacity: 0.68
                        Layout.alignment: Qt.AlignVCenter
                    }
                    PlasmaComponents.Label {
                        text: modelData.value
                        textFormat: Text.StyledText
                        font.weight: Font.Medium
                        Layout.alignment: Qt.AlignVCenter
                    }
                }
            }
        }

        // ── Active severe-weather alert (only when present) ────────────────
        Rectangle {
            visible: tip.topAlert !== null
            Layout.fillWidth: true
            implicitHeight: 1
            color: Kirigami.Theme.textColor
            opacity: 0.14
        }

        RowLayout {
            visible: tip.topAlert !== null
            Layout.fillWidth: true
            Layout.maximumWidth: tip.preferredMaxWidth
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                source: "dialog-warning-symbolic"
                isMask: true
                color: tip.topAlert && tip.weatherRoot
                    ? tip.weatherRoot.alertColor(tip.topAlert.severity)
                    : Kirigami.Theme.neutralTextColor
                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                Layout.preferredHeight: Kirigami.Units.iconSizes.small
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 2
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.weight: Font.Medium
                text: {
                    if (!tip.topAlert || !tip.weatherRoot) return "";
                    var s = tip.weatherRoot.alertText(tip.topAlert);
                    return tip.extraAlerts > 0 ? s + " (+" + tip.extraAlerts + ")" : s;
                }
            }
        }

        // ── Stale / failover footer (only when relevant) ───────────────────
        PlasmaComponents.Label {
            visible: tip.statusLine.length > 0
            Layout.fillWidth: true
            Layout.maximumWidth: tip.preferredMaxWidth
            wrapMode: Text.Wrap
            font: Kirigami.Theme.smallFont
            opacity: 0.65
            textFormat: Text.PlainText
            text: tip.statusLine
        }
    }
}
