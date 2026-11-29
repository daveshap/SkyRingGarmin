# SkyRing release notes

## November 29, 2026 — Digital Sundial recalibration & static weather

Recalibrates SkyRing around its core identity as a high-contrast AMOLED digital sundial, removing clutter and eliminating the 2-second moisture rotation timer:

- **12-hour Hero Solar Time & side Civil Clock:** Promotes apparent solar time to the large center hero clock (`78px` native vector font, `64px` on 4-digit hours) in 12-hour `AM`/`PM` format rather than 24-hour military time. Moves the civil (`LOCAL`) clock to a compact right wing and stacked date (`DOW / MON D`) to the left wing.
- **3-column Sundial telemetry strip & de-duplicated top mark:** Replaces the single-line angle/countdown text and duplicate top degrees label with a structured `INCL | PEAK | TO SUNSET` (or `TO SUNRISE`) strip showing current solar inclination above the horizon alongside today's solar-noon peak angle. Leaves only the golden Solar Noon icon beneath the 12 o'clock tick.
- **Weather-aware Sky Ring solar marker:** Renders the current weather condition glyph (clear sun, partly cloudy, overcast, rain, snow, storm, fog, wind) directly at the Sun's hour-angle position on the outer Sky Ring (`MARKER_R_SUN = 213`, dimmed to 55% below the horizon), never substituting a moon glyph at night so the astronomical Moon marker is never duplicated.
- **Removed second movement row:** Drops the weekly intensity minutes, calories, and floors-climbed row (`drawRowB` and its `ActivityMonitor` reads), preserving daily steps, seven goal-colored daily bars, and the `7d` rolling sum.
- **Conditional Recovery notification box:** Hides recovery completely when `0h` or unavailable so Heart Rate and Stress sit in a spacious two-column layout with wider `96px` 4-hour sparklines. When `timeToRecovery > 0`, displays a coral-outlined rounded notification box (`⏱ Xh / RECOVERY`) to the right of HR and Stress.
- **Static 4-field bottom weather row (no timers):** Displays **Temperature · Relative Humidity · Dew Point · UV Index** simultaneously across the bottom row, removing `MoistureRotation` and `Timer.Timer` completely.

Verified with Connect IQ SDK 9.2.0 (`monkeyc -d fr965 -r -O 2p -w` and `-t -w` with zero warnings) and all host regression suites (`check_candidate.js`, `check_weather.js`, `check_rim_positions.js`).

## October 6, 2026 — humidity/dew-point rotation refactor

The owner approved the dual-clock appearance but reported that moisture readings still stopped alternating. The old implementation mixed selection changes into drawing, reset the selection from lifecycle callbacks, and depended entirely on incoming frames. Source-level reproduction establishes those weaknesses, not the exact sequence on the physical watch. Earlier tests supplied awake frames themselves and did not test independent redraw scheduling.

- Move selection/dwell into `MoistureRotation`, using monotonic `System.getTimer()` milliseconds. Preserve the selected reading across sleep, refreshes, and repeated callbacks; switch once when due, without catch-up loops.
- Keep `drawEnv()` free of timing mutations. Normal awake frames advance the shared state; a single repeating 2,000-ms timer supplies a redraw when needed inside the permitted lifecycle.
- Grant timer permission only from `onExitSleep()`. Stop on hide, sleep, OFF, LOW_POWER, or missing either moisture reading; recheck guards for queued callbacks. Timer callbacks request a redraw only when due and make no data reads.
- Preserve native humidity/dew-point data, distinct vivid icons, paler values, stable slot width, clocks, ring, and the black sleeping display. No additional weather polling or timeout extension is introduced.

Saved with the candidate branch rather than promoting `main`. Garmin's brief high-power window still limits animation. Coincident native/timer callbacks may produce a redundant paint; battery cost and the reported watch sequence have not been measured. [Method and watch checks](WEATHER_ROTATION_UPDATE.md) · [Validation record](VALIDATION.md).


## October 6, 2026 — restore and save the October 2 dual-clock candidate

The temporary October 2 download expired. The exact recorded runtime patch was reapplied to published baseline `0c16b2b`. Only `SkyRingView.mc` changes: clock placement, captions, native font size, shared width fallback, and the reduced solar-detail line. Documentation is reconstructed and dated; the ZIP is not claimed to be byte-identical to the expired archive.

LOCAL is left in warm white and follows the device 12/24-hour preference; am/pm is in the caption. SOLAR is right in amber with a yellow Sun icon and retains 24-hour apparent solar time. Both use matching 64-pixel native fonts, with a shared 48-pixel fallback for wide strings. Peak elevation/date stay above, current angle/countdown below. Astronomy and wake-only behavior are preserved. Saved on `candidate/dual-clock` at the owner's request; `main` stays at the working release pending watch testing. [Candidate guide](DUAL_CLOCK_UPDATE.md).

## October 2, 2026 — publish the September 30 Moon horizon correction

The owner requested publication of the working version. The Moon marker now follows an east/up/west projection of its apparent altitude and azimuth. Its center stays in the upper semicircle while above the horizon and in the lower semicircle while below. This corrects the reported near-horizon placement when the actual Moon was visibly higher in the sky.

The underlying lunar coordinates and phase, Sun's hour-angle placement, ring colors, colorful sunrise/sunset icons, native fonts, weather/recovery behavior, and wake-only lifecycle are retained. One current lunar position is calculated on wake and once per minute while awake. No moonrise/set search, event prediction row, timer, or new data service is added.

The projection drops north/south depth; it is not a calibrated altitude scale. Its center horizon and the marker's upper-limb brightness criterion differ slightly around rise/set. [Method, reason, and limits](MOON_HORIZON_UPDATE.md).

The September 30 candidate passed generic release/test compilation and source-derived checks, including full-day motion; 30 native test functions compiled. October 2 restoration/publication verification is recorded in [VALIDATION.md](VALIDATION.md). Native Garmin VM execution and battery profiling remain unmeasured. The previous published release and rollback point is [`e784b10c50597fd234c242d24eb8779307d5b6ca`](https://github.com/daveshap/SkyRingGarmin/commit/e784b10c50597fd234c242d24eb8779307d5b6ca).


## September 28, 2026 — weather and recovery polish (historical release)

The owner reported that the current build "all seems to work" and requested publication. This release preserves the runtime and resources from that accepted polish build; documentation records the combined September 26–28 changes and their rationale.

- **Recovery:** read Garmin's native `ActivityMonitor.Info.timeToRecovery` whole hours on normal wake/minute refreshes. Zero shows `0h` with **READY**, positive values show their returned hours with **RECOVERY**, and unavailable values show `--`. The recovery-minute complication, first-frame suppression, retries, fallback arbitration, and diagnostic logger are removed. The original cause of the recurring `1m` remains unresolved; that source is no longer used. [Details](RAW_HOURS_UPDATE.md).
- **Weather artwork:** use a lemon-yellow Sun, lavender Moon, silver clouds, blue rain, cyan snow, teal fog, and mint wind. Compound icons retain a separately colored accent beneath their silver cloud layer. String comparisons use `.equals()` so color selection and overlays follow their contents. Icon colors stay vivid even when Garmin's observation is old; temperature text keeps its existing styling. [Details](WEATHER_UPDATE.md#september-28-color-selection-fix).
- **UV:** apply standard risk-category colors to the saturated label and a paler matching number. The number blends 65% toward warm off-white. Rain chance continues to replace UV at 30% or more.
- **Humidity / dew point:** alternate native readings in one fixed-width slot with distinct blue/lavender icons and paler numbers. The slot explicitly tracks which reading is displayed and its two-second dwell. A delayed awake frame flips once when due; ordinary refreshes and frame gaps preserve the selection state. This uses Garmin's normal awake callbacks without a timer or timeout override. [Polish rationale](POLISH_UPDATE.md).

The accepted build retains the sky-ring position/phase calculations, native fonts, readable layout, measured HR/stress histories, goal-colored daily steps, and wake-only lifecycle. No battery, elevation, weather-age footer, or lunar-event prediction row is reintroduced.

Generic SDK 9.2.0 release and test builds and source-derived checks passed. The 26 native test functions were compiled, not run in the Garmin VM; the local FR965 profile is unavailable. Owner acceptance is separate from those development checks and does not establish battery consumption, runtime margin, or every data edge case. [Validation record](VALIDATION.md).

Build `monkey.jungle` for `fr965` using the existing developer key and installed filename; [Windows instructions](BUILD_WINDOWS.md) cover installation. The previously published history/readability build is commit `15f0fdf10e00b5548edf1724d9d54d8fb63fd5ba` and remains a rollback point. No generic executable is supplied as an installable watch build.

## Development history — September 26–28

The September 26 weather candidate introduced UV colors, native dew point, and layered condition icons. The September 27 recovery candidate removed deliberate positive-reading blanking and briefly used a minute complication with an hourly fallback and optional diagnostics. The user still observed `1m`, so the September 28 change moved entirely to raw hours. A later weather fix replaced String identity comparisons, and the final polish increased contrast, restored READY at zero, and repaired the rotation's behavior under delayed frames. The combined final build was the September 28 release. The October 2 Moon correction builds on that baseline. Earlier candidate ZIPs are not the current source.

The [September 27 investigation](RECOVERY_INVESTIGATION.md) remains a dated record of evidence and the superseded implementation. [Recovery debug notes](RECOVERY_DEBUG.md) identify the retired logging path.

## September 25, 2026 — history and readability (historical record)

The owner installed this earlier build on a Forerunner 965 and confirmed that it worked, including stress history. The following record describes the September 25 implementation. Its minute-based recovery confirmation and associated installation checks were superseded on September 28; use the current instructions above. The still-older published build is available at `78f1a1ac774af6b008278f3e35150477a5e17a61`.

### What changed and why

- Replace the stress gauge with a four-hour colored history, matching the HR trace. The large current-stress number already shows the current level; the trace adds context about how that level changed.
- Remove the entire weather-age, battery, and elevation footer, including the battery/elevation reads. These fields were distracting and crowded the lower display. They are not relocated; floors climbed stays as the preferred daily climbing metric.
- Use the space for larger native text and icons, larger charts, and wider vertical spacing. Text requests increase from 88/44/38/32/24/22/20 to 92/48/42/36/26/24/22 pixels; icon cells increase from 26/20 to 28/22 pixels. The allocated HR chart area grows from 76 × 17 to 84 × 25 pixels; the new stress chart uses the same layout area.

HR and stress use a shared four-hour window: 24 ten-minute averages, oldest at the left and newest at the right. They rebuild together approximately every five minutes during ordinary full refreshes and after clock rollback. Each native history scan is newest-first and capped at 1,024 samples. Missing data stays a gap; valid stress zero stays zero. The held current stress reading is never copied into the historical chart.

Both vertical axes adjust to the available values, with a minimum span of 12 bpm for HR and 20 points for stress. The absolute color thresholds below do not move with those axes. The charts need at least two populated buckets to draw, and lines connect only adjacent populated buckets. Isolated older buckets without a neighboring measurement may have no visible mark; the most recent bucket gets an endpoint dot when the chart passes that two-bucket minimum. A blank trace therefore need not mean that the current reading is unavailable.

The ring, Sun/Moon calculations, native font family, icon identity and colors, seven-day goal colors, recovery confirmation, and wake-only lifecycle remain as in the preceding color/recovery build. Weather age is no longer visible but still controls stale-weather styling internally. The enlarged weather row can omit optional high/low, then UV/rain, when necessary to fit; temperature/conditions and humidity take priority.

### Color meaning

Colors apply only to the HR trace, stress trace, and seven daily step bars. Icons and numbers keep their existing colors.

| Color | Hex | HR trace, BPM | Stress trace, rounded mean score |
| --- | --- | --- | --- |
| Purple | `#A64DFF` | Below 60 | 0–14 |
| Blue | `#2D7DFF` | 60–under 70 | 15–25 |
| Green | `#19E68C` | 70–under 90 | 26–50 |
| Yellow | `#FFE338` | 90–under 110 | 51–65 |
| Orange | `#FF8A22` | 110–under 130 | 66–75 |
| Red | `#FF4048` | 130+ | 76–100 |

HR colors use the ten-minute bucket averages; stress colors use rounded ten-minute averages. Both are independent of the automatic height scale. Adjacent half-segments take their nearest bucket's color. Gaps remain gaps; invalid HR samples cannot become a false resting point. These are fixed display bands rather than personalized training zones. Purple stress means a very low score, not an inferred sleep stage. A measured stress zero can appear as a purple trace.

Daily step bars are saturated green below the recorded goal and yellow at or above it. Each past bar uses that date's own `ActivityMonitor.History.stepGoal`; today uses `ActivityMonitor.Info.stepGoal`. Missing or invalid goals remain green, without inventing an achievement. Missing days remain gray dots. There are no extra goal numbers. Today remains the rightmost bar, and height still represents daily step count relative to the largest visible day.

### Recovery confirmation and its limits

The owner observed a brief `1m` after waking even though Garmin's built-in recovery screen had been at zero. The baseline already clears the displayed value and fetches the native complication on wake; it has no local recovery countdown, default-one value, or persistent recovery cache. The native complication reports minutes but exposes no source timestamp. A transient native reading is plausible; it has not been proved on the watch.

The face displays native zero immediately. A first positive wake reading briefly shows `--` until a later normal awake frame, about one second later. It schedules at most two extra recovery-only reads, near +1s and +3s. Normal minute/callback reads satisfy those deadlines; late frames do not generate a catch-up loop. A genuine `1m` still displays as `1m` after confirmation. Missing data remains `--`.

This is a bounded confirmation/refresh mitigation, not proof of a firmware fix. If Garmin keeps returning a stale positive value, the face cannot distinguish it from a genuine value. Using the whole-hour `ActivityMonitor.Info.timeToRecovery` as a zero override would erase valid final-hour minutes, so that alternative was rejected.

There are no added timers, forced updates, background services, storage writes, or changes to wake-only behavior. All rechecks occur after the existing awake guard. Normal rendering adds a bounded number of color changes and line segments; device battery use has not been measured.

### Build, rollback, and follow-up checks

1. Keep your working source folder and device-built `SkyRing.prg` as the rollback copy.
2. Clone or download this revision into a clean folder and open the folder containing `manifest.xml` in VS Code.
3. Build for **Forerunner 965 / fr965**, with your existing developer key and `monkey.jungle`.
4. Install using the same `.prg` filename and application ID as before. Detailed instructions are in [BUILD_WINDOWS.md](BUILD_WINDOWS.md).
5. Confirm that the former WX/battery/elevation footer is gone, text is larger, the remaining rows fit, and sunrise/sunset labels do not collide with the body values. Check the largest step and recovery numbers you normally see.
6. Confirm both colored four-hour traces, current stress still displayed above its trace, and genuine gaps during unavailable stress periods. A measured stress zero must not be treated as missing. Confirm several normal sleep/wake cycles; sleeping stays black.
7. When Garmin's recovery is zero, check that it reads READY after waking. A pending positive read can briefly show `--`; it must not get stuck. Recheck the following morning. When recovery is genuinely positive, confirm that its value returns after approximately one second.
8. Confirm yellow bars against each day's recorded goal, especially if adaptive goals changed. Today is the rightmost bar; a missing goal deliberately cannot turn a bar yellow.

If the blip persists, record whether it lasts less than one second, around three seconds, or longer, and whether the native recovery screen still reads zero. That distinguishes a first-frame transient from a sustained discrepancy without pretending that a minute-valued API has a freshness timestamp.

No prebuilt `.prg` is included: the local generic build is for source checking and is not a device-targeted installable artifact. [VALIDATION.md](VALIDATION.md) records what was and was not executed.

### Simulator finding

The owner saw a current stress value but a blank stress trace in the SDK 9.2.0 simulator, then confirmed that the same build displayed stress history on the physical watch. Current stress and historical stress use separate Garmin sources, so one can be available without the other. A [Garmin forum report](https://forums.garmin.com/developer/connect-iq/f/connect-iq-web-store/441912/emulator-sets-sensor-history-samples-time-into-future) describes simulator history timestamps in the future. This is a plausible explanation for samples being rejected by the four-hour history window, but no raw timestamp log established it for this particular simulator session. No simulator-specific workaround, fabricated history, or diagnostic source changes are included in this release.

### Official API references

- [Recovery complication](https://developer.garmin.com/connect-iq/api-docs/Toybox/Complications.html#COMPLICATION_TYPE_RECOVERY_TIME-const): minute-valued native reading.
- [Complication fields](https://developer.garmin.com/connect-iq/api-docs/Toybox/Complications/Complication.html): no observation timestamp.
- [WatchFace lifecycle](https://developer.garmin.com/connect-iq/api-docs/Toybox/WatchUi/WatchFace.html): normal high-power updates.
- [SensorHistory](https://developer.garmin.com/connect-iq/api-docs/Toybox/SensorHistory.html): measured HR and stress history.
- [Activity history](https://developer.garmin.com/connect-iq/api-docs/Toybox/ActivityMonitor/History.html): recorded per-day steps and step goals.
- [Activity info](https://developer.garmin.com/connect-iq/api-docs/Toybox/ActivityMonitor/Info.html): today's step goal and the less precise whole-hour recovery alternative.
