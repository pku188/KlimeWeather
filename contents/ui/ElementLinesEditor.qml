/*
 * A settings page's section for the Weather Elements shown line by line — in the header,
 * on the hourly cards (elementlines.js). A row per line, with the elements it holds in
 * order: the one it shows, then its fallbacks, an arrow before each. A click on an
 * element offers the others in its place, the + after the last adds a fallback, and the
 * button under the rows adds a line. Elements drag along their row and to another one,
 * rows drag up and down by the rest of them, as in ElementRows. Every change is handed
 * back as the whole list (`edited`), which the page stores.
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Item {
    id: editor
    property string title: ""
    // under the title: where the elements show
    property string description: ""
    // in the tooltip of the info icon beside the title: how the rows work
    property string help: ""
    // in the rows' place when there is none
    property string emptyText: ""
    property var lines: []      // [["wind"], ["snow", "precip"]]
    property var options: []    // every element there is, by name: [{ id, text }]
    property int maxLines: 4
    signal edited(var lines)

    implicitWidth: column.implicitWidth
    implicitHeight: column.implicitHeight

    // An element's height, and everything's beside it: the style's tool button's.
    readonly property real chipHeight: Math.max(addLineProbe.implicitHeight, Kirigami.Units.iconSizes.smallMedium
                                                                             + Kirigami.Units.smallSpacing * 2)
    ToolButton { id: addLineProbe; visible: false; icon.name: "list-add" }

    function nameOf(id) {
        for (var i = 0; i < options.length; ++i)
            if (options[i].id === id) return options[i].text;
        return id;
    }
    // ── Edits ──
    // each on a copy of the lines; one left without an element goes
    function _edit(change) {
        var next = lines.map(function (line) { return line.slice(); });
        change(next);
        edited(next.filter(function (line) { return line.length > 0; }));
    }
    function moveLine(from, to) {
        _edit(function (next) { next.splice(to, 0, next.splice(from, 1)[0]); });
    }
    // `to` is a place between the elements as they are, the moved one included
    function moveElement(line, at, toLine, to) {
        _edit(function (next) {
            var id = next[line].splice(at, 1)[0];
            next[toLine].splice(toLine === line && to > at ? to - 1 : to, 0, id);
        });
    }

    // ── Dragging ──
    // A row: where it came from, where it would land and the room it takes; the rows
    // between make way for it.
    property int dragFrom: -1
    property int dragTo: -1
    property real dragRoom: 0
    property bool rowsAnimate: false
    // An element: its line and place, and where it would land (dropLine -1: nowhere new).
    property int chipLine: -1
    property int chipAt: -1
    property int dropLine: -1
    property int dropAt: -1
    function _dragChipTo(scenePos) {
        dropLine = -1;
        var p = mapFromItem(null, scenePos.x, scenePos.y), id = lines[chipLine][chipAt];
        for (var i = 0; i < rowsRep.count; ++i) {
            var row = rowsRep.itemAt(i), top = row.mapToItem(editor, 0, 0).y, half = column.rowGap / 2;
            if (p.y < top - half || p.y >= top + row.height + half) continue;
            if (i !== chipLine && lines[i].indexOf(id) >= 0) return;   // that line has it already
            // after every element that ends above the pointer or whose middle is left of it
            var flow = row.flow, q = flow.mapFromItem(editor, p.x, p.y), gap = flow.spacing / 2, n = 0, chip;
            for (var c = 0; c < row.chips.count; ++c) {
                chip = row.chips.itemAt(c);
                if (q.y > chip.y + chip.height + gap || (q.y >= chip.y - gap && q.x > chip.x + chip.width / 2)) ++n;
            }
            if (i === chipLine && (n === chipAt || n === chipAt + 1)) return;   // where it is
            // the mark: before the element it would push along, or after the last one on
            // the pointer's own row of them
            var before = row.chips.itemAt(n), after = n > 0 ? row.chips.itemAt(n - 1) : null;
            var atEnd = after && (!before || (before.y !== after.y && q.y <= after.y + after.height + gap));
            var at = flow.mapToItem(editor, atEnd ? after.x + after.width : before.x, (atEnd ? after : before).y);
            dropMark.x = Math.round(at.x + (atEnd ? gap : -gap) - dropMark.width / 2);
            dropMark.y = at.y;
            dropLine = i;
            dropAt = n;
            return;
        }
    }

    // ── The list of elements to pick from ──
    // Opened on an element (to take its place), on a line's + (to add a fallback) and on
    // the button under the rows (to start a line); without those the line has already.
    Menu {
        id: picker
        property int line: -1   // -1: a new line
        property int at: -1     // -1: after the line's last element
        property var choices: []
        readonly property string current: line >= 0 && at >= 0 && line < editor.lines.length
                                          ? editor.lines[line][at] || "" : ""
        function pick(line, at, button) {
            var taken = line >= 0 ? editor.lines[line] : [];
            choices = [];   // drops the last list's current one
            picker.line = line;
            picker.at = at;
            choices = editor.options.filter(function (o) {
                return taken.indexOf(o.id) < 0 || o.id === picker.current;
            });
            popup(button, 0, button.height);
        }
        function chosen(id) {
            var line = picker.line, at = picker.at;
            if (id === current) return;
            editor._edit(function (next) {
                if (line < 0) next.push([id]);
                else if (at < 0) next[line].push(id);
                else next[line][at] = id;
            });
        }
        Instantiator {
            model: picker.choices
            delegate: MenuItem {
                id: choice
                required property var modelData
                text: modelData.text
                onTriggered: picker.chosen(modelData.id)
                contentItem: RowLayout {
                    spacing: Kirigami.Units.largeSpacing
                    ElementIcon {
                        Layout.leftMargin: Kirigami.Units.smallSpacing
                        elementId: choice.modelData.id
                    }
                    Label {
                        Layout.fillWidth: true
                        text: choice.modelData.text
                    }
                    Kirigami.Icon {
                        Layout.preferredWidth: Kirigami.Units.iconSizes.small
                        Layout.preferredHeight: Kirigami.Units.iconSizes.small
                        opacity: choice.modelData.id === picker.current ? 1 : 0
                        source: "checkmark-symbolic"
                    }
                }
            }
            onObjectAdded: (index, object) => picker.insertItem(index, object)
            onObjectRemoved: (index, object) => picker.removeItem(object)
        }
    }

    ColumnLayout {
        id: column
        readonly property real rowGap: Kirigami.Units.smallSpacing
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Kirigami.Units.largeSpacing

        // The section title, drawn as a form's (Kirigami.FormLayout has no room beside its
        // own for the icon): the line under it is about a form's width, and the title
        // stays centered over it, the icon beside it.
        ColumnLayout {
            Layout.alignment: Qt.AlignHCenter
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
                    text: editor.title
                }
                ConfigInfoIcon {
                    id: helpIcon
                    anchors.left: titleLabel.right
                    anchors.leftMargin: Kirigami.Units.smallSpacing * 1.5
                    anchors.verticalCenter: titleLabel.verticalCenter
                    text: editor.help
                }
            }
            Kirigami.Separator {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: Math.max(Kirigami.Units.gridUnit * 11, titleLabel.implicitWidth)
            }
        }
        Label {
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 18
            wrapMode: Text.WordWrap
            text: editor.description
            opacity: 0.7
        }
        Label {
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 18
            visible: editor.lines.length === 0
            wrapMode: Text.WordWrap
            text: editor.emptyText
            font.italic: true
            opacity: 0.7
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: column.rowGap
            visible: editor.lines.length > 0
            Repeater {
                id: rowsRep
                model: editor.lines
                delegate: Rectangle {
                    id: lineRow
                    required property int index
                    required property var modelData   // the line's element ids
                    readonly property alias chips: chipsRep
                    readonly property alias flow: chipsFlow
                    readonly property bool dragged: rowDrag.active
                    // making room for the dragged row: its height up or down
                    readonly property real shift: {
                        var f = editor.dragFrom, t = editor.dragTo;
                        if (f < 0 || index === f) return 0;
                        if (f < t && index > f && index <= t) return -editor.dragRoom;
                        if (f > t && index < f && index >= t) return editor.dragRoom;
                        return 0;
                    }

                    Layout.fillWidth: true
                    implicitHeight: lineContent.implicitHeight + Kirigami.Units.smallSpacing * 2
                    radius: 6
                    z: dragged || editor.chipLine === index ? 1 : 0
                    // the dragged row opaque, so the rows it passes don't show through
                    color: dragged
                        ? Kirigami.ColorUtils.tintWithAlpha(Kirigami.Theme.backgroundColor,
                                                            Kirigami.Theme.highlightColor, 0.3)
                        : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                                  Kirigami.Theme.textColor.b, rowHover.hovered ? 0.08 : 0.05)
                    Behavior on color { ColorAnimation { duration: 100 } }
                    transform: Translate {
                        y: lineRow.dragged ? rowDrag.activeTranslation.y : lineRow.shift
                        Behavior on y {
                            enabled: editor.rowsAnimate && lineRow.index !== editor.dragFrom
                            NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
                        }
                    }

                    RowLayout {
                        id: lineContent
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: Kirigami.Units.smallSpacing
                        anchors.rightMargin: Kirigami.Units.smallSpacing
                        spacing: Kirigami.Units.smallSpacing

                        // level with the first row of elements, as the button at the end
                        Kirigami.Icon {
                            Layout.alignment: Qt.AlignTop
                            Layout.topMargin: Math.round((editor.chipHeight - height) / 2)
                            Layout.preferredWidth: Kirigami.Units.iconSizes.small
                            Layout.preferredHeight: Kirigami.Units.iconSizes.small
                            source: "drag-handle-symbolic"
                            opacity: 0.6
                        }
                        Flow {
                            id: chipsFlow
                            Layout.fillWidth: true
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 12
                            spacing: Kirigami.Units.smallSpacing
                            Repeater {
                                id: chipsRep
                                model: lineRow.modelData
                                delegate: Row {
                                    id: chipItem
                                    required property int index
                                    required property string modelData
                                    readonly property bool dragged: chipDrag.active
                                    spacing: chipsFlow.spacing
                                    z: dragged ? 1 : 0
                                    transform: Translate {
                                        x: chipItem.dragged ? chipDrag.activeTranslation.x : 0
                                        y: chipItem.dragged ? chipDrag.activeTranslation.y : 0
                                    }
                                    // a fallback's: shown when those before it have nothing
                                    Kirigami.Icon {
                                        visible: chipItem.index > 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Kirigami.Units.iconSizes.small
                                        height: width
                                        source: "go-next-symbolic"
                                        opacity: chipItem.dragged ? 0 : 0.6
                                    }
                                    AbstractButton {
                                        id: chip
                                        width: Math.min(implicitWidth, chipsFlow.width - (chipItem.index > 0
                                                        ? Kirigami.Units.iconSizes.small + chipItem.spacing : 0))
                                        height: editor.chipHeight
                                        // the widest icon (the sunrise's) reaches past its box
                                        leftPadding: Kirigami.Units.smallSpacing * 2.5
                                        rightPadding: chipRemove.visible ? Kirigami.Units.smallSpacing
                                                                         : Kirigami.Units.smallSpacing * 2.5
                                        hoverEnabled: true
                                        text: editor.nameOf(chipItem.modelData)
                                        onClicked: picker.pick(lineRow.index, chipItem.index, chip)
                                        ToolTip.visible: hovered && !chipItem.dragged && !picker.visible
                                        ToolTip.delay: Kirigami.Units.toolTipDelay
                                        ToolTip.text: i18n("Click to change, drag to move")
                                        background: Rectangle {
                                            radius: height / 2
                                            // opaque, as a dragged one passes over others; the line's
                                            // own element stands out a little from its fallbacks
                                            color: Kirigami.ColorUtils.tintWithAlpha(
                                                Kirigami.Theme.backgroundColor,
                                                chipItem.dragged || chip.down ? Kirigami.Theme.highlightColor
                                                                              : Kirigami.Theme.textColor,
                                                chipItem.dragged || chip.down ? 0.3
                                                : chip.hovered ? 0.24 : chipItem.index === 0 ? 0.18 : 0.11)
                                            border.width: 1
                                            border.color: chip.visualFocus ? Kirigami.Theme.focusColor : "transparent"
                                        }
                                        contentItem: RowLayout {
                                            spacing: Kirigami.Units.smallSpacing * 1.5
                                            ElementIcon { elementId: chipItem.modelData }
                                            Label {
                                                Layout.fillWidth: true
                                                text: chip.text
                                                elide: Text.ElideRight
                                            }
                                            // a line's only element goes with its line, by the
                                            // button at the end
                                            AbstractButton {
                                                id: chipRemove
                                                visible: lineRow.modelData.length > 1
                                                implicitWidth: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing
                                                implicitHeight: implicitWidth
                                                hoverEnabled: true
                                                padding: Kirigami.Units.smallSpacing / 2
                                                onClicked: editor._edit(function (next) {
                                                    next[lineRow.index].splice(chipItem.index, 1);
                                                })
                                                ToolTip.visible: hovered
                                                ToolTip.delay: Kirigami.Units.toolTipDelay
                                                ToolTip.text: i18n("Remove")
                                                contentItem: Kirigami.Icon {
                                                    source: "window-close-symbolic"
                                                    opacity: chipRemove.hovered || chipRemove.visualFocus ? 1 : 0.5
                                                }
                                            }
                                        }
                                        HoverHandler { cursorShape: Qt.ArrowCursor }
                                        DragHandler {
                                            id: chipDrag
                                            target: null
                                            cursorShape: Qt.ClosedHandCursor
                                            onActiveChanged: {
                                                if (active) {
                                                    editor.chipLine = lineRow.index;
                                                    editor.chipAt = chipItem.index;
                                                    editor._dragChipTo(centroid.scenePosition);
                                                    return;
                                                }
                                                var line = editor.chipLine, at = editor.chipAt,
                                                    toLine = editor.dropLine, to = editor.dropAt;
                                                editor.chipLine = editor.chipAt = editor.dropLine = editor.dropAt = -1;
                                                if (line >= 0 && toLine >= 0) editor.moveElement(line, at, toLine, to);
                                            }
                                            onActiveTranslationChanged: if (active && editor.chipLine >= 0)
                                                                            editor._dragChipTo(centroid.scenePosition)
                                        }
                                    }
                                }
                            }
                            ToolButton {
                                id: addFallback
                                width: height
                                height: editor.chipHeight
                                icon.name: "list-add"
                                enabled: lineRow.modelData.length < editor.options.length
                                opacity: hovered || visualFocus ? 1 : 0.6
                                onClicked: picker.pick(lineRow.index, -1, addFallback)
                                ToolTip.visible: hovered && !picker.visible
                                ToolTip.delay: Kirigami.Units.toolTipDelay
                                ToolTip.text: i18n("Add a fallback: shown when there is nothing to show for the elements before it")
                                HoverHandler { cursorShape: Qt.ArrowCursor }
                            }
                        }
                        ToolButton {
                            Layout.alignment: Qt.AlignTop
                            Layout.preferredHeight: editor.chipHeight
                            icon.name: "edit-delete"
                            onClicked: editor._edit(function (next) { next.splice(lineRow.index, 1); })
                            ToolTip.visible: hovered
                            ToolTip.text: i18n("Remove")
                            HoverHandler { cursorShape: Qt.ArrowCursor }
                        }
                    }

                    HoverHandler { id: rowHover; cursorShape: Qt.OpenHandCursor }
                    DragHandler {
                        id: rowDrag
                        target: null
                        xAxis.enabled: false
                        cursorShape: Qt.ClosedHandCursor
                        onActiveChanged: {
                            if (active) {
                                editor.rowsAnimate = true;
                                editor.dragRoom = lineRow.height + column.rowGap;
                                editor.dragFrom = lineRow.index;
                                editor.dragTo = lineRow.index;
                                return;
                            }
                            // dropped: everything takes its new place at once
                            var from = editor.dragFrom, to = editor.dragTo;
                            editor.rowsAnimate = false;
                            editor.dragFrom = -1;
                            editor.dragTo = -1;
                            if (from >= 0 && to >= 0 && from !== to) editor.moveLine(from, to);
                        }
                        // past every row whose middle its leading edge has crossed (the rows
                        // differ in height)
                        onActiveTranslationChanged: {
                            if (!active || editor.dragFrom < 0) return;
                            var top = lineRow.y + activeTranslation.y, bottom = top + lineRow.height, to = lineRow.index;
                            for (var i = 0; i < rowsRep.count; ++i) {
                                var row = rowsRep.itemAt(i), middle = row.y + row.height / 2;
                                if (i < lineRow.index && top < middle) { to = i; break; }
                                if (i > lineRow.index && bottom > middle) to = i;
                            }
                            editor.dragTo = to;
                        }
                    }
                }
            }
        }

        Button {
            id: addLine
            text: i18n("Add element")
            icon.name: "list-add"
            enabled: editor.lines.length < editor.maxLines
            onClicked: picker.pick(-1, -1, addLine)
        }
    }

    // where a dragged element would land
    Rectangle {
        id: dropMark
        visible: editor.dropLine >= 0
        z: 2
        width: 2
        height: editor.chipHeight
        radius: 1
        color: Kirigami.Theme.highlightColor
    }
}
