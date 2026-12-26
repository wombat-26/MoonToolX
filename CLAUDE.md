# MoonToolX

SwiftUI app for macOS 26+ with a WidgetKit widget (three sizes), plus an app for Apple TV (tvOS 26+).
It shows the Earth–Moon distance to the second (center to center and from the user's location), the Moon
phase as an image rendered at runtime, rise and set times and a ±14-day distance chart. Swift 6, Xcode 27.
Personal, project-specific notes for the owner are in `CLAUDE.local.md` (not in git).

## Layout
- `Shared/`: code used by app, widget (and Apple TV): `Astronomy.swift` (ephemeris, phases, topocentric,
  supermoon logic), `MoonAspect.swift` (libration), `MoonRenderer.swift` (Moon image), `SharedViews.swift`,
  `WidgetViews.swift`, `DemoClock.swift` (screenshot demo mode, debug only), `Localizable.xcstrings`,
  data `moon_de440.bin`, `moon_map_2k.jpg`, `moon_map_4k.jpg`.
- `App/`: macOS app (`MoonToolXApp.swift`, `HelpView.swift` quick guide, `LocationModel.swift`, `SplitFlap.swift`,
  `InfoPlist.xcstrings`, Liquid Glass icon `AppIcon.icon`).
- `Widget/`: widget extension. `Config/`: entitlements (App Sandbox + location), `Version.xcconfig`, DMG layout.
- `Tools/`: verification and generators (see README "When do the tools need to run?").
- The project uses synchronized folders (`PBXFileSystemSynchronizedRootGroup`): new files in these folders join
  their targets automatically; per-target exclusions are exception sets in `project.pbxproj`.

## Build and check
- Build: `xcodebuild -project MoonToolX.xcodeproj -scheme MoonToolX -configuration Debug -destination "platform=macOS" build`
- Every build through the MoonToolX scheme bumps `CURRENT_PROJECT_VERSION` in `Config/Version.xcconfig`
  (pre-action `Tools/bump_build.sh`). After test builds, restore it: `git checkout Config/Version.xcconfig`.
- Astronomy cross-check (run after changes to `Astronomy.swift` or `MoonAspect.swift`):
  `swiftc -O Shared/Astronomy.swift Shared/MoonAspect.swift Tools/main.swift -o /tmp/moonverify && /tmp/moonverify`
- Demo mode for screenshots (debug builds only): launch arguments `-DemoDate 2026-12-24T02:30:00+01:00`,
  `-DemoLocation 48.1374,11.5755`, `-DemoWidgetPreview YES` (Mac), plus `-moonSkyView YES|NO`,
  `-AppleLanguages "(de)" -AppleLocale de_DE`, `-ApplePersistenceIgnoreState YES`.
- Release outside the App Store: `zsh Tools/release.sh` (Developer ID, notarization, DMG + ZIP in `build/release/`).

## Localization
- English is the source language; translations in 7 languages: de, en, es, fr, it, nl, ja.
- Write new UI strings in English in code, then add all six translations to the String Catalog.
- Edit `.xcstrings` files by inserting only the new keys; don't re-serialize the whole file. Xcode's format is
  2-space indent, `"key" : value`, keys sorted.
- Xcode sometimes rewrites catalogs during archive and sets reviewed strings to `needs_review`; set them back
  to `translated` before committing.
- Follow Apple's own terms (Moon phases, Location Services, Edit Widgets…). German phase names stay astronomical
  ("Zunehmende Sichel", "Erstes Viertel"). French uses no-break spaces before ":", "?" and "›". German UI uses "Sie".

## Writing style for docs and texts
- Plain, precise sentences; sentence case for headings; no em dashes in English prose.
- README.md (English) and README.de.md (German) are kept in sync.

## Accuracy notes
- Ephemeris JPL DE440, valid 2020–2099. Rise/set: upper limb with 34′ refraction.
- Location altitude: CoreLocation altitude is used only if `verticalAccuracy > 0`, otherwise 0 m. Macs and Apple TV
  usually report none, so the distance from the user's location can be off by up to the site's altitude
  (Moon at zenith). A manual altitude setting is a known open idea.
