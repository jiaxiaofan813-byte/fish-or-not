# Ice fishing

From December through March the app plans ice trips. People can switch between **Ice** and **Open water** on the home screen; a choice lasts until the calendar reaches the other half of the year. This is a calendar default, not a claim that ice exists.

## Estimate and measurement are two different things

No agency publishes live, per-lake ice thickness, and the Minnesota DNR does not measure it. The app shows a rough **estimate** worked out from past air temperatures, always as a range and always called an estimate, and asks the person to measure. A **measurement** only enters the app when somebody types in what their own tape says.

### How the estimate works

Daily highs and lows since October 15 come from NOAA's Regional Climate Centers ([ACIS](https://www.rcc-acis.org/), gridded, one request per tenth of a degree, reused for six hours). Days between the end of that history and the trip come from the NWS forecast. The method is the degree-day equation in USACE's [ERDC/CRREL TN-04-3](https://webarchive.library.unt.edu/eot2008/20090109023326/http://www.crrel.usace.army.mil/techpub/CRREL_Reports/reports/TN04-3.pdf):

```
FDD    = running sum of (32 - daily mean °F), never below zero
inches = C × √(FDD - lag)
```

| | Thin end of the range | Thick end |
| --- | --- | --- |
| C (USACE: usually 0.3 to 0.6) | 0.30 | 0.55 |
| Lag, lakes up to 200 acres and 35 ft deep | 50 | 0 |
| Lag, larger, deeper or unknown lakes | 150 | 50 |
| Lag when DNR observers reported a freeze-up date; the sum starts that day | 0 | 0 |

The lags and the 0.55 are this project's own fit, not official values. They were set against the reports below, so the match is a sanity check and not an independent validation:

| Place and date | People found | Estimate, small / other lakes |
| --- | --- | --- |
| Ely, Dec 9, 2026 | 2–4 in, shallow lakes only | 1–5 / 0–3 |
| Ely, Dec 23, 2026 | 2–7 in | 4–8 / 2–7 |
| Grand Rapids area, Dec 25, 2026 | averages of 4–7 in | 3–8 / 2–7 |
| Lake of the Woods, Dec 21, 2026 | 4.5–6 in | 3–8 / 1–7 |
| Henning, Dec 21, 2026 | about 3 in on small lakes, larger ones open | 2–6 / 0–4 |
| Lake Pepin, Feb 12, 2020 (Corps of Engineers) | single digits to 17 in | – / 8–16 |
| Lake Pepin, Feb 17, 2026 (Corps of Engineers) | 10–23 in | – / 10–19 |

What it cannot see: snow cover, currents, springs, wind that breaks up new ice, and white ice. Real spots can be thinner than the range.

### What the estimate may do

- **It can say no.** When the middle of the range is under the 4 inch walking minimum, that lake is out for that day, and the reason reads "the ice is probably too thin". Thin ice outranks weather as the stated reason, because the weather will pass sooner.
- **It can never say yes.** A thick estimate does not lift any weather rule, does not fill in the ice check, and does not clear anyone or anything to go on the ice.
- A lake whose thin end is still under 4 inches ranks 10 points lower and says some spots may be too thin.
- **No number during a thaw.** When the last seven days thawed more than they froze, the range is hidden: ice weakens before it thins, and the USACE note gives no method for that phase.
- Someone's own reading from today, at or above the walking minimum, replaces the estimate for that lake.
- Aerated and moving waters get no estimate. A dropped request is tried once more, and a history up to three days old or from a place within 40 km still counts. If there is none, the ice card says the estimate could not load and the answer covers weather only.

### What the measurement may do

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

None of these is a thickness, and none is presented as one. A reported freeze-up date only sets the day the estimate starts counting.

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

`Tests/FishOrNotCoreTests/IceTests.swift` covers the rules above and `IceEstimateTests.swift` the estimate, including the measured cases. `FishOrNotUITests/IceUITests.swift` covers the screens, using DEBUG-only scenarios `ice-good`, `ice-cold`, `ice-storm`, `ice-thaw` and `ice-thin` with a fixed clock. `ice-network` uses live services.

## Checks on the estimate

- Core tests: 83, of which three need the network and run on request. The two that load real temperatures and plan a real trip passed on December 28, 2026.
- UI tests on the iPhone Air simulator: `testThinIceIsANoOnACalmDay`, `testChineseThinIceAndLakePage` and `testAeratedLakeWarnsOnItsPage` passed. The other UI tests last passed before the estimate was added and were not run again.
- The screens were looked at as pictures drawn by a throwaway Mac build of the same views, at iPhone and iPad sizes, in English and Chinese.
- The owner tried 0.3.0 on a real iPhone Duo on December 28, 2026 and reported no problems after the ice hole button became a true circle.
- Not checked: large text sizes on the new card, the iPad simulator, and any run on a real iPad.
