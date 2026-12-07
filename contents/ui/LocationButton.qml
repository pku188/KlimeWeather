/*
 * The location name in the popup header. When 2+ locations are saved (or a saved
 * location differs from the current one), clicking opens a quick switcher menu with
 * a "Manage locations…" item; otherwise it opens the widget's settings on the Location
 * page directly. Hover and press show a rounded plate that reaches a little past the
 * text, so the text itself stays exactly where the header puts it.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

AbstractButton {
    id: btn
    property var root: null   // weatherRoot reference
    property int fontSize: 26

    readonly property var savedLocations: root ? root.savedLocations : []
    readonly property bool hasMenu: savedLocations.length >= 2
        || (savedLocations.length === 1 && !!root && !root.isCurrentLocation(savedLocations[0]))

    // Where the capital letters start, and their vertical middle, from the button's top.
    // The header uses the middle to put the name level with the toolbar buttons at any
    // font size.
    readonly property real capTop: row.y + label.y + label.baselineOffset + capMetrics.tightBoundingRect.y
    readonly property real capCenter: capTop + capMetrics.tightBoundingRect.height / 2

    padding: 0
    hoverEnabled: true
    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight

    background: Item {
        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: -Kirigami.Units.smallSpacing * 2
            anchors.rightMargin: -Kirigami.Units.smallSpacing * 2
            radius: 8   // as the card layout's day tabs
            color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b,
                           btn.pressed ? 0.16 : ((btn.hovered || locationMenu.visible) ? 0.08 : 0))
            Behavior on color { ColorAnimation { duration: 150 } }
        }
    }
    contentItem: Item {
        RowLayout {
            id: row
            anchors.fill: parent
            spacing: Kirigami.Units.smallSpacing
            Kirigami.Icon {
                source: "mark-location"
                roundToIconSize: false   // render at the exact size, not snapped to 16/22/32
                // scale the pin with the font so they stay balanced
                Layout.preferredWidth:  Math.round(btn.fontSize * 1.17)
                Layout.preferredHeight: Math.round(btn.fontSize * 1.17)
            }
            Label {
                id: label
                // gives way first in a popup too narrow for the header
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: btn.root ? btn.root.locationShortName : ""
                // Appearance → Common → Location font style, Bold by default
                font.weight: btn.root ? btn.root.locationFontWeight : Font.Bold
                font.pixelSize: btn.fontSize
            }
            Kirigami.Icon {
                visible: btn.hasMenu
                source: "arrow-down"
                isMask: true
                color: Kirigami.Theme.textColor
                opacity: (btn.hovered || locationMenu.visible) ? 0.85 : 0.45
                roundToIconSize: false
                Layout.leftMargin: Kirigami.Units.smallSpacing
                Layout.preferredWidth:  Math.round(btn.fontSize * 0.65)
                Layout.preferredHeight: Math.round(btn.fontSize * 0.65)
                Behavior on opacity { NumberAnimation { duration: 150 } }
            }
        }
    }
    TextMetrics { id: capMetrics; font: label.font; text: "H" }

    ButtonGroup {
        id: locationGroup
        exclusive: true
    }

    Menu {
        id: locationMenu
        y: btn.height + 4
        x: Math.round(btn.width - width)
        margins: Kirigami.Units.smallSpacing
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

        Instantiator {
            model: btn.savedLocations
            delegate: MenuItem {
                id: locItem
                required property var modelData
                text: {
                    var n = modelData.name || (Number(modelData.lat).toFixed(2) + ", " + Number(modelData.lon).toFixed(2));
                    return modelData.starred ? ("★ " + n) : n;
                }
                checkable: true
                autoExclusive: true
                ButtonGroup.group: locationGroup
                onTriggered: if (btn.root) btn.root.selectSavedLocation(modelData)
                Binding {
                    target: locItem
                    property: "checked"
                    value: !!btn.root && btn.root.isCurrentLocation(locItem.modelData)
                }
            }
            onObjectAdded: (index, object) => locationMenu.insertItem(index, object)
            onObjectRemoved: (index, object) => locationMenu.removeItem(object)
        }
        MenuSeparator {}
        MenuItem {
            id: manageItem
            text: i18n("Manage locations…")
            onTriggered: if (btn.root) btn.root.openLocationSettings()
            // Place the gear icon in the indicator column instead of icon.name so the
            // menu doesn't reserve a second empty icon column between every radio
            // button and its location name; match the radio indicator width so all
            // item labels stay vertically aligned.
            indicator: Kirigami.Icon {
                readonly property real indSize: {
                    var first = locationMenu.count > 0 ? locationMenu.itemAt(0) : null;
                    return (first && first !== manageItem && first.indicator && first.indicator.implicitWidth > 0)
                           ? first.indicator.implicitWidth : Kirigami.Units.iconSizes.small;
                }
                x: manageItem.mirrored ? manageItem.width - width - manageItem.rightPadding : manageItem.leftPadding
                y: Math.round((manageItem.height - height) / 2)
                implicitWidth: indSize
                implicitHeight: indSize
                source: "configure"
                selected: manageItem.highlighted
            }
        }
    }

    onVisibleChanged: if (!visible && locationMenu.visible) locationMenu.close()
    Connections {
        target: btn.root
        function onExpandedChanged() {
            if (!btn.root.expanded && locationMenu.visible) locationMenu.close();
        }
    }

    onClicked: {
        if (!root) return;
        if (hasMenu) {
            if (locationMenu.visible) locationMenu.close();
            else locationMenu.open();
        } else {
            root.openLocationSettings();
        }
    }
    Accessible.name: label.text
    Accessible.description: ToolTip.text
    ToolTip.visible: hovered && !locationMenu.visible
    ToolTip.text: hasMenu ? i18n("Switch or change location") : i18n("Change location")
}
