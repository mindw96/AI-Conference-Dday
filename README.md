# Dday

Dday keeps AI conference deadlines close at hand on macOS, iPhone, iPad, and
Android.

Use it as a quiet macOS menu bar countdown or a Home Screen widget for the
deadline you care about most. iPhone also supports Lock Screen widgets.

[한국어 README](README.ko.md)

## Preview

<p align="center">
  <img src="docs/assets/menubar-preview.png" alt="Dday macOS menu bar badge showing AAAI D-62" width="320">
  <img src="docs/assets/widget-home-preview.png" alt="Dday iPhone Home Screen widgets showing AAAI D-43" width="220">
  <img src="docs/assets/widget-lock-preview.png" alt="Dday iPhone Lock Screen widgets showing AAAI D-43" width="220">
</p>

## Platform Guides

| Experience | Platform | Guide |
| --- | --- | --- |
| Menu Bar D-Day | macOS | [Menu Bar D-Day for macOS](docs/MENUBAR_DDAY.md) |
| Widget D-Day | iPhone, iPad | [Widget D-Day for iPhone and iPad](docs/WIDGET_DDAY.md) |
| Android D-Day | Android | [Dday for Android](Apps/Android/README.md) |

## Features

- Curated AI conference deadline list grouped by Machine Learning, Computer Vision, NLP, and General AI.
- Local-time D-Day calculation with AoE deadline support.
- User-selected main D-Day for the app and widgets.
- Custom D-Days for deadlines that are not in the conference list.
- System Calendar export on iPhone, iPad, and Android for submission deadlines
  and multi-day conference periods.
- Optional on-device reminders on iPhone and iPad for the selected deadline and
  custom D-Days.
- Korean, English, and system-language modes.
- Local-first settings and custom data.
- Manual conference list update from the public GitHub dataset.

## Using 1.6.0

- Combine a conference name, full title, city, year or field in a search such as
  \`ACL 2027 Kyoto\`. Home and Conferences search across all fields and remember
  your selected fields when you clear the search.
- **Paper submissions only** includes abstracts, registration, full papers and ARR
  submissions. Select responses, commitments, decisions or camera-ready dates separately.
- On iPhone, iPad and Mac, combine calendar filters for series and event type.
  On Mac, open the conference calendar and press ⌘F to find and jump to an event.
- Edit a custom deadline without losing its selection. Leave the time unspecified
  or choose AoE, UTC, your device zone or a city. Timed entries preview the date
  and time in Korea and on your device. A web link and notes are optional.
- Each conference shows when its source was checked. Settings or the Mac update
  menu shows when this device last downloaded and saved the catalog.
- On Mac, choose **Open at Login** to enable automatic launch. The menu opens
  System Settings if the operating system requires approval.

## Distribution

- iPhone and iPad: distributed through the App Store.
- macOS: distributed through signed and notarized GitHub Releases.
- Android: under active development and preparing for Google Play internal
  testing.

Current macOS releases require Apple Silicon.

Download the macOS app from the
[latest GitHub Release](https://github.com/mindw96/AI-Conference-Dday/releases/latest).

## Repository Layout

```text
Dday/
  Apps/
    Android/                # Android app and home-screen widget
    Mobile/                 # iPhone/iPad app and WidgetKit extension
  Checks/
    DdayCoreChecks/          # lightweight validation runner
  Sources/
    DdayCore/                # shared models, data loading, and D-Day logic
    DdayApp/                 # macOS menu bar app
  data/
    conferences.json         # public conference deadline dataset
  docs/
  scripts/
```

`DdayCore` is shared across Apple platforms. The Android app implements the same
deadline rules in Kotlin, and every platform reads the canonical public
conference dataset from `data/conferences.json`.

## Development

Build the Swift package:

```bash
swift build
```

Run the core data and calculation checks:

```bash
swift build --product DdayCoreChecks
.build/debug/DdayCoreChecks
```

Build the macOS app bundle:

```bash
./scripts/build_app.sh
```

Build the iPhone/iPad app from Xcode:

```text
Apps/Mobile/DdayMobile.xcodeproj
```

Build and test the Android app:

```bash
cd Apps/Android
./scripts/build_debug.sh
```

For release work, see:

- [macOS Signing and Notarization](docs/MACOS_NOTARIZATION.md)
- [Release Guide](docs/RELEASE_GUIDE.md)
- [TestFlight Preparation Guide](docs/TESTFLIGHT_PREP.md)

## Data

The public conference list lives in:

```text
data/conferences.json
```

Every conference entry should include a source URL and the date when the source
was checked. When correcting a conference, update its `sourceCheckedAt` field
(`YYYY-MM-DD`). Apple and Android compare the latest check date in each catalog
and use the bundle only if it is newer. The cache wins ties, so corrections
that share the same latest date cannot be distinguished.

## Privacy

Dday is local-first. It does not require accounts, collect analytics, or include
tracking SDKs. See [Privacy](docs/PRIVACY.md).

## License

TBD.
