/*
 * General → Profiles: all of the widget's settings under a name, to go back to.
 * Applied, replaced with the current ones, renamed, removed, written to a file and read
 * from one. What a profile holds and how it is checked is settingsprofiles.js.
 *
 * The list has a file of its own, ~/.config/klimeweather/profiles.ini, outside the
 * widget's configuration: Plasma deletes that with the widget, and each widget has its
 * own. So profiles outlive a reset and the widget itself, and every KlimeWeather of the
 * user's lists the same ones.
 * Copyright 2027  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import "settingsprofiles.js" as Profiles

ScrollView {
    id: tab

    // the General page: its cfg_ values are the settings while they wait for OK or Apply
    required property var settingsPage
    // all the settings were replaced: the page takes the new ones
    signal replaced()

    readonly property string homeFolder: String(StandardPaths.writableLocation(StandardPaths.HomeLocation))
    property var profiles: []   // as in the file, in the order of their names
    property var current: []    // for each: whether the settings are the same now

    contentWidth: availableWidth
    implicitWidth: 0   // as wide as the page: the style's own follows the width, in a loop with the Loader
    onVisibleChanged: if (visible) refresh()
    Component.onCompleted: refresh()

    // ── the list ──
    Settings {
        id: store
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/klimeweather/profiles.ini"
    }
    // Read anew each time: another widget's settings window may have changed it.
    function refresh() {
        store.sync();
        profiles = Profiles.parseList(store.value("profiles", "[]"));
        current = profiles.map(function (p) {
            return Profiles.isCurrent(Plasmoid.configuration, tab.settingsPage, p, tab.homeFolder);
        });
    }
    // change(list) changes the list as the file has it now.
    function edit(change) {
        store.sync();
        var list = Profiles.parseList(store.value("profiles", "[]"));
        change(list);
        list.sort(function (a, b) { return a.name.localeCompare(b.name); });
        store.setValue("profiles", JSON.stringify(list));
        store.sync();
        refresh();
    }
    function captured(name) {
        return Profiles.capture(Plasmoid.configuration, settingsPage, homeFolder, name, Plasmoid.metaData.version);
    }

    // ── what the buttons do ──
    function save(name) {
        edit(function (list) {
            var i = Profiles.indexOfName(list, name);
            list.splice(i < 0 ? list.length : i, i < 0 ? 0 : 1, tab.captured(name));
        });
        note.hide();
    }
    function rename(name, to) {
        edit(function (list) {
            var i = Profiles.indexOfName(list, name);
            if (i >= 0) list[i].name = Profiles.cleanName(to);
        });
    }
    function remove(name) {
        edit(function (list) {
            var i = Profiles.indexOfName(list, name);
            if (i >= 0) list.splice(i, 1);
        });
        note.hide();
    }
    function apply(profile, withLocations) {
        var before = Profiles.snapshot(Plasmoid.configuration);
        Profiles.applySettings(Plasmoid.configuration, profile, homeFolder);
        if (withLocations) Profiles.applyLocations(Plasmoid.configuration, profile);
        replaced();
        refresh();
        note.say(Kirigami.MessageType.Positive, i18n("“%1” was applied.", profile.name), before);
    }
    // The settings were reset (General tab): nothing of a profile's is left to undo.
    function settingsReset() {
        note.hide();
        refresh();
    }
    function undo(before) {
        Profiles.restore(Plasmoid.configuration, before);
        replaced();
        refresh();
        note.hide();
    }

    // ── files ──
    // Read and written through a text document, the one way QML has to a file of any
    // name that also says whether it worked (Qt 6.7; the buttons are off without it).
    Component {
        id: textFile
        TextEdit { visible: false; textFormat: TextEdit.PlainText }
    }
    readonly property bool canUseFiles: {
        var t = textFile.createObject(null), can = typeof t.textDocument.saveAs === "function";
        t.destroy();
        return can;
    }
    function exportTo(url, profile, withLocations) {
        var t = textFile.createObject(tab, { text: Profiles.fileText(profile, withLocations) });
        t.textDocument.saveAs(url);
        var saved = t.textDocument.status === TextDocument.Saved;
        t.destroy();
        if (saved) note.say(Kirigami.MessageType.Positive, i18n("“%1” was exported.", profile.name));
        else note.say(Kirigami.MessageType.Error, i18n("The file could not be written. Try another folder."));
    }
    function importFrom(url) {
        var t = textFile.createObject(tab);
        t.textDocument.source = url;
        var read = t.textDocument.status === TextDocument.Loaded;
        var found = read ? Profiles.parseFile(t.text) : {};
        t.destroy();
        if (!found.profile) {
            note.say(Kirigami.MessageType.Error, !read ? i18n("The file could not be read.")
                     : found.error === "newer" ? i18n("This profile is from a newer version of KlimeWeather. Update the widget to import it.")
                     : i18n("This file is not a KlimeWeather profile."));
            return;
        }
        var name = "";
        edit(function (list) {
            name = found.profile.name = Profiles.freeName(list, found.profile.name);
            list.push(found.profile);
        });
        note.say(Kirigami.MessageType.Positive, i18n("“%1” was imported. Apply it to use its settings.", name));
    }

    FileDialog {
        id: exportDialog
        property var profile
        property bool withLocations
        title: i18n("Export profile")
        fileMode: FileDialog.SaveFile
        defaultSuffix: "json"
        nameFilters: [i18n("KlimeWeather profiles") + " (*.json)"]
        onAccepted: tab.exportTo(selectedFile, profile, withLocations)
        function start(p, locations) {
            profile = p;
            withLocations = locations;
            // a name for the file, which can't hold a slash
            selectedFile = StandardPaths.writableLocation(StandardPaths.DocumentsLocation) + "/"
                         + encodeURIComponent("KlimeWeather " + p.name.replace(/[\/\\]+/g, "-")) + ".json";
            open();
        }
    }
    FileDialog {
        id: importDialog
        title: i18n("Import profile")
        nameFilters: [i18n("KlimeWeather profiles") + " (*.json)", i18n("All files") + " (*)"]
        currentFolder: StandardPaths.writableLocation(StandardPaths.DocumentsLocation)
        onAccepted: tab.importFrom(selectedFile)
    }

    // ── a name, for a new profile or another one for a saved one ──
    Kirigami.Dialog {
        id: nameDialog
        property string renamed: ""   // the profile to rename, "" to save a new one
        readonly property string name: Profiles.cleanName(nameField.text)
        readonly property bool taken: Profiles.indexOfName(tab.profiles, name) >= 0
                                      && name.toLowerCase() !== renamed.toLowerCase()
        readonly property bool replaces: taken && renamed === ""
        function start(oldName) {
            renamed = oldName;
            nameField.text = oldName;
            open();
            nameField.forceActiveFocus();
            nameField.selectAll();
        }
        function done() {
            if (!doneAction.enabled) return;
            close();
            if (renamed === "") tab.save(name);
            else tab.rename(renamed, name);
        }
        title: renamed === "" ? i18n("Save the current settings") : i18n("Rename profile")
        standardButtons: Kirigami.Dialog.NoButton
        padding: Kirigami.Units.largeSpacing
        preferredWidth: Kirigami.Units.gridUnit * 22
        customFooterActions: [
            Kirigami.Action {
                id: doneAction
                text: nameDialog.renamed !== "" ? i18n("Rename") : nameDialog.replaces ? i18n("Replace") : i18n("Save")
                icon.name: nameDialog.renamed !== "" ? "edit-rename" : "document-save"
                enabled: nameDialog.name !== "" && (!nameDialog.taken || nameDialog.replaces)
                onTriggered: nameDialog.done()
            },
            Kirigami.Action {
                text: i18n("Cancel")
                icon.name: "dialog-cancel"
                onTriggered: nameDialog.close()
            }
        ]
        ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            RowLayout {
                spacing: Kirigami.Units.largeSpacing
                Label { text: i18n("Name:") }
                TextField {
                    id: nameField
                    Layout.fillWidth: true
                    maximumLength: Profiles.maxName
                    Accessible.name: i18n("Name:")
                    // Enter is this dialog's, not the settings window's OK
                    Keys.onReturnPressed: function (e) { nameDialog.done(); e.accepted = true; }
                    Keys.onEnterPressed:  function (e) { nameDialog.done(); e.accepted = true; }
                }
            }
            // room for it all the time, so the dialog doesn't jump while typing
            Label {
                Layout.fillWidth: true
                opacity: nameDialog.taken ? 0.8 : 0
                font: Kirigami.Theme.smallFont
                elide: Text.ElideRight
                text: nameDialog.renamed === "" ? i18n("Replaces the saved profile with this name.")
                                                : i18n("Another profile has this name.")
            }
        }
    }

    // ── a question before anything that can't be taken back, or that has a choice ──
    Kirigami.Dialog {
        id: ask
        property string question
        property string choice: ""       // a checkbox's text, "" for none
        property string choiceInfo: ""
        property string doText
        property string doIcon
        property var run: function (chosen) {}
        // what: { title, question, doText, doIcon, run, choice, choiceInfo, chosen }
        function start(what) {
            title = what.title;
            question = what.question;
            doText = what.doText;
            doIcon = what.doIcon;
            run = what.run;
            choice = what.choice || "";
            choiceInfo = what.choiceInfo || "";
            choiceBox.checked = !!what.chosen;
            open();
        }
        standardButtons: Kirigami.Dialog.NoButton
        padding: Kirigami.Units.largeSpacing
        // wide enough for its buttons, and a longer question breaks its line
        preferredWidth: Kirigami.Units.gridUnit * 24
        maximumWidth: Kirigami.Units.gridUnit * 24
        customFooterActions: [
            Kirigami.Action {
                text: ask.doText
                icon.name: ask.doIcon
                onTriggered: { ask.close(); ask.run(ask.choice !== "" && choiceBox.checked); }
            },
            Kirigami.Action {
                text: i18n("Cancel")
                icon.name: "dialog-cancel"
                onTriggered: ask.close()
            }
        ]
        ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: ask.question
            }
            RowLayout {
                visible: ask.choice !== ""
                CheckBox {
                    id: choiceBox
                    text: ask.choice
                }
                ConfigInfoIcon { text: ask.choiceInfo }
            }
        }
    }
    function askApply(p) {
        var places = Profiles.hasLocations(p);
        ask.start({
            title: i18n("Apply “%1”?", p.name),
            question: i18n("The profile's settings replace all the current ones right away."),
            doText: i18n("Apply"), doIcon: "dialog-ok-apply",
            choice: places ? i18n("Restore its locations too") : "",
            choiceInfo: i18n("Sets the location the profile was saved with, and adds its saved locations to yours."),
            // a widget without a location is a new one, where they are most likely wanted
            chosen: !Plasmoid.configuration.locationConfigured,
            run: function (withLocations) { tab.apply(p, withLocations); }
        });
    }
    function askExport(p) {
        if (!Profiles.hasLocations(p)) {
            exportDialog.start(p, false);
            return;
        }
        ask.start({
            title: i18n("Export “%1”?", p.name),
            question: i18n("The profile is written to a file, to keep as a copy, use on another computer or share."),
            doText: i18n("Export…"), doIcon: "document-export",
            choice: i18n("Include its locations"),
            choiceInfo: i18n("The location the profile was saved with and the saved locations. Leave them out of a file you share: they can tell where you live."),
            run: function (withLocations) { exportDialog.start(p, withLocations); }
        });
    }
    function askReplace(p) {
        ask.start({
            title: i18n("Replace “%1”?", p.name),
            question: i18n("The current settings replace the ones the profile holds."),
            doText: i18n("Replace"), doIcon: "document-save",
            run: function () { tab.save(p.name); }
        });
    }
    function askRemove(p) {
        ask.start({
            title: i18n("Remove “%1”?", p.name),
            question: i18n("The profile is deleted for good. The widget's settings don't change, and files you exported stay."),
            doText: i18n("Remove"), doIcon: "edit-delete",
            run: function () { tab.remove(p.name); }
        });
    }

    // ── UI ──
    ColumnLayout {
        width: tab.availableWidth
        spacing: Kirigami.Units.largeSpacing

        // dimmed, as the Shortcuts tab's
        Label {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            opacity: 0.8
            wrapMode: Text.WordWrap
            text: i18n("A profile holds every setting of this widget. Profiles stay when you reset the settings or remove the widget, and every KlimeWeather widget of yours lists them. Export one to keep a copy or to use it on another computer.")
        }
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Kirigami.Units.smallSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.largeSpacing
            Button {
                text: i18n("Save Current Settings…")
                icon.name: "document-save"
                onClicked: nameDialog.start("")
            }
            Button {
                text: i18n("Import…")
                icon.name: "document-import"
                visible: tab.canUseFiles
                onClicked: importDialog.open()
            }
        }
        // what the last button did
        Kirigami.InlineMessage {
            id: note
            property var before: null   // the settings a profile replaced, for Undo
            function say(kind, what, undoTo) {
                type = kind;
                text = what;
                before = undoTo || null;
                visible = true;
            }
            function hide() { visible = false; before = null; }
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            showCloseButton: true
            actions: [
                Kirigami.Action {
                    visible: note.before !== null
                    text: i18n("Undo")
                    icon.name: "edit-undo"
                    onTriggered: tab.undo(note.before)
                }
            ]
        }

        // the profiles, rows as the Location page's saved locations
        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.smallSpacing

            Label {
                visible: tab.profiles.length === 0
                text: i18n("No saved profiles yet.")
                opacity: 0.6
            }
            Repeater {
                model: tab.profiles
                delegate: Rectangle {
                    id: row
                    required property int index
                    required property var modelData
                    readonly property bool isCurrent: tab.current[index] === true
                    readonly property date saved: new Date(modelData.saved)

                    Layout.fillWidth: true
                    implicitHeight: rowLay.implicitHeight + Kirigami.Units.smallSpacing * 2
                    radius: 6
                    color: isCurrent
                        ? Qt.rgba(Kirigami.Theme.highlightColor.r, Kirigami.Theme.highlightColor.g,
                                  Kirigami.Theme.highlightColor.b, 0.15)
                        : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                                  Kirigami.Theme.textColor.b, rowHover.hovered ? 0.10 : 0.05)
                    Behavior on color { ColorAnimation { duration: 100 } }

                    RowLayout {
                        id: rowLay
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: Kirigami.Units.largeSpacing
                        anchors.rightMargin: Kirigami.Units.smallSpacing
                        spacing: Kirigami.Units.smallSpacing

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Label {
                                Layout.fillWidth: true
                                text: row.modelData.name
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                font.bold: true
                            }
                            Label {
                                Layout.fillWidth: true
                                visible: !isNaN(row.saved.getTime())
                                text: visible ? i18nc("%1 is a date and time", "Saved %1",
                                                      row.saved.toLocaleString(Qt.locale(), Locale.ShortFormat)) : ""
                                elide: Text.ElideRight
                                opacity: 0.6
                                font: Kirigami.Theme.smallFont
                            }
                        }
                        Label {
                            text: i18nc("a settings profile: the settings are the same now", "Active")
                            visible: row.isCurrent
                            opacity: 0.7
                            font: Kirigami.Theme.smallFont
                            Layout.rightMargin: Kirigami.Units.smallSpacing
                        }
                        // also on the active one: its sizes, layout or locations can differ
                        Button {
                            text: i18n("Apply")
                            icon.name: "dialog-ok-apply"
                            onClicked: tab.askApply(row.modelData)
                        }
                        ProfileButton {
                            text: i18n("Replace with the current settings")
                            icon.name: "document-save"
                            onClicked: tab.askReplace(row.modelData)
                        }
                        ProfileButton {
                            text: i18n("Export to a file")
                            icon.name: "document-export"
                            visible: tab.canUseFiles
                            onClicked: tab.askExport(row.modelData)
                        }
                        ProfileButton {
                            text: i18n("Rename")
                            icon.name: "document-edit"
                            onClicked: nameDialog.start(row.modelData.name)
                        }
                        ProfileButton {
                            text: i18n("Remove")
                            icon.name: "edit-delete"
                            onClicked: tab.askRemove(row.modelData)
                        }
                    }
                    HoverHandler { id: rowHover }
                }
            }
        }
    }

    // an icon with its name as the tooltip, which a screen reader reads too
    component ProfileButton: ToolButton {
        display: AbstractButton.IconOnly
        ToolTip.visible: hovered
        ToolTip.text: text
    }
}
