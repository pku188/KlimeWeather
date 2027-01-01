/*
 * A weather-condition icon for the popup. It draws the active pack's static SVG,
 * and where the view animates icons at this spot it shows the pack's animated SVG
 * instead. The icon fills this item, scaled by the pack's per-condition zoom
 * (main.qml iconZoom), in both forms alike.
 *
 * Animated icons are shared: every ConditionIcon showing the same picture at the
 * same size draws one ConditionIconShared, handed out by AnimatedIconCache. Only
 * what is asked for is loaded: a static-only spot never touches the animated files,
 * nor the VectorImage module, and only the monochrome pack loads the effects
 * module that tints it.
 *
 * As a Weather Element's icon (elementColored set: the "Weather and temperature"
 * element), the picture comes from the Element icon pack instead (main.qml
 * elementWeatherIcon): its Meteocons style in colour, or its custom folder, whose
 * missing icons show the weather icon pack's; without colour, Meteocons' monochrome.
 *
 * Static icons are drawn by an Image, not Kirigami.Icon. Image shares one raster
 * per icon and size between every copy (Qt's pixmap cache); in Plasma,
 * Kirigami.Icon re-reads and re-renders the SVG for each of the hundred or so
 * icons the two layouts hold, which measured ~200 ms of every popup open.
 *
 * Copyright 2026  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
import QtQuick
import org.kde.kirigami as Kirigami

Item {
    id: icon
    property var weatherRoot: null
    property int code: -1
    property int day: 1
    property real cloud: NaN
    // The view's animation option for this spot.
    property bool animate: false
    // The view's go-ahead to build an animated icon nobody has built yet. It takes
    // a few milliseconds, so views hold this back until the popup is open and its
    // entrance has played (the static icon looks the same at rest), and the graph
    // also while it scrolls. An icon someone already built is used at once.
    property bool canBuild: true
    // Let the animation move; false holds it on its current frame.
    property bool playing: false

    // As a Weather Element's icon: that element's "Use colored icons"; undefined for the
    // weather icon pack's, as everywhere else.
    property var elementColored: undefined
    // … in the Detailed view, which can have an Element icon pack of its own
    property bool elementDetailed: false
    readonly property bool _asElement: elementColored !== undefined && !!weatherRoot
    // Light-surface check on this item's own visual tree (so PanelTooltip keeps its
    // light-theme cloud outline even when fadedLightText switches the popup dark).
    readonly property bool _localLight: !!weatherRoot && weatherRoot._isDark(Kirigami.Theme.textColor)
    // the Element icon pack's Meteocons style, null for its custom folder
    readonly property var _elementPack: _asElement ? weatherRoot.elementWeatherPack(elementColored, elementDetailed) : null
    readonly property string _elementDir: !_asElement ? ""
        : elementDetailed ? weatherRoot.detailedIconDir : weatherRoot.readingIconDir
    // the custom Element folder's icon, while it has one (else the weather icon pack's)
    readonly property string _elementWanted: _asElement ? weatherRoot.elementWeatherIcon(code, day, cloud, elementColored, undefined, _localLight, elementDetailed) : ""
    property bool _elementMissing: false
    on_ElementWantedChanged: _elementMissing = false
    // a missing local file fails while the source is still being bound: set a turn
    // later, as at once it is a binding loop (see PanelElement)
    function _markMissing() { _elementMissing = true; }
    // drawn from the Element icon pack (see above)
    readonly property bool _element: _asElement
        && (_elementPack !== null || (_elementDir !== "" && !_elementMissing))

    readonly property real zoom: !weatherRoot ? 1
        : _element ? weatherRoot.iconZoom(code, day, _elementPack !== null) : weatherRoot.iconZoom(code, day)
    readonly property string animSource: !(animate && weatherRoot) ? ""
        : _element ? weatherRoot.elementWeatherIconAnimated(code, day, cloud, elementColored, _localLight, elementDetailed)
        : weatherRoot.conditionIconAnimated(code, day, cloud, _localLight)

    // ── the static icon ──
    readonly property string stillSource: !weatherRoot ? "weather-none-available"
        : _element ? _elementWanted : weatherRoot.conditionIcon(code, day, cloud, undefined, _localLight)
    // a file (bundled or custom pack) rather than an icon-theme name
    readonly property bool _stillIsFile: stillSource.indexOf("file:") === 0
    // The software renderer can't run shaders: no tint effect, and VectorImage's
    // masks come out missing (an icon's sun or moon would vanish).
    readonly property bool _softwareRendered: icon.GraphicsInfo.api === GraphicsInfo.Software
    readonly property bool _tinted: !weatherRoot ? false
        : _element ? (_elementPack !== null && _elementPack.mask === true) : weatherRoot.iconPackIsMask
    readonly property int _px: Math.round(width * zoom)

    Image {
        anchors.centerIn: parent
        width: icon._px
        height: width
        sourceSize: Qt.size(width, height)
        visible: !icon._vectorShown
        source: (icon._stillIsFile && !icon._tinted) ? icon.stillSource : ""
        // the custom Element folder lacks this icon: show the weather icon pack's
        onStatusChanged: if (status === Image.Error && icon._element && icon._elementPack === null)
                             Qt.callLater(icon._markMissing)
    }
    Loader {
        id: tintedStill
        anchors.centerIn: parent
        width: icon._px
        height: width
        active: icon._stillIsFile && icon._tinted && !icon._softwareRendered
        visible: !icon._vectorShown
        source: active ? "ConditionIconStillTinted.qml" : ""
    }
    // Only a file: a theme name (no forecast) unloads the item, but this binding can run
    // first — before _stillIsFile catches up, so the test is its own — and the name was
    // opened as a file.
    Binding { target: tintedStill.item; property: "source"
              value: icon.stillSource.indexOf("file:") === 0 ? icon.stillSource : ""
              when: tintedStill.item !== null }
    Binding { target: tintedStill.item; property: "tint"; value: Kirigami.Theme.textColor; when: tintedStill.item !== null }
    // Icon-theme names (the System pack, and "no data yet"), plus the monochrome
    // pack where the tint effect can't run: Kirigami.Icon tints it by itself.
    Kirigami.Icon {
        anchors.centerIn: parent
        width: icon._px
        height: width
        roundToIconSize: false   // honour the exact zoom; don't snap to 32/48
        visible: !icon._vectorShown
        readonly property bool wanted: !icon._stillIsFile || (icon._tinted && icon._softwareRendered)
        isMask: icon._tinted
        color: Kirigami.Theme.textColor
        source: wanted ? icon.stillSource : ""
    }

    // ── the animated icon ──
    readonly property var _cache: weatherRoot ? weatherRoot.iconCache : null
    // which shared icon this one wants ("" = none; software-rendered sessions stay static)
    readonly property string _wantKey: (animSource !== "" && _cache && !_softwareRendered)
        ? _cache.key(animSource, _px, _tinted) : ""
    property Item _shared: null
    readonly property bool _vectorShown: _shared !== null && _shared.ok
    // read by AnimatedIconCache: a shared icon moves while any of its users would
    readonly property bool wantsToPlay: playing && visible && _vectorShown

    function _release() {
        if (!_shared) return;
        var h = _shared;
        _shared = null;
        if (_cache) _cache.detach(h, icon);
    }
    function _sync() {
        var k = _wantKey;
        if (k === "" || !visible) { _release(); return; }
        if (_shared && _shared.key === k) return;
        var h = _cache.find(k);
        if (!h && !canBuild) { _release(); return; }   // static until building is allowed
        _release();
        _shared = h || _cache.create(k, animSource, _px, _tinted);
        _cache.attach(_shared, icon);
    }
    on_WantKeyChanged: _sync()
    onCanBuildChanged: _sync()
    onVisibleChanged: _sync()
    onWantsToPlayChanged: if (_shared && _cache) _cache.refresh(_shared)
    Component.onCompleted: _sync()
    Component.onDestruction: _release()

    // Built only while there is a shared icon to draw: a ShaderEffect left with no
    // texture logs "Texture t1 is not assigned a valid texture provider" on every
    // frame, and a static icon has no use for one.
    Loader {
        anchors.centerIn: parent
        width: icon._px
        height: width
        active: icon._vectorShown
        sourceComponent: ShaderEffect {
            // no shaders given: the default ones draw `source`
            property var source: icon._shared ? icon._shared.texture : null
        }
    }
}
