# App Review screen recording runbook

Apple wants each recording to **start with launching the app** and show the typical flow.
Aim for 2–3 minutes. Go slowly: pause about a second on each screen so a reviewer can read it.
If a tap misses, just carry on.

## Before you start (iPhone)

1. If Tankful is open, close it fully: swipe up from the bottom, hold, then swipe Tankful's card away.
2. Put Tankful's icon somewhere you can reach easily, or plan to open it from Spotlight.
3. Turn on Do Not Disturb so no notifications show up in the recording.
4. Your phone opens the **sample garage** (RAV4, F-150, Civic, drivers Jordan and Sam), not your own data.

## iPhone recording

**Start:** Control Center › Screen Recording, wait for the 3-second countdown, then:

| # | Do this | Shows Apple |
|---|---|---|
| 1 | Tap **Tankful** on the home screen | App launch |
| 2 | Pause on **Home**, then scroll slowly to the bottom and back up | Year totals, Needs Attention, cars, spending, Where You Fill Up |
| 3 | Tap **Log Fill-up** › **2025 Toyota RAV4 Hybrid** | New fill-up |
| 4 | **Odometer** `19733`, **Gallons** `8.7` | Real MPG appears as you type (about 38) |
| 5 | Scroll down, **Dashboard MPG** `39.8`, tap **Done** | Dashboard vs. real comparison |
| 6 | Tap **Station** › **Find Stations Near Me** › **Allow While Using App** › pick any station | Station picker and nearby search (location is asked for only here) |
| 7 | Tap **Save** | Back on Home, RAV4 "Filled up today" |
| 8 | Tap the **RAV4** card and scroll slowly through its page | MPG, Dashboard vs Real, registration, insurance, card pictures, specs, chart, reminders |
| 9 | Under Maintenance, tap **Log Service**, tap **Tire Rotation**, **Odometer** `19740`, **Cost** `25`, tap **Save** | Logging service |
| 10 | Under Cost of Ownership, tap **Add Expense**, choose **Parking**, amount `12`, tap **Save** | Costs |
| 11 | Tap **•••** (top right) › **Check for Recalls…**, wait for results, then close | NHTSA recall lookup |
| 12 | Tap **‹** (top left) twice to reach the main list, then tap **Drivers** | Drivers |
| 13 | Tap **Jordan**, then tap the license picture | License details and card picture |
| 14 | Go back to the main list, tap the **gear** (top left) for Settings, scroll through **Privacy** (Face ID lock) and **Backups** | Optional lock, backups. Don't turn the lock on |

**Stop:** tap the red recording indicator › Stop. The video saves to Photos. AirDrop it to this Mac.

## Mac recording

With Tankful closed, start a Snagit video of the **whole screen** (not a window: that leaves out the
launch and the Settings window), then tell Claude **"Mac ready"**. A copy of Tankful with the sample
garage opens, so the recording shows the app launching, which Apple requires. Pause about a second on
each screen.

| # | Do this |
|---|---|
| 1 | Wait for **Home**, then scroll to the bottom and back up |
| 2 | Click the **RAV4** card, then scroll slowly through its page and back up |
| 3 | Click **Log Fill-up**. **Odometer** `19400`, **Gallons** `8600` (it becomes 8.600, about 38 MPG) |
| 4 | Scroll down: **Dashboard MPG** `39.8`. Click **Station** and pick **Costco** (skip Find Stations Near Me) |
| 5 | Click **Save**, look over the summary, click **Done** |
| 6 | Under Maintenance, **Log Service**: **Tire Rotation**, odometer `19400`, cost `25`, **Save** |
| 7 | Under Cost of Ownership, **Add Expense**: **Parking**, amount `12`, **Save** |
| 8 | **•••** (top right) › **Check for Recalls…**, wait for the results, then close |
| 9 | Show the sidebar if it's hidden, click **Drivers**, and click Jordan's license picture |
| 10 | **Tankful › Settings…** (⌘,), scroll through Region, Privacy and Backups. Don't turn the lock on |

Stop Snagit and save the video to Desktop.

## When you're done

Tell me where the two videos are. I'll then:
- attach them to the App Review reply
- attach Mac build 3
- show you the reply before anything is sent
- put the normal Tankful back on your phone so it opens your real data again
