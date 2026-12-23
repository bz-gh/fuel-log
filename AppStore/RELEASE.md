# Releasing Tankful

Where the App Store release stands, and how to ship the next build. Update the status
section whenever something is submitted, approved or rejected.

## Status (updated Dec 22, 2026)

| Platform | Version | Build attached | State |
|---|---|---|---|
| iOS / iPadOS | 1.0 | 3 | **Waiting for Review** since Dec 8, 2026 (checked Dec 22: still queued, no new messages from Apple) |
| macOS | 1.0 | 3 (build 4 uploaded Dec 22, to be attached once processed) | **Unresolved Issues**: submitted Dec 7, rejected under Guideline 2.1; Apple's message has no reply yet |

History:
- Build 1 submitted, rejected under **Guideline 2.1 (Information Needed)**: Apple asked for a
  screen recording on a physical device and answers about purpose, setup, external services,
  regions, regulated content and in-app purchases. Answers: `ReviewReply.md` (also pasted into
  App Review Information › Notes).
- Build 3 (station picker, renamed to Tankful) uploaded for iOS and Mac on Dec 8, 2026. iOS
  resubmitted with the iPhone recording attached.

Left to do for the Mac:
1. Attach build 4 to macOS 1.0 once processed. If the upload says "Failed to Use Accounts", sign in
   again under Xcode › Settings › Accounts.
2. (Done Dec 22) `ReviewReply-Mac.md` is in App Review Information › Notes.
3. Record the Mac walkthrough (`RecordingRunbook.md`), attach it, reply to Apple's message, submit.

Since build 3, on `main` for the next build: the fill-up form works out the third of gallons,
price and total; home screen quick actions to log a fill-up per car; a summary after each new
fill-up; Settings › Region (units and currency); fuel typed with the decimal placed for you; Scan Pump removed (From Photo for receipts stays). Before submitting build 4, update the
listing's promotional text and description from `Listing.md` and the third iPhone screenshot
("Snap the pump"), which shows the removed feature.

## App Store Connect

- App: **Tankful: MPG & Car Toolbox**, Apple ID `6843880877`, bundle ID `com.brianzandy.FuelLog`
  (one universal-purchase app for iPhone, iPad and Mac), team `26H5ZKHUMW`.
- Listing text, keywords, privacy answers and URLs: `Listing.md`. Screenshots and creatives:
  `Screenshots/`, `Creative Assets/` (see `README.md` here).
- Support, privacy and marketing pages: `docs/`, served by GitHub Pages at
  https://bz-gh.github.io/fuel-log/.
- App Privacy: Data Not Collected. Location is used once, on device, only when the user taps
  Find Stations Near Me.
- No in-app purchases, accounts or sign-in.

## Shipping a new build

1. Bump `CURRENT_PROJECT_VERSION` in `project.yml` (and `MARKETING_VERSION` for a new version),
   then `xcodegen generate`.
2. Run the core tests: `cd FuelLogCore && swift test`.
3. Archive and upload each platform:

   ```bash
   xcodebuild -project FuelLog.xcodeproj -scheme FuelLog -configuration Release \
     -destination 'generic/platform=iOS' -archivePath build/iOS.xcarchive \
     -allowProvisioningUpdates archive
   xcodebuild -exportArchive -archivePath build/iOS.xcarchive \
     -exportOptionsPlist AppStore/Tools/export.plist -exportPath build/export-iOS \
     -allowProvisioningUpdates
   ```

   Repeat with `generic/platform=macOS` and `build/macOS.xcarchive` for the Mac.
   `export.plist` uploads straight to App Store Connect with automatic signing.
4. Wait for processing (an email, or Builds in App Store Connect shows VALID), attach the build
   to each platform's version, and submit.

## Recording for App Review

`RecordingRunbook.md` is the script. To show the sample garage instead of your own data on a
real iPhone, use a **Debug** build with demo mode:

1. Make the demo garage (`README.md` here, "Regenerating after UI changes", step 1), then copy
   it into the app's Documents as `demo/`, plus an empty file named `use-demo`:

   ```bash
   xcrun devicectl device copy to --device <device id> --domain-type appDataContainer \
     --domain-identifier com.brianzandy.FuelLog --source <demo folder> --destination Documents/demo
   ```

2. Install the Debug build. Every launch, including from the home screen, opens the demo garage,
   and automatic backups stay off.
3. Afterwards install a Release build (`-configuration Release`, then
   `xcrun devicectl device install app`). Release builds ignore demo mode, so the phone opens the
   real iCloud log again.

For the Mac, run an unsandboxed Debug copy with its own bundle ID (so it never touches the real
app's container) and `FUELLOG_ROOT=<demo folder>`, plus `-autoBackup NO -lockPrivateInfo NO`.
