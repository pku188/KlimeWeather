/*
 * An element's icon in the settings' lists of elements, in the text colour: the
 * Meteocons reading icon the element shows (main.qml readingIcon) — a reading's own, a
 * cloud with the sun for the weather icon, a thermometer for the temperature, a
 * crescent for the moon, the sun of an afternoon for the date, a cloud with the sun for
 * the Detailed view's weather and temperature, the fog for visibility, the wind with dust
 * for pollen; the widget's own for the air's quality and feels like, waves beside the
 * thermometer (contents/icons/klime) — and the
 * icon theme's for the location and the condition.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import org.kde.kirigami as Kirigami
import "../icons/meteocons/readings/monochrome.js" as MonoReadings
import "../icons/klime/readings.js" as OwnReadings
import "iconweights.js" as IconWeights

Item {
    id: elementIcon
    property string elementId: ""

    readonly property var readings: ({
        icon: "partly-cloudy-day", temp: "thermometer", hiLo: "thermometer", precipRate: "umbrella", wind: "wind",
        feelsLike: "feels-like", humidity: "humidity", precipSum: "raindrops",
        uv: "uv-index", pressure: "barometer", sun: "sunrise", dewPoint: "thermometer-raindrop",
        snowSum: "snowflake", cloud: "cloudy", moon: "moon-waxing-crescent", moonTimes: "moonrise", date: "time-afternoon",
        weather: "partly-cloudy-day", airQuality: "air-quality", visibility: "fog", pollen: "wind-dust",
        sunshine: "sunshine", solar: "solar", precipTiming: "raindrop", vsYesterday: "thermometer",
        // the hourly cards' own (main.qml hourlyMetricIcon; the wind shows its arrow there)
        windGust: "wind", precip: "umbrella", precipAmt: "raindrop", snow: "snowflake"
    })
    readonly property string reading: readings[elementId] || ""
    // the monochrome icon in the text colour, as small icons are drawn, as a data URL
    // (as main.qml readingIcon)
    readonly property string readingUrl: {
        // (Meteocons' icon, or the widget's own where it has none: the air quality…)
        var svg = reading ? MonoReadings.svg[reading] || OwnReadings.monochrome[reading] : "";
        return svg ? "data:image/svg+xml;utf8," + encodeURIComponent(
                         IconWeights.weighted(svg, IconWeights.weight.monochrome.small)
                             .replace(/currentColor/g, "" + Kirigami.Theme.textColor)) : "";
    }

    implicitWidth: Kirigami.Units.iconSizes.smallMedium
    implicitHeight: implicitWidth
    // the reading icons' artwork leaves the edges of their box empty
    Image {
        visible: elementIcon.reading.length > 0
        anchors.centerIn: parent
        width: Math.round(parent.width * 1.6)
        height: width
        sourceSize: Qt.size(width, height)
        source: visible ? elementIcon.readingUrl : ""
    }
    Kirigami.Icon {
        visible: elementIcon.reading.length === 0
        anchors.fill: parent
        source: elementIcon.elementId === "location" ? "mark-location-symbolic" : "draw-text-symbolic"
    }
}
