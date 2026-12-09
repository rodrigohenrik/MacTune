# Changelog

All notable changes to MacTune are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/): MAJOR for breaking changes, MINOR for new features, PATCH for fixes.

Add every user-visible change under **Unreleased** as you work. `Tools/release.sh` turns that section into the next version.

## [Unreleased]

## [1.2.0] - 2026-12-08

### Added

- Processes: new graphical view (default) with a treemap of memory by app, a share bar, app icons and a details panel with the Close app action. The classic list is one click away.

### Fixed

- Alerts: notifications are now shown even while MacTune is the active app, so "Test notification" works. The test now tells you when macOS has notifications blocked or the alert style set to None, and opens System Settings on request. New `MacTune --test-notification` command prints the permission state.

### Changed

- New **Settings** section in the sidebar gathers every app preference: language, open at login, updates, cache rules, protected folders, alerts and speed test engine. Cleaning now only holds the cleaning functions.
- Dates and times follow the regional format of the Mac (order, month names, 12/24 hour), in any app language.

## [1.1.0] - 2026-12-08

### Added

- Spanish interface (Español), selectable in Cleaning, Settings. `Tools/check_strings.py` now validates every language and its format placeholders.
- Update notifications: MacTune checks GitHub Releases once a day, shows an update card in the sidebar and in the menu bar popup, and sends one system notification per new version. It never downloads or installs anything by itself. It can be turned off in Cleaning, Settings, or checked on demand with **Check now**.
- `MacTune --check-update [version]` command to test the update check from the terminal.
- `Tools/release.sh` to bump the version, build, tag and publish a release.

### Changed

- README, CONTRIBUTING and release process updated.

## [1.0] - 2026-12-04

### Added

- Live monitor with history: CPU, per-core load, memory pressure, swap, disk and network.
- Safe cleanup with dry run, and a measured optimization with before and after numbers.
- Processes grouped by app, startup items, large files, app uninstaller and alerts.
- Menu bar popup with clock, usage bars and shortcuts.
- Interface in English and Portuguese (BR), selectable inside the app.
- Universal build for Apple Silicon and Intel, with a styled DMG installer.
