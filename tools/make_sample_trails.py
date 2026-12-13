"""Generates Moss/Resources/SeedTrails.json: sample routes around Redwood Creek.
The routes are synthetic (they do not follow real paths). Replace with real GPX-derived
trails before shipping, then run tools/seed_to_sql.py.

    python3 tools/make_sample_trails.py
"""
import json, math, random
from pathlib import Path

R = 6371000.0
def dest(lat, lon, bearing_deg, dist):
    b = math.radians(bearing_deg); la = math.radians(lat); lo = math.radians(lon); d = dist / R
    la2 = math.asin(math.sin(la)*math.cos(d) + math.cos(la)*math.sin(d)*math.cos(b))
    lo2 = lo + math.atan2(math.sin(b)*math.sin(d)*math.cos(la), math.cos(d) - math.sin(la)*math.sin(la2))
    return math.degrees(la2), math.degrees(lo2)
def hav(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((la2-la1)/2)**2 + math.cos(la1)*math.cos(la2)*math.sin((lo2-lo1)/2)**2
    return 2*R*math.asin(math.sqrt(h))
def length(pts): return sum(hav(pts[i], pts[i+1]) for i in range(len(pts)-1))

def wander(start, heading, total, seed, loop=False, step=25.0):
    rnd = random.Random(seed)
    pts = [start]; lat, lon = start; h = heading; turn = 0.0
    n = int(total / step)
    for i in range(n):
        if loop:
            # steer gradually so the path closes back on the start
            frac = i / n
            target = heading + 360 * frac
            h += (target - h) * 0.15
        turn = turn * 0.8 + rnd.uniform(-14, 14)
        lat, lon = dest(lat, lon, h + turn, step)
        pts.append((lat, lon))
    if loop:
        pts.append(start)
    return [(round(a, 6), round(b, 6)) for a, b in pts]

def at_fraction(pts, f):
    total = length(pts); target = total * f; acc = 0
    for i in range(len(pts)-1):
        d = hav(pts[i], pts[i+1])
        if acc + d >= target:
            t = (target - acc) / d if d else 0
            return (round(pts[i][0] + (pts[i+1][0]-pts[i][0])*t, 6), round(pts[i][1] + (pts[i+1][1]-pts[i][1])*t, 6))
        acc += d
    return pts[-1]

trails = [
  dict(id="fern-loop", name="Fern loop", summary="A shaded loop through sword ferns and second-growth redwoods, following the creek before climbing gently back to the trailhead.",
       region="Redwood Creek", difficulty="easy", featured=True, start=(37.8935, -122.5735), heading=320, total=2800, loop=True, seed=4, minutes=42, gain=95,
       wps=[(0.14,"Moss bridge","Cross the moss bridge","Old cedar footbridge over the creek","drop.fill"),
            (0.33,"Fern grotto","Look for wood fern","Along the shaded creek","leaf.fill"),
            (0.52,"Clover bank","Pause at the clover bank","Sunny clearing beside the trail","sun.max.fill"),
            (0.71,"Hollow redwood","Find the hollow redwood","Big tree on the uphill side","tree.fill"),
            (0.88,"Creek overlook","Stop at the creek overlook","Bench above the bend","binoculars.fill")]),
  dict(id="creekside-moss", name="Creekside moss", summary="An easy out-and-back along the creek, past mossy boulders and a small cascade.",
       region="Redwood Creek", difficulty="easy", featured=False, start=(37.8968, -122.5802), heading=20, total=1600, loop=False, seed=11, minutes=28, gain=30,
       wps=[(0.30,"Mossy boulders","Look for the mossy boulders","Right side of the creek","leaf.fill"),
            (0.65,"Little cascade","Listen for the cascade","Where the creek drops","drop.fill"),
            (0.97,"Pool turnaround","Reach the quiet pool","End of the trail","flag.checkered")]),
  dict(id="old-growth-path", name="Old growth path", summary="A quiet climb into a grove of old-growth redwoods, some over a thousand years old.",
       region="Muir Ridge", difficulty="moderate", featured=False, start=(37.9002, -122.5711), heading=70, total=3400, loop=False, seed=21, minutes=55, gain=180,
       wps=[(0.20,"Fairy ring","Find the fairy ring","Circle of young redwoods","tree.fill"),
            (0.45,"Burl wall","Look for the burl wall","Knotted trunk by the switchback","leaf.fill"),
            (0.72,"Cathedral grove","Enter the cathedral grove","Keep your voice low here","sparkles"),
            (0.96,"Grove bench","Rest at the grove bench","Top of the climb","figure.seated.side")]),
  dict(id="ridge-lookout", name="Ridge lookout", summary="A steady climb out of the canyon to an open ridge with views over the forest canopy.",
       region="Muir Ridge", difficulty="hard", featured=False, start=(37.8911, -122.5689), heading=140, total=5100, loop=False, seed=33, minutes=95, gain=410,
       wps=[(0.18,"Switchbacks","Climb the switchbacks","Steady grade through oak","figure.hiking"),
            (0.42,"Spring","Find the hillside spring","Small pipe by the rock","drop.fill"),
            (0.70,"Manzanita","Pass the manzanita tunnel","Red-barked shrubs","leaf.fill"),
            (0.98,"Lookout","Reach the lookout","Views over the canopy","mountain.2.fill")]),
]

out = []
for i, t in enumerate(trails):
    pts = wander(t["start"], t["heading"], t["total"], t["seed"], loop=t["loop"])
    L = length(pts)
    wps = []
    for j, (f, title, prompt, detail, sym) in enumerate(t["wps"]):
        la, lo = at_fraction(pts, f)
        wps.append(dict(id=f'{t["id"]}-{j+1}', title=title, prompt=prompt, detail=detail, symbol=sym, imageName=None, imageURL=None, latitude=la, longitude=lo, order=j))
    out.append(dict(id=t["id"], name=t["name"], summary=t["summary"], region=t["region"],
        distanceMeters=round(L), estimatedMinutes=t["minutes"], elevationGainMeters=t["gain"], difficulty=t["difficulty"],
        imageName=f'trail-{t["id"]}', imageURL=None, isFeatured=t["featured"], sortOrder=i,
        route=[dict(lat=a, lon=b) for a, b in pts], waypoints=wps, updatedAt="2026-12-01T00:00:00Z"))
    print(t["name"], round(L), "m", len(pts), "pts", "closes" if t["loop"] else "", round(hav(pts[0], pts[-2])) if t["loop"] else "")
out_path = Path(__file__).resolve().parent.parent / "Moss/Resources/SeedTrails.json"
json.dump(out, open(out_path, "w"), indent=1)
