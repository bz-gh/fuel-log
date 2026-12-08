# App Store assets

## Screenshots

Ready to upload, at Apple's required sizes, opaque PNG:

| Folder | Size | Use for |
|---|---|---|
| `Screenshots/iPhone 6.3in (required)` | 1206 × 2622 | iPhone (App Store Connect scales these to other iPhones) |
| `Screenshots/iPad 13in` | 2752 × 2064 | iPad (scaled to smaller iPads) |
| `Screenshots/iPhone Duo` | 2853 × 2007 | iPhone Duo open, if App Store Connect offers a Duo slot |
| `Screenshots/Mac` | 2880 × 1800 | Mac |

Upload in file-name order. `Screenshots/Uncaptioned` has the raw captures for a website or press.
`Creative Assets/` has the product page header and search results images (5244 × 2950).

All screenshots use a made-up demo garage, not real data. Card and license pictures are clearly
marked SAMPLE (`Tools/make_sample_cards.swift`).

## Regenerating after UI changes

1. `python3 Tools/make_demo_garage.py <dir>` writes `demo.csv` and reminder files. Import it once
   (below), then `swift Tools/make_sample_cards.swift <cards dir>` and
   `python3 Tools/make_demo_extras.py <log folder> <cards dir>` add vehicle details, events,
   expenses, drivers and card pictures.
2. Run a Debug build with these environment variables:
   - `FUELLOG_IMPORT=<dir>/demo.csv` imports the demo garage at launch.
   - `FUELLOG_LOCAL=1` (simulator) or `FUELLOG_ROOT=<folder>` (Mac) keeps it out of iCloud.
   - `FUELLOG_SCREENSHOTS=1` hides the storage footer.
   - `FUELLOG_SELECT=drivers` or a vehicle's name opens that page once loaded.
   - Mac only: `FUELLOG_SNAPSHOT_DIR=<folder>` with `FUELLOG_SNAPSHOT_AFTER=4` (or Debug › Save
     Window Snapshot, ⌃⌥⌘S). The macOS sidebar can't be captured, so add `FUELLOG_HIDE_SIDEBAR=1`.
     Build an unsandboxed copy with its own bundle ID for this so it can read the demo folder and
     never touches the real app's container (and pass `-autoBackup NO`).
   Copy the `rem-*.json` files into the store's `Reminders` folder to show reminders.
3. Simulator status bar: `xcrun simctl status_bar <device> override --time 9:41 --batteryState discharging --batteryLevel 100`.
4. Capture with `xcrun simctl io <device> screenshot file.png`.
5. Frame: `swiftc -O Tools/frame_screenshot.swift -o frame` then
   `./frame in.png out.png 1320 2868 light "Title" "Subtitle"` (use `dark` for dark-mode shots).

## Captions used

iPhone:
1. **MPG and your whole garage** · This year, what needs attention and every car, at a glance.
2. **Is your dashboard honest?** · Real MPG next to what the trip computer claims, tank by tank.
3. **Snap the pump. Done.** · Gallons, price and total read from a photo, right on your phone.
4. **Your car's toolbox** · Plate, insurance, specs and card pictures, ready when asked.
5. **What it really costs** · Fuel, service, insurance and more, per month and per mile.
6. **Every driver, covered** · Licenses, expiry reminders and Face ID lock. (dark)

iPad and Mac reuse 1 and 6, plus **Real MPG, and everything else** for the vehicle page.
iPhone Duo: **Unfold your garage** and **Made for iPhone Duo**.
