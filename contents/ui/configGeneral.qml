/*
 * General settings, in four tabs: General — the forecasts, refresh, alerts and the
 * day's start — Units, Profiles — all the settings under a name, to go back to
 * (ConfigProfiles.qml) — and Shortcuts: a list of the popup's keys (main.qml handleKey)
 * and Ctrl + wheel over the graph, nothing to set.
 * (Location → configLocation.qml; graph detail and the per-layout header-info
 *  pickers → configAppearance.qml, inside the layout tabs.)
 * Copyright 2026  pku188, bvlthvzvr — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import "providers"
import "providers/sources.js" as Sources
import "settingsprofiles.js" as Profiles

Item {
    id: page

    // cfg_* properties are auto-bound to the config keys by Plasma.
    property string cfg_temperatureUnit
    property alias  cfg_refreshInterval: refreshSpin.value
    property alias  cfg_showAlerts: alertsCheck.checked
    property int    cfg_minAlertSeverity
    property alias  cfg_alertNotifications: alertNotifyCheck.checked
    property string cfg_windUnit
    property string cfg_pressureUnit
    property string cfg_pressureReference
    property string cfg_precipUnit
    property string cfg_visibilityUnit
    property string cfg_airQualityIndex
    property int    cfg_clockFormat           // -1 never chosen: the system's
    property int    cfg_detailDayStartHour
    property string cfg_forecastSource
    property string cfg_alternativeSource
    property alias  cfg_forecastDays: forecastDaysSpin.value

    // The forecasts to choose from, as the widget lists them (providers/sources.js),
    // the same in both lists whatever the other holds; the alternative's with None
    // first. The default again works as None: the widget then doesn't switch.
    readonly property OpenMeteo openMeteo: OpenMeteo {}
    readonly property MetNo metNo: MetNo {}
    readonly property var sources: Sources.list(openMeteo.models, metNo.source)
    readonly property var alternativeSources: [{ id: "none", text: i18n("None") }].concat(sources)

    // What "Follow system" resolves to, shown in its brackets. The same rules as
    // main.qml's units, windUnitApi, pressureUnitApi, precipImperial and use24Hour —
    // keep them in step.
    readonly property int  localeMeasurement: Qt.locale().measurementSystem
    readonly property bool localeUses12Hour:
        /[aA]/.test(Qt.locale().timeFormat(Locale.ShortFormat).replace(/'[^']*'/g, ""))
    // "Follow system (°C)": the short form is taken from the brackets of the option
    // the system resolves to, so it reads the same as that option in any language.
    function followSystem(options, value) {
        for (var i = 0; i < options.length; ++i) {
            if (options[i].value !== value) continue;
            var m = /\(([^()]*)\)\s*$/.exec(options[i].text);
            return i18n("Follow system (%1)", m ? m[1] : options[i].text);
        }
        return i18n("Follow system (%1)", value);
    }

    // ── The Shortcuts tab ──
    // Plasma's own page for the key that opens the popup, by the name Plasma gives it
    // (in its own translations), which the tab's intro points to.
    readonly property string shortcutsPageName:
        i18ndc("plasma_shell_org.kde.plasma.desktop", "@title:group for configuration dialog page", "Keyboard Shortcuts")
    // The rows of the list, a key (or keys that work as a pair) to a row, each once:
    // what it does is the same in every layout, or close enough to say once (Left /
    // Right step days in the Graph's overview, as Up / Down do everywhere).
    readonly property var keyRows: [
        { keys: "1 / 2 / 3",
          what: [i18nc("the Daily forecast layout's button", "Forecast"),
                 i18nc("the Weather graph layout's button", "Graph"),
                 i18nc("the Detailed view layout's button", "Details")].join(" / ") },
        { keys: "← / →", what: i18n("Earlier or later hours") },
        { keys: "↑ / ↓, " + i18nc("a keyboard key", "Page Up") + " / " + i18nc("a keyboard key", "Page Down"),
          what: i18n("Previous or next day") },
        { keys: i18nc("a keyboard key", "Home") + " / 0", what: i18n("Back to the current hour") },
        { keys: "+ / −, " + i18nc("a shortcut: the Ctrl key held while turning the mouse wheel", "Ctrl + wheel"),
          what: i18n("Shorter or longer graph range") },
        { keys: "G", what: i18n("Change what the graph shows") },
        { keys: i18nc("a keyboard key", "Enter"), what: i18n("Open the day's hours in the graph overview") },
        { keys: "R / F5", what: i18n("Refresh") }
    ]

    // ── Reset all settings ──
    // Every setting goes back to its default from main.xml (the configuration holds
    // each one's default as "<key>Default"), except what isn't a preference: where
    // the widget is — its location and the saved ones — and its own marks.
    readonly property var keptOnReset: Profiles.locationKeys.concat(Profiles.noSettings)
    function resetAllSettings() {
        var c = Plasmoid.configuration, keys = c.keys(), has = {}, i, k;
        for (i = 0; i < keys.length; ++i) has[keys[i]] = true;
        for (i = 0; i < keys.length; ++i) {
            k = keys[i];
            // (the "…Default" entries have no default of their own, so they skip too)
            if (!has[k + "Default"] || keptOnReset.indexOf(k) >= 0) continue;
            c[k] = c[k + "Default"];
        }
        settingsReplaced();
        if (profilesLoader.item) profilesLoader.item.settingsReset();
    }
    // All the settings have new values, from a reset or a profile.
    function settingsReplaced() {
        var c = Plasmoid.configuration, keys = c.keys();
        Profiles.markReplaced(c);
        c.writeConfig();
        // Plasma saves only the open page, from its cfg_ values: take the new values
        // here too, or OK / Apply would write this page's old ones back.
        for (var i = 0; i < keys.length; ++i)
            if (("cfg_" + keys[i]) in page) page["cfg_" + keys[i]] = c[keys[i]];
        syncControls();
    }
    // the lists pick their entry from cfg_ values only when asked
    function syncControls() {
        forecastCombo.sync();
        alternativeCombo.sync();
        alertLevelCombo.sync();
        unitCombo.sync();
        windUnitCombo.sync();
        pressureUnitCombo.sync();
        pressureRefCombo.sync();
        precipUnitCombo.sync();
        visibilityUnitCombo.sync();
        airIndexCombo.sync();
        clockFormatCombo.sync();
        dayStartCombo.sync();
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Kirigami.Units.largeSpacing

        TabBar {
            id: tabBar
            Layout.fillWidth: true
            TabButton { text: i18n("General") }
            TabButton { text: i18n("Units") }
            TabButton { text: i18n("Profiles") }
            TabButton { text: i18n("Shortcuts") }
        }

        // each tab a scroll view holding its form, as on the Location page: a tab
        // taller than the settings window scrolls rather than cutting off its last
        // settings
        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: tabBar.currentIndex

            // ── General: the forecasts, alerts and the rest ──
            ScrollView {
                id: generalTab
                contentWidth: availableWidth
                Kirigami.FormLayout {
                    width: generalTab.availableWidth

                    // two sections, titled as on the Location page
                    Kirigami.Separator {
                        Kirigami.FormData.label: i18n("Weather data")
                        Kirigami.FormData.isSection: true
                    }
                    ConfigSpinBox {
                        id: forecastDaysSpin
                        Kirigami.FormData.label: i18n("Forecast days:")
                        from: 1
                        to: 10
                    }
                    ConfigSpinBox {
                        id: refreshSpin
                        Kirigami.FormData.label: i18n("Refresh interval (minutes):")
                        from: 1
                        to: 180
                        stepSize: 5
                    }
                    ConfigComboBox {
                        id: forecastCombo
                        Kirigami.FormData.label: i18n("Default forecast:")
                        textRole: "text"
                        model: page.sources
                        function sync() {
                            currentIndex = 0;   // Best match, also for a name no longer listed
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].id === page.cfg_forecastSource) { currentIndex = i; break; }
                        }
                        Component.onCompleted: sync()
                        onActivated: page.cfg_forecastSource = model[currentIndex].id
                    }
                    ConfigComboBox {
                        id: alternativeCombo
                        Kirigami.FormData.label: i18n("Alternative forecast:")
                        textRole: "text"
                        model: page.alternativeSources
                        function sync() {
                            currentIndex = 0;   // None, also for a name no longer listed
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].id === page.cfg_alternativeSource) { currentIndex = i; break; }
                        }
                        Component.onCompleted: sync()
                        onActivated: page.cfg_alternativeSource = model[currentIndex].id
                        ToolTip.text: i18n("The forecast the source button in the widget switches to, and back. The Weather graph can also draw it as a second line: where the two part, the forecast is uncertain. None keeps the button from switching.")
                    }
                    RowLayout {
                        Kirigami.FormData.label: i18n("Weather alerts:")
                        CheckBox {
                            id: alertsCheck
                            text: i18n("Show weather alerts")
                        }
                        ConfigInfoIcon {
                            text: i18n("Weather alerts come from KDE Public Alert Server. It collects official weather warnings from agencies around the world so you get worldwide alerts without contacting, or exposing yourself to each individual agency.")
                        }
                    }
                    ConfigComboBox {
                        id: alertLevelCombo
                        Kirigami.FormData.label: i18n("Show alerts at or above:")
                        enabled: alertsCheck.checked   // only meaningful when alerts are on
                        textRole: "text"
                        // CAP severity ranks (see alertRank in main.qml): the floor for display
                        model: [
                            { text: i18n("Minor"),    value: 1 },
                            { text: i18n("Moderate"), value: 2 },
                            { text: i18n("Severe"),   value: 3 },
                            { text: i18n("Extreme"),  value: 4 }
                        ]
                        function sync() {
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === page.cfg_minAlertSeverity) { currentIndex = i; break; }
                        }
                        Component.onCompleted: sync()
                        onActivated: page.cfg_minAlertSeverity = model[currentIndex].value
                    }
                    CheckBox {
                        id: alertNotifyCheck
                        Kirigami.FormData.label: i18n("Alert notifications:")
                        text: i18n("Notify about new alerts")
                        enabled: alertsCheck.checked
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("Sends each new alert at or above the level above to the system's notifications, once. A click on it opens the widget.")
                    }
                    Kirigami.Separator {
                        Kirigami.FormData.label: i18n("Miscellaneous")
                        Kirigami.FormData.isSection: true
                    }
                    ConfigComboBox {
                        id: dayStartCombo
                        Kirigami.FormData.label: i18n("Day starts at:")
                        textRole: "text"
                        // the hour a day other than today opens at (detailDayStartHour), in the Daily
                        // forecast and the Detailed view: 6 AM skips the night, Midnight opens at 00:00
                        model: [
                            { text: i18n("6 AM"),     value: 6 },
                            { text: i18n("Midnight"), value: 0 }
                        ]
                        function sync() {
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === page.cfg_detailDayStartHour) { currentIndex = i; break; }
                        }
                        Component.onCompleted: sync()
                        onActivated: page.cfg_detailDayStartHour = model[currentIndex].value
                        ToolTip.text: i18n("The hour a day opens at when you pick it, in the Daily forecast and the Detailed view. Today always opens at the current hour.")
                    }
                    Button {
                        text: i18n("Reset All Settings…")
                        icon.name: "edit-reset"
                        onClicked: resetPrompt.open()
                    }
                }
            }

            // ── Units ──
            ScrollView {
                id: unitsTab
                contentWidth: availableWidth
                Kirigami.FormLayout {
                    width: unitsTab.availableWidth
                    ConfigComboBox {
                        id: unitCombo
                        Kirigami.FormData.label: i18n("Temperature unit:")
                        textRole: "text"
                        model: {
                            var opts = [
                                { text: i18n("Celsius (°C)"),    value: "celsius"    },
                                { text: i18n("Fahrenheit (°F)"), value: "fahrenheit" }
                            ];
                            // °F only where the locale is US imperial
                            var sys = page.localeMeasurement === Locale.ImperialUSSystem ? "fahrenheit" : "celsius";
                            return [{ text: page.followSystem(opts, sys), value: "system" }].concat(opts);
                        }
                        function sync() {
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === page.cfg_temperatureUnit) { currentIndex = i; break; }
                        }
                        Component.onCompleted: sync()
                        onActivated: page.cfg_temperatureUnit = model[currentIndex].value
                    }
                    ConfigComboBox {
                        id: windUnitCombo
                        Kirigami.FormData.label: i18n("Wind speed unit:")
                        textRole: "text"
                        model: {
                            var opts = [
                                { text: i18n("Kilometers per hour (km/h)"), value: "kmh" },
                                { text: i18n("Miles per hour (mph)"),       value: "mph" },
                                { text: i18n("Meters per second (m/s)"),    value: "ms"  },
                                { text: i18n("Knots (kn)"),                 value: "kn"  },
                                { text: i18n("Beaufort scale (bft)"),       value: "bft" }
                            ];
                            // mph wherever the locale is imperial (the UK's too)
                            var sys = page.localeMeasurement === Locale.MetricSystem ? "kmh" : "mph";
                            return [{ text: page.followSystem(opts, sys), value: "auto" }].concat(opts);
                        }
                        function sync() {
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === page.cfg_windUnit) { currentIndex = i; break; }
                        }
                        Component.onCompleted: sync()
                        onActivated: page.cfg_windUnit = model[currentIndex].value
                    }
                    ConfigComboBox {
                        id: pressureUnitCombo
                        Kirigami.FormData.label: i18n("Air pressure unit:")
                        textRole: "text"
                        model: {
                            var opts = [
                                { text: i18n("Hectopascals (hPa)"),            value: "hPa"  },
                                { text: i18n("Inches of mercury (inHg)"),      value: "inHg" },
                                { text: i18n("Millimeters of mercury (mmHg)"), value: "mmHg" }
                            ];
                            // inHg where the locale is US imperial
                            var sys = page.localeMeasurement === Locale.ImperialUSSystem ? "inHg" : "hPa";
                            return [{ text: page.followSystem(opts, sys), value: "auto" }].concat(opts);
                        }
                        function sync() {
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === page.cfg_pressureUnit) { currentIndex = i; break; }
                        }
                        Component.onCompleted: sync()
                        onActivated: page.cfg_pressureUnit = model[currentIndex].value
                    }
                    ConfigComboBox {
                        id: pressureRefCombo
                        Kirigami.FormData.label: i18n("Air pressure level:")
                        textRole: "text"
                        model: [
                            { text: i18n("Sea-level"),                value: "seaLevel" },
                            { text: i18n("Surface (local elevation)"), value: "surface"  }
                        ]
                        function sync() {
                            currentIndex = 0;
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === page.cfg_pressureReference) { currentIndex = i; break; }
                        }
                        Component.onCompleted: sync()
                        onActivated: page.cfg_pressureReference = model[currentIndex].value
                        ToolTip.text: i18n("Whether the pressure reading shows sea-level pressure or actual surface pressure at the location's elevation. The gauge in Details always follows sea-level pressure, and its tooltip shows both.")
                    }
                    ConfigComboBox {
                        id: precipUnitCombo
                        Kirigami.FormData.label: i18n("Precipitation unit:")
                        textRole: "text"
                        model: {
                            var opts = [
                                { text: i18n("Millimeters (mm)"), value: "mm" },
                                { text: i18n("Inches (in)"),      value: "in" }
                            ];
                            // inches where the locale is US imperial (the UK measures rain in mm)
                            var sys = page.localeMeasurement === Locale.ImperialUSSystem ? "in" : "mm";
                            return [{ text: page.followSystem(opts, sys), value: "auto" }].concat(opts);
                        }
                        function sync() {
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === page.cfg_precipUnit) { currentIndex = i; break; }
                        }
                        Component.onCompleted: sync()
                        onActivated: page.cfg_precipUnit = model[currentIndex].value
                        ToolTip.text: i18n("Snowfall follows it: centimeters with millimeters, inches with inches.")
                    }
                    ConfigComboBox {
                        id: visibilityUnitCombo
                        Kirigami.FormData.label: i18n("Visibility unit:")
                        textRole: "text"
                        model: {
                            var opts = [
                                { text: i18n("Kilometers (km)"), value: "km" },
                                { text: i18n("Miles (mi)"),      value: "mi" }
                            ];
                            // miles wherever the locale is imperial (the UK's too), as the wind's mph
                            var sys = page.localeMeasurement === Locale.MetricSystem ? "km" : "mi";
                            return [{ text: page.followSystem(opts, sys), value: "auto" }].concat(opts);
                        }
                        function sync() {
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === page.cfg_visibilityUnit) { currentIndex = i; break; }
                        }
                        Component.onCompleted: sync()
                        onActivated: page.cfg_visibilityUnit = model[currentIndex].value
                    }
                    ConfigComboBox {
                        id: airIndexCombo
                        Kirigami.FormData.label: i18n("Air quality index:")
                        textRole: "text"
                        model: {
                            var opts = [
                                { text: i18n("European (EAQI)"), value: "european" },
                                { text: i18n("US (AQI)"),        value: "us" }
                            ];
                            // the US one where the locale is US imperial
                            var sys = page.localeMeasurement === Locale.ImperialUSSystem ? "us" : "european";
                            return [{ text: page.followSystem(opts, sys), value: "auto" }].concat(opts);
                        }
                        function sync() {
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === page.cfg_airQualityIndex) { currentIndex = i; break; }
                        }
                        Component.onCompleted: sync()
                        onActivated: page.cfg_airQualityIndex = model[currentIndex].value
                        ToolTip.text: i18n("The index the Air quality element shows. Each has its own scale and bands.")
                    }
                    ConfigComboBox {
                        id: clockFormatCombo
                        Kirigami.FormData.label: i18n("Clock format:")
                        textRole: "text"
                        // value is the stored mode (main.qml clockFormat), not the index
                        model: [
                            { text: i18n("Follow system (%1)", page.localeUses12Hour ? i18nc("short for 12-hour time", "12h")
                                                                                     : i18nc("short for 24-hour time", "24h")),
                              value: 0 },
                            { text: i18n("12-hour time"),          value: 1 },
                            { text: i18n("24-hour time"),          value: 2 }
                        ]
                        // never chosen: what main.qml derives from the older checkbox
                        function sync() {
                            var m = page.cfg_clockFormat >= 0 ? page.cfg_clockFormat : 0;
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === m) { currentIndex = i; break; }
                        }
                        Component.onCompleted: sync()
                        onActivated: page.cfg_clockFormat = model[currentIndex].value
                    }
                }
            }

            // ── Profiles ──
            // Built when first shown, and kept: it reads the profiles' file and compares
            // each one with the settings, which opening this page needn't wait for.
            Loader {
                id: profilesLoader
                readonly property bool shown: StackLayout.isCurrentItem
                property bool built: false
                active: shown || built
                onLoaded: built = true
                sourceComponent: ConfigProfiles {
                    settingsPage: page
                    onReplaced: page.settingsReplaced()
                }
            }

            // ── Shortcuts: the popup's keys (main.qml handleKey) and Ctrl + wheel over
            //    the graph, a list to read ──
            ScrollView {
                id: keyboardTab
                contentWidth: availableWidth
                ColumnLayout {
                    width: keyboardTab.availableWidth
                    spacing: Kirigami.Units.largeSpacing

                    // what these keys are, apart from the one Plasma's own page sets:
                    // dimmed as the Sources page's descriptions are, with room under it
                    // before the list
                    Label {
                        Layout.fillWidth: true
                        Layout.leftMargin: Kirigami.Units.largeSpacing
                        Layout.rightMargin: Kirigami.Units.largeSpacing
                        Layout.bottomMargin: Math.round(Kirigami.Units.largeSpacing * 1.5)
                        opacity: 0.8
                        wrapMode: Text.WordWrap
                        text: i18n("These shortcuts work while the widget's popup is open. A key that opens the popup can be set on the \"%1\" page.",
                                   page.shortcutsPageName)
                    }

                    // A row per key: the keys in bold, right-aligned as a form's labels
                    // are, then what they do, the descriptions lined up in a column.
                    // Filled a column at a time (flow), so each column is one Repeater.
                    GridLayout {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.maximumWidth: keyboardTab.availableWidth - Kirigami.Units.largeSpacing * 2
                        flow: GridLayout.TopToBottom
                        rows: page.keyRows.length
                        columnSpacing: Kirigami.Units.largeSpacing * 2
                        rowSpacing: Math.round(Kirigami.Units.largeSpacing * 1.5)

                        Repeater {
                            model: page.keyRows
                            delegate: Label {
                                required property var modelData
                                Layout.alignment: Qt.AlignRight | Qt.AlignTop
                                font.bold: true
                                text: modelData.keys
                            }
                        }
                        Repeater {
                            model: page.keyRows
                            delegate: Label {
                                required property var modelData
                                Layout.alignment: Qt.AlignLeft | Qt.AlignTop
                                // the column as wide as its longest line, narrower (wrapping)
                                // only where the page is
                                Layout.fillWidth: true
                                Layout.maximumWidth: implicitWidth
                                wrapMode: Text.Wrap
                                text: modelData.what
                            }
                        }
                    }
                }
            }
        }
    }

    Kirigami.PromptDialog {
        id: resetPrompt
        title: i18n("Reset all settings?")
        subtitle: i18n("Every setting of this widget goes back to its default. Your location, saved locations and profiles are kept.")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18n("Reset")
                icon.name: "edit-reset"
                onTriggered: { page.resetAllSettings(); resetPrompt.close(); }
            },
            Kirigami.Action {
                text: i18n("Cancel")
                icon.name: "dialog-cancel"
                onTriggered: resetPrompt.close()
            }
        ]
    }
}
