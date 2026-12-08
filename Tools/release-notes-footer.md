
**Install**

1. Download `MacTune.dmg`, open it and drag MacTune to Applications. If you already have MacTune, choose Replace.
2. On first launch macOS blocks the app, because it is signed locally and not notarized. This is expected. Click **OK** (not Move to Trash), then:
   - **macOS 15 or later:** System Settings, Privacy & Security, scroll to Security, click **Open Anyway** next to the MacTune message and confirm with Touch ID or your password. Right-click, Open no longer works on macOS 15.
   - **macOS 14 or earlier:** right-click the app, choose Open and confirm.
   - **Terminal alternative:** `xattr -dr com.apple.quarantine /Applications/MacTune.app`

Requires macOS 13 or later. Universal build (Apple Silicon and Intel). Free for noncommercial use under the PolyForm Noncommercial License 1.0.0.

SHA-256 of `MacTune.dmg`: `{{SHA}}`
