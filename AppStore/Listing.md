# App Store listing: Tankful 1.0

Copy each field into App Store Connect. Character limits are Apple's; the count after each
field is this draft's length.

---

## App name (30 max)

**Tankful: MPG & Car Toolbox** (26)

On the home screen the app is just **Tankful**.

## Subtitle (30 max)

**MPG tracker, records & cards** (28)

Alternative: **Real MPG, service & car cards** (29)

## Category

- Primary: **Utilities**
- Secondary: **Travel**

## Promotional text (170 max, can be changed any time without review)

> Track real MPG and everything about your car: log fill-ups, log service, see what it really costs, and keep insurance cards and licenses ready. All private, in iCloud. (167)

## Description (4,000 max)

> Tankful tracks the real fuel economy of every car you drive, and keeps everything else about your car in one place: service, costs, insurance cards, licenses and more.
>
> REAL MPG VS. YOUR DASHBOARD
> • Enter the odometer and gallons, and the real MPG for that tank appears as you type
> • Add what the trip computer said, and see how far off it was, tank by tank
> • Partial fills and missed fill-ups are handled, so your averages stay accurate
> • Pick your station from the ones you use, or find stations nearby with Apple Maps
> • See where you fill up most and which stations are cheaper than your average
>
> FAST FILL-UPS
> • Read gallons, price and total from a photo of your receipt; only numbers that check out are filled in
> • Receipts are read entirely on your device; the picture is never stored or sent
> • Or type any two of gallons, price and total, and Tankful works out the third
> • After each fill-up, see that tank's real MPG next to your last tank and your average
> • Use miles or kilometers, gallons or liters, MPG or L/100 km, and your own currency
>
> YOUR WHOLE GARAGE AT A GLANCE
> • Home shows this year's spending, miles and price per gallon across all your cars
> • Needs Attention flags service that's due and renewals coming up
> • Keep the cars you own, rentals and past cars in one place
>
> A TOOLBOX FOR EVERY CAR
> • Plate, VIN, insurance company, policy number and claims line, one tap to copy or call
> • Tire size and pressures, oil type and capacity, fuel grade, wipers and paint color
> • Pictures of your insurance card and registration, scanned straight from the camera
> • Look up a VIN to fill in the year, make, model, trim and engine
> • Check NHTSA safety recalls for your car's model and year
> • A timeline of everything that happens: purchase, road trips, accidents, inspections, recalls, sale
>
> WHAT IT REALLY COSTS
> • Log insurance, registration, loan payments, parking, tolls and more, once or repeating
> • See the total cost of ownership, per month and per mile, and the value lost when you sell
>
> MAINTENANCE AND REMINDERS
> • Log oil changes, tire rotations, brakes and anything else, with receipts and photos
> • Reminders by miles, months or both, whichever comes first
> • Heads-up notifications before registration, insurance or a driver's license expires
>
> EVERY DRIVER
> • Keep each driver's license details and pictures of the front and back
> • Record who filled up, and see each driver's fill-ups and miles for the year
> • Optional Face ID lock for drivers and card pictures
> • Ask Siri: "Show my insurance card in Tankful"
>
> YOUR DATA, YOUR WAY
> • No account, no ads, no tracking
> • Syncs between your iPhone, iPad and Mac through your own iCloud Drive
> • A daily backup on each device, plus one-file backups you can keep anywhere
> • Import your history from a Fuelly CSV; export to a spreadsheet any time
>
> Made for iPhone, iPhone Duo, iPad and Mac, with full dark mode.

(about 2,870)

## Keywords (100 max, commas, no spaces after commas)

**gas mileage,fuel,fill up,maintenance,oil change,insurance card,recall,vin,driver license,expenses** (97)

Words already in the name and subtitle (MPG, car, toolbox, tracker, records, cards) are indexed
from there, so they're left out here to save room. Don't add other apps' names (like Fuelly or
GasBuddy): Apple's guidelines (2.3.7) don't allow competitor names in keywords. Mentioning Fuelly
import in the description is fine.

## What's New (version 1.0)

> First release of Tankful. Track real MPG and keep your whole car organized: fill-ups, service, costs, cards and drivers. (120)

## URLs

- Support URL: **https://bz-gh.github.io/fuel-log/support.html**
- Marketing URL (optional): **https://bz-gh.github.io/fuel-log/**
- Privacy Policy URL: **https://bz-gh.github.io/fuel-log/privacy.html**

The pages are in the `docs/` folder of this project, ready for GitHub Pages
(repository Settings › Pages › Deploy from branch › `main` › `/docs`).

## Copyright

**2026 Brian Zandy**

## Age rating

Answer **None** to every content question. Result: **4+**.

## App Privacy ("nutrition label")

- "Do you or your third-party partners collect data from this app?" → **No, we do not collect data from this app.**
- Result: **Data Not Collected**

This matches `FuelLog/PrivacyInfo.xcprivacy`. iCloud Drive storage is Apple's service under the
user's own account, so it isn't collection by you. VIN and recall lookups go straight from the
device to NHTSA's public database only when the user taps, and neither you nor a partner receives
them. "Find Stations Near Me" uses the device's location once, through Apple Maps, only when
tapped; the location is never stored or sent to you. Apple's definition of "collect" is data that you or your partners can access, so this still
reads as Data Not Collected, but it's your call to confirm. Card and license pictures stay in the
user's iCloud Drive.

## Pricing

Your call. One purchase covers iPhone, iPad and Mac (universal purchase) because it's one app record.

## App Review information

- Sign-in required: **No**
- Notes:

> Tankful needs no account. To try it, tap "Add Your First Vehicle", then "Log Fill-up" twice with increasing odometer readings to see real MPG; entering a "Dashboard MPG" on the second fill-up shows the dashboard comparison. "From Photo" in a fill-up reads gallons, price and total from a receipt picture on the device. The Drivers page stores license details and card pictures the user adds; Settings › Privacy can lock them behind Face ID. "Look Up This VIN" (Edit Vehicle) and "Check for Recalls" (a car's ••• menu) query NHTSA's public vehicle database, sending only the VIN or make/model/year, and only when tapped. In a fill-up, Station › "Find Stations Near Me" asks for location once and lists nearby gas stations from Apple Maps; location is used only then. Siri: "Show my insurance card in Tankful". Data syncs through the user's own iCloud Drive; with iCloud off, data stays on the device.

## Export compliance

Already answered in the app (`ITSAppUsesNonExemptEncryption = NO`), so App Store Connect won't ask.
