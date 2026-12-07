# App Store assets

## Screenshots

Ready to upload, at Apple's required sizes, opaque PNG:

| Folder | Size | Use for |
|---|---|---|
| `Screenshots/iPhone 6.9in` | 1320 × 2868 | iPhone (App Store Connect scales these to smaller iPhones) |
| `Screenshots/iPad 13in` | 2752 × 2064 | iPad (scaled to smaller iPads) |
| `Screenshots/Mac` | 2880 × 1800 | Mac |

Upload in file-name order. `Screenshots/Uncaptioned` has the raw captures for a website or press.

All screenshots use a made-up demo garage (`Tools/make_demo_garage.py`), not real data.

## Regenerating after UI changes

1. `python3 Tools/make_demo_garage.py <dir>` writes `demo.csv` and reminder files.
2. Run a Debug build with these environment variables:
   - `FUELLOG_IMPORT=<dir>/demo.csv` imports the demo garage at launch.
   - `FUELLOG_LOCAL=1` (simulator) or `FUELLOG_ROOT=<folder>` (Mac) keeps it out of iCloud.
   - `FUELLOG_SCREENSHOTS=1` hides the storage footer.
   - Mac only: `FUELLOG_SNAPSHOT_DIR=<folder>`, then Debug › Save Window Snapshot (⌃⌥⌘S).
     The new macOS sidebar can't be captured this way, so hide the sidebar first.
   Copy the `rem-*.json` files into the store's `Reminders` folder to show reminders.
3. Simulator status bar: `xcrun simctl status_bar <device> override --time 9:41 --batteryState discharging --batteryLevel 100`.
4. Capture with `xcrun simctl io <device> screenshot file.png`.
5. Frame: `swiftc -O Tools/frame_screenshot.swift -o frame` then
   `./frame in.png out.png 1320 2868 light "Title" "Subtitle"` (use `dark` for dark-mode shots).

## Captions used

1. **Every car you drive** · Your cars, rentals and past cars, all in one place.
2. **Is your dashboard honest?** · Compare the trip computer with real MPG, tank by tank.
3. **See trends. Stay ahead.** · MPG for every tank, and reminders before service is due.
4. **Real MPG as you fill up** · Log a tank in seconds and see the result instantly.
5. **Beautiful in the dark** · Full dark mode on iPhone, iPad and Mac.
