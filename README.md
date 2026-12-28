# Fish or Not

**One question. Your next fishing plan.**

An iPhone and iPad app that helps you decide **whether to fish, when to go, where to go, what to target, and what to bring**—based on the next few days of weather, nearby waters, fish species, and the gear you already own.

> **FISH OR NOT?**
>
> Find your best fishing window.

**App status:** Available on the [App Store](https://apps.apple.com/us/app/fish-or-not/id6828826150) for iPhone and iPad.

[Project overview](https://jiaxiaofan.net/projects/fish-or-not/) · [Xiaofan Jia · More projects](https://jiaxiaofan.net/)

**Public source snapshot:** This repository contains the iOS 17+ source and development history. The checked-in Xcode project declares version **0.3.0 (build 1)**; this does not establish that it matches the current App Store binary. The instructions and feature notes below describe this public source snapshot, not a release certification.

The snapshot uses live Apple Maps driving estimates, NOAA/NWS hourly forecasts, a transparent local recommendation engine, and statewide Minnesota DNR records. See [Statewide Minnesota directory](#statewide-minnesota-directory) for coverage and comparison limits. Scores describe trip-weather comfort, not catch probability.

> **Development note:** Before changing product scope or core UX, read [`docs/PRODUCT_DECISIONS.md`](docs/PRODUCT_DECISIONS.md). It is the current source of truth for approved product decisions, scope guardrails, localization, sharing, maps, ice-fishing safety, knots, tips, and the planned Fish Camera.

## Ice Season

From December through March, the app plans **ice trips**. It weighs wind chill, gusts, visibility, snow and daylight over the next five days, and leaves out lakes with DNR-listed aeration systems and moving water. No agency publishes live ice thickness, so the app shows a **rough range worked out from daily air temperatures since fall**, clearly marked as an estimate. When the middle of that range is under 4 inches the answer is no; the estimate never turns a no into a yes. Drill, measure, and drag the ice in **Ice check** to see what DNR guidelines allow. A reading below the walking minimum turns the answer into **STAY OFF**. The pack list follows the fish, your shelter and the thickness you measured. Rules and sources: [`docs/ICE_FISHING.md`](docs/ICE_FISHING.md).

No ice is ever 100% safe.

## Run the Public Source

Open `FishOrNot.xcodeproj` in Xcode 16 or later, select the **FishOrNot** scheme and an iPhone simulator, then Run. The deployment target is **iOS 17+**. No API key or account is required. On a physical iPhone, select your signing team and a unique bundle identifier.

1. Choose a starting point using current location or a city/address search.
2. Set your maximum drive, shore/boat access, duration and target fish in **Preferences**. Optionally classify your gear.
3. Tap the hole in the ice. Choose **All waters**, a straight-line mile radius, a county, or **Favorites** in **Customize search** before tapping. Star waters in the catalog or detail screen. The nearest 12 eligible waters are compared, or up to 60 with **Compare more waters** enabled.
4. Review the best window, verified access, current drive estimate, recorded species and gear suggestions. Open Apple Maps or share the plan.

GPS is session-only; a manually selected origin, preferences and gear stay on this iPhone. Weather errors offer retry, with recent cached forecasts labeled explicitly. Empty results explain what could not fit. The result reports the comparison scope and links to its sources. Times use Minnesota's America/Chicago zone; units follow the locale. English and Simplified Chinese are included.

The hole opens into the water below, a lure drops and a fish comes to look. Once the live result is ready it either takes the lure or turns away and the hole freezes over. Reduce Motion skips the decorative animation. There are no fictional recommendations in normal launches.

**Validation:** Run `swift test` for the core. Set `FISH_OR_NOT_NETWORK_TEST=1` to include the real NWS smoke test. Product → Test in Xcode runs simulator flows, localization, missing-data states, manual origin search and the real MapKit/NWS integration. With multiple Xcode installations, select the full developer directory first. See [`docs/LIVE_RECOMMENDATIONS.md`](docs/LIVE_RECOMMENDATIONS.md) for sources, score rules, freshness, comparison limits, privacy and test fixtures.

## Product Vision

Turn a simple question—“Should I go fishing?”—into a clear, practical plan. Fish or Not starts with a recommendation, then explains the conditions behind it so anglers can make their own call.

The project began with a 50-water / 91-access-point Twin Cities pilot, documented in [`docs/WATER_SOURCES.md`](docs/WATER_SOURCES.md). The public source now includes a statewide Minnesota LakeFinder snapshot; see [Statewide Minnesota directory](#statewide-minnesota-directory) for its coverage and limits.

## Core Experience

1. **Open the app.** Tap the hole in the ice. Only after the tap, a short fish reveal and its catch-or-turn-away ending leads into the plan; Reduce Motion skips the animation. Small **My Gear** and **Preferences** entries support the main action.
2. **Tap once.** Compare available fishing windows over the next five days with nearby locations, target species, and your preferences.
3. **Get a direct answer.** See **YES** or **NOT TODAY**, followed by the best available plan. If today looks poor, show the next better opportunity when one is available.
4. **Understand the plan.** See why the window ranks well, where to fish, what to target, what to bring, and a backup option when available.

### Example result

*Illustrative only; this is not a live forecast or a real location recommendation.*

> **YES. GO SATURDAY.**
>
> **Best window:** 6:40–9:10 AM
>
> **Where:** Example Lake · 18 min away
>
> **Target:** Crappie
>
> **Score:** 89 / 100
>
> **Bring:** Ultralight rod, small jigs, and your existing light tackle
>
> **Why:** A favorable morning window that fits your shore access and gear preferences.

The score is a relative ranking of trip suitability, **not a probability of catching fish**. Results should explain their main factors and clearly identify missing or stale data. If the app cannot make a useful recommendation, it should say so.

## Original MVP Scope

- **Simple home screen:** One primary button and a short path from question to plan.
- **Local trip preferences:** Starting location, maximum drive time, shore or boat access, available trip duration and target fish.
- **My Gear:** A small, manually maintained inventory of rods, tackle, and bait to inform practical suggestions.
- **Weather comparison:** Evaluate upcoming windows using available forecast conditions such as temperature, wind, precipitation, and daylight.
- **Nearby waters:** Start with curated location, access, and species records for the selected launch area, displayed with a map and travel context.
- **Local recommendation engine:** Rank compatible time, place, and species combinations with transparent rules and explainable scoring.
- **Actionable result:** Yes/No decision, best time window, recommended location, target species, score, gear checklist, supporting reasons, and a backup when available.
- **Useful fallback states:** Handle denied location access, unavailable forecasts, and insufficient local coverage; allow a manually selected starting location.

### Later, beyond the MVP

Catch logs, personalized learning, notifications, widgets, Apple Watch, Siri Shortcuts, broader geographic coverage, and richer species or tackle guidance. Social feeds, a marketplace, and a cloud account system are outside the initial scope.

## Public Source Tech Stack

| Area | Approach |
| --- | --- |
| iPhone interface | Swift and SwiftUI |
| Maps and travel context | MapKit |
| Forecast data | NOAA/NWS hourly API for the US pilot; replaceable provider, WeatherKit planned after provisioning |
| Location | Core Location, with a manual location fallback |
| Water and species data | Bundled, curated local records with source and update metadata |
| Preferences and gear | On-device Codable profiles in UserDefaults; public weather cache in Caches |
| Recommendations | Local Swift rules and scoring engine with explainable factors |

Start with a native app and local data. Validate the recommendation flow before adding server infrastructure or more complex models. Map display alone will not establish fishing access or species coverage; those details need their own maintained records.

## Development Milestones

- [x] Establish the project name, product vision, and repository homepage.
- [x] **1 · Define the first trip:** Twin Cities pilot, 50 waters, source-matched species and transparent initial weather factors.
- [x] **2 · Prototype the core flow:** Build the large-button home screen and result screen using clearly labeled sample data, including local preferences and gear storage.
- [x] **3 · Connect real inputs:** Local preferences/gear, GPS/manual origin, actual MapKit driving estimates and NWS forecasts.
- [ ] **4 · Field-validate recommendations:** Local ranking, explanations, backup plans and missing-data handling are implemented; calibrate the heuristics with real trip feedback.
- [ ] **5 · Continue validation:** Refine accessibility, permission flows, forecast attribution, and trip usability through device and field testing.
- [x] **App availability:** Fish or Not is available on the App Store. This milestone does not certify that the public source matches the distributed binary.

These milestones record the project's development history and remaining validation work, not release commitments. App Store availability is separate from field calibration and seasonal closure coverage. Earlier dated development and review notes describe the status at the time they were written.

## 简短中文说明

**Fish or Not（钓鱼还是摸鱼）** 是 iPhone 和 iPad 钓鱼出行助手，已在 [App Store](https://apps.apple.com/us/app/fish-or-not/id6828826150) 上架，回答去不去、什么时候去、去哪、钓什么、带什么。本公开仓库的 Xcode 项目标记为 **0.3.0（构建 1）**，尚未核实与当前商店安装包完全一致。以下运行说明与功能记录针对公开源码：真实定位／手动出发点、Apple 地图车程、NOAA/NWS 天气，以及 Minnesota 全州 LakeFinder 数据快照。点按前可选全部水域、英里半径、County 或收藏，默认比较最近的 12 个符合条件的水域，开启扩大比较后最多 60 个。装备支持分类与鱼种匹配，结果支持导航及分享。

**冰钓季：** 12 月到次年 3 月，App 自动按冰钓来判断，看未来五天的体感温度、阵风、能见度、降雪和天光，并排除 DNR 名单上的增氧湖和流动水域。没有机构公布实时冰厚，App 会用入秋以来每天的气温推算一个大概范围，并写明是估计。范围的中间值不到 4 英寸，答案就是不去；估算不会把“不去”变成“去”。自己钻孔量过后，在“量冰厚”里拖动冰层，就能对照 DNR 标准看够不够；不到步行最低标准时，答案会变成“别上冰”。装备清单会跟着鱼种、帐篷和你量的厚度变化。没有百分之百安全的冰。规则和来源见 [`docs/ICE_FISHING.md`](docs/ICE_FISHING.md)。

用 Xcode 打开 `FishOrNot.xcodeproj` 即可运行，无需天气 API key。评分是透明规则计算的出行天气舒适度，不代表上鱼概率，也不判断冰面或水域安全。鱼种记录属于历史依据；全州快照的覆盖数量与局限见下方说明，缺少记录的水域不会被猜测推荐。具体规则、来源及局限见 [`docs/LIVE_RECOMMENDATIONS.md`](docs/LIVE_RECOMMENDATIONS.md)。


### Scope and waiting interaction update

Users choose all catalog waters, a mile radius, a county, or favorites before tapping. Favorite IDs, radius and county persist with existing preferences; the legacy compare-all flag is decoded for migration. The current 12/60-water comparison limits are described below. The shared press/eye/fish/hook reveal starts immediately, then holds with a small worm on the hook while inputs load. Only the catch/lift or hesitate/turn/escape ending waits for the verdict. Escape flips the fish to face left before it swims left. Reduce Motion continues to skip decorative motion, and cancellation resets the scene.


### Statewide Minnesota directory

The bundled LakeFinder snapshot now contains **7,788 unique water IDs** from searches of all **87 counties** (Red Lake County returns no records). It includes lakes, reservoirs and river records present in LakeFinder, rather than every physical water body in Minnesota. **2,842** have fish listings; **1,706** have matched public access, totaling **2,386** access records. Waters without a matched entrance remain searchable and favoritable but cannot generate navigation or trip recommendations. Lake details include available area/depth data and links to official surveys, maps and regulations.

Quick searches evaluate up to the **12 nearest eligible waters** (or 60 when “Compare more waters” is enabled) within the chosen county, radius or favorites scope. The result discloses evaluated versus eligible counts; this is not an exhaustive statewide ranking. Old favorites retain their stable DNR IDs.

Refresh: `python3 scripts/import_minnesota.py` validates a new snapshot without saving; add `--write` to replace resources after validation. `--resume` reuses downloaded responses less than an hour old. Coverage counts and exclusions are recorded in `MinnesotaImportManifest.json`. Access review expires after 90 days; official status and site signs still apply.


Weather is shared by county within each comparison. The nearest selected water in that county supplies the NOAA/NWS reference location; it is not an official county-wide forecast. Concurrent lakes share one in-flight request, and the result identifies the county and reference water. Routes, access checks and arrival windows remain specific to each lake. Local conditions can differ within a county, particularly on large lakes.


Fish selection now covers every recorded DNR fish name in the bundled statewide snapshot: 75 selectable species/group entries, plus Any species. Customize search and Preferences use a searchable selection screen. Broad Bass/Crappie selections remain available alongside exact recorded species such as largemouth/smallmouth bass and black/white crappie. Existing saved identifiers remain compatible. New names without classified size or tackle information explicitly show that gap; they are not assigned generic bass tackle or invented difficulty ratings.


### iPad

The app is now a universal iPhone/iPad target. iPad supports all four orientations and resizable windows. The full-window lake directory uses a native list/detail split view that collapses to a navigation stack in compact space. On windows at least 900 pt wide, the live result pairs the best-window card with its access map; narrower windows stack them. Home and forms retain readable content widths. Saved preferences, favorites and gear continue using the same local profile.
