#!/usr/bin/env python3
"""Build FishOrNot/Core/Resources/IceRecords.json from two official Minnesota DNR sources.

1. Ice-in history: https://maps.dnr.state.mn.us/cgi-bin/climatology/ice_in_by_year.cgi?year=
2. Aerated lakes report (PDF, saved as text): https://files.dnr.state.mn.us/eco/lakeaeration/aerated-lakes.pdf

It also lists catalog waters with moving water (rivers, pools, reservoirs, Superior), which ice mode never recommends:
DNR warns that ice over flowing water and currents is often dangerous.

Usage: import_ice.py ICE_IN.json AERATED.txt CATALOG.json CHECKED_AT(ISO 8601, UTC) OUTPUT.json
Neither source reports ice thickness; the app must never derive one from them.
"""
import json, re, sys

ice_path, aerated_path, catalog_path, checked_at, out_path = sys.argv[1:6]
history = {}
for row in json.load(open(ice_path, encoding="utf-8"))["results"]:
    lake, count, median = row["id"], row["ice_in_number_of_entries"], row["ice_in_median_since_1950"]
    # DNR writes the median as a date in the placeholder year 2099.
    if not re.fullmatch(r"\d{8}", lake) or not re.fullmatch(r"2099-(1[0-2]|0[1-3])-\d\d", median or ""):
        continue
    history[lake] = {"median": median[5:], "years": count}
text = open(aerated_path, encoding="utf-8").read()
season = re.search(r"PERMIT SEASON:\s*(\d{4}) - (\d{4})", text)
aerated = sorted(set(re.findall(r"(?<!\d)\d{8}(?!\d)", text)) - {"20200813"})
MOVING = re.compile(r"\b(river|creek|pool|channel|stream|flowage|lock|dam|backwater|slough|falls|rapids|reservoir|mississippi)\b", re.I)
NAMED = {"Superior", "St. Croix", "Pepin"}  # a Great Lake and two river lakes whose names do not say so
moving = sorted(w["lakeNumber"] for w in json.load(open(catalog_path, encoding="utf-8"))["waters"]
                if w["name"] in NAMED or MOVING.search(w["name"])
                or any(re.search(r"\bmississippi|\bst\. croix river|\bminnesota river", a["name"], re.I) for a in w["accessPoints"]))
if len(history) < 400 or len(aerated) < 150 or not season:
    sys.exit(f"Unexpected source shape: {len(history)} ice-in lakes, {len(aerated)} aerated lakes")
json.dump({"schemaVersion": 1, "checkedAt": checked_at, "aeratedSeason": f"{season[1]}–{season[2][2:]}",
           "aerated": aerated, "movingWater": moving, "iceIn": dict(sorted(history.items()))},
          open(out_path, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print(f"{len(history)} ice-in lakes, {len(aerated)} aerated lakes ({season[1]}–{season[2]}), {len(moving)} moving waters")
