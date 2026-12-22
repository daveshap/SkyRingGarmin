# Findings, removed experiments, and known limits

This records what we learned while moving from RowWatch to SkyRing and refining the Digital Sundial architecture. It distinguishes reported device behavior, source changes, and checks verified in the Forerunner 965 (`fr965`) simulator and on physical hardware. The current `main` build features the zero-timer, `Graphics.BufferedBitmap`-cached **Digital Sundial** layout: 12-hour Apparent Solar Hero Clock (strictly `--:--` without location—no meridian or `ClockTime.dst` guesswork), dynamically centered Day/Date and `LOCAL` civil clock wings, 3-part Top Celestial Crown (`SOL/EQU ##d | UV # | FULL/NEW ##d`), refracted `INCL | PEAK | TO SUNSET/SUNRISE` strip, bookend HR & Stress 4-hour sparklines, `+12h` noon-anchored DST-safe 7-day step bars, static 3-field weather row (`Temp | RH | Dew Point`), and conditional `> 0h` bottom-pocket Recovery pill.

## What has actually been verified

| Evidence | What it establishes | What it does not establish |
|---|---|---|
| User installed earlier RowWatch builds on a Forerunner 965 and reported that they worked | The development, signing, sideloading, and basic dashboard approach worked on the user's watch | It does not validate later SkyRing changes |
| User supplied SkyRing screenshots and feedback after font, spacing, and lunar changes | Those revisions rendered; the native-font revision looked better to the user | Screenshots cannot prove refresh behavior, numerical accuracy, or battery life |
| User reported intermittent black screens after sleep | There was a real wake/display problem in an earlier revision | No instrumented device trace established one exclusive cause |
| Garmin reported a watchdog stack through `onUpdate → refresh → refreshLunarEvents → events → position → coordinates` | The old synchronous lunar-event calculation exceeded the callback's execution allowance | It does not establish an exact watchdog threshold or blame `cosD()` itself |
| User reported lunar rise/set fields blanking after the bounded-worker replacement | That replacement did not meet the user's reliability expectations | The report does not establish whether scheduling, cache invalidation, location, or another lifecycle condition caused every blank |
| Owner installed the September 25 history/readability build and reported it works on the FR965, including stress history | The previously blank simulated stress trace is available on the owner's physical watch | This is not a measurement of battery life, runtime margin, or every edge case |
| Owner reported on September 28 that the polish build "all seems to work" and requested publication | That weather/recovery baseline was accepted | The report does not itemize every weather state, overnight recovery case, or firmware edge case |
| Owner requested publication of the working version on October 2, after the September 30 Moon candidate | Publication is authorized for the Moon-horizon revision | No instrumented on-watch astronomy or performance log was supplied |
| SDK 9.2.0 `fr965` compilation + FR965 simulator execution passed | Release `.prg` (`-r -O 2p -w`, `0` warnings) and all `32/32` native Monkey C `(:test)` unit tests execute and pass in the FR965 simulator VM | Simulator execution does not measure multi-day physical wrist battery consumption |
| Source-derived arithmetic and reference checks passed | Checked Sun/Moon geometry, lunar reference values, horizon state, phase, and UTC/location handling agree with the recorded expectations | A JavaScript arithmetic replay is not Garmin VM execution or a device performance measurement |

**The owner accepted the September 28 polish baseline and authorized publication of the working version on October 2.** The earlier September 25 report separately established that stress history worked on the physical FR965 despite a blank simulated chart. Neither report quantifies memory use, watchdog margin, battery consumption, or a complete overnight recovery regression. See [VALIDATION.md](VALIDATION.md) for the scope of confirmation and remaining checks.

## Fonts and readability

Earlier SkyRing experiments used generated bitmap atlases for text. The user reported chunky text and, in another iteration, outline-like or broken-looking glyphs. We removed that text rendering path rather than continuing to tune generated glyphs. The precise contribution of atlas generation, transparency, and rendering to each screenshot was not isolated on-device.

All current text requests Garmin's native `RobotoCondensedRegular`, with `RobotoRegular` and built-in font fallbacks. Font ascents are measured once during layout. This follows the text approach that worked in RowWatch. The remaining bitmap font resources contain **icons only**, not letters or numeric readings. Native font availability and exact rendering still depend on the device.

Small labels deliberately use bright off-white colors, including `#E2DDD4` and `#DCD8D0`. Colorful sunrise and sunset glyphs remain distinct: orange/yellow for sunrise and blue/yellow for sunset. The outer ring was retained when lunar event labels were removed. The later history/readability update removes the status footer and uses its space for larger native text, larger icons, and more separation between rows.

Reference: Garmin [Graphics / getVectorFont](https://developer.garmin.com/connect-iq/api-docs/Toybox/Graphics.html#getVectorFont-instance_function).

## Wake, sleep, and battery policy

The requirement is a wake-only face. There is no always-on renderer, scrolling content, or `Timer.Timer` instance anywhere in the codebase.

`WakeState.resolve()` treats `System.getDisplayMode()` as authoritative where available. Lifecycle flags are a compatibility fallback, so an old sleeping/visibility flag cannot by itself keep a display that reports HIGH_POWER black. OFF returns before drawing or reading data. LOW_POWER clears to black (`0` lit pixels) and returns before data work. Redundant `WatchUi.requestUpdate()` calls in lifecycle hooks and 24/7 `Complications.subscribeToUpdates()` push callbacks are deliberately omitted so Garmin's runtime drives updates cleanly on wake and minute boundaries with zero background sleep wakeups.

Sky/Meeus astronomy, Sky Ring slices, weather, and date refresh once per civil minute (`nowSec / 60`); same-minute wrist wakes preserve the 1-minute astronomy cache and only poll lightweight live Steps, Recovery, and Stress (with 30s HR-history and 60s Stress-history fallback cooldowns). During `1 Hz` high-power awake frames, `SkyRingView` caches the rendered `454 × 454` face in a graphics-pool `Graphics.BufferedBitmap` keyed on `(civilMinute, vitalsRevision, solarMinute, roundedHr)`, turning unchanged `1 Hz` ticks into a single `dc.drawBitmap(0, 0, bmp)` blit.

References: Garmin [WatchFace lifecycle](https://developer.garmin.com/connect-iq/api-docs/Toybox/WatchUi/WatchFace.html) and [System display mode](https://developer.garmin.com/connect-iq/api-docs/Toybox/System.html#getDisplayMode-instance_function).

## Recovery and other body readings

Recovery uses only Garmin's native whole-hour `ActivityMonitor.Info.timeToRecovery` API, displayed as a conditional bottom-pocket coral pill (`#h REC`) **only** when strictly positive (`hours > 0`), leaving the 6 o'clock pocket empty when rested (`0h`) or unavailable (`null`). Recovery complications, minute precision, first-frame suppression, and recovery-only retries are absent.

The September 27 investigation reproduced code-caused blanking but did not establish the cause of the recurring on-watch `1m`. Its historical findings remain in [RECOVERY_INVESTIGATION.md](RECOVERY_INVESTIGATION.md). The current face bypasses that minute source by explicit user request; it does not claim to repair Garmin firmware. The direct source may differ from Garmin's built-in screen near hourly boundaries. [Current behavior](RAW_HOURS_UPDATE.md).

Stress uses Garmin's complication, with a recent valid history sample as fallback. It can retain a valid value for up to 30 minutes when a new sample is unavailable. That means the display is not always an instantaneous stress measurement. Historical sample timestamps are retained so rereading one old sample does not make it fresh again. HR likewise depends on whichever Garmin samples are available; the face does not improve the underlying sensor's accuracy.

Reference: Garmin [Complications](https://developer.garmin.com/connect-iq/api-docs/Toybox/Complications.html), especially recovery time and stress.

## Stress history, simulator behavior, and missing data

The stress meter was replaced with a four-hour history because the large number already communicates current stress. Both HR and stress histories use 24 ten-minute averages and rebuild together about every five minutes while awake. Fixed saturated colors convey the absolute bands even as chart height rescales; purple stress denotes a low measured score, not a sleep-stage classification. Current stress and history are separate data paths: the retained current number is never inserted into the chart.

The owner saw a current stress number and a blank history in the SDK 9.2.0 simulator, then confirmed the same build works on the watch. A [Garmin forum report](https://forums.garmin.com/developer/connect-iq/f/connect-iq-web-store/441912/emulator-sets-sensor-history-samples-time-into-future) describes simulator history timestamps in the future. Such samples fall outside this face's valid historical window, but no raw log proved that was the specific cause in this session. No simulator-specific workaround or diagnostic changes are shipped.

The renderer requires at least two populated buckets and connects only neighboring populated buckets. Isolated older measurements may produce no visible mark. Missing observations are not zeroes and are not joined by fabricated lines; measured stress zero is valid. A blank chart can therefore reflect sparse or unavailable history even when a current number is present. See the [display guide](DISPLAY_GUIDE.md) and [release color table](RELEASE_NOTES.md#color-meaning).

## Requested readings that are absent

| Reading | Current decision and reason |
|---|---|
| Overnight HRV / HRV status | Not implemented. No documented native source usable by this project was established. An external-service/API-key approach was rejected because the user wants Garmin's own ecosystem only. This is not a claim that all future Garmin APIs, devices, or third-party complications can never provide HRV. Beat-to-beat data would also not automatically reproduce Garmin's overnight HRV status. |
| Respiration | Removed at the user's request because they did not find it useful/accurate enough. A documented respiration complication exists; this is a product choice, not an API impossibility. |
| VO2 max | Removed at the user's request because it changes slowly and occupied space. Garmin documents VO2 complications; they are not used here. |
| Sleep | Not implemented or validated on this target. Current Garmin documentation lists a sleep-score complication starting with API 6.0.2; that alone does not establish availability on the user's FR965 firmware. |
| Exercise load, altitude acclimation, heat acclimation | Not implemented. A reliable supported source for these specific readings on this target was not established during this work. Training status, where exposed, should not be silently substituted for numerical exercise load. |
| Chest-strap connection indicator | Not implemented or proven. A general Bluetooth/phone connection indicator does not establish that a specific HR strap is connected or supplying the displayed HR. |
| Battery, weather-age timer, and current elevation | Removed from the bottom row at the owner's request to reduce clutter and improve readability. Weather observation age still controls stale styling internally; daily floors climbed remains. These are layout choices, not missing APIs. |
| Body Battery and SpO2 | Deliberately excluded by the user. |

Revisit an omitted reading only when its exact meaning, public source, target support, and failure behavior can be demonstrated. Do not add speculative identifiers or require an outside account just to fill a slot.

## Weather and activity semantics

The weather icon uses Garmin's **condition code**, not merely daytime/nighttime. Clear and partly cloudy states have day/night variants; cloudy, rain, snow, thunder, fog, and wind conditions have their own groups. Unknown codes display `?`. Cloud cover is not inferred from the user's view of the sky.

The current condition groups have distinctive colors, with a lemon-yellow Sun, lavender Moon, and silver cloud overlays on partly cloudy and rain/snow/thunderstorm icons. Condition-selection rules and temperature text are unchanged. A September 28 correction replaced String identity comparisons with `String.equals()` so condition colors, cloud layers, and weather-row accents select reliably. The icon colors still describe the cached Garmin observation; more colorful artwork does not make that observation fresher or more local.

Garmin's `CurrentConditions` is cached weather. The face reads its observation time for stale-weather styling; the visible `WX` age timer has been removed. Rereading the object does not fetch a new observation. This project does not make network weather requests or guarantee weather updates at a fixed interval. A stale or geographically different station observation can disagree with conditions at the user's wrist.

UV sits in the Top Celestial Crown (`SOL/EQU ##d | UV # | FULL/NEW ##d`) using standard EPA/NWS risk-category colors on its label and a 65% pale blend on its value. Temperature (2-layer white glass + red mercury thermometer), Relative Humidity (blue droplet), and Dew Point (lavender thermometer+drop) render simultaneously in a static 3-column bottom weather row with zero rotation timers. Weather condition artwork renders on the Sky Ring's solar position marker (`34 × 34` `icons34`) when fresh (`<= 120 min`) and reverts cleanly to the plain Sun glyph (`'c'`) when weather is missing, unknown, or `> 120 min` stale.

The `7d` step total is **today so far plus the previous six local calendar dates**, anchoring historical `ActivityMonitor.History.startOfDay` timestamps `+12h` to local noon before `Gregorian.info()` so Fall-Back DST (`-1h`) and westward travel never shift calendar dates backward across midnight. Valid daily bars are green below that date's recorded goal and yellow at or above it (`7d*` indicates fewer than 7 days of history).

References: Garmin [CurrentConditions](https://developer.garmin.com/connect-iq/api-docs/Toybox/Weather/CurrentConditions.html), [Weather conditions](https://developer.garmin.com/connect-iq/api-docs/Toybox/Weather.html), and [ActivityMonitor](https://developer.garmin.com/connect-iq/api-docs/Toybox/ActivityMonitor.html). The date-window implementation is in `source/DaySteps.mc`.

## Moon position, the watchdog failure, and the simplification

The September 30 investigation reproduced a display bug: at 10 a.m. in Hillsborough, the Moon was about 16.57° above the horizon, but its hour angle of about 85.8° placed the old marker almost at 3 o'clock. The ephemeris was accurate against the captured USNO comparison; the drawing used the wrong quantity for the intended visual meaning. Normal once-per-minute refresh was too small an effect to explain the discrepancy.

The Moon now uses an east/up/west projection of its apparent altitude and azimuth. Its center appears above or below the horizontal diameter consistently with its apparent altitude. The projection omits north/south depth, so the dial is not a degree-for-degree altitude scale; it has a degeneracy at a due-north or due-south horizon crossing. The helper provides a deterministic side there, but a one-dimensional rim cannot preserve every three-dimensional sky direction continuously. The Sun remains a **local-hour-angle dial**, and its colored ring still describes the Sun's cycle.

Each body's upper-limb horizon state is computed separately and affects marker brightness. The Moon's center-based projection can cross the diameter slightly after its first illuminated limb becomes visible. The Moon remains visible, but dim, below the modeled horizon. Its illuminated disc follows the current phase and waxing/waning state. Hemisphere orientation is conventional; the exact apparent tilt of the illuminated limb is not rendered.

UTC, real location, double-precision day counts, and lunar coordinates matter. The current reference check is tied to an explicit instant and location, not an undated search snippet. See [LUNAR_CALCULATIONS.md](LUNAR_CALCULATIONS.md) for the captured USNO comparison and method. A cached weather station or old location can still give an inaccurate position after travel. Without a usable real location, markers are suppressed and the ring is neutral instead of presenting a time-zone estimate as a physical sky position.

The failed event experiment repeatedly calculated lunar coordinates across a 48-hour window, with additional crossing refinement, inside one screen update. The supplied watchdog stack and that code path identify the expensive search. Drawing the rim marker was not the bulk operation. Caching helped later updates but did not protect the first calculation with an empty cache.

A replacement spread event calculations across bounded awake updates and retained progress across sleeps. Numerical and source scheduling checks did not establish satisfactory watch behavior: the user still reported blank event fields. Rather than add more state and visual clutter, the current build removes moonrise/set, next-full/new predictions, their workers, caches, lifecycle hooks, and placeholders entirely. They are not merely hidden. That simplification initially restored the footer's spacing. The later history/readability update removes the footer entirely and redistributes the space among the retained readings.

The retained lunar calculation evaluates **one current position** plus a closed-form 1-step Newton syzygy countdown (`FULL ##d` while waxing, `NEW ##d` while waning; zero search loops) during the once-per-minute astronomy refresh, paired with a closed-form 1-step Newton Solstice/Equinox countdown (`SOL ##d` / `EQU ##d`). Daily moonrise/moonset horizon scans remain absent.

## Lessons for future changes

- Test an empty cache and the first visible frame. A correct result and a fast warm cache do not make an expensive first callback safe.
- Separate mathematical accuracy from Garmin runtime behavior. Generic compilation and host-side replay cannot establish watchdog margin or battery cost.
- Describe the display's semantics explicitly: hour angle versus altitude, cached weather versus a new observation, daily history versus an exact elapsed-time window.
- Keep unavailable data visibly unavailable. Do not substitute a different health metric or reset old observation timestamps.
- Preserve the working wake-only policy, native text, bright labels, and readable spacing. Add a field only when its value outweighs its cost in runtime, state, and screen area.

For a new on-device failure, capture the full Garmin stack, build/revision, firmware, whether it followed wake, and whether location/weather data were available. That evidence is more useful than repeatedly adjusting an unverified cause.
