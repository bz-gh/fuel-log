# Fuel Log

A fuel log for iPhone, iPad and Mac that replaces GasBuddy/Fuelly. It tracks
owned, rental and sold cars, and compares each car's trip-computer MPG with the
real miles ÷ gallons figure.

## Layout

- `FuelLogCore/` — Swift package with the models, MPG math, Fuelly CSV importer
  and iCloud Drive store. Run its tests with `swift test`.
- `FuelLog/` — the SwiftUI app (one multiplatform target).
- `project.yml` — XcodeGen spec. Run `xcodegen generate` after adding or removing files.

## Sync

Data lives in iCloud Drive as one small JSON file per record, inside a
**Fuel Log** folder you can browse in Files or Finder:

```
Fuel Log/Vehicles/<id>.json
Fuel Log/Fill-ups/<id>.json
Fuel Log/Service/<id>.json
Fuel Log/Photos/<photo-id>.jpg
```

Car photos are shrunk to 2048 px JPEGs (a few hundred KB) before saving. Each new photo
gets a new file name, so other devices never show an out-of-date picture.

There's no server. Separate files mean edits on different devices don't
conflict; if the same record is edited in two places, the newest copy wins.
Without iCloud (signed out, or an unsigned build) the app keeps data on the
device and says so at the bottom of the sidebar.

## Before running on a real device

1. Set `DEVELOPMENT_TEAM` in `project.yml` to your team ID.
2. Change `com.example.FuelLog` and `iCloud.com.example.FuelLog` to IDs of your
   own, in `project.yml` **and** in the `NSUbiquitousContainers` key in
   `FuelLog/Info.plist`.
3. `xcodegen generate`, open `FuelLog.xcodeproj`, and run. Automatic signing
   registers the iCloud container.

For test runs, set `FUELLOG_LOCAL=1` in the scheme's environment to keep data out of
iCloud Drive, and `FUELLOG_IMPORT=/path/to/export.csv` to import at launch (Debug only).

## Importing

Use **+ › Import Fuelly / GasBuddy CSV…**. Re-importing the same file is safe:
rows already imported are skipped. A note that contains only a number (for
example `19.9`) is imported as that fill-up's dashboard MPG. A Fuelly "Reset"
fill-up becomes "missed logging the previous fill-up".

## Maintenance

Each car's page has a Maintenance section: tap **Log Service** to record a job, pick
what was done from the common list (or add your own), and the tiles above the history
show when each job was last done, in miles and time. Imported Fuelly service records use
the same names, so history lines up.

## Reminders

Each car can have service reminders: every N miles or M months, whichever comes first
(defaults: 5,000 miles or 12 months, changeable per reminder, and either can be turned
off). A reminder counts from the most recent service record that includes its job, so
logging the service resets it. The mileage side estimates a due date from the last six
months of driving.

Each device schedules its own local notification for 9 AM on the due date (no server
involved), and the app icon badge shows how many are due or overdue. Reminders are
stored as `Fuel Log/Reminders/<id>.json` and sync like everything else.

## MPG rules

- A full fill-up closes a tank: distance since the last full fill-up ÷ all
  gallons added since, including partial fills.
- "Missed previous fill-up" restarts the calculation at that entry.
- Dashboard MPG: reset the trip computer at every full fill-up, and log what it
  showed for the tank. Averages are weighted by distance, not by tank.
