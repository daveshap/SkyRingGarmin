# Garmin Connect IQ & HRM 600 Engineering Bible (Invariants & Post-Mortem Catalog)

- **Version:** `1.06`
- **Effective Date:** `2026-12-30`
- **Target Hardware & SDK:** Garmin Forerunner 965 (`fr965`, CIQ 5.2 / SDK 9.2.0, Compiler2 `-O 2p -w`) + Garmin HRM 600 (BLE `0x180D` / Garmin `0x0087` Open Mode + ANT+)
- **Monorepo Single Source of Truth (`C:\Garmin_HRM_Apps`):**
  1. `Garmin_HRM_Walk_Hike/` (Walk & Hike HRM)
  2. `Garmin_HRM_Breathing_Biofeedback/` (HRV / RSA & IMST Biofeedback HRM)
  3. `Garmin_HRM_Mobility/` (3D Posture Sphere & Autonomic Mobility HRM)
  4. `Garmin_HRM_4x4/` (Norwegian 4x4, Hill Max HR Calibration & Hill Intervals HRM)
  5. `Garmin_HRM_Cycling/` (Road, Gravel & MTB Cycling HRM with Virtual Power & 2-Layer Stamina Cap)
  *(Companion watch-face repository: `C:\SkyRingGarmin`)*
- **Canonical Sync Rule:** `C:\Garmin_HRM_Apps\docs\GARMIN_ENGINEERING_BIBLE.md` and `C:\Garmin_HRM_Apps\docs\GARMIN_DESIGN_UI_UX_BIBLE.md` are the single canonical Bible pair for the entire HRM-centric app suite (enforced by `node tools/check_all.js` with zero duplicate per-app copies). Every field bug, hardware quirk, DSP edge case, or power drain discovered anywhere in the suite MUST be cataloged here and enforced in automated `tools/check_*.js` and `(:test)` suites so the same bug is never repeated.

---

## 1. Master Architecture Invariants (Quick Checklist)

1. **Zero Radio Hijack:** Never call `BluetoothLowEnergy.pairDevice(...)` and never open `new Ant.GenericChannel(...)` against an HRM strap. Let Garmin's native sensor hub own the `.FIT` strap connection while `HrmManager` verifies external presence passively.
2. **Zero `getRegisteredSensors()` Gate:** Never require `Sensor.getRegisteredSensors()` to list the strap before declaring `STATE_CONNECTED`—straps paired in Open Mode via the FR965 native *Sensors & Accessories* menu are frequently omitted from CIQ `getRegisteredSensors()`.
3. **Suppress Wrist OHR While Strap Is Locked (With Watchdog & Teardown Restore):** Call `Sensor.disableSensorType(Sensor.SENSOR_ONBOARD_HEARTRATE)` once the external strap locks, guard with a `3.5s..10s` live-HR watchdog, and **always** restore `SENSOR_ONBOARD_HEARTRATE` on teardown.
4. **Wrap-Safe 32-Bit Timers Only:** `System.getTimer()` is a signed 32-bit integer that wraps negative after `24.85` days of watch uptime. Store optional timestamps strictly as `Number? = null` (never `-1`) and compute every elapsed duration via `((nowMs - thenMs) & 0x7FFFFFFF)`.
5. **`.equals()` String Comparisons Only:** Never write `str == "literal"` or `str != "literal"` in Monkey C (`==` tests object identity, not character equality).
6. **Zero Guesswork Physiology & Zero Auto-Laps:** Never fabricate Firstbeat Exercise Load, EPOC, or Acute:Chronic Ratio in Monkey C, and never call `Session.addLap()` automatically during interval/hill transitions (triggers loud Garmin Connect Mobile phone voice callouts).
7. **True `0 Hz` Post-Save Shutdown & Display-Mode Power Scaling:** Shut down UI timers, BLE scan, `Sensor`, `registerSensorDataListener`, and `Position.LOCATION_DISABLE` immediately upon entering `PHASE_SAVED`; draw `0 Hz` in `DISPLAY_MODE_OFF` and `0.2 Hz` in `DISPLAY_MODE_LOW_POWER`.
8. **Single Canonical `bin/<App>.prg` Binary:** Compile with `-r -O 2p -w` (`0` warnings) strictly to `bin/<App>.prg` (never leave duplicate `.prg` copies inside `source/`), and always terminate `simulator.exe` in a `finally` block after unit tests.

---

## 2. Complete Post-Mortem Bug Catalog (`ENG-001` – `ENG-031`)

Every bug below occurred during real development, 10-agent adversarial audits, or outdoor FR965 + HRM 600 field testing across our 5 apps.

---

### Domain A: HRM 600 Radio, Pairing, BLE/ANT+ Coexistence & Wrist OHR

#### `ENG-001` — HRM 600 Secure Mode Lockout & `BluetoothLowEnergy.pairDevice()` Radio Hijack
- **Symptom:** App stayed stuck on `"SEARCHING / TAP TO RECONNECT"` even after confirming `"Connect to HRM in Open Mode"`, or hijacked the BLE link so Garmin's native `.FIT` recorder lost heart rate.
- **Root Cause:** The HRM 600 supports encrypted *Secure Mode* (2 LED blinks) and unencrypted *Open Mode* (3 LED blinks; toggled by holding/pressing the strap button when pairing in FR965 *Settings -> Sensors & Accessories*). Calling `BluetoothLowEnergy.pairDevice()` from Connect IQ attempts an independent GATT connection that fails on Secure connections or steals the single peripheral slot from Garmin's firmware sensor hub. Similarly, opening a raw `Ant.GenericChannel` conflicts with native ANT+ HRM recording.
- **Permanent Fix:** Pair HRM 600 to the watch in **Open Mode** via the native FR965 Sensors menu. In Connect IQ, **never** call `pairDevice()` or `Ant.GenericChannel`; fuse passive BLE advertisements (`0x180D` Heart Rate UUID + `0x0087` Garmin manufacturer data), `AntPlus` listener state, high-rate `heartBeatIntervals` R-R proof, and fresh native `Sensor`/`Activity` HR.

#### `ENG-002` — 1–2 Hz BLE Scan Reconnect Thrash & Nonstop Wrist Buzzing
- **Symptom:** Watch disconnected, beeped, and buzzed once or twice per second continuously.
- **Root Cause:** BLE advertisement packets do not arrive on a deterministic 1.000s clock (radio coexistence with SatIQ GPS and ANT+ creates `1.5–4.0s` packet gaps), and toggling BLE scan reset connection state on every brief gap.
- **Permanent Fix:** Implemented a 4-state hysteresis machine (`SEARCHING`, `CONNECTED`, `RECONNECTING`, `DROPPED`) with a silent `8–12s` `STATE_RECONNECTING` grace buffer, continuous fresh native HR continuity proof (`externalProofAlive`), duty-cycled passive scan bursts, and a single debounced drop alert only when grace fully expires.

#### `ENG-003` — `Sensor.getRegisteredSensors()` False-Disconnect Regression
- **Symptom:** After a power-audit refactor, `Walk/Hike HRM` refused to connect to the HRM 600 at all even though the FR965 system *Sensors* menu explicitly showed `HRM 600: Connected`.
- **Root Cause:** Gating external strap confirmation on `Sensor.getRegisteredSensors(Sensor.SENSOR_HEARTRATE)` returning an enabled entry failed because FR965 firmware frequently returns an empty iterator for BLE/Open-Mode straps managed by the native sensor hub.
- **Permanent Fix:** Excised all `getRegisteredSensors()` gates across every app and banned `hasRegisteredExternalHrm` / `mHasEnabledNativeExternalHrm` in `tools/check_*.js`.

#### `ENG-004` — Works in Lobby, Freezes Forever on `"RECONNECTING 0s"` Once Activity Starts
- **Symptom:** Pre-start Lobby showed live HRM 600 BPM, but pressing `START` froze the strap state on yellow `"RECONNECTING 0s"` for the entire workout.
- **Root Cause:** Two interacting bugs: (1) starting `ActivityRecording.Session` shifted HR delivery timing while `reconnectSecondsLeft()` clamped to `0` without transitioning out of `STATE_RECONNECTING` when cached HR timestamps were laundered across a `6s + 8s` fallback chain; and (2) calling `Sensor.enableSensorType(SENSOR_HEARTRATE)` during a reconnect pulse invalidated `Sensor.registerSensorDataListener` without re-registering it.
- **Permanent Fix:** `sampleFreshSystemHeartRate()` accepts ONLY genuinely fresh ticks (`<= 1.8s` `onSensorEvent` push or newly sanitized sample, zero timestamp laundering); `reconnectSecondsLeft` transitions cleanly to `STATE_DROPPED` or `STATE_CONNECTED`; and `hrm.consumeBeatListenerRefreshNeeded()` immediately re-arms OHR suppression and `registerSensorDataListener`.

#### `ENG-005` — Wrist Optical HR Fallback Contamination & Continuous 24/7 Stress Recording
- **Symptom:** Exiting an activity showed Garmin's main Stress and wrist HR widgets had recorded continuously as if no workout occurred, and brief strap dropouts risked blending wrist PPG into `.FIT` HR.
- **Root Cause:** Native firmware apps automatically disable onboard optical PPG when an external strap locks and suppress 24/7 Stress while `ActivityRecording.Session` is recording; third-party CIQ apps must explicitly manage `SENSOR_ONBOARD_HEARTRATE` alongside an active `ActivityRecording.Session`.
- **Permanent Fix:**
  1. When `hrm.isConnected()` is true, call `Sensor.enableSensorType(Sensor.SENSOR_HEARTRATE)` followed by `Sensor.disableSensorType(Sensor.SENSOR_ONBOARD_HEARTRATE)` (checking boolean return).
  2. Run a `3.5s..10.0s` live-HR watchdog: if firmware blocks external HR flow after disabling onboard OHR, automatically restore onboard OHR and set `mOnboardSuppressionBlocked = true` for that session.
  3. **Always** restore `Sensor.enableSensorType(Sensor.SENSOR_ONBOARD_HEARTRATE)` inside `disableHeartRateSensor()` teardown so back-to-back sessions or watch faces are never left without OHR.

#### `ENG-006` — Green `STRAP` Header + Red `WRIST` Pill Contradiction on Home Screen
- **Symptom:** Top header showed green `[ STRAP ]`, yet a crimson `[ WRIST ]` badge rendered right beside the big HR number.
- **Root Cause:** `WalkHikeView` branched on `if (strapConnected && zone >= 1)`, so during warmup when `hr < Zone 1 floor` (`zone == 0`, `<Z1`), execution fell into the `else` branch and drew the red `[ WRIST ]` degraded-source badge!
- **Permanent Fix:** Branch strictly on `if (strapConnected)` (rendering `<Z1` cleanly inside the nominal strap-locked branch) so `[ WRIST ]` is mathematically impossible whenever `strapConnected == true`.

#### `ENG-007` — Nullable `ScanResult.getServiceUuids()` Crash & Stale Post-Save Strap Lock
- **Symptom:** Malformed BLE advertisements from nearby devices could return `null` for `res.getServiceUuids()`, and `returnToLobby()` briefly flashed green `CONNECTED` before scanning.
- **Permanent Fix:** Wrap `ScanResult` UUID iteration in `try/catch` with explicit `if (uuids == null)` guard, and call `resetConnectionState()` inside `HrmManager.stopListening()`.

---

### Domain B: ECG R-R Beat-to-Beat DSP, Artifact Filtering & Exercise Physiology

#### `ENG-008` — Beat-to-Beat Split-Beat Spikes (`77 >> 136 BPM` Double-Trigger Artifacts)
- **Symptom:** Across quiet breathing and IMST modes, live beat-to-beat HR occasionally jumped from `77 BPM` (`780 ms` R-R) to `136–154 BPM` (`390–440 ms` R-R) for 1–2 seconds before dropping right back to `77 BPM`.
- **Root Cause:** Prominent T-waves, dry electrode patches, or vigorous IMST inspiratory chest-wall EMG occasionally double-trigger the strap's R-wave detector mid-cycle, splitting one `780–880 ms` cardiac interval into two short intervals (`[390, 390]` in one packet or `[440]` followed by `[440]` across consecutive packets). Raw `60000 / 440 = 136.4 BPM`. Meanwhile, BLE `0x2A37` can also emit a 1-second upward spike or downward dropout, and polling `Activity.Info` + `onSensorEvent` at 2 Hz double-counted rejection counters.
- **Permanent Fix:**
  1. **Layer 1 (Cross-Packet Split-Beat Recombiner):** Hold short `< 0.74 × anchor` R-R intervals in `mPendingShortRr` (up to `1600 ms`) and sum consecutive fragments (`[440] + [440] = 880 ms`, or 3-way `[200, 210, 370] = 780 ms`) when their sum lands within `0.74×..1.34×` of the 5-beat median anchor.
  2. **Layer 2 (Asymmetric Step & 5-Beat Median Filter with 4-Beat Consistent Re-Anchor):** Reject isolated unphysiological jumps, but if `4` consecutive rejected beats agree within `<= 15%` of *each other*, treat as a genuine physiological transition and re-anchor cleanly.
  3. **Layer 3 (3-Beat Median + Time-Normalized IIR):** Smooth display BPM with `alpha = dt / (dt + tau)` so filter time constant (`~1.4s`) stays invariant across `55 BPM` vs `195 BPM`.
  4. **System HR Sanitizer (`acceptSanitizedSystemHr`):** Symmetric upward (`4s`) and downward (`2s` consistent) glitch rejection with `700 ms` 2-Hz tick deduplication and a `5s` post-start/resume/reconnect grace window.

#### `ENG-009` — Fatal `1/2×` Sub-Harmonic R-R Deadlock (`165 BPM` Locked at `83 BPM`)
- **Symptom:** If Beat 0 at sprint start was a single missed-beat double interval (`726 ms` = `83 BPM`), followed by real `363 ms` (`165 BPM`) sprint beats, the split-beat recombiner summed every pair of `363 + 363 = 726 ms` indefinitely—locking displayed HR at `83 BPM` forever and preventing the 4x4 `85%` timer from ever starting!
- **Root Cause:** Allowing recombination off a 1-beat anchor with unlimited consecutive recombinations creates a stable `2× R-R` (`1/2× BPM`) sub-harmonic attractor.
- **Permanent Fix:** Three independent safeguards:
  1. Disable split-beat recombination until `mRecentCount >= 3` validated beats establish a real median anchor.
  2. Hard-cap `mConsecutiveRecombines < 2` so genuine high-cadence beats can never be summed continuously.
  3. Cross-check `mDisplayBpm` every second against `hrm.strapBpm()` (`0x2A37`); `> 25%` divergence for `3s` flushes `clearRrState()` immediately.

#### `ENG-010` — Premature `3s` Max HR Spike, Arbitrary `"MAX LOCKED"` App Freeze & `+1 BPM` Buzz Storm
- **Symptom:** During outdoor hill calibration, hitting a new high froze the entire app on `"MAX LOCKED"`, reported `"HILLS 0"` on completion, buzzed 5 times in a row from `172 -> 173 -> 174 -> 177 BPM` while accelerating, and used a too-short `3s` peak window.
- **Root Cause:** `singleRampPlateau` locked `mCalLocked = true` on Hill #1 before hill-completion accounting ran, `if (mCalLocked) return;` halted state updates, and firing an alert on every `+1 BPM` increment spammed haptics mid-climb.
- **Permanent Fix:**
  1. **15-Second Sustained Rolling ECG Mean (`PEAK_WIN_SEC = 15`):** Requires `15` strictly consecutive trusted HRM 600 1-Hz samples (~45 heartbeats; resets to `0` across any null/dropout gap so pre- and post-gap glitches never stitch). Matches clinical 15-second CPET smoothing and eliminates transient 3-second noise (note: Garmin Connect's 4-hour overview chart downsamples to 1–2 min averages, e.g. `172 BPM`, whereas the activity peak and our 15s mean capture sustained peak `177 BPM`).
  2. **Zero Arbitrary Guardrails:** Removed `mCalLocked` and fixed climb-duration/climb-count minimums completely—hill detection runs open-ended for 1 hill or 10 hills.
  3. **5-Second Post-Crest Single Chirp:** Evaluates new peak HR once per climb `5s` after cresting into `AT THE TOP` / `DESCENDING` to capture post-exertion cardiac lag with one clean R2-D2 chirp instead of buzzing on every `+1 BPM` step.
  4. **Explicit After-Action Binary Choice:** Never silently overwrites `calibratedMaxHr`; presents giant blocky `SET MAX <Y>` vs `KEEP <X>` buttons supporting both upward and downward recalibration (rolling back cleanly on `Discard`).

#### `ENG-011` — 4x4 Oscillation Cheating, Boundary Ping-Pong & `%`-vs-Gate Rounding Contradiction
- **Symptom:** Hovering just below `85%` during the 3s freeze debounce still decremented `workRemainingSec` (gifting free interval credit); hovering on the exact `85%` BPM threshold ping-ponged freeze/resume every few seconds; and standard integer rounding displayed `"85%"` at `157 BPM` (`157 / 185 = 84.86%`) while freezing the timer as `"TOO LOW"`.
- **Permanent Fix:**
  - Hold `workRemainingSec` immediately on any tick `< mWorkLowBpm` (debounce delays only the audio/visual freeze alarm, never gifts work credit).
  - Require `2s` sustained `>= mWorkLowBpm` (or `1s` at `>= mWorkLowBpm + 2`) to resume from `ST_WORK_FROZEN`, with `6–10s` audio cooldowns.
  - Define `workLowForMax = ceil(0.85 * maxHr)`, `restLowForMax = ceil(0.70 * maxHr)`, `workHighForMax = floor(0.95 * maxHr)`, and clamp `pctOfMax()` across boundaries so a below-floor BPM (`< workLow`) always renders `<= 84%` and an over-ceiling BPM (`> workHigh`) always renders `>= 96%`.
  - Suppress `"TOO LOW"` push alerts when `validHr == null` (strap dropout freezes silently while `HrmManager` reports `NO HRM`, rather than telling the runner to run faster!).
  - Silence `< 70%` recovery warnings during Rep 4's final 3:00 cooldown (and after `HILL LAPS` reaches its `16:00 @ 85%+` & `25:00 @ 70%+` dual goal).

#### `ENG-012` — Phase-Lag Fragility in Breath Coherence & IMST Final-Breath Ambiguity
- **Symptom:** Zero-lag correlation between lung volume and heart rate underscored valid resonance breathing whenever individual baroreflex phase lead shifted (`~90°–120°`), and uniform `6 × (2s + 4s)` IMST cycles had an overly long `4s` exhale and made Breath 6 feel like Breath 7 was coming.
- **Permanent Fix:** Compute phase-invariant `2 × 2` centered ordinary-least-squares harmonic projection ($R^2 \in [0, 100\%]$) of beat-to-beat HR onto $[\cos\theta(t), \sin\theta(t)]$ in $O(1)$ memory (with `20s` stage washout in Resonance Finder); shorten IMST exhale to `2.5s` (`4.5s` cycle); display `6 LEFT .. 1 LEFT -> LAST! -> 0 LEFT` inside the ring; and flip the final rep's exhale label immediately to `"SET DONE"` / `"ALL DONE"`.

---

### Domain C: Barometric Altimeter, GPS Kinematics & 3D IMU Math

#### `ENG-013` — Noisy GPS Altitude Overwriting Smooth Barometer & DEM `>= 25m` Jump Deadlock
- **Symptom:** Grade `%` jumped wildly on flat streets when `onPositionEvent` overwrote barometric altitude with `±10m` GPS vertical noise, and a `+35m` FR965 DEM auto-calibration jump either triggered a fake hill climb or permanently bricked a hysteresis ascent counter gated on `diff < 25.0f`.
- **Permanent Fix:** Only accept `Position.Info.altitude` when barometric altitude (`Activity.Info.altitude` / `Sensor.Info.altitude`) is stale `> 5000 ms`. On any physically impossible 1-second altitude step (`|step| > 4.0 m/s`), shift `mAltHist`, `mValleyAltM`, `mClimbStartAltM`, and `mClimbPeakAltM` by `step` without adding ascent gain, and re-anchor `mAscentRefAltM = alt` whenever `|diff| >= 25.0f`.

#### `ENG-014` — Delayed Climb #2 V-Turnaround Detection, Summit Lag & Asymmetric Far-Side Hills
- **Symptom:** In outdoor hill testing, Climb #1 detected promptly, but turning around at the bottom for Climb #2 didn't trigger until Climb #2 was nearly over; summit flattening lagged `7s`; stopping at a crosswalk froze `+8%` grade; and going *up and over* a ridge down to a different bottom altitude broke fixed-floor logic.
- **Root Cause:** `mFlatCruiseSec` tested `grade < 1.5f` without a lower bound (`grade > -1.2f`), so negative `-8%` downhill grades incremented `mFlatCruiseSec` to `12` mid-descent and overwrote `mValleyAltM` with a high mid-hill altitude right before the bottom V-turnaround!
- **Permanent Fix:** Built the **4-Phase Relative Terrain Hill Detector** (`AT BOTTOM` / `ASCENDING` / `AT THE TOP` / `DESCENDING`):
  - Restrict valley drift adaptation strictly to flat ground (`-1.2% < grade < +1.2%` and `|step| <= 0.12 m`).
  - Combine 5-second smoothed grade (`GRADE_WIN = 5`) with 2-second local grade (`mShortGradePct`) and valley/peak-anchored turnaround grade so bottom V-turnarounds detect in `2–4s` and summit crests enter `AT THE TOP` in `3s`.
  - Track local extrema (`mValleyAltM`, `mClimbPeakAltM`) purely by slope regime so descending the far side of a mountain to an altitude `30 m` lower (or higher) than the first valley re-anchors `AT BOTTOM` automatically.
  - Decay `mLiveGradePct` to `0.0%` when stationary (`dDist < 3.0 m && |dAlt| < 0.8 m`), and call `flushActiveClimbOnSave()` before `session.stop()` so saving at the summit credits the completed climb.

#### `ENG-015` — Antipodal $180^\circ$ Singularity & Centripetal Contamination on 3D Mobility Sphere
- **Symptom:** Rapidly inverting wrist/trunk orientation ($\hat{g}_1 \cdot \hat{g}_2 \approx -1$) during mobility flows caused geodesic slerp normalization `0 / 0 -> NaN` (`72`-bin Fibonacci posture sphere corruption), while fast arm swings injected centripetal acceleration into static tilt angles.
- **Permanent Fix:** Gate quasi-static posture sphere projection on `||a| - 1g| < 0.18g`; when $\hat{g}_1 \cdot \hat{g}_2 < -0.999$, construct deterministic orthonormal tangent basis vector $\hat{u} \perp \hat{g}_1$ and slerp via $\hat{g}_1 \cos\theta + \hat{u} \sin\theta$ (`0` `NaN`s across all $S^2$ pairs); score movement fluidity separately via dimensionless Log Dimensionless Jerk (LDLJ).

---

### Domain D: Native `.FIT` Recording, Zero-Guesswork Firstbeat Law & Phone Audio Trap

#### `ENG-016` — Homegrown Exercise Load (`25` vs `12`) & Acute:Chronic (`1.8` vs `1.2`) Divergence
- **Symptom:** Walk/Hike post-exercise summary reported Exercise Load `25` and Acute:Chronic Ratio `1.8`, whereas Garmin Connect recorded `12` and `1.2` (`120 / 100`), and Hike vs. Walk produced mismatched effort numbers.
- **Root Cause:** Connect IQ SDK `9.2.0` provides **zero API** to read Garmin's internal Firstbeat activity EPOC / Exercise Load or rolling 7-day acute / 28-day chronic load history (`UserProfile` is also read-only for writing `HRmax`). Any TRIMP/HR-reserve formula coded in Monkey C lacks Garmin's personal VO2max/history state and inevitably diverges from Garmin Connect. Furthermore, native Garmin apps pause briefly on *"Processing..."* while firmware commits `.FIT` Firstbeat metrics.
- **Permanent Fix (The Zero-Guesswork Law):**
  1. Excised every estimated Exercise Load, EPOC, Acute:Chronic, and DFA-alpha1 proxy across all apps.
  2. Record genuine native `.FIT` sports (`SPORT_WALKING`, `SPORT_HIKING`, `SPORT_RUNNING`, `SPORT_TRAINING` + `SUB_SPORT_BREATHING` / `SUB_SPORT_FLEXIBILITY_TRAINING`) with `:name` strictly `<= 15` characters so Garmin's firmware Firstbeat engine computes real VO2 Max, Exercise Load, Training Effect, and Recovery Time natively.
  3. On Watch After-Action Reports, display **only** real measured telemetry and native SDK fields (`Activity.Info.trainingEffect`, `calories`, `averageHeartRate`, `elapsedDistance`, `timerTime`) plus a multi-step post-save settle read (`2.5s / 5.0s / 8.0s` one-shot timer while GPS/BLE radios stay 100% OFF) of `ActivityMonitor.getInfo().timeToRecovery`.

#### `ENG-017` — `Session.addLap()` Smartphone Voice Callout Trap
- **Symptom:** During outdoor 4x4 / hill testing, the runner's paired smartphone shouted `"Lap 1"` and `"Lap 2"` out loud on every phase transition.
- **Root Cause:** Calling `mFitSession.addLap()` inside Connect IQ broadcasts a native `.FIT` lap event that triggers Garmin Connect Mobile's *Audio Prompts -> Lap Alert* voice announcer on the phone.
- **Permanent Fix:** **Permanently banned automatic `.addLap()` calls** (enforced by static regex failure in `tools/check_4x4.js`). Manage all rep, rest, and hill-climb transitions internally in `IntervalEngine` and `FitContributor` fields so the phone remains 100% silent.

#### `ENG-018` — `.FIT` Save Pipeline Ordering, Smart-Recording Flatlines & Hotkey-Exit Data Loss
- **Symptom:** Calling `captureSavedSummary()` before `session.stop()` missed finalized `averageSpeed`/`calories`; writing `MESG_TYPE_SESSION` `FitContributor` fields only after `stop()` dropped developer summaries on several firmware builds; leaving the last valid `%HRmax` in a `MESG_TYPE_RECORD` field during strap dropout drew a fake flatline; and exiting via an FR965 hardware hotkey skipped `Save` and lost the run.
- **Permanent Fix:**
  1. **Mandatory Save Sequence:** `flushActiveClimbOnSave()` -> `writeSessionFitSummaries()` -> `mFitSession.stop()` -> `captureSavedSummary()` -> `mFitSession.save()` (with `discard()` fallback inside `catch` / `!ok` so orphaned recording handles never block future workouts).
  2. **Smart-Recording Discipline:** Update `MESG_TYPE_SESSION` fields continuously whenever values change while recording, and write `0` once to `MESG_TYPE_RECORD` HR fields on strap dropout rather than repeating stale values every second.
  3. **Hotkey-Exit Auto-Save (`stopAppServices` / `onStop`):** If `mFitSession != null`, auto-save workouts with `mActiveSeconds >= 10` and `discard()` accidental `< 10s` starts.
  4. **Garmin Connect Sideload Note:** Raw `FitContributor` streams are embedded in every `.FIT` file, while `fitcontributions.xml` chart labels render in Garmin Connect Mobile/Web when installed via the Connect IQ Store (including a private **Beta App** upload).

---

### Domain E: Monkey C Runtime, 32-Bit Timers, Battery Drain, Input & Build Traps

#### `ENG-019` — Signed 32-Bit `System.getTimer()` 24.85-Day Negative Wraparound
- **Symptom:** After `~24.85` days (`2,147,483,647 ms`) of watch uptime without a reboot, `System.getTimer()` wraps to `-2,147,483,648`. Sentinel checks like `if (mLastHrMs > 0)` or `if (mLastMs == -1)` and raw subtractions `nowMs - mStartMs` immediately fail, freezing timers, falsely dropping HRM lock, or bricking touch cooldowns.
- **Permanent Fix:** All optional millisecond timestamps MUST be typed `Number? = null` (never `-1`, enforced by `tools/check_*.js`), and all elapsed-time math MUST go through wrap-safe bitmasking:
  ```monkeyc
  public static function elapsedMs(nowMs as Number, thenMs as Number?) as Number {
      if (thenMs == null) { return 0x7FFFFFFF; }
      return (nowMs - (thenMs as Number)) & 0x7FFFFFFF;
  }
  ```

#### `ENG-020` — Monkey C `String ==` Identity Trap, Untyped `Storage` & Per-Frame Heap Churn
- **Symptom:** `if (str == "--")` evaluates `false` in Monkey C even when `str` contains `"--"` because `==` on `String` objects checks pointer identity; corrupted `Application.Storage` keys crash unguarded casts; and allocating arrays/dictionaries inside `onUpdate()` or `15–25 Hz` sensor callbacks spikes GC latency and battery draw.
- **Permanent Fix:** Enforce `.equals(...)` via static regex across all `.mc` files; guard every `Storage.getValue()` with `try/catch` + `instanceof`; and pre-allocate all ring buffers, median scratch arrays (`mSortTmp[5]`), and plot vertex arrays (`mPlotX`, `mPlotY`) once in `initialize()`.

#### `ENG-021` — Six-Subsystem Battery & Phantom Power Drain Audit (`Walk/Hike`, `SkyRing`, All Apps)
- **Symptom:** Early builds drained FR965 battery rapidly during and after workouts and on the `SkyRingGarmin` watch face.
- **Root Causes & Permanent 6-Point Power Architecture:**
  1. **Post-Save `0 Hz` Hardware Shutdown:** Previously, BLE scan, GPS, `Sensor`, and the `1 Hz` / `15 Hz` UI timer kept running on the After-Action Report (`PHASE_SAVED`). Now `shutdownRuntimeHardware()` stops all timers, BLE scan, `registerSensorDataListener`, `Sensor.enableSensorEvents(null)`, `Sensor.setEnabledSensors([])`, and `Position.LOCATION_DISABLE` immediately on Save.
  2. **Display-Mode Refresh Scaling (`System.getDisplayMode()`):** Never call `WatchUi.requestUpdate()` when `DISPLAY_MODE_OFF`; throttle `DISPLAY_MODE_LOW_POWER` AOD redraws to `0.2 Hz` (every `5s`, plus immediate redraw on mode/HRM state transition); run `15 Hz` pacer timers **only** in `DISPLAY_MODE_HIGH_POWER` (stepping down to `1 Hz` in `LOW_POWER`/`OFF`).
  3. **SatIQ GPS + Explicit Teardown (Zero GPS on Indoor Apps):** Use `Position.CONFIGURATION_SAT_IQ` where supported, pair with `Position.enableLocationEvents(Position.LOCATION_DISABLE, null)` + `mGpsQuality = Position.QUALITY_NOT_AVAILABLE`, poll `Position.getInfo().accuracy` at 1 Hz so tunnel/canopy loss reflects honestly, and **omit `Positioning` from `manifest.xml`** on stationary indoor apps (`Breathing Biofeedback`, `Mobility`).
  4. **High-Rate Listener Gating:** Register `Sensor.registerSensorDataListener` (`heartBeatIntervals` / `accelerometer`) **only** during `PHASE_ACTIVE` while `mAppActive` (and `hrm.isConnected()` for R-R); unregister immediately on Pause, Lobby, Saved, or backgrounding.
  5. **CIQ 5.2 Multitasking Hooks:** Implement `AppBase.onInactive()` and `AppBase.onActive()` so backgrounding via FR965 hotkeys suspends UI redraws and sensor sync cleanly.
  6. **Watch-Face Specifics (`SkyRingGarmin`):** Cache vector fonts, solar ephemeris (`SolarHelper`), and complication lookups across minute boundaries rather than recalculating every second; remove off-black full-screen fills; and honor `onEnterSleep()` / `onExitSleep()` strictly.

#### `ENG-022` — `Attention.backlight(true)` 60-Second Crash (`BacklightOnTooLongException`) & Arm-Down Wake
- **Symptom:** Calling `Attention.backlight(true)` continuously for `>= 60s` crashes Connect IQ apps on real FR965 hardware with `Attention.BacklightOnTooLongException`, and auto-pulsing backlight after a 5s rest during `DISPLAY_MODE_OFF` lit up an arm-down watch mid-run and wasted battery (or deadlocked cooldown if rest tracking only checked `DISPLAY_LOW_POWER`).
- **Permanent Fix:**
  - Cap continuous backlight hold strictly at `KEEP_AWAKE_MAX_WINDOW_MS = 48000` (`48s`, pulsed every `3s`) inside `pulseBacklightSafe()` wrapped in `try/catch` (entering cooldown immediately if firmware throws).
  - Track cooldown rest across **both** `DISPLAY_LOW_POWER` and `DISPLAY_OFF` (`dispMode != DISPLAY_HIGH_POWER`).
  - On outdoor running apps (`4x4`), default `Screen Hold` to `Standard` wrist-raise wake, and when `Max Awake` is enabled, extend active wrist-raise / touch windows up to `48s` without **ever** auto-waking an arm-down `DISPLAY_OFF` watch. (Stationary eye-monitoring apps like `Breathing Biofeedback` may re-wake after a `>= 5s` burn-in rest window while `PHASE_ACTIVE`.)

#### `ENG-023` — FR965 Touch + 5-Button Input Collisions (`SWIPE_RIGHT`, Sticky Drag, Premature Lobby Start)
- **Symptom:**
  1. Swiping right on the touchscreen triggered `BehaviorDelegate.onBack()` and paused or exited the workout.
  2. A sticky boolean `mSwipeSuppressedForGesture = true` set during `onDrag` stayed stuck `true` when a slow drag ended without firing a synthetic `onSwipe`, swallowing the user's next physical `UP`/`DOWN` button press!
  3. Middle IMST page felt "slippery" (double-stepping 2 pages on one swipe) when `onDrag` and `onNextPage`/`onSwipe` both fired on one gesture.
  4. Tapping `Walk` or `Hike` in the Lobby started the `.FIT` activity immediately instead of letting the user wait for HRM + GPS lock and press `START`.
  5. Popping `Menu2` manually alongside `WatchUi.Confirmation` corrupted the view stack.
- **Permanent Fix:**
  1. Stamp physical `KEY_ESC`/`KEY_LAP` and `KEY_UP`/`KEY_DOWN` timestamps in `onKeyPressed()` (returning `false`), so `onBack()` distinguishes physical `BACK` from touchscreen `SWIPE_RIGHT` (which routes cleanly to `handleTouchTurn(-1)`).
  2. Replace sticky drag booleans with a **time-bounded** `mDragSuppressUntilMs = nowMs + 280` window plus a unified `TOUCH_TURN_COOLDOWN_MS = 450` single-detent gate (`1 gesture == 1 page` everywhere).
  3. Return `false` from `onSelect()` so touchscreen taps reach coordinate-checked `onTap()` while physical `START` is handled explicitly in `onKey(KEY_ENTER / KEY_START)`.
  4. Keep Lobby mode/option toggles strictly non-starting; only the bottom Start CTA pill or physical `START` calls `requestStartFromLobby()`.
  5. Replace `Pause Menu2` with `Discard Confirmation` using `WatchUi.switchToView(...)` so Confirmation's built-in auto-pop returns straight to the root view with zero double-pop crashes.

#### `ENG-024` — White Halo Fringe on Colored BMFont Icons, UUID Collisions & Stale `source/*.prg`
- **Symptom:** Tinted 24 px icons showed ugly gray/white pixel halos against dark cards, and rebuilding `bin/<App>.prg` without updating `source/<App>.prg` left users sideloading an old binary from Windows Explorer.
- **Permanent Fix:** Author all custom icon fonts as **8-bit grayscale** PNGs with `alphaChnl=1 redChnl=0 greenChnl=0 blueChnl=0` in `icons24.fnt` (verified `4-shade [0,1,2,3]` `.mbc` cache); assign a globally unique 32-hex UUID in every repo's `manifest.xml`; and copy `bin/<App>.prg` -> `source/<App>.prg` with SHA-256 verification on every build.

#### `ENG-025` — Windows Connect IQ SDK 9.2.0 Unit-Test CLI Flags & Zombie `simulator.exe` Cleanup
- **Symptom:** Passing `-t` to `monkeyc.bat` or `monkeydo.bat` fails or runs normal launch instead of `(:test)` unit tests, and leaving `simulator.exe` open locks ports or clutters the desktop.
- **Permanent Fix:** On Windows PowerShell 5.1 with SDK `9.2.0`:
  1. Compile unit-test `.prg` using `--unit-test` (without `-r`).
  2. Launch `simulator.exe`, wait `~5s`, and execute `monkeydo.bat bin\<App>_test.prg fr965 /t`.
  3. **Always** wrap simulator test or screenshot runs in `try { ... } finally { Get-Process simulator -ErrorAction SilentlyContinue | Stop-Process -Force }`.
  4. Re-compile release `.prg` with `-r -O 2p -w` (`0` warnings) immediately afterward so `bin\<App>.prg` and `source\<App>.prg` are never left containing debug/unit-test bytecode.

---

### Domain F: Exercise-Physiology & Cross-App Protocol Verification (`v1.02` Additions)

#### `ENG-026` — Clinical NTNU CERG 4x4 Stride-Triggered Ramp vs. Cumulative `80%` Hill Intervals & `60%` Recovery Floor
- **Symptom / Assumption Caught:**
  1. Starting the `4:00` Norwegian 4x4 clock only after reaching `85% HRmax` ignored NTNU CERG's `1–2 min` cardiac ramp-up inside each `4:00` interval (forcing `16:00` physically `>= 85%` instead of clinical `~10–12 min`).
  2. Applying `85%` to up-and-down hill repeats over-prescribed workout duration because ACSM / Garmin Z4+Z5 HIIT begins at **`80% HRmax`** (`hillWorkLowForMax = ceil(0.80 * maxHr)`), and hill repeats are purely cumulative across variable hill lengths (never a fixed `4:00` stop timer).
  3. Setting the active-recovery `"JOG UP"` warning floor at `70% HRmax` treated the *ceiling* of NTNU CERG's **`60–70% HRmax`** recovery band as the floor.
- **Permanent Fix:**
  1. **Stride-Triggered 4x4 Clock:** Keep `AntPlus.RunningDynamics` active alongside BLE Open Mode (`HrmManager.strapWalkingFlag`) to read the HRM 600's flight-phase detector (`RunningDynamicsData.walkingFlag == false` = running, `true` = walking), fused with FR965 wrist cadence (`>= 146 spm`) + SatIQ GPS speed (`>= 2.25 m/s`) fallback. Confirming **`4` consecutive seconds** of running stride fires `CUE_INTERVAL_START` and starts the `4:00` interval clock immediately, followed by `CUE_R2D2_LOCK_IN` once HR locks `>= 85% HRmax` (`90s` ramp grace; `> 95%` overshoot alarm; strap dropout freezes cleanly).
  2. **Purely Cumulative `HILL INTERVALS`:** Targets **`16:00` (`960s`) cumulative `>= 80% HRmax`** + **`25:00` (`1500s`) cumulative `>= 60% HRmax`** across any hill duration with zero `4:00` rep timer or stop-at-4-min alerts.
  3. **CERG `60%` Active Recovery Floor:** `restLowForMax = ceil(0.60 * maxHr)` (`60–70%` Zone 2 recovery).

#### `ENG-027` — Lehrer `120s` Resonance Finder Stages, Multi-Breath Stretch-Release Filtering & `±1.5%` Flat Baseline
- **Symptom / Assumption Caught:**
  1. `90s` Resonance Finder stages (`70s` after `20s` washout) captured only `5` complete breaths at `4.5 br/min`, under-sampling slow cadences relative to `6.5 br/min`.
  2. In `Mobility`, scoring intra-hold parasympathetic `"RELEASING"` off a `-2 BPM` drop in `~2.5s`-smoothed HR after `8s` could false-trigger on a single normal exhalation's RSA dip (`6–12 BPM` cyclic swing with zero net relaxation).
  3. In `Walk/Hike`, accepting grades up to `±2.5%` for `10s` as "flat" diluted Hill Impact deltas on mild false-flats, and `WorkoutSession.mc` lacked `acceptSanitizedSystemHr()`.
- **Permanent Fix:**
  1. Upgraded `FINDER_STAGE_MS` to clinical **`120,000 ms` (`2:00`/stage = `10:00` total, `100s` steady-state scored window)** per Lehrer & Vaschillo guidelines.
  2. Upgraded `MobilityEngine` intra-hold release to compare a breath-cycle-smoothed HR (`mHoldSlowBpm`, `0.20/0.80` beat EMA) against a multi-beat settling mean (`<= 6.5s`) after `>= 10s` hold (`hrDelta <= -3.0 BPM`), verified by unit test to reject pure cyclic `±6 BPM` RSA waves.
  3. Tightened `Walk/Hike` flat calibration to `15s` at `|grade| <= 1.5%` and unified `acceptSanitizedSystemHr()` + the `>= 3-beat` / `< 2-recombine` anti-harmonic zero-alloc R-R filter across all R-R engines.

#### `ENG-028` — `<= 15`-Character `.FIT` Session Name Limit & Dual Sport-HR Zone Profile Fallback
- **Symptom:** `MobilityMode.fitSessionName` passed `"Calisthenics Mobility"` (`21` chars, exceeding Garmin's `15`-char `ActivityRecording.createSession` `:name` guideline), and FR965 maintains separate `HR_ZONE_SPORT_GENERIC` vs `HR_ZONE_SPORT_RUNNING` tables in `UserProfile`.
- **Permanent Fix:** Shortened to `"Calisthenics"` (`12` chars), added automated `<= 15`-char `:name` assertions to `tools/check_*.js`, and added `HR_ZONE_SPORT_GENERIC -> HR_ZONE_SPORT_RUNNING` fallback in `ZoneTracker`.

#### `ENG-029` — Real-Time Rolling `120s` DFA $\alpha_1$ Ramp Inflation, `Double` Heap-Boxing Watchdog Trap & Artifact Gate
- **Hazards Identified & Prevented:**
  1. **Hill-Climb Ramp Inflation:** Computing Peng et al. (1995) integrated walk $y(k) = \sum(RR_i - \overline{RR})$ without removing slow macro HR drift turns a `100 -> 160 BPM` hill climb into a giant quadratic arch in $y(k)$, inflating $\alpha_1$ from `0.58` up to `1.17` (making hard climbs falsely look like easy Zone 1 rest).
  2. **Connect IQ 32-Bit VM `Double` Heap-Boxing Watchdog Crash vs. `float32` Prefix Cancellation:** In Garmin's 32-bit Connect IQ VM, `Number` and `Float` are immediate unboxed stack values, whereas `Double` and `Long` are heap-boxed objects—so allocating/reading `Array<Double>[361]` + calling helper methods inside `O(N)` loops tripped Garmin's `Watchdog Tripped Error - Code Executed Too Long` in simulator launch testing! Conversely, summing raw millisecond $y(k)^2$ in `Float` overflows `float32` significand precision (`3.6e10`).
  3. **Strap-Bounce White-Noise Contamination:** Unfiltered downhill impact artifacts (`> 10%` rejected beats) inject uncorrelated randomness that drags $\alpha_1$ toward `0.50` ("fake fatigue").
- **Permanent Fix (`CardioRespEngine.mc`, `StaminaEngine.mc`):**
  1. **Closed-Form $O(N)$ Odd-Reflected Prefix-Sum Detrender (`DFA_RING_CAP = 180`):** Build one cumulative sum `rawP[0..N]` of `rr[i] - rr[0]` and evaluate every `33-beat` (`W = 16`) odd-reflected local baseline via `1` closed-form subtraction (`0.000` slope shift across steep exponential hill ramps, zero inner method calls, `< 15%` of Connect IQ's strict `Timer` callback bytecode watchdog!).
  2. **100% Unboxed `Float` (`float32`) Prefix Sums in `10 ms` Units (`5s` Step, Zero Heap Alloc):** Scaling integrated $y(k)$ in `10 ms` units (`* 0.01f`) bounds `P2[180]` inside exact `float32` significand precision while running entirely in unboxed 32-bit `Float` across 5 geometric Peng scales `[4, 6, 8, 12, 16]` with precomputed `ln(n)`.
  3. **Artifact & Strap Quality Gates:** Quarantine wrist OHR (`!strapConnected -> null`), track an `80`-beat attempt quality ring (`> 10%` rejected ectopic beats -> `STAM_NOISY` / `SIGNAL NOISY`), and fuse autonomic load $L_{\alpha}(\alpha_1)$ with `15s`-smoothed unmodified native Firstbeat `ActivityMonitor.Info.respirationRate` $L_{fR}(f_R)$ into real-time `STRAIN` (`0..100%`) and `STAMINA` (`100..0%`).

#### `ENG-030` — Cycling Virtual Power Flat-Wind Contamination, Circular Ring-Head Reset & Wrist-vs-Track Heading
- **Hazards Identified & Prevented (`Garmin_HRM_Cycling`):**
  1. **Unseen Headwind / Drafting Poisoning Fatigue Math:** Because aerodynamic power scales with $(v + v_{\text{wind}})^2 \cdot v$, uncompensated flat-road virtual power can err by `±50–100%` in wind/drafting—falsely triggering "bonk/drift" if fed into `W/BPM` durability ratios.
  2. **Wrist Compass vs. Bike Travel Direction:** On a wrist-worn watch gripping bike handlebars, `Activity.Info.currentHeading` (magnetic compass) can point 45–90° off travel direction; meteorological wind projection requires GPS travel direction (`Activity.Info.track` / moving `Position.Info.heading`) and `UserProfile.Profile.weight` in **grams** (`/ 1000.0f`), not kg.
  3. **Circular Smoothing Ring-Head Desync on Coast:** Zeroing `mPwrCount = 0` on coasting without also zeroing `mPwrHead = 0` caused the first post-coast sample (e.g., real power meter `245 W`) to write to slot `1` while the averaging loop read stale slot `0`.
- **Permanent Fix (`CyclingPowerEngine.mc`):**
  1. **Gravity-Fraction `>= 65%` Durability Gate:** Display flat/rolling virtual power honestly as `EST ~W` (with `Toybox.Weather` sheltered wind & barometric air density $\rho$), while strictly gating Layer-2 Durability Max-Tank Ceiling checkpoints (`>= 30s` `W/BPM` + `W/BR`) on **`gravFrac >= 0.65f` & `grade >= 4.0%` sustained `>= 5s`** (or real hardware `Activity.Info.currentPower`).
  2. **Paired `resetPowerSmooth()`:** Always reset both `mPwrHead = 0` and `mPwrCount = 0` on coast clamps, pauses, and power-source transitions; project meteorological wind-FROM vectors strictly onto `Activity.Info.track`; and guard `Toybox.Weather` caches against `> 2h` staleness.

#### `ENG-031` — ~30% Overnight Battery Drain: Post-Save `[ DONE ]` Lobby Re-Ignition, Background Multitasking Leaks, Granular `Sensor` Teardown & `DISPLAY_OFF` Auto-Wake Loops
- **Field Symptom:** ~30% overnight battery drain (~3.8–4.3%/hr across 7–8 hours of sleep vs normal FR965 ~0.15–0.3%/hr).
- **Five Interlocking Root Causes Uncovered Across the Suite:**
  1. **Post-Workout `[ DONE ]` / `BACK` / `START` Silently Re-Ignited All Radios (`Walk_Hike`, `Cycling`, `Biofeedback`, `Mobility`):** On `PHASE_SAVED` After-Action Reports, tapping **`[ DONE ]`** (or pressing physical **`BACK`** or **`START`** in `Walk_Hike` and `Cycling`) called `returnToLobby()` -> `startAppServices()` instead of exiting the app—immediately re-enabling Dual-Band SatIQ GPS (`Position.LOCATION_CONTINUOUS`), BLE passive scan pulses, `AntPlus.RunningDynamics`, continuous high-power `Sensor.SENSOR_HEARTRATE`, and a `1 Hz` `Timer.Timer` while the user lowered their wrist thinking the app had closed.
  2. **Missing / Incomplete CIQ 5.2 `onInactive()` Hardware Suspension & Zero Idle-Lobby Timeout:** Leaving an app in `PHASE_LOBBY` via an FR965 Watch-Face hotkey / Sleep Mode (`AppBase.onInactive()` without `onStop()`) or forgetting an unstarted Lobby left GPS, BLE scanning, ANT+, HR sensors, and `1 Hz` timers running indefinitely (`Walk_Hike`, `Biofeedback`, and `Mobility` lacked `onInactive()` completely; `4x4` and `Cycling` kept GPS/timers/sensors alive in `PHASE_LOBBY`).
  3. **Granular `Sensor.enableSensorType(SENSOR_HEARTRATE)` Teardown Trap & Missing OHR Restore:** `BiofeedbackSession` and `MobilitySession` never re-enabled `SENSOR_ONBOARD_HEARTRATE` on teardown after suppressing it during strap lock, while `Walk_Hike`, `4x4`, and `Cycling` called `Sensor.enableSensorType(Sensor.SENSOR_HEARTRATE)` *during teardown* without calling `Sensor.disableSensorType(Sensor.SENSOR_HEARTRATE)` (capable of leaving System 7/8's granular workout-HR channel active after `setEnabledSensors([])`).
  4. **`Biofeedback` & `Mobility` Infinite `DISPLAY_OFF` `Attention.backlight(true)` Auto-Wake Loop:** `manageScreenKeepAwake()` ran in `PHASE_LOBBY` as well as `PHASE_ACTIVE` and called `Attention.backlight(true)` 5 seconds after entering `DISPLAY_OFF`—creating an unbounded `48s ON / 5s OFF` AMOLED + `15 Hz` timer auto-wake loop if an open-ended session was left active.
  5. **Flag-Gated `stopBleScan()` on Teardown:** `teardownBle()` delegated to `stopBleScan()`, which skipped `BluetoothLowEnergy.setScanState(SCAN_STATE_OFF)` if `mBleScanning` or `mBleReady` ever desynced.
- **Permanent Five-Layer Fix Across All 5 HRM Apps:**
  1. **Clean Exit on `[ DONE ]` & `BACK` in `PHASE_SAVED`:** Physical `BACK` (`return false` after `stopAppServices()`) and `[ DONE ]` (`exitSavedApp()` -> `stopAppServices()` + `System.exit()`) terminate the app cleanly with **0 radios running**.
  2. **Mandatory `onInactive()` / `onActive()` + 3-Minute Idle-Lobby Auto-Sleep (`LOBBY_IDLE_SLEEP_MS = 180000`):** Every app implements `AppBase.onInactive()` / `onActive()`. Backgrounding in `PHASE_LOBBY` / `PHASE_SAVED` or idling `>= 3 min` screen-off (`>= 5 min` awake) in `PHASE_LOBBY` executes `shutdownRuntimeHardware()` (`0 Hz`, GPS OFF, BLE OFF, ANT+ OFF, Sensors OFF); any user tap/button/foreground resume wakes Lobby services cleanly.
  3. **Canonical Sensor Teardown Order:** `Sensor.enableSensorEvents(null)` -> `Sensor.enableSensorType(SENSOR_ONBOARD_HEARTRATE)` -> `Sensor.disableSensorType(SENSOR_HEARTRATE)` (plus bike sensors in Cycling) -> `Sensor.setEnabledSensors([])`.
  4. **Unconditional `SCAN_STATE_OFF` & `ENG-007` State Reset:** `teardownBle()` unconditionally calls `BluetoothLowEnergy.setScanState(SCAN_STATE_OFF)` and `stopListening()` clears `mPendingNativeReenable = false` + connection state across all 5 apps.
  5. **Strict `PHASE_ACTIVE`-Only, Zero-`DISPLAY_OFF` Backlight Hold:** `manageScreenKeepAwake` never runs in `PHASE_LOBBY`, never wakes `DISPLAY_OFF`, and caps AOD hands-free re-wakes in `Biofeedback` / `Mobility` at `MAX_HANDSFREE_AWAKE_MS = 900000` (`15 min`).
