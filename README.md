# Tankful

Tankful (code name Fuel Log, so the project, target and bundle ID still say FuelLog) is a
fuel log and car toolbox for iPhone, iPad, Mac and iPhone Duo. It tracks owned, rental and sold
cars, compares each car's trip-computer MPG with the real miles ÷ gallons figure, and keeps
service, reminders, costs, events, stations, drivers' licenses, insurance and registration
cards, VIN details and recalls.

**App Store release status and how to ship a build: [`AppStore/RELEASE.md`](AppStore/RELEASE.md).**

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

## Releasing to the App Store

See [`AppStore/RELEASE.md`](AppStore/RELEASE.md) for the current review status, App Store Connect
details, the archive and upload commands, and how to record App Review walkthroughs. Listing text:
`AppStore/Listing.md`. Screenshots and how to regenerate them: `AppStore/README.md`. Privacy,
support and landing pages for GitHub Pages: `docs/`.

Already in the project: light, dark and tinted icons; `PrivacyInfo.xcprivacy` (no tracking, no
data collected); `ITSAppUsesNonExemptEncryption = NO`; iPhone, iPad (all orientations) and Mac.
Version numbers are `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `project.yml`.

## Identifiers

- Team: `26H5ZKHUMW`
- Bundle ID: `com.brianzandy.FuelLog` (iPhone, iPad and Mac share it: one app, universal purchase)
- iCloud container: `iCloud.com.brianzandy.FuelLog` (also the `NSUbiquitousContainers` key in
  `FuelLog/Info.plist`; the two must match)

Run `xcodegen generate`, open `FuelLog.xcodeproj`, and run. With automatic signing, Xcode
registers the App ID and iCloud container the first time.

## Importing and exporting

**Settings › Export CSV…** (or File › Export CSV… on the Mac) writes the whole log in
Fuelly's format with three extra columns (Dashboard MPG, Vehicle ID, Fuel Log ID).
Importing that file restores it exactly, and importing it again adds nothing.

## Importing from Fuelly

Use **+ › Import Fuelly / GasBuddy CSV…**. Re-importing the same file is safe:
rows already imported are skipped. A note that contains only a number (for
example `19.9`) is imported as that fill-up's dashboard MPG. A Fuelly "Reset"
fill-up becomes "missed logging the previous fill-up".

## Units and currency

Settings › Region picks distance (miles or kilometers), fuel (U.S. gallons, liters or imperial
gallons), fuel economy (MPG, imperial MPG, L/100 km or km/L) and currency. New installs start
with what the device's region usually uses. The log is always stored in miles, U.S. gallons and
price per U.S. gallon (`UnitPreferences` in the core does the conversions), so switching never
changes a record and CSV import/export stays in Fuelly's U.S. units. The currency is only the
symbol shown; amounts are not converted.

## Logging a fill-up

The fuel amount is typed the way a pump shows it, with the decimal point placed for you (1 2 5 0 0
is 12.500 gal; litres take two places). Type any two of gallons, price per gallon and total, and the third is worked out (gallons and
price to 3 places, the total to the cent). The two most recently typed win, so a price carried
over from the last fill-up is replaced once you type gallons and the total.

After saving a new fill-up, a summary shows that tank's real MPG against the last tank and the
car's average, what it cost (per gallon and per mile), miles and days since the last fill-up, and
any service coming due. A partial fill-up says its gallons count toward the next full tank; a
missed fill-up says the count starts over.

Receipts can be read with **Scan Receipt** (the document camera, iPhone and iPad) or **From Photo**. (Live pump scanning was removed as unreliable.)

On iPhone and iPad, touch and hold the app icon for a **Log Fill-up** quick action for each of
up to four cars (yours first, then rentals; most recently filled up first).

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
