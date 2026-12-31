/*
 * The info icon beside something on the settings pages: its tooltip explains it. It
 * works as the Detailed view's elements do (DetailedElement) — hovering shows the
 * tooltip after the usual delay, and a click shows it at once or hides it. One hidden by
 * a click stays hidden while the pointer stays; leaving the icon hides it and resets
 * both. On a touch screen a tap shows it, and it goes with a second tap or a tap
 * anywhere else (the tooltip's own close policy, see onClosed).
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import org.kde.kirigami as Kirigami

Kirigami.Icon {
    id: info
    property string text: ""

    property bool _pinned: false      // shown by a click
    property bool _dismissed: false   // hidden by a click while hovered

    implicitWidth: Kirigami.Units.iconSizes.small
    implicitHeight: implicitWidth
    source: "documentinfo"
    opacity: hover.hovered || _pinned ? 1.0 : 0.65

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
        onHoveredChanged: if (!hovered) { info._pinned = false; info._dismissed = false; }
    }
    TapHandler {
        onTapped: {
            if (tip.visible) {
                info._pinned = false;
                info._dismissed = true;
            } else {
                info._dismissed = false;
                info._pinned = true;
                // a hover's delay may be running already, which a new one doesn't restart
                tip.open();
            }
        }
    }
    ToolTip {
        id: tip
        visible: !info._dismissed && (info._pinned || hover.hovered)
        delay: info._pinned ? 0 : Kirigami.Units.toolTipDelay
        text: info.text
        onClosed: info._pinned = false
        // Above the icon, the style's own place, or under it where the window has no room
        // over it: the tooltip got moved over the icon there, which took the pointer off it.
        y: {
            var top = visible ? info.mapToItem(null, 0, 0).y : 0;
            return top - 3 - implicitHeight >= margins ? -implicitHeight - 3 : info.height + 3;
        }
    }
}
