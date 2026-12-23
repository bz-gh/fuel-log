# Reply to App Review for the Mac version (Guideline 2.1, Information Needed)

Used for the reply in App Store Connect **and** App Review Information › Notes on macOS 1.0
(4,000 characters max). Attach the Mac recording to both. iOS has its own: `ReviewReply.md`.

---

Hello, and thank you for reviewing Tankful for Mac. Build 4 is attached to this version. Answers to each point:

1. SCREEN RECORDING
Attached: a recording captured on a physical Mac. It starts by launching the app and shows the typical flow: the Home summary, logging a fill-up with real MPG and the summary that follows, a vehicle's records, logging service, adding an expense, the recall check, drivers and card pictures, and Settings. It uses sample data. Tankful has no accounts, no sign-in, no user-generated content shared with others, and nothing for sale, so there are no login, deletion, reporting or purchase flows to show.

2. PURPOSE AND AUDIENCE
Tankful is for anyone who owns, drives or rents a car and wants to know its real fuel economy and keep its records in one place. Dashboard readouts are often optimistic; Tankful calculates the real figure for every tank from the odometer and fuel, and shows how far off the car's own trip computer was. It also keeps service history and reminders, costs of ownership, insurance and registration card pictures, driver's license details, VIN details and safety recalls together. Everything stays in the user's own iCloud Drive, with no account.

3. SETUP AND MAIN FEATURES
No login, credentials or sample files are needed.
- Click "Add Your First Vehicle" and enter a name (year, make and model are optional).
- Click "Log Fill-up" and enter an odometer reading and gallons. The decimal point in gallons is placed for you: type 12500 for 12.500. Log a second fill-up with a higher odometer reading to see real MPG and a comparison with the last tank.
- In a fill-up, "From Photo" reads gallons, price and total from a picture of a receipt, on the device. "Station" lets the user pick a station they've used, or "Find Stations Near Me" (location is requested only then).
- On a car's page: Log Service, Add Event, Add Expense, and the ••• menu for Edit Vehicle (with "Look Up This VIN") and "Check for Recalls".
- Drivers (sidebar): add a driver, their license details and pictures of the card.
- Tankful › Settings: Region (units and currency), Privacy (optional lock for drivers and cards), Backups.

4. EXTERNAL SERVICES
- Apple iCloud Drive (the user's own account) for storage and sync.
- NHTSA (U.S. National Highway Traffic Safety Administration) free public APIs, for VIN decoding and recalls. Called only when the user clicks "Look Up This VIN" or "Check for Recalls"; only the VIN or make/model/year is sent.
- Apple MapKit, to list nearby gas stations when the user clicks "Find Stations Near Me".
- Apple's on-device Vision text recognition for receipts, and LocalAuthentication for the optional lock.
No AI services, analytics, advertising, authentication or payment services are used.

5. REGIONS
The app works the same in every region. Units and currency default to the device's region and can be changed in Settings. VIN lookup and recalls come from the U.S. NHTSA database, so they may find nothing for vehicles sold only outside the U.S.

6. REGULATED INDUSTRY / THIRD-PARTY MATERIAL
Not applicable. Tankful is a personal record keeper and does not provide insurance, financial, legal or government services. Users store pictures of their own cards for their own reference. Fuel station names are plain text typed by the user or returned by Apple Maps; no third-party logos are included. NHTSA data is public U.S. government data.

7. IN-APP PURCHASES
None. Tankful has no in-app purchases or subscriptions.

Thank you!
