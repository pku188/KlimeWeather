/*
 * Appearance settings — a Common tab for what the layouts share (and beside it how the
 * header's Weather Elements look), a tab for which Weather Elements the headers and the
 * hourly cards show, then one each for the Daily forecast (the card layout), the Weather
 * graph, the Detailed view and the panel.
 * Copyright 2026  pku188, bvlthvzvr — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import org.kde.kirigami as Kirigami
import "panelelements.js" as PanelElements
import "detailedelements.js" as DetailedElements
import "elementlines.js" as ElementLines

Item {
    id: page
    // shared by the three scroll-animation spins below
    readonly property string slideTip: i18n("How long the graph takes to glide to its new position after one scroll notch. A bigger scroll step covers more ground, so it wants a longer glide to feel the same. 0 jumps straight there.")
    // for both headers' lists on the Elements tab
    readonly property string headerElementsHelp: i18n("Each row is one line beside the temperature, up to four. Add fallbacks to a row for when its first element has nothing to show, such as snowfall on a day without snow. The readings follow whichever hour you hover.")
    readonly property string headerElementsEmpty: i18n("The header shows no elements beside the temperature.")
    // the two layouts' Weather Elements styles, and what they are
    readonly property var elementsStyles: [
        { text: i18n("Icons"), value: 1 },
        { text: i18n("Text"),  value: 0 }
    ]
    readonly property string elementsStyleHelp: i18n("Icons shows each element's icon — the one the hourly cards use — in place of its label. The times of sunrise, sunset, moonrise and moonset have icons in both styles.")
    // shared by the panel's size spins
    readonly property string panelSizeTip: i18n("A percentage of the panel's thickness: its height, or a vertical panel's width.")

    // cfg_* are auto-bound to the config keys by Plasma. The Common tab's controls
    // stay aliased at the page root; Tabs 1–5 load lazily behind Loaders so their
    // cfg_* keys live here as plain typed properties synced via Binding +
    // onValueModified/onToggled (keeping Apply, OK and Defaults working even before
    // a tab is opened).

    // shared (Common tab — built synchronously on open)
    property string cfg_iconPack
    property string cfg_customIconDir
    property string cfg_readingIconPack
    property string cfg_readingIconDir
    property string cfg_detailedIconPack
    property string cfg_detailedIconDir
    property alias cfg_backgroundTransparency: backgroundTransparencySpin.value
    // Detailed layout (its forecast days are one setting for every layout, General)
    property alias cfg_heroIconSize:       heroSpin.value
    property alias cfg_tempFontSize:       tempSpin.value
    property int   cfg_dailyNameFontSize
    property int   cfg_dailyIconSize
    property int   cfg_dailyTempFontSize
    property alias cfg_windArrowSize:      windArrowSpin.value
    property bool  cfg_showDayDate
    property bool  cfg_showDayPrecip
    property bool  cfg_showDaySunshine
    property bool  cfg_hourlyCardsFirst
    property int   cfg_hourlyIconSize
    property int   cfg_hourlyTempFontSize
    property int   cfg_hourlyCardFontSize
    property int   cfg_hourFontSize
    // the hour's font as the cards draw it (main.qml's hourFontSize)
    readonly property int hourFontSize: cfg_hourFontSize || Math.round(cfg_hourlyCardFontSize * 1.1)
    property alias cfg_conditionFontSize:  condFontSpin.value
    property alias cfg_locationFontSize:   locFontSpin.value
    property int   cfg_locationFontWeight
    property alias cfg_providerFontSize:   providerFontSpin.value
    property alias cfg_toolbarIconSize:    toolbarIconSpin.value
    property alias cfg_layoutButtonFontSize: layoutButtonSpin.value
    property alias cfg_dayPillFontSize:      dayPillSpin.value
    // Detailed view
    property int   cfg_detailedViewFontSize
    property int   cfg_detailedViewFontWeight
    property int   cfg_detailedEntrancePercent
    property string cfg_detailedViewElements
    property int   cfg_cardAnimation
    // the Weather Elements and the hourly cards' (elementlines.js); under each what it was
    // before it was a list, read until the list is edited
    property string cfg_headerElements
    property string cfg_simpleHeaderElements
    property string cfg_hourlyElements
    property string cfg_headerMetric1
    property string cfg_headerMetric2
    property string cfg_headerMetric3
    property string cfg_headerMetric4
    property alias  cfg_headerInfoFontSize: elementsFontSpin.value
    property int    cfg_headerInfoFontWeight
    property int    cfg_cardsPerScroll
    property int    cfg_cardSlideMs
    property int    cfg_cardDealDurationPercent
    // Simple layout (forecast days moved here from General). The graph zoom has no
    // entry here: it is toggled from the graph's own toolbar, and declaring it would let
    // Apply write back the value this page loaded, undoing a toolbar zoom made meanwhile.
    property int   cfg_simpleHourlyIconSize
    property int   cfg_simpleHourFontSize
    property int   cfg_simpleGraphTempFontSize
    property int   cfg_simpleDayMarkerFontSize
    property int   cfg_simplePrecipFontSize
    property int   cfg_graphScrollHoursDay
    property int   cfg_graphScrollHoursDetail
    property int   cfg_graphScrollHoursWide
    property int   cfg_graphSlideMsDetail
    property int   cfg_graphSlideMsDay
    property int   cfg_graphSlideMsWide
    property int   cfg_graphEntrancePercent
    property int   cfg_graphColorMode
    property int   cfg_precipBandOpacity
    property int   cfg_precipLabelMode
    property bool  cfg_showDayMarkerDate
    property string cfg_simpleHeaderMetric1
    property string cfg_simpleHeaderMetric2
    property string cfg_simpleHeaderMetric3
    property string cfg_simpleHeaderMetric4
    property string cfg_hourlyMetric1
    property string cfg_hourlyMetric2
    property string cfg_hourlyMetric1Fallback
    property string cfg_hourlyMetric1Fallback2
    property string cfg_hourlyMetric2Fallback
    property string cfg_hourlyMetric2Fallback2
    // Panel (compact view)
    property int   cfg_panelIconPercent
    property int   cfg_panelFontPercent
    property bool  cfg_panelColorIcon
    property bool  cfg_panelColorText
    property string cfg_panelElements
    property int   cfg_panelTempFontWeight
    property int   cfg_panelSecondLineFontWeight
    property int   cfg_panelElementSpacing
    property int   cfg_panelElementSeparator
    property string cfg_panelElementSeparatorText
    property int   cfg_panelTooltipMode
    property bool  cfg_dayMarkerIconColored
    property alias cfg_readingIconsColored: readingColorCheck.checked
    property alias cfg_weatherSpecificColors: weatherColorsCheck.checked
    property bool  cfg_dailyHiLoColored
    property bool  cfg_hourlyIconsColored
    property bool  cfg_hourlyValuesColored
    property int   cfg_forecastElementsFontWeight
    property bool  cfg_hourlyPrecipGradient
    property bool  cfg_detailedIconsColored
    property bool  cfg_detailedValuesColored
    property int   cfg_headerElementsStyle
    property int   cfg_simpleHeaderElementsStyle
    property int   cfg_panelSecondLinePercent

    // The option lists below are sorted by their translated names.
    function sortedOptions(list) {
        return list.sort(function (a, b) { return a.text.localeCompare(b.text); });
    }
    // The chosen lines of elements, from the list or the settings before it.
    function _olderSetting(name) { return page["cfg_" + name]; }
    readonly property var headerLines: ElementLines.parse(
        cfg_headerElements, ElementLines.olderHeader(_olderSetting), ElementLines.header)
    readonly property var simpleHeaderLines: ElementLines.parse(
        cfg_simpleHeaderElements, ElementLines.olderSimpleHeader(_olderSetting), ElementLines.header)
    readonly property var hourlyLines: ElementLines.parse(
        cfg_hourlyElements, ElementLines.olderHourly(_olderSetting), ElementLines.hourly)
    // Weather Elements options (id ↔ label), shared by the card and graph headers.
    readonly property var detailMetricOptions: sortedOptions([
        { text: i18n("Feels like"),             id: "feelsLike"  },
        { text: i18n("Dew point"),              id: "dewPoint"   },
        { text: i18n("Humidity"),               id: "humidity"   },
        { text: i18n("UV Index"),               id: "uv"         },
        { text: i18n("High / low temperature"), id: "hiLo"       },
        { text: i18n("Compared with yesterday"), id: "vsYesterday" },
        { text: i18n("Precipitation (hourly)"), id: "precipRate" },
        { text: i18n("Precipitation (daily)"),  id: "precipSum"  },
        { text: i18n("Next rain or snow"),      id: "precipTiming" },
        { text: i18n("Wind"),                   id: "wind"       },
        { text: i18n("Snowfall today"),         id: "snowSum"    },
        { text: i18n("Cloud cover"),            id: "cloud"      },
        { text: i18n("Air pressure"),           id: "pressure"   },
        { text: i18n("Sunrise / sunset"),       id: "sun"        },
        { text: i18n("Date"),                   id: "date"       },
        { text: i18n("Moon phase"),             id: "moon"       },
        { text: i18n("Moonrise / moonset"),     id: "moonTimes"  },
        { text: i18n("Weather and temperature"), id: "weather"   },
        { text: i18n("Air quality"),            id: "airQuality" },
        { text: i18n("Visibility"),             id: "visibility" },
        { text: i18n("Pollen"),                 id: "pollen"     },
        { text: i18n("Sunshine duration"),      id: "sunshine"   },
        { text: i18n("Solar radiation"),        id: "solar"      }
    ])
    // Per-hour options for the Detailed hourly-card readouts (chance/amount are
    // per-hour, unlike the header's daily-total precip/snow sums), and their fallbacks.
    readonly property var hourlyMetricOptions: sortedOptions([
        { text: i18n("Wind"),          id: "wind"      },
        { text: i18n("Wind + gust"),   id: "windGust"  },
        { text: i18n("Precip chance"), id: "precip"    },
        { text: i18n("Precip amount"), id: "precipAmt" },
        { text: i18n("Snowfall"),      id: "snow"      },
        { text: i18n("Feels like"),    id: "feelsLike" },
        { text: i18n("Dew point"),     id: "dewPoint"  },
        { text: i18n("Humidity"),      id: "humidity"  },
        { text: i18n("UV Index"),      id: "uv"        },
        { text: i18n("Cloud cover"),   id: "cloud"     },
        { text: i18n("Air pressure"),  id: "pressure"  },
        { text: i18n("Air quality"),   id: "airQuality" },
        { text: i18n("Visibility"),    id: "visibility" },
        { text: i18n("Pollen"),        id: "pollen"    },
        { text: i18n("Solar radiation"), id: "solar"   }
    ])
    // ── Panel Elements (cfg_panelElements JSON ↔ ListModel mirror) ──
    // Each element's name; a reading's as in the Weather Elements.
    function panelElementName(id) {
        switch (id) {
        case "icon":       return i18n("Weather icon");
        case "temp":       return i18n("Temperature");
        case "location":   return i18n("Location");
        case "condition":  return i18n("Condition");
        case "hiLo":       return i18n("High / low temperature");
        case "precipRate": return i18n("Precipitation (hourly)");
        case "wind":       return i18n("Wind (speed / gust)");
        case "feelsLike":  return i18n("Feels like");
        case "humidity":   return i18n("Humidity");
        case "precipSum":  return i18n("Precipitation (daily)");
        case "uv":         return i18n("UV Index");
        case "pressure":   return i18n("Air pressure");
        case "sun":        return i18n("Sunrise / sunset");
        case "dewPoint":   return i18n("Dew point");
        case "snowSum":    return i18n("Snowfall");
        case "cloud":      return i18n("Cloud cover");
        case "date":       return i18n("Date");
        case "moon":       return i18n("Moon phase");
        case "moonTimes":  return i18n("Moonrise / moonset");
        case "airQuality": return i18n("Air quality");
        case "visibility": return i18n("Visibility");
        case "pollen":     return i18n("Pollen");
        case "sunshine":   return i18n("Sunshine duration");
        case "solar":      return i18n("Solar radiation");
        case "precipTiming": return i18n("Next rain or snow");
        case "vsYesterday":  return i18n("Compared with yesterday");
        }
        return id;
    }
    // the Panel Elements' editable list (Panel tab)
    ElementsModel {
        id: panelEdit
        allIds: PanelElements.all
        parse: PanelElements.parse
        stringify: PanelElements.stringify
        nameOf: page.panelElementName
        json: page.cfg_panelElements
        onEdited: (json) => page.cfg_panelElements = json
    }
    // the ids shown on the panel, for the settings that apply to them
    readonly property var panelShownIds: panelEdit.shownIds
    readonly property bool panelShowsIcon: panelShownIds.length === 0 || panelShownIds.indexOf("icon") >= 0
    readonly property bool panelShowsTemp: panelShownIds.indexOf("temp") >= 0
    readonly property bool panelShowsReading: panelShownIds.some(function (id) {
        return PanelElements.readings.indexOf(id) >= 0;
    })
    readonly property bool panelShowsSecondary: panelShownIds.some(function (id) {
        return id !== "icon" && id !== "temp";
    })
    // the Extended hover tooltip has readings whatever the panel shows, in the panel's
    // two colour settings
    readonly property bool tooltipShowsReadings: cfg_panelTooltipMode === 2
    // spacing and separators need two elements to go between
    readonly property bool panelShowsSeveral: panelShownIds.length > 1

    // ── Detailed view Elements (cfg_detailedViewElements) ──
    // Each element's name and icon, as in the Weather Elements' list. The moon has its
    // rise and set as well as its phase there, and goes by them, as the sun does.
    function detailedElementIcon(id) { return id === "moon" ? "moonTimes" : id; }
    function detailedElementName(id) {
        id = detailedElementIcon(id);
        for (var i = 0; i < detailMetricOptions.length; ++i)
            if (detailMetricOptions[i].id === id) return detailMetricOptions[i].text;
        return id;
    }
    ElementsModel {
        id: detailedEdit
        allIds: DetailedElements.all
        parse: DetailedElements.parse
        stringify: DetailedElements.stringify
        nameOf: page.detailedElementName
        iconOf: page.detailedElementIcon
        json: page.cfg_detailedViewElements
        onEdited: (json) => page.cfg_detailedViewElements = json
    }

    // The last character of `text` as it is seen: a letter with its accents, or an
    // emoji with what belongs to it — a skin tone, the variation selector that makes
    // it colourful, the emoji joined to it (a family, a profession), the second letter
    // of a flag. JavaScript here counts in UTF-16 units, so even 😄 is two of them.
    function lastCharacter(text) {
        var clusters = [], i = 0;
        while (i < text.length) {
            var hi = text.charCodeAt(i), cp = hi, len = 1;
            if (hi >= 0xD800 && hi <= 0xDBFF && i + 1 < text.length) {
                var lo = text.charCodeAt(i + 1);
                if (lo >= 0xDC00 && lo <= 0xDFFF) { cp = (hi - 0xD800) * 0x400 + (lo - 0xDC00) + 0x10000; len = 2; }
            }
            var ch = text.substr(i, len);
            i += len;
            var last = clusters.length > 0 ? clusters[clusters.length - 1] : null;
            var mark = (cp >= 0x0300 && cp <= 0x036F) || (cp >= 0x1AB0 && cp <= 0x1AFF)
                    || (cp >= 0x1DC0 && cp <= 0x1DFF) || (cp >= 0x20D0 && cp <= 0x20FF)   // accents, keycap
                    || (cp >= 0xFE00 && cp <= 0xFE0F) || (cp >= 0xFE20 && cp <= 0xFE2F)   // variation selectors
                    || (cp >= 0x1F3FB && cp <= 0x1F3FF)                                   // skin tones
                    || (cp >= 0xE0020 && cp <= 0xE007F)                                   // tags (subdivision flags)
                    || cp === 0x200D;                                                     // zero-width joiner
            var flagHalf = cp >= 0x1F1E6 && cp <= 0x1F1FF;
            if (last && (mark || last.joined || (flagHalf && last.flagHalves === 1))) {
                last.text += ch;
                last.joined = cp === 0x200D;
                if (flagHalf) last.flagHalves = 2;
            } else {
                clusters.push({ text: ch, joined: false, flagHalves: flagHalf ? 1 : 0 });
            }
        }
        return clusters.length > 0 ? clusters[clusters.length - 1].text : "";
    }

    // Warm hidden tabs 1–5 one by one asynchronously after the Common tab paints,
    // mirroring main.qml's staggered layout warm-up: opening Appearance only pays
    // for Tab 0 (~100 ms), while clicking any tab before warm-up reaches it finishes
    // synchronously on the spot (`asynchronous: !shown`).
    property int _warmTab: 0
    readonly property bool _warmingBusy:
        (_warmTab >= 1 && elementsLoader.status === Loader.Loading)
        || (_warmTab >= 2 && dailyForecastLoader.status === Loader.Loading)
        || (_warmTab >= 3 && weatherGraphLoader.status === Loader.Loading)
        || (_warmTab >= 4 && detailedViewLoader.status === Loader.Loading)
    Timer {
        id: tabWarmTimer
        repeat: true
        interval: page._warmTab === 0 ? 120 : 60
        running: page.visible && page._warmTab < 5 && !page._warmingBusy
        onTriggered: page._warmTab += 1
    }

    FolderDialog {
        id: iconFolderDialog
        title: i18n("Choose icon folder")
        onAccepted: page.cfg_customIconDir = selectedFolder
    }
    FolderDialog {
        id: readingFolderDialog
        title: i18n("Choose icon folder")
        onAccepted: page.cfg_readingIconDir = selectedFolder
    }
    FolderDialog {
        id: detailedFolderDialog
        title: i18n("Choose icon folder")
        onAccepted: page.cfg_detailedIconDir = selectedFolder
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Kirigami.Units.largeSpacing

        TabBar {
            id: tabBar
            Layout.fillWidth: true
            // The settings window opens narrower than all the tabs at their full width:
            // there each gives up some of the air beside its name, so none is out of view.
            // (Once they are all built: reading a tab's width builds it, squeeze included.)
            property bool built: false
            Component.onCompleted: built = true
            readonly property real squeeze: {
                if (!built) return 0;
                var wide = 0;
                for (var i = 0; i < count; ++i) wide += itemAt(i).implicitWidth;
                return Math.max(0, Math.min(Kirigami.Units.gridUnit, (wide - width) / count));
            }
            Repeater {
                model: [i18n("Common"), i18n("Elements"), i18n("Daily forecast"),
                        i18n("Weather graph"), i18n("Detailed view"), i18n("Panel")]
                TabButton {
                    required property string modelData
                    text: modelData
                    width: Math.floor(implicitWidth - tabBar.squeeze)
                }
            }
        }

        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: tabBar.currentIndex

            // ── Common to the layouts ──
            // The header is built the same way in every layout — same icon,
            // temperature, condition, location, source and buttons, in the same spots —
            // so these size them in all of them rather than three times over. Beside
            // them, the look of the header's Weather Elements.
            ScrollView {
                id: commonTab
                contentWidth: availableWidth
                GridLayout {
                    // side by side, or the Weather Elements under the rest in a window too
                    // narrow for both, which cut them off
                    columns: commonForm.implicitWidth + elementsColumn.implicitWidth
                             + elementsColumn.Layout.leftMargin + columnSpacing <= commonTab.availableWidth ? 2 : 1
                    columnSpacing: Kirigami.Units.gridUnit * 2
                    rowSpacing: Kirigami.Units.gridUnit
                    Kirigami.FormLayout {
                        id: commonForm
                        Layout.alignment: Qt.AlignTop
                        // The condition-icon pack applies to both layouts and the panel,
                        // which is what makes it a Common setting.
                        ConfigComboBox {
                            id: iconPackCombo
                            Kirigami.FormData.label: i18n("Weather icon pack:")
                            textRole: "text"
                            // each option stores its pack id (matches the registry in main.qml);
                            // a saved id missing here (the retired "basmilius") selects the
                            // first entry, which is also what main.qml falls back to
                            model: [
                                { text: i18n("Meteocons (fill)"),       id: "meteocons-fill"       },
                                { text: i18n("Meteocons (flat)"),       id: "meteocons-flat"       },
                                { text: i18n("Meteocons (line)"),       id: "meteocons-line"       },
                                { text: i18n("Meteocons (monochrome)"), id: "meteocons-monochrome" },
                                { text: i18n("System theme"),           id: "system"               },
                                { text: i18n("Custom folder…"),         id: "custom"               }
                            ]
                            Component.onCompleted: {
                                for (var i = 0; i < model.length; ++i)
                                    if (model[i].id === page.cfg_iconPack) { currentIndex = i; break; }
                            }
                            onActivated: page.cfg_iconPack = model[currentIndex].id
                        }
                        RowLayout {
                            Kirigami.FormData.label: i18n("Custom folder:")
                            visible: page.cfg_iconPack === "custom"
                            Button {
                                text: i18n("Choose…")
                                icon.name: "folder-open"
                                onClicked: iconFolderDialog.open()
                                ToolTip.visible: hovered
                                ToolTip.text: i18n("Folder with SVGs named like the bundled set (wi-day-sunny.svg, wi-night-clear.svg, …). Tip: copy contents/icons/meteocons/fill/static/ as a starting point so every condition is covered, then edit.")
                            }
                            Label {
                                Layout.fillWidth: true
                                // cap the layout contribution so a long path can't inflate the
                                // form width (elide trims rendering, not implicitWidth)
                                Layout.preferredWidth: Kirigami.Units.gridUnit * 10
                                elide: Text.ElideMiddle
                                opacity: 0.7
                                textFormat: Text.PlainText   // a path, never markup
                                text: page.cfg_customIconDir
                                      ? page.cfg_customIconDir.replace(/^file:\/\//, "")
                                      : i18n("(none selected)")
                            }
                        }
                        // The colour icons before the readings, in every view that shows them
                        // in colour; each view's "Use colored icons" still picks monochrome.
                        // The Detailed view can have its own instead (Detailed view tab).
                        ConfigComboBox {
                            id: readingPackCombo
                            Kirigami.FormData.label: i18n("Element icon pack:")
                            textRole: "text"
                            // each option stores its pack id (main.qml readingIconPack)
                            model: [
                                { text: i18n("Meteocons (flat)"), id: "meteocons-flat" },
                                { text: i18n("Meteocons (line)"), id: "meteocons-line" },
                                { text: i18n("Custom folder…"),   id: "custom"         }
                            ]
                            Component.onCompleted: {
                                for (var i = 0; i < model.length; ++i)
                                    if (model[i].id === page.cfg_readingIconPack) { currentIndex = i; break; }
                            }
                            onActivated: page.cfg_readingIconPack = model[currentIndex].id
                            ToolTip.text: i18n("The icons of the Weather Elements wherever they are colored: in the header, on the daily tabs and the hourly cards, on the panel, at the Weather graph's sunrise and sunset, and in the Detailed view when its own is \"Same as in Common\". The \"Weather and temperature\" element takes its weather icons too, and so does the panel's weather icon when the Weather icon pack is monochrome. Each of those has its own \"Use colored icons\"; without it, the icons are monochrome.")
                        }
                        RowLayout {
                            Kirigami.FormData.label: i18n("Custom folder:")
                            visible: page.cfg_readingIconPack === "custom"
                            Button {
                                id: readingFolderButton
                                text: i18n("Choose…")
                                icon.name: "folder-open"
                                onClicked: readingFolderDialog.open()
                                // Wider than the style's, which breaks every line at 14
                                // gridUnits: this text got so high that a small window moved
                                // it over the button.
                                ToolTip {
                                    id: readingFolderTip
                                    visible: readingFolderButton.hovered
                                    contentWidth: Kirigami.Units.gridUnit * 24
                                    text: i18n("Folder with SVGs named like the bundled set (thermometer.svg, humidity.svg, wind.svg, …); an icon missing from it shows Meteocons' flat one. Weather icons named as the Weather icon pack's (wi-day-sunny.svg, …) are optional: without them, the \"Weather and temperature\" element shows the Weather icon pack's, and the panel's weather icon Meteocons' line one. Tip: copy contents/icons/meteocons/readings/flat/ as a starting point, then edit.")
                                    contentItem: Label {
                                        text: readingFolderTip.text
                                        wrapMode: Text.Wrap
                                        Kirigami.Theme.colorSet: readingFolderTip.Kirigami.Theme.colorSet
                                        Kirigami.Theme.inherit: false
                                    }
                                }
                            }
                            Label {
                                Layout.fillWidth: true
                                // as the icon pack's: a long path can't widen the form
                                Layout.preferredWidth: Kirigami.Units.gridUnit * 10
                                elide: Text.ElideMiddle
                                opacity: 0.7
                                textFormat: Text.PlainText   // a path, never markup
                                text: page.cfg_readingIconDir
                                      ? page.cfg_readingIconDir.replace(/^file:\/\//, "")
                                      : i18n("(none selected)")
                            }
                        }
                        ConfigComboBox {
                            id: animationCombo
                            Kirigami.FormData.label: i18n("Weather icon animation:")
                            textRole: "text"
                            // each option adds to the one above it (main.qml cardAnimation)
                            model: [
                                { text: i18n("None"),                       value: 0 },
                                { text: i18n("Header icon"),                value: 1 },
                                { text: i18n("Header and daily tab icons"), value: 2 },
                                { text: i18n("Full layout"),                value: 3 }
                            ]
                            Component.onCompleted: currentIndex = Math.max(0, Math.min(3, page.cfg_cardAnimation))
                            onActivated: page.cfg_cardAnimation = model[currentIndex].value
                            ToolTip.text: i18n("Which icons move, in every layout: the header's, then the Daily forecast's daily tabs, then the hourly cards and the Weather graph's hour icons.")
                        }
                        ConfigSpinBox {
                            id: backgroundTransparencySpin
                            Kirigami.FormData.label: i18n("Background transparency:")
                            from: 0
                            to: 100
                            stepSize: 5
                            // the unit lives on the value, as with the precipitation gradient
                            textFromValue: (value, locale) => i18n("%1%", value)
                            valueFromText: (text, locale) => parseInt(text.replace(/[^0-9]/g, "") || "0", 10)
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("How see-through the widget's background is: the popup's when the widget is on a panel, its frame when it is on the desktop. 0% leaves the theme's background as it is, 100% shows none.")
                        }
                        ConfigSpinBox {
                            id: heroSpin
                            Kirigami.FormData.label: i18n("Header icon size:")
                            from: 48
                            to: 200
                            stepSize: 4
                        }
                        ConfigSpinBox {
                            id: tempSpin
                            Kirigami.FormData.label: i18n("Temperature font:")
                            from: 24
                            to: 120
                            stepSize: 2
                        }
                        ConfigSpinBox {
                            id: condFontSpin
                            Kirigami.FormData.label: i18n("Condition font:")
                            from: 12
                            to: 64
                            stepSize: 1
                        }
                        ConfigSpinBox {
                            id: locFontSpin
                            Kirigami.FormData.label: i18n("Location font:")
                            from: 12
                            to: 64
                            stepSize: 1
                        }
                        ConfigComboBox {
                            id: locWeightCombo
                            Kirigami.FormData.label: i18n("Location font style:")
                            textRole: "text"
                            // the value is the font weight itself
                            model: [
                                { text: i18n("Regular"),  value: 400 },
                                { text: i18n("SemiBold"), value: 600 },
                                { text: i18n("Bold"),     value: 700 }
                            ]
                            Component.onCompleted: {
                                for (var i = 0; i < model.length; ++i)
                                    if (model[i].value === page.cfg_locationFontWeight) { currentIndex = i; break; }
                            }
                            onActivated: page.cfg_locationFontWeight = model[currentIndex].value
                            ToolTip.text: i18n("SemiBold needs a font that has it. Where yours doesn't, the nearest weight it has is used — normally Bold.")
                        }
                        ConfigSpinBox {
                            id: providerFontSpin
                            Kirigami.FormData.label: i18n("Weather source font:")
                            from: 8
                            to: 40
                            stepSize: 1
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("Sizes the MET Norway / Open-Meteo button; its logo scales with the text.")
                        }
                        ConfigSpinBox {
                            id: toolbarIconSpin
                            Kirigami.FormData.label: i18n("Toolbar icon size:")
                            from: 16
                            to: 40
                            stepSize: 1
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("Sizes the buttons in the popup's corners: keep open, zoom and refresh.")
                        }
                        ConfigSpinBox {
                            id: layoutButtonSpin
                            Kirigami.FormData.label: i18n("Layout buttons font:")
                            from: 8
                            to: 32
                            stepSize: 1
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("Sizes the Forecast, Graph and Details buttons under the location.")
                        }
                        ConfigSpinBox {
                            id: dayPillSpin
                            Kirigami.FormData.label: i18n("Day buttons font:")
                            from: 8
                            to: 32
                            stepSize: 1
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("Sizes the day buttons of the Detailed view and the Weather graph.")
                        }
                        ConfigSpinBox {
                            id: windArrowSpin
                            Kirigami.FormData.label: i18n("Wind direction arrow:")
                            from: 10
                            to: 48
                            stepSize: 1
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("Size of the arrow that follows a wind reading: on the hourly cards, in the Weather Elements and in the Detailed view.")
                        }
                    }
                    // The header's Weather Elements, as the title says: the other places that
                    // show elements have their own settings, on their tabs.
                    ColumnLayout {
                        id: elementsColumn
                        Layout.alignment: Qt.AlignTop
                        Layout.fillWidth: false
                        Layout.leftMargin: Kirigami.Units.gridUnit
                        spacing: Kirigami.Units.largeSpacing
                        ConfigSectionTitle {
                            Layout.alignment: Qt.AlignHCenter
                            title: i18n("Weather Elements in the header")
                            help: i18n("The readings beside the temperature, at the top of the Forecast and Graph layouts. Elements in other places are styled on their own tabs.")
                        }
                        Kirigami.FormLayout {
                            id: elementsForm
                            Layout.fillWidth: true
                            ConfigSpinBox {
                                id: elementsFontSpin
                                Kirigami.FormData.label: i18n("Font:")
                                from: 7
                                to: 32
                                stepSize: 1
                            }
                            ConfigComboBox {
                                id: elementsWeightCombo
                                Kirigami.FormData.label: i18n("Font style:")
                                textRole: "text"
                                // the value is the font weight itself
                                model: [
                                    { text: i18n("Regular"),  value: 400 },
                                    { text: i18n("SemiBold"), value: 600 },
                                    { text: i18n("Bold"),     value: 700 }
                                ]
                                Component.onCompleted: {
                                    for (var i = 0; i < model.length; ++i)
                                        if (model[i].value === page.cfg_headerInfoFontWeight) { currentIndex = i; break; }
                                }
                                onActivated: page.cfg_headerInfoFontWeight = model[currentIndex].value
                                ToolTip.text: i18n("SemiBold needs a font that has it. Where yours doesn't, the nearest weight it has is used — normally Bold.")
                            }
                            // a style for each layout with Weather Elements in its header
                            ConfigComboBox {
                                id: elementsStyleCombo
                                Kirigami.FormData.label: i18n("Forecast style:")
                                textRole: "text"
                                model: page.elementsStyles
                                Component.onCompleted: currentIndex = page.cfg_headerElementsStyle === 0 ? 1 : 0
                                onActivated: {
                                    // the graph's, never picked, goes by this one: it keeps what it has
                                    if (page.cfg_simpleHeaderElementsStyle < 0)
                                        page.cfg_simpleHeaderElementsStyle = page.cfg_headerElementsStyle;
                                    page.cfg_headerElementsStyle = model[currentIndex].value;
                                }
                                ToolTip.text: page.elementsStyleHelp
                            }
                            ConfigComboBox {
                                id: simpleElementsStyleCombo
                                Kirigami.FormData.label: i18n("Graph style:")
                                textRole: "text"
                                model: page.elementsStyles
                                Component.onCompleted: currentIndex = (page.cfg_simpleHeaderElementsStyle < 0
                                    ? page.cfg_headerElementsStyle : page.cfg_simpleHeaderElementsStyle) === 0 ? 1 : 0
                                onActivated: page.cfg_simpleHeaderElementsStyle = model[currentIndex].value
                                ToolTip.text: page.elementsStyleHelp
                            }
                            CheckBox {
                                id: readingColorCheck
                                Kirigami.FormData.label: i18n("Icon color:")
                                text: i18n("Use colored icons")
                                ToolTip.visible: hovered
                                ToolTip.text: i18n("Colors the icons of the Weather Elements in the header.")
                            }
                            CheckBox {
                                id: weatherColorsCheck
                                Kirigami.FormData.label: i18n("Font color:")
                                text: i18n("Use weather-specific color")
                                ToolTip.visible: hovered
                                ToolTip.text: i18n("Colors the values of the Weather Elements in the header — blue for precipitation, green to red for the UV index, and so on. Off, they follow your theme.")
                            }
                        }
                    }
                }
            }

            // ── Elements (the headers' and the hourly cards') ──
            Loader {
                id: elementsLoader
                property bool built: false
                readonly property bool shown: tabBar.currentIndex === 1
                active: shown || page._warmTab >= 1 || built
                asynchronous: !shown
                onLoaded: built = true
                sourceComponent: elementsTabComp
            }

            // ── Daily forecast (the card layout) ──
            Loader {
                id: dailyForecastLoader
                property bool built: false
                readonly property bool shown: tabBar.currentIndex === 2
                active: shown || page._warmTab >= 2 || built
                asynchronous: !shown
                onLoaded: built = true
                sourceComponent: dailyForecastTabComp
            }

            // ── Weather graph ──
            Loader {
                id: weatherGraphLoader
                property bool built: false
                readonly property bool shown: tabBar.currentIndex === 3
                active: shown || page._warmTab >= 3 || built
                asynchronous: !shown
                onLoaded: built = true
                sourceComponent: weatherGraphTabComp
            }

            // ── Detailed view ──
            Loader {
                id: detailedViewLoader
                property bool built: false
                readonly property bool shown: tabBar.currentIndex === 4
                active: shown || page._warmTab >= 4 || built
                asynchronous: !shown
                onLoaded: built = true
                sourceComponent: detailedViewTabComp
            }

            // ── Panel (compact view) ──
            Loader {
                id: panelLoader
                property bool built: false
                readonly property bool shown: tabBar.currentIndex === 5
                active: shown || page._warmTab >= 5 || built
                asynchronous: !shown
                onLoaded: built = true
                sourceComponent: panelTabComp
            }
        }
    }

    // ── Elements ──
    // What the two headers and the hourly cards show, line by line. The Detailed view's
    // and the panel's are on their own tabs, with the rest of what sets those out.
    Component {
        id: elementsTabComp
        ScrollView {
            id: elementsTab
            contentWidth: availableWidth
            ColumnLayout {
                width: elementsTab.availableWidth
                spacing: Kirigami.Units.gridUnit * 1.5
                ElementLinesEditor {
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.largeSpacing
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    title: i18n("Daily forecast header")
                    description: i18n("The readings beside the temperature at the top of the Forecast layout.")
                    help: page.headerElementsHelp
                    emptyText: page.headerElementsEmpty
                    lines: page.headerLines
                    options: page.detailMetricOptions
                    maxLines: ElementLines.MAX_LINES
                    onEdited: (lines) => page.cfg_headerElements = JSON.stringify(lines)
                }
                ElementLinesEditor {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    title: i18n("Hourly cards")
                    description: i18n("The readings under the temperature on each hourly card of the Forecast layout.")
                    help: i18n("Each row is one line on the cards, up to four. Add fallbacks to a row for the hours its first element has nothing to show, such as snowfall in an hour without snow.")
                    emptyText: i18n("The cards show no elements under the temperature.")
                    lines: page.hourlyLines
                    options: page.hourlyMetricOptions
                    maxLines: ElementLines.MAX_LINES
                    onEdited: (lines) => page.cfg_hourlyElements = JSON.stringify(lines)
                }
                ElementLinesEditor {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    Layout.bottomMargin: Kirigami.Units.largeSpacing
                    title: i18n("Weather graph header")
                    description: i18n("The readings beside the temperature at the top of the Graph layout.")
                    help: page.headerElementsHelp
                    emptyText: page.headerElementsEmpty
                    lines: page.simpleHeaderLines
                    options: page.detailMetricOptions
                    maxLines: ElementLines.MAX_LINES
                    onEdited: (lines) => page.cfg_simpleHeaderElements = JSON.stringify(lines)
                }
            }
        }
    }

    // ── Daily forecast (the card layout) ──
    Component {
        id: dailyForecastTabComp
        ScrollView {
            contentWidth: availableWidth
            RowLayout {
                Kirigami.FormLayout {
                    Layout.alignment: Qt.AlignTop
                    ConfigSpinBox {
                        id: cardScrollSpin
                        Kirigami.FormData.label: i18n("Cards per scroll:")
                        from: 1
                        to: 12
                        Binding on value { value: page.cfg_cardsPerScroll }
                        onValueModified: page.cfg_cardsPerScroll = value
                    }
                    ConfigSpinBox {
                        id: cardSlideSpin
                        Kirigami.FormData.label: i18n("Scroll animation:")
                        from: 0
                        to: 2000
                        stepSize: 50
                        Binding on value { value: page.cfg_cardSlideMs }
                        onValueModified: page.cfg_cardSlideMs = value
                        // the unit lives on the value, as with the graph's scroll animation
                        textFromValue: (value, locale) => i18n("%1 ms", value)
                        valueFromText: (text, locale) => parseInt(text.replace(/[^0-9]/g, "") || "0", 10)
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("How long the cards take to glide to their new place after one scroll notch, and the day tabs to bring in a day left out. More cards per scroll covers more ground, so it wants a longer glide to feel the same. 0 jumps straight there.")
                    }
                    ConfigSpinBox {
                        id: cardDealSpin
                        Kirigami.FormData.label: i18n("Card entrance duration:")
                        // Percentage of the original pace, so lower is faster and 0
                        // is no entrance at all — see dealPercent in FullView.qml.
                        from: 0
                        to: 150
                        stepSize: 10
                        Binding on value { value: page.cfg_cardDealDurationPercent }
                        onValueModified: page.cfg_cardDealDurationPercent = value
                        textFromValue: (value, locale) => i18n("%1%", value)
                        valueFromText: (text, locale) => parseInt(text.replace(/[^0-9]/g, "") || "0", 10)
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("How long the hourly cards take to fly in when a day opens, as a percentage of the original pace: lower is faster, 0 turns the animation off.")
                    }
                    ConfigSpinBox {
                        id: dailySpin
                        Kirigami.FormData.label: i18n("Daily tab icon size:")
                        from: 12
                        to: 64
                        stepSize: 2
                        Binding on value { value: page.cfg_dailyIconSize }
                        onValueModified: page.cfg_dailyIconSize = value
                    }
                    ConfigSpinBox {
                        id: hourlySpin
                        Kirigami.FormData.label: i18n("Hourly icon size:")
                        from: 16
                        to: 80
                        stepSize: 2
                        Binding on value { value: page.cfg_hourlyIconSize }
                        onValueModified: page.cfg_hourlyIconSize = value
                    }
                    ConfigSpinBox {
                        id: dailyNameSpin
                        Kirigami.FormData.label: i18n("Day name font:")
                        from: 8
                        to: 32
                        stepSize: 1
                        Binding on value { value: page.cfg_dailyNameFontSize }
                        onValueModified: page.cfg_dailyNameFontSize = value
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("The day name. The date under it follows at a slightly smaller size.")
                    }
                    ConfigSpinBox {
                        id: dailyTempSpin
                        Kirigami.FormData.label: i18n("Daily temperature font:")
                        from: 8
                        to: 32
                        stepSize: 1
                        Binding on value { value: page.cfg_dailyTempFontSize }
                        onValueModified: page.cfg_dailyTempFontSize = value
                    }
                    ConfigSpinBox {
                        id: hourSpin
                        Kirigami.FormData.label: i18n("Hour font:")
                        from: 7
                        to: 40
                        stepSize: 1
                        Binding on value { value: page.hourFontSize }
                        onValueModified: page.cfg_hourFontSize = value
                    }
                    ConfigSpinBox {
                        id: hourlyTempSpin
                        Kirigami.FormData.label: i18n("Hourly temperature font:")
                        from: 8
                        to: 40
                        stepSize: 1
                        Binding on value { value: page.cfg_hourlyTempFontSize }
                        onValueModified: page.cfg_hourlyTempFontSize = value
                    }
                    ConfigSpinBox {
                        id: forecastElementsSpin
                        Kirigami.FormData.label: i18n("Weather elements font:")
                        from: 7
                        to: 32
                        stepSize: 1
                        Binding on value { value: page.cfg_hourlyCardFontSize }
                        onValueModified: {
                            // the hour's, never picked, goes by this one: it keeps what it has
                            if (page.cfg_hourFontSize <= 0) page.cfg_hourFontSize = page.hourFontSize;
                            page.cfg_hourlyCardFontSize = value;
                        }
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("The hourly cards' readings and the daily tabs' precipitation and sunshine; their icons grow with it.")
                    }
                    CheckBox {
                        id: dayDateCheck
                        Kirigami.FormData.label: i18n("Daily tabs:")
                        text: i18n("Show the date under each day")
                        Binding on checked { value: page.cfg_showDayDate }
                        onToggled: page.cfg_showDayDate = checked
                    }
                    CheckBox {
                        id: dayPrecipCheck
                        text: i18n("Show daily precipitation")
                        Binding on checked { value: page.cfg_showDayPrecip }
                        onToggled: page.cfg_showDayPrecip = checked
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("Each day's precipitation total, under its high and low temperature.")
                    }
                    CheckBox {
                        id: daySunshineCheck
                        text: i18n("Show sunshine duration")
                        Binding on checked { value: page.cfg_showDaySunshine }
                        onToggled: page.cfg_showDaySunshine = checked
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("How long the sun shines each day, under its high and low temperature.")
                    }
                    CheckBox {
                        id: hourlyFirstCheck
                        Kirigami.FormData.label: i18n("Hourly cards:")
                        text: i18n("Show above the daily tabs")
                        Binding on checked { value: page.cfg_hourlyCardsFirst }
                        onToggled: page.cfg_hourlyCardsFirst = checked
                    }
                    CheckBox {
                        id: hourlyPrecipGradientCheck
                        text: i18n("Show precipitation gradient")
                        Binding on checked { value: page.cfg_hourlyPrecipGradient }
                        onToggled: page.cfg_hourlyPrecipGradient = checked
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("Tints a card blue from its lower left corner where rain is likely, and white from its upper right where snow is: the likelier, the stronger.")
                    }
                    // how the daily tabs and the hourly cards both draw their readings
                    CheckBox {
                        id: dailyHiLoColorCheck
                        Kirigami.FormData.label: i18n("Weather elements style:")
                        text: i18n("Use colored H/L")
                        Binding on checked { value: page.cfg_dailyHiLoColored }
                        onToggled: page.cfg_dailyHiLoColored = checked
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("The daily tabs' high temperature in orange, the low in blue. Off, they follow your theme.")
                    }
                    CheckBox {
                        id: hourlyIconColorCheck
                        text: i18n("Use colored icons")
                        Binding on checked { value: page.cfg_hourlyIconsColored }
                        onToggled: page.cfg_hourlyIconsColored = checked
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("Colors the icons before the hourly cards' readings and the daily tabs' precipitation and sunshine.")
                    }
                    CheckBox {
                        id: hourlyValueColorCheck
                        text: i18n("Use weather-specific color")
                        Binding on checked { value: page.cfg_hourlyValuesColored }
                        onToggled: page.cfg_hourlyValuesColored = checked
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("Colors the hourly cards' readings and the daily tabs' precipitation and sunshine — blue for precipitation, green to red for the UV index, and so on. Off, they follow your theme.")
                    }
                    ConfigComboBox {
                        id: forecastWeightCombo
                        Kirigami.FormData.label: i18n("Font style:")
                        textRole: "text"
                        // the value is the font weight itself
                        model: [
                            { text: i18n("Regular"),  value: 400 },
                            { text: i18n("SemiBold"), value: 600 },
                            { text: i18n("Bold"),     value: 700 }
                        ]
                        Component.onCompleted: {
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === page.cfg_forecastElementsFontWeight) { currentIndex = i; break; }
                        }
                        onActivated: page.cfg_forecastElementsFontWeight = model[currentIndex].value
                        ToolTip.text: i18n("The hourly cards' readings and the daily tabs' precipitation and sunshine.") + "\n"
                            + i18n("SemiBold needs a font that has it. Where yours doesn't, the nearest weight it has is used — normally Bold.")
                    }
                }
            }
        }
    }

    // ── Weather graph ──
    Component {
        id: weatherGraphTabComp
        ScrollView {
            contentWidth: availableWidth
            RowLayout {
                Kirigami.FormLayout {
                    Layout.alignment: Qt.AlignTop
                    // No "forecast days" here any more: the graph is fixed at today
                    // + 2 days, the span both providers can draw as a real curve.
                    // The card layout's own day count lives in its tab.
                    // One step per zoom level: the two views show a very different
                    // number of hours, so a single shared value would feel wrong in
                    // one of them.
                    // The steps move in whole label intervals (every hour is labelled at
                    // 12 hours, every 2nd at 24, every 4th at 48). A step that doesn't
                    // divide that way lands the window on the other parity, so every
                    // temperature label on screen changes at once: measured at 25 of 25
                    // labels for an odd step in the 24-hour view, against none for an even
                    // one. Typed-in values are still accepted; the arrows just keep to the
                    // steps that stay smooth.
                    ConfigSpinBox {
                        id: graphScrollDetailSpin
                        Kirigami.FormData.label: i18n("Scroll step, 12-hour view (hours):")
                        from: 1
                        to: 12
                        Binding on value { value: page.cfg_graphScrollHoursDetail }
                        onValueModified: page.cfg_graphScrollHoursDetail = value
                    }
                    ConfigSpinBox {
                        id: graphScrollDaySpin
                        Kirigami.FormData.label: i18n("Scroll step, 24-hour view (hours):")
                        from: 2
                        to: 24
                        stepSize: 2
                        Binding on value { value: page.cfg_graphScrollHoursDay }
                        onValueModified: page.cfg_graphScrollHoursDay = value
                    }
                    ConfigSpinBox {
                        id: graphScrollWideSpin
                        Kirigami.FormData.label: i18n("Scroll step, 48-hour view (hours):")
                        from: 4
                        to: 48
                        stepSize: 4
                        Binding on value { value: page.cfg_graphScrollHoursWide }
                        onValueModified: page.cfg_graphScrollHoursWide = value
                    }
                    // Kept as a block of their own below the steps rather than paired
                    // with each one: the three steps are read against each other, and so
                    // are the three durations.
                    ConfigSpinBox {
                        id: graphSlideDetailSpin
                        Kirigami.FormData.label: i18n("Scroll animation, 12-hour view:")
                        from: 0
                        to: 2000
                        stepSize: 50
                        Binding on value { value: page.cfg_graphSlideMsDetail }
                        onValueModified: page.cfg_graphSlideMsDetail = value
                        // the unit lives on the value, which keeps the label column
                        // narrow enough for a small config window
                        textFromValue: (value, locale) => i18n("%1 ms", value)
                        valueFromText: (text, locale) => parseInt(text.replace(/[^0-9]/g, "") || "0", 10)
                        ToolTip.visible: hovered
                        ToolTip.text: page.slideTip
                    }
                    ConfigSpinBox {
                        id: graphSlideDaySpin
                        Kirigami.FormData.label: i18n("Scroll animation, 24-hour view:")
                        from: 0
                        to: 2000
                        stepSize: 50
                        Binding on value { value: page.cfg_graphSlideMsDay }
                        onValueModified: page.cfg_graphSlideMsDay = value
                        // the unit lives on the value, which keeps the label column
                        // narrow enough for a small config window
                        textFromValue: (value, locale) => i18n("%1 ms", value)
                        valueFromText: (text, locale) => parseInt(text.replace(/[^0-9]/g, "") || "0", 10)
                        ToolTip.visible: hovered
                        ToolTip.text: page.slideTip
                    }
                    ConfigSpinBox {
                        id: graphSlideWideSpin
                        Kirigami.FormData.label: i18n("Scroll animation, 48-hour view:")
                        from: 0
                        to: 2000
                        stepSize: 50
                        Binding on value { value: page.cfg_graphSlideMsWide }
                        onValueModified: page.cfg_graphSlideMsWide = value
                        // the unit lives on the value, which keeps the label column
                        // narrow enough for a small config window
                        textFromValue: (value, locale) => i18n("%1 ms", value)
                        valueFromText: (text, locale) => parseInt(text.replace(/[^0-9]/g, "") || "0", 10)
                        ToolTip.visible: hovered
                        ToolTip.text: page.slideTip
                    }
                    ConfigSpinBox {
                        id: graphEntranceSpin
                        Kirigami.FormData.label: i18n("Graph entrance duration:")
                        from: 0
                        to: 150
                        stepSize: 10
                        Binding on value { value: page.cfg_graphEntrancePercent }
                        onValueModified: page.cfg_graphEntrancePercent = value
                        textFromValue: (value, locale) => i18n("%1%", value)
                        valueFromText: (text, locale) => parseInt(text.replace(/[^0-9]/g, "") || "0", 10)
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("How long the graph curves take to rise into shape when the view opens, as a percentage of the original pace: lower is faster, 0 turns the animation off.")
                    }
                    ConfigSpinBox {
                        id: simpleIconSpin
                        Kirigami.FormData.label: i18n("Hourly icon size:")
                        from: 12
                        to: 64
                        stepSize: 2
                        Binding on value { value: page.cfg_simpleHourlyIconSize }
                        onValueModified: page.cfg_simpleHourlyIconSize = value
                    }
                    ConfigSpinBox {
                        id: simpleHourSpin
                        Kirigami.FormData.label: i18n("Hour font:")
                        from: 7
                        to: 32
                        stepSize: 1
                        Binding on value { value: page.cfg_simpleHourFontSize }
                        onValueModified: page.cfg_simpleHourFontSize = value
                    }
                    ConfigSpinBox {
                        id: simpleGraphTempSpin
                        Kirigami.FormData.label: i18n("Graph temperature font:")
                        from: 8
                        to: 40
                        stepSize: 1
                        Binding on value { value: page.cfg_simpleGraphTempFontSize }
                        onValueModified: page.cfg_simpleGraphTempFontSize = value
                    }
                    ConfigSpinBox {
                        id: simpleDayMarkerSpin
                        Kirigami.FormData.label: i18n("Day markers font:")
                        from: 8
                        to: 32
                        stepSize: 1
                        Binding on value { value: page.cfg_simpleDayMarkerFontSize }
                        onValueModified: page.cfg_simpleDayMarkerFontSize = value
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("The date at each new day on the graph, and the sunrise and sunset times with their icons.")
                    }
                    ConfigSpinBox {
                        id: simplePrecipSpin
                        Kirigami.FormData.label: i18n("Precipitation font:")
                        from: 7
                        to: 32
                        stepSize: 1
                        Binding on value { value: page.cfg_simplePrecipFontSize }
                        onValueModified: page.cfg_simplePrecipFontSize = value
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("The graph's precipitation labels: the chance, and over it the amount, a step smaller, or the snowfall.")
                    }
                    ConfigComboBox {
                        id: graphColorCombo
                        Kirigami.FormData.label: i18n("Graph color:")
                        textRole: "text"
                        // the VALUE is graphColorMode, not the index, so the list can
                        // be reordered without renumbering anyone's saved setting
                        model: [
                            { text: i18n("Temperature curve & precipitation"), value: 4 },
                            { text: i18n("Temperature & precipitation"),       value: 0 },
                            { text: i18n("Temperature only"),                  value: 1 },
                            { text: i18n("Precipitation only"),                value: 2 },
                            { text: i18n("None"),                              value: 3 }
                        ]
                        Component.onCompleted: {
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === page.cfg_graphColorMode) { currentIndex = i; break; }
                        }
                        onActivated: page.cfg_graphColorMode = model[currentIndex].value
                    }
                    ConfigSpinBox {
                        id: precipBandSpin
                        Kirigami.FormData.label: i18n("Precipitation gradient:")
                        from: 0
                        to: 90
                        stepSize: 5
                        Binding on value { value: page.cfg_precipBandOpacity }
                        onValueModified: page.cfg_precipBandOpacity = value
                        // the unit lives on the value, as with the card entrance
                        textFromValue: (value, locale) => i18n("%1%", value)
                        valueFromText: (text, locale) => parseInt(text.replace(/[^0-9]/g, "") || "0", 10)
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("How dense the shaded band under the precipitation curve is. It fades toward the floor either way; 0 leaves the curve as a bare line.")
                    }
                    ConfigComboBox {
                        id: precipLabelCombo
                        Kirigami.FormData.label: i18n("Precipitation labels:")
                        textRole: "text"
                        // value is a bit pair, not the index: 1 = the chance, 2 = the amount
                        model: [
                            { text: i18n("Chance and amount"), value: 3 },
                            { text: i18n("Amount"),            value: 2 },
                            { text: i18n("Chance"),            value: 1 },
                            { text: i18n("Hide"),              value: 0 }
                        ]
                        Component.onCompleted: {
                            for (var i = 0; i < model.length; ++i)
                                if (model[i].value === page.cfg_precipLabelMode) { currentIndex = i; break; }
                        }
                        onActivated: page.cfg_precipLabelMode = model[currentIndex].value
                    }
                    CheckBox {
                        id: dayMarkerDateCheck
                        Kirigami.FormData.label: i18n("Day markers:")
                        text: i18n("Show the date under the weekday")
                        Binding on checked { value: page.cfg_showDayMarkerDate }
                        onToggled: page.cfg_showDayMarkerDate = checked
                    }
                    CheckBox {
                        id: dayMarkerColorCheck
                        text: i18n("Use colored day markers")
                        Binding on checked { value: page.cfg_dayMarkerIconColored }
                        onToggled: page.cfg_dayMarkerIconColored = checked
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("Colors the graph's day markers and its sunrise and sunset icons, times and glow.")
                    }
                }
            }
        }
    }

    // ── Detailed view ──
    // Its forecast days and font, beside them the elements to add, and under
    // both the Detailed view Elements: what it shows, in order — two to the
    // first row, three to every row after it.
    Component {
        id: detailedViewTabComp
        ScrollView {
            id: detailedTab
            contentWidth: availableWidth
            ColumnLayout {
                width: detailedTab.availableWidth
                spacing: Kirigami.Units.largeSpacing

                // the form at the left, the list at the right, ending level with
                // the rows under them; or the list under the form, as wide as the rows,
                // in a window too narrow for both, which cut it and the rows off
                GridLayout {
                    id: detailedTop
                    readonly property bool sideBySide: detailedForm.implicitWidth + columnSpacing * 2 + detailedAddList.implicitWidth
                                                       + Layout.rightMargin <= detailedTab.availableWidth
                    Layout.fillWidth: true
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    columns: sideBySide ? 3 : 1
                    columnSpacing: Kirigami.Units.gridUnit
                    rowSpacing: Kirigami.Units.largeSpacing
                    Kirigami.FormLayout {
                        id: detailedForm
                        Layout.alignment: Qt.AlignTop
                        Layout.fillWidth: false
                        // this view's own, or Common's; only the colored icons have packs
                        ConfigComboBox {
                            id: detailedPackCombo
                            Kirigami.FormData.label: i18n("Element icon pack:")
                            enabled: page.cfg_detailedIconsColored
                            textRole: "text"
                            // each option stores its pack id (main.qml detailedIconPack)
                            model: [
                                { text: i18n("Same as in Common"), id: "common"         },
                                { text: i18n("Meteocons (flat)"),  id: "meteocons-flat" },
                                { text: i18n("Meteocons (line)"),  id: "meteocons-line" },
                                { text: i18n("Custom folder…"),    id: "custom"         }
                            ]
                            Component.onCompleted: {
                                for (var i = 0; i < model.length; ++i)
                                    if (model[i].id === page.cfg_detailedIconPack) { currentIndex = i; break; }
                            }
                            onActivated: page.cfg_detailedIconPack = model[currentIndex].id
                            ToolTip.text: i18n("The elements' colored icons in this view: the Element icon pack picked in Common, or another one.")
                        }
                        RowLayout {
                            Kirigami.FormData.label: i18n("Custom folder:")
                            visible: page.cfg_detailedIconPack === "custom"
                            enabled: page.cfg_detailedIconsColored
                            Button {
                                text: i18n("Choose…")
                                icon.name: "folder-open"
                                onClicked: detailedFolderDialog.open()
                                ToolTip.visible: hovered
                                ToolTip.text: i18n("Folder with SVGs named like the bundled set (thermometer.svg, humidity.svg, wind.svg, …); an icon missing from it shows Meteocons' flat one.")
                            }
                            Label {
                                Layout.fillWidth: true
                                // as the icon packs' in Common: a long path can't widen the form
                                Layout.preferredWidth: Kirigami.Units.gridUnit * 8
                                elide: Text.ElideMiddle
                                opacity: 0.7
                                textFormat: Text.PlainText   // a path, never markup
                                text: page.cfg_detailedIconDir
                                      ? page.cfg_detailedIconDir.replace(/^file:\/\//, "")
                                      : i18n("(none selected)")
                            }
                        }
                        ConfigSpinBox {
                            id: detailedFontSpin
                            Kirigami.FormData.label: i18n("Element font:")
                            from: 8
                            to: 32
                            stepSize: 1
                            Binding on value { value: page.cfg_detailedViewFontSize }
                            onValueModified: page.cfg_detailedViewFontSize = value
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("The elements' names and values; their icons grow with it.")
                        }
                        ConfigComboBox {
                            id: detailedWeightCombo
                            Kirigami.FormData.label: i18n("Element font style:")
                            textRole: "text"
                            // the values' weight; the value is the font weight itself
                            model: [
                                { text: i18n("Regular"),  value: 400 },
                                { text: i18n("SemiBold"), value: 600 },
                                { text: i18n("Bold"),     value: 700 }
                            ]
                            Component.onCompleted: {
                                for (var i = 0; i < model.length; ++i)
                                    if (model[i].value === page.cfg_detailedViewFontWeight) { currentIndex = i; break; }
                            }
                            onActivated: page.cfg_detailedViewFontWeight = model[currentIndex].value
                        }
                        CheckBox {
                            id: detailedIconColorCheck
                            Kirigami.FormData.label: i18n("Element icon color:")
                            text: i18n("Use colored icons")
                            Binding on checked { value: page.cfg_detailedIconsColored }
                            onToggled: page.cfg_detailedIconsColored = checked
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("Colors the elements' icons, and the sun on its arc.")
                        }
                        CheckBox {
                            id: detailedValueColorCheck
                            Kirigami.FormData.label: i18n("Element font color:")
                            text: i18n("Use weather-specific color")
                            Binding on checked { value: page.cfg_detailedValuesColored }
                            onToggled: page.cfg_detailedValuesColored = checked
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("Colors the elements' values — blue for precipitation, green to red for the UV index, and so on. Off, they follow your theme.")
                        }
                        ConfigSpinBox {
                            id: detailedEntranceSpin
                            Kirigami.FormData.label: i18n("Element entrance duration:")
                            // a percentage of the original pace, as the cards' entrance
                            // (see entrancePace in DetailedView.qml)
                            from: 0
                            to: 150
                            stepSize: 10
                            Binding on value { value: page.cfg_detailedEntrancePercent }
                            onValueModified: page.cfg_detailedEntrancePercent = value
                            textFromValue: (value, locale) => i18n("%1%", value)
                            valueFromText: (text, locale) => parseInt(text.replace(/[^0-9]/g, "") || "0", 10)
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("How long the elements take to come in when the view opens, as a percentage of the original pace: lower is faster, 0 turns the animation off.")
                        }
                    }
                    Item {
                        visible: detailedTop.sideBySide
                        Layout.fillWidth: true
                    }
                    // the elements not in the view, to add from
                    ElementAddList {
                        id: detailedAddList
                        Layout.alignment: Qt.AlignTop
                        Layout.fillWidth: !detailedTop.sideBySide
                        Layout.leftMargin: detailedTop.sideBySide ? 0 : Kirigami.Units.largeSpacing
                        elements: detailedEdit
                        buttonText: i18n("Add to view")
                        emptyText: i18n("Every element is in the view.")
                    }
                }

                // the section title as the Location page has it
                Kirigami.FormLayout {
                    Layout.fillWidth: true
                    Kirigami.Separator {
                        Kirigami.FormData.label: i18n("Detailed view Elements")
                        Kirigami.FormData.isSection: true
                    }
                    Item {
                        implicitWidth: Kirigami.Units.gridUnit * 11
                        implicitHeight: 0
                    }
                }
                Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    wrapMode: Text.WordWrap
                    text: i18n("The view shows its elements in this order, three to a row.")
                    opacity: 0.7
                }
                ElementRows {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    elements: detailedEdit
                    nameOf: page.detailedElementName
                    hideText: i18n("Hide in the view")
                    showText: i18n("Show in the view")
                }
            }
        }
    }

    // ── Panel (compact view) ──
    // The sizes and fonts, beside them the elements to add, and under both the
    // Panel Elements: what the panel shows, in order.
    Component {
        id: panelTabComp
        ScrollView {
            id: panelTab
            contentWidth: availableWidth
            ColumnLayout {
                width: panelTab.availableWidth
                spacing: Kirigami.Units.largeSpacing

                // the form at the left, the list at the right, ending level with
                // the rows under them; or the list under the form, as wide as the rows,
                // in a window too narrow for both, which cut it and the rows off
                GridLayout {
                    id: panelTop
                    readonly property bool sideBySide: panelForm.implicitWidth + columnSpacing * 2 + panelAddList.implicitWidth
                                                       + Layout.rightMargin <= panelTab.availableWidth
                    Layout.fillWidth: true
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    columns: sideBySide ? 3 : 1
                    columnSpacing: Kirigami.Units.gridUnit
                    rowSpacing: Kirigami.Units.largeSpacing
                    Kirigami.FormLayout {
                        id: panelForm
                        Layout.alignment: Qt.AlignTop
                        Layout.fillWidth: false
                        CheckBox {
                            id: panelColorCheck
                            Kirigami.FormData.label: i18n("Icon color:")
                            text: i18n("Use colored icons")
                            enabled: page.panelShowsIcon || page.panelShowsReading || page.tooltipShowsReadings
                            Binding on checked { value: page.cfg_panelColorIcon }
                            onToggled: page.cfg_panelColorIcon = checked
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("Colors the weather icon and the icons before the readings, and the readings' icons in the Extended hover tooltip. The panel's weather icon is the Weather icon pack's, or the Element icon pack's when the Weather icon pack is monochrome.")
                        }
                        CheckBox {
                            id: panelTextColorCheck
                            Kirigami.FormData.label: i18n("Font color:")
                            text: i18n("Use weather-specific color")
                            enabled: page.panelShowsTemp || page.panelShowsReading || page.tooltipShowsReadings
                            Binding on checked { value: page.cfg_panelColorText }
                            onToggled: page.cfg_panelColorText = checked
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("Colors the temperature and reading values on the panel, and the readings in the Extended hover tooltip — cold to hot for temperature, blue for precipitation, green to red for the UV index, and so on. Off, they follow your theme.")
                        }
                        ConfigSpinBox {
                            id: panelIconSpin
                            Kirigami.FormData.label: i18n("Weather icon size:")
                            enabled: page.panelShowsIcon
                            from: 50
                            to: 200
                            stepSize: 5
                            Binding on value { value: page.cfg_panelIconPercent }
                            onValueModified: page.cfg_panelIconPercent = value
                            textFromValue: (value, locale) => i18n("%1%", value)
                            valueFromText: (text, locale) => parseInt(text.replace(/[^0-9]/g, "") || "0", 10)
                            ToolTip.visible: hovered
                            ToolTip.text: page.panelSizeTip
                        }
                        ConfigSpinBox {
                            id: panelFontSpin
                            Kirigami.FormData.label: i18n("Temperature font:")
                            enabled: page.panelShowsTemp
                            from: 20
                            to: 90
                            stepSize: 2
                            Binding on value { value: page.cfg_panelFontPercent }
                            onValueModified: page.cfg_panelFontPercent = value
                            textFromValue: (value, locale) => i18n("%1%", value)
                            valueFromText: (text, locale) => parseInt(text.replace(/[^0-9]/g, "") || "0", 10)
                            ToolTip.visible: hovered
                            ToolTip.text: page.panelSizeTip
                        }
                        ConfigComboBox {
                            id: panelTempWeightCombo
                            Kirigami.FormData.label: i18n("Temperature font style:")
                            enabled: page.panelShowsTemp
                            textRole: "text"
                            // the value is the font weight itself
                            model: [
                                { text: i18n("Regular"),  value: 400 },
                                { text: i18n("SemiBold"), value: 600 },
                                { text: i18n("Bold"),     value: 700 }
                            ]
                            Component.onCompleted: {
                                for (var i = 0; i < model.length; ++i)
                                    if (model[i].value === page.cfg_panelTempFontWeight) { currentIndex = i; break; }
                            }
                            onActivated: page.cfg_panelTempFontWeight = model[currentIndex].value
                        }
                        ConfigSpinBox {
                            id: panelSecondarySpin
                            Kirigami.FormData.label: i18n("Secondary font:")
                            enabled: page.panelShowsSecondary
                            from: 15
                            to: 70
                            stepSize: 2
                            Binding on value { value: page.cfg_panelSecondLinePercent }
                            onValueModified: page.cfg_panelSecondLinePercent = value
                            textFromValue: (value, locale) => i18n("%1%", value)
                            valueFromText: (text, locale) => parseInt(text.replace(/[^0-9]/g, "") || "0", 10)
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("Everything on the panel but the weather icon and the temperature: the location, the condition and the readings. A percentage of the panel's thickness.")
                        }
                        ConfigComboBox {
                            id: panelSecondLineWeightCombo
                            Kirigami.FormData.label: i18n("Secondary font style:")
                            enabled: page.panelShowsSecondary
                            textRole: "text"
                            // the value is the font weight itself
                            model: [
                                { text: i18n("Regular"),  value: 400 },
                                { text: i18n("SemiBold"), value: 600 },
                                { text: i18n("Bold"),     value: 700 }
                            ]
                            Component.onCompleted: {
                                for (var i = 0; i < model.length; ++i)
                                    if (model[i].value === page.cfg_panelSecondLineFontWeight) { currentIndex = i; break; }
                            }
                            onActivated: page.cfg_panelSecondLineFontWeight = model[currentIndex].value
                        }
                        ConfigSpinBox {
                            id: panelSpacingSpin
                            Kirigami.FormData.label: i18n("Element spacing:")
                            enabled: page.panelShowsSeveral
                            from: -10
                            to: 40
                            stepSize: 1
                            Binding on value { value: page.cfg_panelElementSpacing }
                            onValueModified: page.cfg_panelElementSpacing = value
                            textFromValue: (value, locale) => i18n("%1 px", value)
                            valueFromText: (text, locale) => parseInt(text.replace(/[^0-9-]/g, "") || "0", 10)
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("Pixels added to the space between the elements, on both sides of a separator, and between a vertical panel's lines. 0 keeps the panel's own spacing, which grows with its thickness; below 0 brings the elements closer.")
                        }
                        // the kind of separator, and beside it the mark itself: the
                        // bullet's shown, a custom one typed in
                        RowLayout {
                            Kirigami.FormData.label: i18n("Element separator:")
                            enabled: page.panelShowsSeveral
                            ConfigComboBox {
                                id: panelSeparatorCombo
                                textRole: "text"
                                // the value is what main.xml stores
                                model: [
                                    { text: i18n("None"),    value: 0 },
                                    { text: i18n("Bullet"),  value: 1 },
                                    { text: i18n("Custom…"), value: 2 }
                                ]
                                Component.onCompleted: currentIndex = Math.max(0, Math.min(2, page.cfg_panelElementSeparator))
                                onActivated: page.cfg_panelElementSeparator = model[currentIndex].value
                            }
                            TextField {
                                id: panelSeparatorField
                                readonly property bool custom: page.cfg_panelElementSeparator === 2
                                Layout.preferredWidth: Kirigami.Units.gridUnit * 2.5
                                horizontalAlignment: TextInput.AlignHCenter
                                enabled: custom
                                text: custom ? page.cfg_panelElementSeparatorText
                                             : page.cfg_panelElementSeparator === 1 ? "•" : ""
                                // one character, an emoji too: a new one typed replaces the
                                // one there
                                onTextEdited: {
                                    page.cfg_panelElementSeparatorText = page.lastCharacter(text.trim());
                                    text = Qt.binding(function () {
                                        return custom ? page.cfg_panelElementSeparatorText
                                                      : page.cfg_panelElementSeparator === 1 ? "•" : "";
                                    });
                                }
                                ToolTip.visible: hovered && custom
                                ToolTip.text: i18n("Your own separator: a single character.")
                            }
                        }
                        ConfigComboBox {
                            id: panelTooltipCombo
                            Kirigami.FormData.label: i18n("Hover tooltip:")
                            textRole: "text"
                            // the value is what main.xml stores (0 Off, 1 Compact, 2 Extended)
                            model: [
                                { text: i18nc("@item:inlistbox hover tooltip mode", "Off"),      value: 0 },
                                { text: i18nc("@item:inlistbox hover tooltip mode", "Compact"),  value: 1 },
                                { text: i18nc("@item:inlistbox hover tooltip mode", "Extended"), value: 2 }
                            ]
                            function sync() { currentIndex = Math.max(0, Math.min(2, page.cfg_panelTooltipMode)); }
                            Component.onCompleted: sync()
                            Connections {
                                target: page
                                function onCfg_panelTooltipModeChanged() { panelTooltipCombo.sync(); }
                            }
                            onActivated: page.cfg_panelTooltipMode = model[currentIndex].value
                            ToolTip.text: i18n("What shows when hovering the widget on the panel or in the System Tray: nothing, a short city and condition line, or an extended summary with key readings and alerts.")
                        }
                    }

                    Item {
                        visible: panelTop.sideBySide
                        Layout.fillWidth: true
                    }
                    // the elements not on the panel, to add from
                    ElementAddList {
                        id: panelAddList
                        Layout.alignment: Qt.AlignTop
                        Layout.fillWidth: !panelTop.sideBySide
                        Layout.leftMargin: panelTop.sideBySide ? 0 : Kirigami.Units.largeSpacing
                        elements: panelEdit
                        buttonText: i18n("Add to panel")
                        emptyText: i18n("Every element is on the panel.")
                    }
                }

                // the section title as the Location page has it: the line under it
                // about a form's width
                Kirigami.FormLayout {
                    Layout.fillWidth: true
                    Kirigami.Separator {
                        Kirigami.FormData.label: i18n("Panel Elements")
                        Kirigami.FormData.isSection: true
                    }
                    Item {
                        implicitWidth: Kirigami.Units.gridUnit * 11
                        implicitHeight: 0
                    }
                }

                ElementRows {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    elements: panelEdit
                    nameOf: page.panelElementName
                    hideText: i18n("Hide on the panel")
                    showText: i18n("Show on the panel")
                    emptyText: i18n("With no element shown, the panel shows the weather icon.")
                }
            }
        }
    }
}
