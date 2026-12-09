# Notes for Claude

- Start with `README.md` (architecture, sync, MPG rules) and `AppStore/RELEASE.md` (App Store
  status, what's left, how to ship). Keep the status table in RELEASE.md current.
- XcodeGen project: edit `project.yml`, never the `.xcodeproj`; run `xcodegen generate` after
  adding or removing files.
- Logic belongs in `FuelLogCore` with Swift Testing tests (`cd FuelLogCore && swift test`); the
  app target is SwiftUI views.
- One multiplatform target (iOS, iPadOS, macOS). Build both before committing UI changes.
- Debug-only switches: `FUELLOG_ROOT`, `FUELLOG_LOCAL`, `FUELLOG_IMPORT`, `FUELLOG_SCREENSHOTS`,
  `FUELLOG_SELECT`, demo mode (`Documents/use-demo`). See `AppStore/README.md` and RELEASE.md.
- Never run demo or screenshot builds against the real app container or the user's iCloud log.
- Ask before submitting to App Review, replying to Apple, or anything else sent from App Store
  Connect.
