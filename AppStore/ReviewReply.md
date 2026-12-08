# Reply to App Review (Guideline 2.1, Information Needed)

Apple asked for this in the reply **and** in App Review Information › Notes (4,000 max).
The text below fits both (about 3,600 characters). Attach the screen recordings to the reply.

---

Hello, and thank you for reviewing Tankful (formerly listed as Fuel Log). Build 3 is attached to this version. Answers to each point:

1. SCREEN RECORDING
Attached: recordings captured on a physical iPhone (and a Mac for the macOS version) running the latest OS. Each starts by launching the app and shows the typical flow: the Home summary, logging a fill-up with real MPG vs. the dashboard, a vehicle's records, reminders and costs, the recall check, logging an event, drivers and card pictures, and Settings. Tankful has no accounts, no sign-in, no user-generated content shared with others, and nothing for sale, so there are no login, deletion, reporting or purchase flows to show.

2. PURPOSE AND AUDIENCE
Tankful is for anyone who owns, drives or rents a car and wants to know its real fuel economy and keep its records in one place. Dashboard MPG readouts are often optimistic; Tankful calculates the real MPG for every tank from the odometer and gallons, and shows how far off the car's own trip computer was. It also keeps the rest of a car's paperwork together: service history and reminders, costs of ownership, insurance and registration card pictures, driver's license details for each driver in the household, VIN details and safety recalls. Everything stays in the user's own iCloud Drive, with no account.

3. SETUP AND MAIN FEATURES
No login, credentials or sample files are needed.
- Tap "Add Your First Vehicle" and enter a name (year, make and model are optional).
- Tap "Log Fill-up" and enter an odometer reading and gallons. Log a second fill-up with a higher odometer reading to see real MPG. Enter "Dashboard MPG" to see the comparison.
- In a fill-up, "From Photo" reads gallons, price and total from a picture of a pump or receipt, on the device. "Station" lets the user pick a station they've used, or "Find Stations Near Me" (location is requested only then).
- On a car's page: Add Service, Add Event, Add Expense, and the ••• menu for Edit Vehicle (with "Look Up This VIN") and "Check for Recalls".
- Drivers (sidebar or Home): add a driver, their license details and pictures of the card.
- Settings › Privacy: optional Face ID lock for drivers and cards. Settings › Backups: back up and restore.
- Siri: "Show my insurance card in Tankful".

4. EXTERNAL SERVICES
- Apple iCloud Drive (the user's own account) for storage and sync.
- NHTSA (U.S. National Highway Traffic Safety Administration) free public APIs: vPIC for VIN decoding and the recalls API. Called only when the user taps "Look Up This VIN" or "Check for Recalls"; only the VIN or make/model/year is sent.
- Apple MapKit, to list nearby gas stations when the user taps "Find Stations Near Me".
- Apple's on-device Vision text recognition for pump and receipt scanning, and LocalAuthentication for the optional Face ID lock.
No AI services, analytics, advertising, authentication or payment services are used.

5. REGIONS
The app works the same in every region. Units are miles, gallons and U.S. dollars. VIN lookup and recalls come from the U.S. NHTSA database, so they may find nothing for vehicles sold only outside the U.S.; everything else is unaffected.

6. REGULATED INDUSTRY / THIRD-PARTY MATERIAL
Not applicable. Tankful is a personal record keeper and does not provide insurance, financial, legal or government services. Users store pictures of their own cards for their own reference. Fuel station names are plain text typed by the user or returned by Apple Maps; no third-party logos or trademarks are included. NHTSA data is public U.S. government data.

7. IN-APP PURCHASES
None. Tankful has no in-app purchases or subscriptions.

Thank you!
