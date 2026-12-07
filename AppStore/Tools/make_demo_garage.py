# Generates a believable demo garage for App Store screenshots, in Fuel Log's CSV format.
import csv, random, uuid, json, sys, datetime as dt
random.seed(7)
out = sys.argv[1]
today = dt.datetime(2026, 12, 5, 17, 30)
cars = [
  dict(id="A1B2C3D4-0000-4000-8000-000000000001", name="2025 Toyota RAV4 Hybrid", mpg=39.0, dash=1.045, gal=11.2, odo=1200, start=dt.datetime(2025,10,2), every=9, price=3.29, octane=87),
  dict(id="A1B2C3D4-0000-4000-8000-000000000002", name="2023 Ford F-150", mpg=20.2, dash=1.06, gal=24.5, odo=22300, start=dt.datetime(2025,9,20), every=11, price=3.39, octane=87),
  dict(id="A1B2C3D4-0000-4000-8000-000000000003", name="RENTAL 2025 Honda Civic", mpg=36.5, dash=1.03, gal=10.4, odo=8400, start=dt.datetime(2026,8,3), every=3, price=3.79, octane=87, end=dt.datetime(2026,8,15)),
  dict(id="A1B2C3D4-0000-4000-8000-000000000004", name="SOLD 2019 Subaru Outback", mpg=27.5, dash=1.05, gal=15.1, odo=41000, start=dt.datetime(2023,1,8), every=12, price=3.15, octane=87, end=dt.datetime(2025,9,1)),
]
stations = ["Shell", "Costco", "Chevron", "Exxon", "Sheetz", "BP", "Costco", "Wawa"]
pay = ["Visa", "Apple Pay", "Mastercard"]
cols = ["Type","MPG","Date","Time","Vehicle","Odometer","Filled Up","Cost/Gallon","Gallons","Total Cost","Octane",
        "Gas Brand","Location","Tags","Payment Type","Tire Pressure","Notes","Services","Dashboard MPG","Vehicle ID","Fuel Log ID"]
rows = []
last_odo = {}
for c in cars:
    d, odo, price = c["start"], c["odo"], c["price"]
    end = c.get("end", today)
    first = True
    while d <= end:
        gal = round(c["gal"] * random.uniform(0.82, 1.08), 3)
        season = 1 - 0.06 * (d.month in (12, 1, 2))
        mpg = c["mpg"] * season * random.uniform(0.93, 1.07)
        if not first:
            odo += round(mpg * gal)
        price = max(2.79, min(4.19, price + random.uniform(-0.12, 0.12)))
        dash = "" if first or random.random() < 0.12 else f"{mpg * c['dash'] * random.uniform(0.985, 1.015):.1f}"
        t = d.replace(hour=random.choice([7, 8, 12, 17, 18]), minute=random.choice([5, 12, 24, 37, 48]))
        rows.append(["Gas", "", t.strftime("%Y-%m-%d"), t.strftime("%-I:%M %p"), c["name"], str(odo), "Full",
                     f"{price:.3f}", f"{gal:.3f}", f"{price*gal:.2f}", str(c["octane"]), random.choice(stations), "", "",
                     random.choice(pay), "", "", "", dash, c["id"], str(uuid.UUID(int=random.getrandbits(128), version=4)).upper()])
        first = False
        d += dt.timedelta(days=c["every"] + random.randint(-2, 3))
    last_odo[c["id"]] = odo

def service(car, date, odo, cost, items, shop, notes=""):
    rows.append(["Service", "", date, "9:00 AM", cars[car]["name"], str(odo), "", "", "", f"{cost:.2f}", "", "", shop, "", "", "",
                 notes, ", ".join(items), "", cars[car]["id"], str(uuid.UUID(int=random.getrandbits(128), version=4)).upper()])
rav, f150 = last_odo[cars[0]["id"]], last_odo[cars[1]["id"]]
service(0, "2026-03-12", 4400, 0, ["Engine Oil", "Oil Filter", "Tire Rotation", "Inspection"], "Toyota of Springfield", "Complimentary maintenance")
service(0, "2026-08-28", rav - 1450, 89.95, ["Engine Oil", "Oil Filter"], "Toyota of Springfield")
service(0, "2026-08-28", rav - 1450, 42.10, ["Cabin Air Filter"], "Toyota of Springfield")
service(1, "2025-11-14", 24100, 1124.60, ["Tires", "Wheel Alignment"], "Discount Tire", "Michelin Defender LTX, 275/60R20")
service(1, "2026-06-02", f150 - 3100, 119.99, ["Engine Oil", "Oil Filter", "Tire Rotation"], "Main Street Ford")
service(1, "2026-10-18", f150 - 900, 64.50, ["Windshield Wipers", "Car Wash"], "DIY")
service(3, "2024-05-20", 52000, 685.00, ["Brake Pads"], "Subaru of Springfield")
rows.sort(key=lambda r: r[2], reverse=True)
with open(f"{out}/demo.csv", "w", newline="") as f:
    w = csv.writer(f); w.writerow(cols); w.writerows(rows)

def reminder(car, item, miles, months, rid):
    return dict(id=rid, vehicleID=cars[car]["id"], item=item, intervalMiles=miles, intervalMonths=months,
                modifiedAt="2026-12-01T12:00:00Z")
rems = [reminder(0, "Engine Oil", 5000, 12, "B1B2C3D4-0000-4000-8000-000000000001"),
        reminder(0, "Tire Rotation", 15000, 12, "B1B2C3D4-0000-4000-8000-000000000002"),
        reminder(1, "Engine Oil", 7500, 12, "B1B2C3D4-0000-4000-8000-000000000003"),
        reminder(1, "Wheel Alignment", 20000, 24, "B1B2C3D4-0000-4000-8000-000000000004")]
for r in rems:
    with open(f"{out}/rem-{r['id']}.json", "w") as f: json.dump(r, f, indent=2, sort_keys=True)
print(len(rows), "rows; RAV4 odo", rav, "F-150 odo", f150)
