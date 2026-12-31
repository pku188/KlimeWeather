# KlimeWeather

Weather widget for KDE Plasma 6, without the noise.

Multiple forecast sources, three layouts, and readouts you choose.

This is a fork of [Bare Weather](https://github.com/bvlthvzvr/BareWeather), preserving its strict privacy principles while adding quality-of-life improvements.

<img alt="klime-weather-1" src="https://pkucaj.com/github/img/klime-weather-1.png" />

## Features

### Multiple weather sources

- **MET Norway** and 16 **Open-Meteo** forecast models (global and regional) — switch between your default and alternative forecasts directly from the source button in the popup.

### Three layouts, one click apart

- **Forecast** — daily tabs showing the date, high/low and (optionally) the day's precipitation over a scrollable strip of hourly cards, each with up to four readings of your choice. Click any card to open that hour in the Details view.
- **Graph** — a temperature curve and precipitation band showing hourly readings in a 12-, 24-, or 48-hour view (with sunrise/sunset markers and day buttons), plus a multi-day High/Low overview zoom showing all forecast days (up to 10) at a glance. Click any day in the overview to jump straight into its hourly curve.
- **Details** — all Weather Elements for a single hour at a glance, along with that hour's condition and temperature, animated pressure and air-quality gauges, a wind compass, and the sun and moon moving along their arcs across the sky.

### Readouts you pick

- Up to **10 days** of forecast with a wide range of **Weather Elements**: air pressure, air quality, cloud cover, date, dew point, feels like, high/low temperature, humidity, moon phase, moonrise/moonset, pollen, hourly or daily precipitation, snowfall, sunrise/sunset, sunshine, UV index, visibility, and wind (with a direction arrow).
- Pick what the header and the hourly cards show, line by line, and give any line **fallbacks** for when its element has nothing to show — e.g. snowfall → precipitation amount → UV index.
- Display any Weather Elements on your **panel**, arranged in any order via drag-and-drop. On a vertical panel, they automatically wrap onto multiple lines.
- Customizable units and time format, following your system locale by default.

### Customization & extras

- **Adaptive styling** — colors follow your system color scheme, with adjustable background transparency.
- **Meteocons icons in four styles** — fill, flat, line, or monochrome, animated or static. Your system icon theme or a custom folder of your own icons works too.
- **Personalize almost anything** — nearly every text element has its own font-size setting, and each layout offers additional customization options.
- **Severe-weather alerts** — official warnings via the KDE FOSS Public Alert Server, filtered to your chosen minimum severity, with optional desktop notifications for each new alert.
- **Saved locations with favorites** — search by name, enter coordinates manually, or detect your location automatically.
- **Scroll through the forecast** — use the mouse wheel to step through hours and days, with step distance and speed configurable per view. Hover anywhere along the graph to inspect that hour's conditions.
- **Exact wind direction arrow** — a crisp, resizable arrow that rotates to the exact reported angle instead of snapping to fixed compass points.

### Faster and smoother

- **Icons are vectors, not video** — animated icons use Meteocons' own SVG animations played by Qt Quick instead of 3 MB of pre-rendered WebP frames. The widget package is over four times smaller and the popup opens noticeably faster. Each distinct icon is rendered once and shared across all matching weather slots.
- **Never opens empty** — the last forecast is cached on disk, so after a reboot the widget displays weather right away instead of waiting for the network. If a fetch fails, it lets you know and keeps retrying.
- **Instant layout switching** — hidden layouts warm up in the background after the popup first opens, keeping login lightweight while making layout switches instant with no blank frames.
- **Smooth threaded graph rendering** — the graph curve is painted on a dedicated background thread (skipping unneeded passes when dry or snow-free), keeping scrolling and dragging fluid without blocking the UI.
- **Conditional refreshes** — when a forecast hasn't changed, the server responds with just a few bytes instead of resending the full payload.

## Install

### KDE Store

Right-click your panel or desktop → **Add Widgets…** → **Get New Widgets** → **Download New Plasma Widgets**, then search for **KlimeWeather**.

### From a release file

1. Download the latest plasmoid from the [Releases](https://github.com/pku188/KlimeWeather/releases) page.
2. Install it using either:
   - **GUI:** Right-click panel or desktop → **Add Widgets…** → **Get New Widgets** → **Install Widget from Local File…**
   - **Terminal:**
     ```bash
     kpackagetool6 --type Plasma/Applet --install KlimeWeather.plasmoid
     ```

### Upgrade from an older version

```bash
kpackagetool6 --type Plasma/Applet --upgrade KlimeWeather.plasmoid
systemctl --user restart plasma-plasmashell
```

### Build from source

```bash
git clone https://github.com/pku188/KlimeWeather.git
cd KlimeWeather
python3 tools/build-plasmoid.py
```

## Credits

- Fork of [Bare Weather](https://github.com/bvlthvzvr/BareWeather)
- Weather, air quality, and pollen data from [Open-Meteo](https://open-meteo.com) (including Copernicus Atmosphere Monitoring Service data)
- Weather data from [MET Norway](https://www.met.no/en)
- Icons derived from [Meteocons](https://github.com/basmilius/meteocons) by Bas Milius (MIT). See `contents/icons/*/ATTRIBUTION.md` for details.
- Severe-weather alerts via the [KDE FOSS Public Alert Server](https://invent.kde.org/webapps/foss-public-alert-server) (AGPL)
- Automatic location detection via [Mullvad](https://mullvad.net)

## License

GPL-2.0-or-later — see [LICENSE](LICENSE).
