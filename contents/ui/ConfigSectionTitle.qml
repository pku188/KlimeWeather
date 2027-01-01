/*
 * A settings page's section title with an info icon beside it, drawn as a form's own
 * (Kirigami.FormLayout has no room beside its titles for the icon): the line under it is
 * about a form's width, and the title stays centered over it, the icon beside it.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

ColumnLayout {
    id: section
    property string title: ""
    property string help: ""      // the info icon's tooltip

    spacing: Kirigami.Units.smallSpacing

    // with room for the icon on both sides: outside of it the icon got no hover
    Item {
        Layout.alignment: Qt.AlignHCenter
        implicitWidth: titleLabel.implicitWidth + (helpIcon.width + helpIcon.anchors.leftMargin) * 2
        implicitHeight: titleLabel.implicitHeight
        Kirigami.Heading {
            id: titleLabel
            anchors.centerIn: parent
            level: 3
            type: Kirigami.Heading.Type.Primary
            text: section.title
        }
        ConfigInfoIcon {
            id: helpIcon
            anchors.left: titleLabel.right
            anchors.leftMargin: Kirigami.Units.smallSpacing * 1.5
            anchors.verticalCenter: titleLabel.verticalCenter
            text: section.help
        }
    }
    Kirigami.Separator {
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: Math.max(Kirigami.Units.gridUnit * 11, titleLabel.implicitWidth)
    }
}
