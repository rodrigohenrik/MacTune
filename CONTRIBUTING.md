# Contributing to MacTune

Thanks for your interest. Bug reports, translations and focused pull requests are welcome.

## Before you start

- For anything bigger than a small fix, open an issue first so we can agree on the approach.
- Security problems must not go in public issues. See [SECURITY.md](SECURITY.md).
- Be kind. See the [Code of Conduct](CODE_OF_CONDUCT.md).

## License of contributions

MacTune is source-available under the [PolyForm Noncommercial License 1.0.0](LICENSE.md). By submitting a contribution you agree that it is licensed under the same license, and you allow the maintainer to also distribute it under other terms, for example a commercial license.

## Build and check

Requirements: macOS 13 or later and the Xcode Command Line Tools.

```bash
# type-check only (fast)
swiftc -swift-version 5 -parse-as-library -target x86_64-apple-macos13.0 -typecheck Sources/*.swift

# every L("...") key must exist in every language file, with matching placeholders
python3 Tools/check_strings.py

# full build: universal app (arm64 + x86_64), local signature and DMG in dist/
./build.sh

# faster build for your own architecture only
ARCHS=$(uname -m) ./build.sh
```

A universal build takes about five minutes. Do not run two builds at the same time.

## Code guidelines

- Swift 5 language mode, SwiftUI, no external dependencies.
- Code, comments, commit messages and identifiers in English.
- Anything that deletes files must stay inside the user's home folder, have a dry run first, and prefer the Trash over permanent deletion.
- Keep the layout working without scrolling on the main screens (Cleaning and Large files may scroll).

## Translations

- English is the source language. The English text is the key: write `L("Some text")` in Swift, never hard-coded user-facing strings.
- Translations live in `Resources/<language>.lproj/Localizable.strings`. Portuguese (pt-BR) and Spanish (es) exist. To add a language, create a new `.lproj` folder with the same keys, add it to `CFBundleLocalizations` in `Info.plist`, and add it to the `AppLanguage` enum in `Sources/I18n.swift`. Other languages are welcome.
- Use `%@` for text and `%ld` for integers in format strings, and keep placeholders in the same order.
- Run `python3 Tools/check_strings.py` before opening the pull request.

## Pull requests

- One topic per pull request, with a short description of what changed and why.
- Say which Mac and macOS version you tested on.
- UI changes: include a screenshot, with any personal data (network names, IPs, usernames, app lists) hidden.

## Versions and releases (maintainers)

- Versioning follows [Semantic Versioning](https://semver.org/): PATCH for fixes, MINOR for new features, MAJOR for breaking changes.
- Every user-visible change goes under `## [Unreleased]` in `CHANGELOG.md`, in the same commit as the change.
- To publish: `Tools/release.sh X.Y.Z` from a clean, up-to-date `main`. It bumps `Info.plist`, dates the changelog, builds the universal DMG, verifies it, tags `vX.Y.Z` and creates the GitHub release with `MacTune.dmg` attached, after asking for confirmation.
- Installed copies detect the new release through the GitHub Releases API, so always publish with the tag format `vX.Y.Z` and keep the asset name `MacTune.dmg`.
