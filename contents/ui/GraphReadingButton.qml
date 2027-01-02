/*
 * What the Weather graph's curve shows: a button with the reading's icon, before the
 * range buttons (GraphPills). A click opens the list — the temperature, feels like, the
 * wind with its gusts, the pressure, the UV index — and the mouse wheel over it steps
 * along it. A reading the forecast doesn't have is greyed out in the list. Under them, two
 * checkboxes for what is drawn with any of them: the other forecast as a faint line behind
 * the curve (greyed out with no alternative forecast chosen in the settings), and the
 * precipitation. The multi-day overview is always of the high and low temperatures, so
 * another reading picked there opens the hours.
 * As high as the pills beside it, with their plate.
 * Copyright 2027  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import org.kde.kirigami as Kirigami
import "wheel.js" as Wheel

AbstractButton {
    id: btn
    property var weatherRoot: null
    property int fontPx: Kirigami.Theme.defaultFont.pixelSize + 2   // the pills beside it
    readonly property string reading: weatherRoot ? weatherRoot.graphReadingOnScreen : "temp"

    padding: 0
    hoverEnabled: true
    implicitWidth: row.implicitWidth + Math.round(Kirigami.Units.gridUnit * 0.7)
    implicitHeight: Math.max(Math.round(Kirigami.Units.gridUnit * 1.7), Math.round(fontPx * 1.9))

    background: Rectangle {
        radius: height / 2
        color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b,
                       btn.pressed ? 0.16 : ((btn.hovered || menu.visible) ? 0.08 : 0))
        Behavior on color { ColorAnimation { duration: 150 } }
    }
    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing
            ElementIcon {
                anchors.verticalCenter: parent.verticalCenter
                elementId: btn.reading === "feels" ? "feelsLike" : btn.reading
                implicitWidth: Math.round(btn.fontPx * 1.3)
            }
            Kirigami.Icon {
                anchors.verticalCenter: parent.verticalCenter
                source: "arrow-down"
                isMask: true
                color: Kirigami.Theme.textColor
                opacity: (btn.hovered || menu.visible) ? 0.85 : 0.45
                roundToIconSize: false
                width: Math.round(btn.fontPx * 0.8)
                height: width
                Behavior on opacity { NumberAnimation { duration: 150 } }
            }
        }
    }

    ButtonGroup {
        id: readingGroup
        exclusive: true
    }
    Menu {
        id: menu
        y: btn.height + 4
        margins: Kirigami.Units.smallSpacing
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        Instantiator {
            model: btn.weatherRoot ? btn.weatherRoot.graphReadings : []
            delegate: MenuItem {
                id: item
                required property string modelData
                text: btn.weatherRoot.graphReadingName(modelData)
                enabled: btn.weatherRoot.graphReadingsKnown.indexOf(modelData) >= 0
                checkable: true
                autoExclusive: true
                ButtonGroup.group: readingGroup
                onTriggered: btn.weatherRoot.setGraphReading(modelData)
                Binding {
                    target: item
                    property: "checked"
                    value: btn.reading === item.modelData
                }
            }
            onObjectAdded: (index, object) => menu.insertItem(index, object)
            onObjectRemoved: (index, object) => menu.removeItem(object)
        }
        // (the readings are inserted before these)
        MenuSeparator {}
        MenuItem {
            id: secondItem
            readonly property var other: btn.weatherRoot ? btn.weatherRoot.otherSource : null
            text: other ? i18nc("@option:check draw a second forecast in the Weather graph; %1 is whose, e.g. MET Norway", "Second forecast (%1)", other.name)
                        : i18nc("@option:check greyed out: no alternative forecast is chosen in the settings", "Second forecast (none chosen)")
            enabled: other !== null
            checkable: true
            onTriggered: btn.weatherRoot.setGraphSecondSource(checked)
            Binding {
                target: secondItem
                property: "checked"
                value: secondItem.other !== null && btn.weatherRoot.graphSecondSource
            }
        }
        MenuItem {
            id: precipItem
            text: i18n("Precipitation")
            checkable: true
            onTriggered: btn.weatherRoot.setGraphPrecipitation(checked)
            Binding {
                target: precipItem
                property: "checked"
                value: !btn.weatherRoot || btn.weatherRoot.graphPrecipitation
            }
        }
    }
    onClicked: menu.visible ? menu.close() : menu.open()
    onVisibleChanged: if (!visible && menu.visible) menu.close()
    Connections {
        target: btn.weatherRoot
        function onExpandedChanged() { if (!btn.weatherRoot.expanded && menu.visible) menu.close(); }
    }

    WheelHandler {
        id: readingWheel
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real acc: 0
        onWheel: (wheel) => {
            wheel.accepted = true;
            var d = Wheel.step(readingWheel, wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x);
            if (d !== 0 && btn.weatherRoot) btn.weatherRoot.stepGraphReading(d, false);
        }
    }

    readonly property string shows: !weatherRoot ? ""
        : i18nc("@info:tooltip the reading the Weather graph's curve shows", "Graph shows: %1", weatherRoot.graphReadingName(reading))
    readonly property string tipText: weatherRoot ? weatherRoot.keyedTip(shows, "G") : ""
    Accessible.role: Accessible.ButtonMenu
    Accessible.name: shows
    Accessible.onPressAction: clicked()
    ToolTip.text: tipText
    ToolTip.visible: hovered && !menu.visible && tipText !== ""
    ToolTip.delay: Kirigami.Units.toolTipDelay
}
