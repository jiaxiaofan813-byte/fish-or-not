# Ice fishing

From December through March the app plans ice trips. People can switch between **Ice** and **Open water** on the home screen; a choice lasts until the calendar reaches the other half of the year. This is a calendar default, not a claim that ice exists.

## The app never estimates ice thickness

No agency publishes live, per-lake ice thickness, and the Minnesota DNR does not measure it. So the answer page is about the **weather**, says so, and asks the person to measure. A thickness only enters the app when somebody types in what their own tape says.

- **Ice check** compares that measurement with the [DNR ice thickness guidelines](https://www.dnr.state.mn.us/safety/ice/thickness.html): 4 inches of clear ice to walk, 6 inches to stay in one spot for more than two hours, 5–7 for a snowmobile or small ATV, 7–8 for a side-by-side. White ice is about half as strong, so every minimum doubles.
- Cars and trucks are shown as reference numbers only. The app never clears a vehicle to drive on ice.
- A reading taken today under the walking minimum turns a yes into **STAY OFF** and removes navigation. A thicker reading never turns a weather no into a yes.
- Only today's reading for that lake counts. Readings stay on the device.

## Lakes that are never suggested

`IceRecords.json` lists lakes left out of ice trips:

- **Aerated lakes**, from the [DNR aerated lakes list](https://www.dnr.state.mn.us/eco/lakeaeration/index.html). Aeration keeps water open and ice thin.
- **Moving or very large water**: rivers, flowages, river pools and similar records in the bundled catalog.

If this file cannot be read, the app suggests no ice trip at all. The result page says how many waters were left out. Both kinds can still be opened in the lake directory, with a warning.

## What else is official

- **Usual freeze-up date**: the median ice-in date for lakes with DNR records, bundled in the same file.
- **Reported freeze-up this winter**: requested from the DNR ice-in service, at most every 12 hours. The request carries only the year. DNR publishes these dates late, so an empty answer is normal and the app falls back to the usual date.
- **Recent air temperatures** from the nearest NWS station, over up to three days. Three or more hours above freezing asks for more frequent testing.

None of these is a thickness, and none is presented as one.

## The weather answer

Hourly wind chill, gusts, visibility, snowfall and ice accumulation come from the NWS forecast grid; temperature, sustained wind, precipitation chance and summary come from the hourly forecast. When only the hourly page is down, which happens, the grid supplies those values too. When the grid is unavailable the app calculates wind chill with the NWS formula, uses sustained wind, and says so.

A window is ruled out by any of these:

| Rule | Without a shelter | With a shelter |
| --- | --- | --- |
| Lowest wind chill | below 0°F | -19°F or colder |
| Strongest gust | above 20 mph | above 30 mph |
| Visibility | under 1 mile | under 1 mile |
| New snow in the window | 2 inches or more | 2 inches or more |
| Thunder, sleet, freezing rain, blizzard, any ice accumulation | always | always |

-19°F is where the [NWS wind chill chart](https://www.weather.gov/safety/cold-wind-chill-chart) puts frostbite at 30 minutes. The other limits are product choices for comfort, not official thresholds.

Windows that remain are scored and need at least 65:

```
score = clamp(100
    - max(0, gust - 5) × 1.2            (0.6 with a shelter)
    - max(0, 20 - wind chill °F) × 1.0  (0.4 with a shelter)
    - precipitation chance × 0.1        (0.35 when it is above freezing)
    - inches of new snow × 8
    - 8 if any hour is above freezing
    + 8 if the window is within an hour of sunrise or sunset, 0, 100)
```

Trips may start up to an hour before sunrise and end up to an hour after sunset. As in open water, a suitable window today always means yes, even if a later day scores higher. The score describes comfort, not the chance of catching fish.

## Fish

Ice trips cover bluegill, crappie, yellow perch, walleye and northern pike, and only where DNR records them. Walleye and northern pike are not suggested after the inland season closes on the last Sunday in February. Lake-specific rules are not modeled; the result says to check them.

## Refreshing the lake lists

`python3 scripts/import_ice.py ICE_IN.json AERATED.txt CATALOG.json CHECKED_AT OUTPUT.json` rebuilds `IceRecords.json` from a DNR ice-in download, the text of the current aerated lakes list, and the bundled catalog. **The aerated list changes every winter: refresh it each November.**

## Tests

`Tests/FishOrNotCoreTests/IceTests.swift` covers the rules above. `FishOrNotUITests/IceUITests.swift` covers the screens, using DEBUG-only scenarios `ice-good`, `ice-cold`, `ice-storm` and `ice-thaw` with a fixed clock. `ice-network` uses live services.
