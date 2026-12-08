#!/usr/bin/env python3
"""Adds the toolbox side of the demo garage to a log folder that already has the imported
demo.csv: vehicle details, purchase events, expenses, drivers and card pictures.

    python3 make_demo_extras.py <log folder> <cards dir from make_sample_cards.swift>
"""
import json, os, sys, glob, shutil, uuid, datetime as dt

root, cards = sys.argv[1], sys.argv[2]
def load(folder):
    out = []
    for p in glob.glob(os.path.join(root, folder, "*.json")):
        with open(p) as f: out.append((p, json.load(f)))
    return out
def save(folder, obj):
    os.makedirs(os.path.join(root, folder), exist_ok=True)
    with open(os.path.join(root, folder, obj["id"] + ".json"), "w") as f: json.dump(obj, f, indent=2, sort_keys=True)
def iso(d): return d.strftime("%Y-%m-%dT%H:%M:%SZ")
def pid(name):
    i = str(uuid.uuid4()).upper()
    os.makedirs(os.path.join(root, "Photos"), exist_ok=True)
    shutil.copy(os.path.join(cards, name), os.path.join(root, "Photos", i + ".jpg"))
    return i
now = dt.datetime.utcnow()
uid = lambda: str(uuid.uuid4()).upper()

vehicles = {v["name"]: (p, v) for p, v in load("Vehicles")}
fuel = load("Fill-ups")
def first_fill(vid): return min(dt.datetime.fromisoformat(f["date"].replace("Z", "")) for _, f in fuel if f["vehicleID"] == vid)

jordan, sam = uid(), uid()
save("Drivers", {"id": jordan, "name": "Jordan Taylor", "dateOfBirth": "1988-04-12T12:00:00Z", "licenseNumber": "S123 4567 8901",
                 "licenseRegion": "NJ", "licenseClass": "D", "licenseIssued": "2023-01-02T12:00:00Z",
                 "licenseExpires": iso(now + dt.timedelta(days=18)), "restrictions": "Corrective lenses", "phone": "(555) 010-2030",
                 "notes": "", "licensePhotos": {"front": pid("license-front.jpg"), "back": pid("license-back.jpg")}, "modifiedAt": iso(now)})
save("Drivers", {"id": sam, "name": "Sam Rivera", "licenseRegion": "NJ", "licenseClass": "D", "licenseExpires": "2030-08-14T12:00:00Z",
                 "notes": "", "modifiedAt": iso(now)})

def details(name, info, events, expenses, card=False):
    p, v = vehicles[name]
    if card: info["insuranceCard"] = {"front": pid("insurance-front.jpg")}
    v["info"] = info
    with open(p, "w") as f: json.dump(v, f, indent=2, sort_keys=True)
    start = first_fill(v["id"])
    for days, kind, title, odo, amount in events:
        save("Events", {"id": uid(), "vehicleID": v["id"], "date": iso(start + dt.timedelta(days=days)), "kind": kind, "title": title,
                        "odometer": odo, "amount": amount, "notes": "", "modifiedAt": iso(now)})
    for days, cat, amount, rep, notes in expenses:
        save("Expenses", {"id": uid(), "vehicleID": v["id"], "date": iso(start + dt.timedelta(days=days)), "category": cat,
                          "amount": amount, "repeats": rep, "notes": notes, "modifiedAt": iso(now)})
    return v["id"]

rav = details("Toyota RAV4 Hybrid", {
    "licensePlate": "TKF 2025", "plateRegion": "NJ", "registrationExpires": iso(now + dt.timedelta(days=140)),
    "insuranceCompany": "Coastline Mutual", "policyNumber": "CM-4471-0921", "insurancePhone": "1-800-555-0142",
    "insuranceRenews": "2027-06-01T12:00:00Z", "tireSize": "225/60R18", "tirePressureFront": 35, "tirePressureRear": 35,
    "oilType": "0W-16 synthetic", "oilCapacity": "4.8 qt", "fuelGrade": "Regular 87", "make": "Toyota", "model": "RAV4",
    "trim": "XLE Hybrid", "engine": "2.5L I4 Hybrid", "drivetrain": "AWD", "paintColor": "Ruby Flare Pearl"},
    [(-3, "purchased", "", 12, 36450), (120, "roadTrip", "Big Sur & Highway 1", None, None), (200, "inspection", "", None, 0)],
    [(-3, "insurance", 138, "monthly", "Coastline Mutual"), (-3, "registration", 214, "yearly", ""),
     (40, "carWash", 120, "yearly", "Wash club"), (150, "tolls", 64, "never", "E-ZPass top-up")], card=True)
f150 = details("Ford F-150", {
    "licensePlate": "HAUL 150", "plateRegion": "NJ", "registrationExpires": iso(now + dt.timedelta(days=60)),
    "insuranceCompany": "Coastline Mutual", "policyNumber": "CM-4471-1187", "tireSize": "275/60R20", "oilType": "5W-30 synthetic",
    "oilCapacity": "8.8 qt", "make": "Ford", "model": "F-150", "trim": "XLT", "engine": "5.0L V8", "drivetrain": "4WD"},
    [(-5, "purchased", "", 21, 58900), (90, "modification", "Bed liner & tonneau cover", None, 1450)],
    [(-5, "insurance", 172, "monthly", "Coastline Mutual"), (-5, "payment", 689, "monthly", "Auto loan"),
     (-5, "registration", 298, "yearly", "")])

# The latest fill-ups have a driver.
for p, f in sorted(fuel, key=lambda x: x[1]["date"], reverse=True)[:16]:
    f["driverID"] = jordan if f["vehicleID"] == f150 else sam if f["vehicleID"] == rav else None
    if f["driverID"] is None: del f["driverID"]
    with open(p, "w") as fh: json.dump(f, fh, indent=2, sort_keys=True)
print("demo extras written")
