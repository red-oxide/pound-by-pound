<!--
SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
SPDX-License-Identifier: MPL-2.0
-->

# Pound by Pound

An iOS app for tracking weight toward a goal, one milestone at a time: milestones every few pounds or as percentages, with a forecast of when you'll reach each one. Weigh-ins come from Apple Health, so a smart scale whose app syncs to Health shows up automatically.

## Features

- **Apple Health**: reads body mass, body fat %, lean body mass and BMI, and saves manual entries back to Health. A HealthKit observer with background delivery refreshes the app (and fires milestone notifications) soon after a scale app syncs a new weigh-in.
- **Trend weight**: an exponentially smoothed average (the Hacker's Diet trend, adjusted for gaps between weigh-ins), so day-to-day water swings don't decide your progress. Smoothing is light, medium or heavy (20, 10 or 5% a day), or a plain 7-day average. When the scale logs several readings in one day, only the earliest counts. Progress and milestones can go by the trend or by the scale reading itself.
- **Milestones**, in one of three modes:
  - *% of the way to goal*: by default 10, 25, 50, 75 and 90%, then the goal itself.
  - *% of body weight*: by default 5, 10, 15 and 20% of your starting weight; any past the goal are skipped.
  - *Every set amount*: a milestone every 5 lb (or 2 kg, or any step you choose) from your start, then the goal.
    A milestone counts as reached when the **trend** crosses it, and you get a local notification when that happens.
- **Forecast**: fitted to your daily weigh-ins from the last 2, 4, 8 or 12 weeks, 6 months, a year, or everything since your start as a straight line, a weighted line (recent weeks count more), slowing (the same percentage every week) or a curve. It gives a projected date, with a likely range, for every unreached milestone and for the goal, and draws a dashed forecast on the chart. With an optional target date, it also shows the pace you need and how many days ahead or behind you are.
- **Body composition**: chart body fat %, lean mass and BMI alongside weight, and see how the change since your start splits between fat and lean mass.
- **Widgets**: a small home-screen ring with your trend weight and what's left to go, a medium "Next milestone" widget with its projected date and the goal date, and lock-screen circular, rectangular and inline versions. The app writes a snapshot to a shared App Group after each refresh (including background Health deliveries), and the widgets read it from there.
- Works for gaining as well as losing.
- lb or kg (defaults to your region).

## Not medical advice

Forecasts and milestone dates are estimates from your own weigh-ins. They are
not medical advice. Talk to a doctor before starting a weight-loss plan.

## Smart scale setup

Most smart scales have no public API, so the scale's own app is the bridge. In it, turn on Apple Health sync for weight, body fat %, lean body mass and BMI. The scale's app then writes each weigh-in to Health, and this app reads it from there.

## Building

Needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
just open      # xcodegen, then open SeventhInning.xcodeproj
```

Set your team under Signing & Capabilities, or `DEVELOPMENT_TEAM` in
`project.yml`. The app and the widget extension share the App Group
`group.org.red-oxide.7th-inning`; with automatic signing Xcode registers it the
first time you build to a device. HealthKit needs a real device for real data.
The simulator works if you add sample weights in its Health app.

The math (trend, forecast, milestones, schedule) lives in a Foundation-only
package, `Packages/SeventhInningCore`, with its own tests that run with SwiftPM
on Linux or a Mac (`just test`).

## Layout

```
project.yml                     XcodeGen spec (Info.plists + entitlements generated)
Packages/SeventhInningCore/     pure-Swift logic + XCTest, shared by app and widgets
  Sources/.../Models.swift      units, samples, metrics, goal
  Sources/.../Analysis.swift    daily readings, trend, projection, milestones, composition
  Sources/.../Snapshot.swift    widget snapshot + App Group store
  Sources/.../Formatting.swift  weight and date formatting
SeventhInning/
  SeventhInningApp.swift        app + delegate (registers the Health observer at launch)
  AppModel.swift                observable state, persistence, notifications, widget updates
  Services/HealthKitService.swift  HealthKit reads/writes/observer
  Views/                        Today, Milestones, History, Settings, goal editor, chart
  Assets.xcassets/AppIcon       1024 px app icon (single size; iOS scales it)
SeventhInningWidgets/           WidgetKit extension: Progress (small + lock screen), Next Milestone (medium)
assets/app-icon.svg             icon source; re-export with
                                rsvg-convert -w 1024 -h 1024 assets/app-icon.svg -o AppIcon-1024.png
nix/                            flake-parts modules: dev shell, devfmt languages, reuse check
```

## Development

```sh
just           # list the recipes
just fmt       # swift-format and the other formatters (devfmt's treefmt setup)
just verify    # check formatting, then nix flake check (formatting, reuse lint)
just update    # relock the Nix pins (tack)
```

Nix inputs are pinned with [tack](https://github.com/manic-systems/tack) in
`.tack/pins.toml`, not flake inputs, so there is no `flake.lock`. The
`update-pins` workflow relocks them daily and commits the new lock to master.

Changes are recorded in [CHANGELOG.md](CHANGELOG.md). Versions are calendar
versions, `YY.MINOR.PATCH` (26.0.0, then 26.0.1, 26.1.0, and 27.0.0 in January).
A release sets `MARKETING_VERSION` in `project.yml` to it and
`CURRENT_PROJECT_VERSION` to the same as digits, with MINOR and PATCH as three
each (26000000 for 26.0.0, 26001002 for 26.1.2), and is tagged
`vYY.MINOR.PATCH`. Pushing the tag builds the iOS app and uploads it to
TestFlight (`.github/workflows/testflight.yml`).

## License

Pound by Pound is [REUSE](https://reuse.software) compliant; every file states
its license in an SPDX header or in `REUSE.toml` (`reuse lint` checks this, also
in `nix flake check`).

- The app, build files and docs are licensed under the
  [Mozilla Public License 2.0](LICENSES/MPL-2.0.txt). It keeps changes to its
  files open while allowing distribution through the App Store, which the GPL
  does not.

- The app icon (`assets/app-icon.svg` and its rendered PNG in
  `SeventhInning/Assets.xcassets/AppIcon.appiconset`) is licensed under
  [Creative Commons Attribution-ShareAlike 4.0](LICENSES/CC-BY-SA-4.0.txt).

- tack's vendored resolver (`.tack/default.nix`) is tack's, under the
  [European Union Public Licence 1.2](LICENSES/EUPL-1.2.txt).

### Name and logo

The Pound by Pound name and icon identify the Pound by Pound project. The
licenses above cover copyright, not trademarks: you're welcome to use the icon
to refer to Pound by Pound, but forks and derived apps must use their own name
and icon.
