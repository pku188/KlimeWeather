/*
 * Settings profiles (General → Profiles, ConfigProfiles.qml): all of the widget's
 * settings under a name, to go back to, or to take along in a file. This is what a
 * profile holds and how it is checked and applied; the list and the files are the
 * tab's.
 *
 * A profile: { name, saved, version, settings, locations }. settings has every
 * setting by its name in main.xml, and locations the ones in locationKeys, apart:
 * they come along only where asked for, both when a profile is applied (another look
 * is no reason to move the weather elsewhere) and when it is exported (a file to share
 * shouldn't say where its author lives).
 *
 * config below is Plasmoid.configuration, which has each setting's default as
 * "<key>Default". A profile's file may come from anyone and from another version of
 * the widget, so nothing in it is taken as it is (see settingValue, parseFile).
 * Copyright 2027  pku188 — SPDX-License-Identifier: GPL-2.0-or-later
 */
.pragma library

// The file's format, raised only when an older widget couldn't make sense of a newer
// one's file. Settings that come and go don't count: see settingValue.
var fileFormat = 1;

// Where the widget is, which a reset keeps too (configGeneral.qml)
var locationKeys = ["latitude", "longitude", "locationName", "locationTimezone",
                    "locationConfigured", "savedLocations"];
// No settings: the older ones carried over once at startup and what was done once then
// (main.qml, Component.onCompleted: undone, the next start would add elements to the
// Detailed view that were taken off it), and the mark that all the settings were
// replaced (markReplaced). A reset leaves them alone too.
var noSettings = ["weatherProvider", "openMeteoModel", "detailedAirElementsAdded",
                  "detailedSolarElementsAdded", "settingsReplaced"];
// Settings the widget itself changes as it is used: they belong to a profile, but one
// of them being different now doesn't make it another profile (isCurrent).
var changedInUse = ["alternativeActive", "popupLayout", "keepOpen", "graphZoom", "graphReading",
                    "graphPrecipitation", "graphSecondSource", "desktopLayoutSizes", "simplePopupManual",
                    "detailPopupWidth", "detailPopupHeight", "detailPopupRowsHeight",
                    "simplePopupWidth", "simplePopupHeight",
                    "detailedViewPopupWidth", "detailedViewPopupHeight"];
// The numbers a setting can have, by its name, the first that fits: wide enough for
// whatever the settings pages offer, and no further, as an icon 10000 pixels wide in
// a file would take Plasma down with it.
var ranges = [[/^forecastDays$/, 1, 10], [/^refreshInterval$/, 1, 180],
              [/Popup(Width|Height|RowsHeight)$/, 0, 10000], [/Ms(Day|Detail|Wide)?$/, 0, 5000],
              [/Hours|PerScroll$/, 1, 48], [/Weight$/, 100, 900], [/Spacing$/, -10, 40],
              [/^clockFormat$/, -1, 2], [/^minAlertSeverity$/, 1, 4], [/./, 0, 200]];
var maxFavorites = 3;   // as on the Location page
var maxName = 80;       // characters in a profile's name

// Every setting a profile holds. forecastSource first: a new default forecast puts
// the alternative out of use (main.qml, onDefaultSourceIdChanged), which the profile's
// alternativeActive then has the last word on.
function settingKeys(config) {
    var keys = config.keys(), has = {}, out = ["forecastSource"];
    keys.forEach(function (k) { has[k] = true; });
    keys.forEach(function (k) {
        // (the "…Default" entries have no default of their own, so they drop out too)
        if (has[k + "Default"] && out.indexOf(k) < 0
                && locationKeys.indexOf(k) < 0 && noSettings.indexOf(k) < 0) out.push(k);
    });
    return out;
}

// A folder inside the home folder is kept as "~/…": it then works under another
// user's name as well, and a shared file doesn't tell this one's.
function _isFolder(key) { return /IconDir$/.test(key); }
function _shortFolder(path, home) {
    var p = String(path);
    if (p.indexOf(home + "/") === 0) return "~" + p.slice(home.length);
    var plain = home.replace(/^file:\/\//, "");
    return p.indexOf(plain + "/") === 0 ? "~" + p.slice(plain.length) : p;
}

// The widget's settings as a profile. page is the settings page shown, whose cfg_
// values are the newer ones while they wait for OK or Apply.
function capture(config, page, home, name, version) {
    var settings = {}, locations = {};
    settingKeys(config).forEach(function (k) {
        var v = page && ("cfg_" + k) in page ? page["cfg_" + k] : config[k];
        settings[k] = _isFolder(k) ? _shortFolder(v, home) : v;
    });
    locationKeys.forEach(function (k) { locations[k] = config[k]; });
    return { name: cleanName(name), saved: new Date().toISOString(), version: version || "",
             settings: settings, locations: locations };
}

// The desktop sizes, {"cards": [width, height], ...}, as text: each within the range
// the popup's sizes have, anything else left out; "" for none.
function _desktopSizes(json) {
    var out = {}, any = false, sizes;
    try { sizes = JSON.parse(json || "{}"); } catch (e) { return ""; }
    for (var layout in sizes) {
        var s = sizes[layout];
        if (!/^(cards|graph|details)$/.test(layout) || !Array.isArray(s) || s.length !== 2
                || !s.every(function (n) { return typeof n === "number" && n > 0 && n <= 10000; })) continue;
        out[layout] = s;
        any = true;
    }
    return any ? JSON.stringify(out) : "";
}

// What a profile sets a setting to: its own value where that is one the setting can
// have, else the default, also for a setting newer than the profile.
function settingValue(config, profile, key, home) {
    var def = config[key + "Default"], v = (profile.settings || {})[key];
    if (typeof v !== typeof def) return def;
    if (typeof v === "number") {
        if (!isFinite(v)) return def;
        for (var i = 0; i < ranges.length; ++i)
            if (ranges[i][0].test(key)) return Math.max(ranges[i][1], Math.min(ranges[i][2], Math.round(v)));
    }
    if (typeof v === "string") {
        if (v.length > 20000) return def;
        if (key === "desktopLayoutSizes") return _desktopSizes(v);
        if (_isFolder(key)) {
            if (v.indexOf("~/") === 0) return home + v.slice(1);
            // a folder on this computer only: icons would be fetched from any other
            return /^(file:\/\/)?\/(?!\/)/.test(v) ? v : def;
        }
    }
    return v;
}

// The setting handlers in the widget may answer one setting by changing another, so a
// second round puts right what the first one's changes undid. A profile without desktop
// sizes (from a widget on a panel) leaves a desktop widget its own.
function applySettings(config, profile, home) {
    var keys = settingKeys(config);
    for (var round = 0; round < 2; ++round)
        keys.forEach(function (k) {
            var v = settingValue(config, profile, k, home);
            if (config[k] !== v && !(k === "desktopLayoutSizes" && v === "")) config[k] = v;
        });
}

// Is this what the settings are now (on page, where not saved yet)?
function isCurrent(config, page, profile, home) {
    return settingKeys(config).every(function (k) {
        if (changedInUse.indexOf(k) >= 0) return true;
        var now = page && ("cfg_" + k) in page ? page["cfg_" + k] : config[k];
        var then = settingValue(config, profile, k, home);
        // (a folder can be a plain path, written by hand, or a file URL)
        return _isFolder(k) ? _shortFolder(now, home) === _shortFolder(then, home) : now === then;
    });
}

// An open popup takes the sizes saved for it only when told to (main.qml, FullView's
// _settingsReplaced). Last of all, once every setting is in place.
function markReplaced(config) { config.settingsReplaced = String(Date.now()); }

// ── Locations ──
// A coordinate: a number, or one as text, which the rest of the widget takes as well;
// NaN for anything else, an empty text too (Number("") is 0).
function _coord(v, limit) {
    var n = typeof v === "number" || (typeof v === "string" && v.trim() !== "") ? Number(v) : NaN;
    return Math.abs(n) <= limit ? n : NaN;
}
function _place(p) {
    if (!p || typeof p !== "object") return null;
    var lat = _coord(p.lat, 90), lon = _coord(p.lon, 180);
    if (isNaN(lat) || isNaN(lon)) return null;
    var out = { name: cleanName(p.name), lat: lat, lon: lon, 
                tz: typeof p.tz === "string" && /^[\w+\-\/]{1,64}$/.test(p.tz) ? p.tz : "" };
    if (p.starred) out.starred = true;
    return out;
}
function _places(json) {
    try {
        var list = JSON.parse(json || "[]");
        return Array.isArray(list) ? list.map(_place).filter(function (p) { return p !== null; }) : [];
    } catch (e) {
        return [];
    }
}
// The location a profile was saved with, or null.
function _ownPlace(profile) {
    var l = profile.locations || {};
    return l.locationConfigured === true
        ? _place({ name: l.locationName, lat: l.latitude, lon: l.longitude, tz: l.locationTimezone }) : null;
}
function hasLocations(profile) {
    return _ownPlace(profile) !== null || _places((profile.locations || {}).savedLocations).length > 0;
}
// The profile's location becomes the widget's, and its saved ones join those already
// there: none is lost, whichever list is the newer one.
function applyLocations(config, profile) {
    var own = _ownPlace(profile), list = _places(config.savedLocations), stars = 0;
    _places((profile.locations || {}).savedLocations).forEach(function (p) {
        // the same place: as near as the Location page takes for one
        if (!list.some(function (q) { return Math.abs(p.lat - q.lat) < 0.01 && Math.abs(p.lon - q.lon) < 0.01; }))
            list.push(p);
    });
    list.forEach(function (p) { if (p.starred && ++stars > maxFavorites) delete p.starred; });
    config.savedLocations = JSON.stringify(list.filter(function (p) { return p.starred; })
                                   .concat(list.filter(function (p) { return !p.starred; })));
    if (!own) return;
    config.locationName = own.name;
    config.latitude = own.lat;
    config.longitude = own.lon;
    config.locationTimezone = own.tz;
    config.locationConfigured = true;
}

// ── Undo ── everything as it is now, locations too, and back to it
function snapshot(config) {
    var all = {};
    settingKeys(config).concat(locationKeys).forEach(function (k) { all[k] = config[k]; });
    return all;
}
function restore(config, all) {
    for (var round = 0; round < 2; ++round)
        for (var k in all) if (config[k] !== all[k]) config[k] = all[k];
}

// ── Names, the list and the files ──
// One line of plain text: names are shown in places that would read markup.
function cleanName(name) {
    return (typeof name === "string" ? name : "").replace(/[\u0000-\u001f\u007f<>]+/g, " ")
        .replace(/\s+/g, " ").trim().slice(0, maxName).trim();
}
function indexOfName(list, name) {
    var n = cleanName(name).toLowerCase();
    for (var i = 0; i < list.length; ++i) if (list[i].name.toLowerCase() === n) return i;
    return -1;
}
// "Evening", or "Evening (2)" where the list has an Evening already. A long name is cut
// to make room for the number: cut off as a name's end is, it made no new name, ever.
function freeName(list, name) {
    for (var n = 2, out = name; indexOfName(list, out) >= 0; ++n) {
        var end = " (" + n + ")";
        out = name.slice(0, maxName - end.length).trim() + end;
    }
    return out;
}
function _profile(p) {
    if (!p || typeof p !== "object" || !p.settings || typeof p.settings !== "object"
            || Array.isArray(p.settings)) return null;
    return { name: cleanName(p.name) || "KlimeWeather", saved: typeof p.saved === "string" ? p.saved : "",
             version: typeof p.version === "string" ? p.version : "", settings: p.settings,
             locations: p.locations && typeof p.locations === "object" ? p.locations : {} };
}
function parseList(json) {
    try {
        var list = JSON.parse(json || "[]");
        return Array.isArray(list) ? list.map(_profile).filter(function (p) { return p !== null; }) : [];
    } catch (e) {
        return [];
    }
}

function fileText(profile, withLocations) {
    var out = { app: "KlimeWeather", format: fileFormat, version: profile.version, name: profile.name,
                saved: profile.saved, settings: profile.settings };
    if (withLocations) out.locations = profile.locations;
    // The text goes through a text document on its way out and in again, which turns
    // the no-break space into a plain one and the line separators into line breaks.
    return JSON.stringify(out, null, 2).replace(/[\u007f-\u00a0\u2028\u2029\ufdd0-\ufdef\ufff9-\uffff]/g, function (c) {
        return "\\u" + ("000" + c.charCodeAt(0).toString(16)).slice(-4);
    }) + "\n";
}
// { profile }, or { error }: "newer" for a format this widget doesn't know, "foreign"
// for anything that is no profile.
function parseFile(text) {
    var o;
    try { o = JSON.parse(text); } catch (e) { return { error: "foreign" }; }
    if (!o || o.app !== "KlimeWeather" || typeof o.format !== "number") return { error: "foreign" };
    if (o.format > fileFormat) return { error: "newer" };
    var p = _profile(o);
    return p ? { profile: p } : { error: "foreign" };
}
