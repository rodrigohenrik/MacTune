#!/bin/bash
# Publishes a new MacTune release.
# Usage: Tools/release.sh X.Y.Z
#
# Steps: checks, bump version in Info.plist, date the CHANGELOG, build, verify, commit, tag,
# push, and create the GitHub release with MacTune.dmg attached. Asks before publishing.
# Requires: git, gh (authenticated), python3, Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."

V="${1:-}"
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Usage: Tools/release.sh X.Y.Z (for example 1.1.0)"; exit 1; }

[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || { echo "Run on the main branch."; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Working tree is not clean. Commit or stash first."; exit 1; }
git fetch -q origin
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "main is not in sync with origin/main."; exit 1; }
if git rev-parse "v$V" >/dev/null 2>&1; then echo "Tag v$V already exists."; exit 1; fi

NOTES="$(awk '/^## \[Unreleased\]/{f=1;next} /^## \[/{f=0} f' CHANGELOG.md | sed '/./,$!d')"
[ -n "$NOTES" ] || { echo "CHANGELOG.md has nothing under [Unreleased]."; exit 1; }

CUR="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' Info.plist)"
echo "Current version: $CUR (build $BUILD)  ->  New version: $V (build $((BUILD + 1)))"
echo
echo "Release notes:"
echo "$NOTES"
echo

python3 Tools/check_strings.py

/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $V" Info.plist
/usr/libexec/PlistBuddy -c "Set CFBundleVersion $((BUILD + 1))" Info.plist
python3 - "$V" "$(date +%Y-%m-%d)" <<'PY'
import sys
v, d = sys.argv[1], sys.argv[2]
s = open("CHANGELOG.md", encoding="utf-8").read()
s = s.replace("## [Unreleased]\n", f"## [Unreleased]\n\n## [{v}] - {d}\n", 1)
open("CHANGELOG.md", "w", encoding="utf-8").write(s)
PY

chmod +x build.sh
./build.sh

APPBIN="dist/MacTune.app/Contents/MacOS/MacTune"
codesign --verify --deep --strict dist/MacTune.app
hdiutil verify dist/MacTune.dmg >/dev/null
echo "Architectures: $(lipo -archs "$APPBIN")"
BUILT="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' dist/MacTune.app/Contents/Info.plist)"
[ "$BUILT" = "$V" ] || { echo "Built app reports $BUILT, expected $V."; exit 1; }

SHA="$(shasum -a 256 dist/MacTune.dmg | cut -d' ' -f1)"
{ echo "$NOTES"; sed "s/{{SHA}}/$SHA/" Tools/release-notes-footer.md; } > dist/release-notes.md

echo
echo "Ready: MacTune $V, SHA-256 $SHA"
read -r -p "Commit, tag v$V, push and publish the release? [y/N] " ANS
if [ "$ANS" != "y" ] && [ "$ANS" != "Y" ]; then
  git checkout -- Info.plist CHANGELOG.md
  echo "Cancelled. Version bump reverted."
  exit 1
fi

git add Info.plist CHANGELOG.md
git commit -q -m "Release v$V"
git tag -a "v$V" -m "MacTune $V"
git push -q origin main "v$V"
gh release create "v$V" dist/MacTune.dmg --title "MacTune $V" --notes-file dist/release-notes.md --latest
echo "Published: https://github.com/rodrigohenrik/MacTune/releases/tag/v$V"
