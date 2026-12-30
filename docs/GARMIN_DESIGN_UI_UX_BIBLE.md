# Garmin AMOLED Design, UI & UX Bible (Visual Dictionary)

- **Version:** `1.05`
- **Effective Date:** `2026-12-27`
- **Target Hardware & SDK:** Garmin Forerunner 965 (`fr965`, `454 × 454` round AMOLED, 5-button + capacitive touchscreen, Connect IQ 5.2 / SDK 9.2.0) + Garmin HRM 600
- **Monorepo Single Source of Truth (`C:\Garmin_HRM_Apps`):**
  1. `Garmin_HRM_Walk_Hike/` (Walk & Hike HRM)
  2. `Garmin_HRM_Breathing_Biofeedback/` (HRV / RSA & IMST Biofeedback HRM)
  3. `Garmin_HRM_Mobility/` (3D Posture Sphere & Autonomic Mobility HRM)
  4. `Garmin_HRM_4x4/` (Norwegian 4x4, Hill Max HR Calibration & Hill Intervals HRM)
  5. `Garmin_HRM_Cycling/` (Road, Gravel & MTB Cycling HRM with Virtual Power & 2-Layer Stamina Cap)
  *(Companion watch-face repository: `C:\SkyRingGarmin`)*
- **Canonical Sync Rule:** `C:\Garmin_HRM_Apps\docs\GARMIN_DESIGN_UI_UX_BIBLE.md` and `C:\Garmin_HRM_Apps\docs\GARMIN_ENGINEERING_BIBLE.md` are the single canonical Bible pair for the entire HRM-centric app suite (enforced by `node tools/check_all.js` with zero duplicate per-app copies). Bump `Version` whenever a new visual pattern or field-tested UX rule is ratified.

---

## 1. Fighter-Pilot Avionics Philosophy ("Attention Is Scarce")

1. **Single-Source Deduplication:** Every piece of telemetry appears **once** on a screen in its most intuitive form.
   - Never print a standalone elevation number beside an elevation chart that already renders a live altitude bug.
   - Never repeat total elapsed time inside a center ring when the top-right header pill already displays the clock.
   - Never duplicate live BPM in both a hero lockup and a secondary split cell on the same page.
2. **0.2-Second Glance Legibility Over Density:** When walking, hiking, or sprinting uphill in bright sunlight, attention is scarce and arm motion blurs tiny glyphs. **Add another clean, thematically grouped page rather than crowding a screen or shrinking fonts.**
3. **One Unmistakable Theme Per Page:** A user swiping onto any page must grasp its single theme immediately without reading micro-captions (e.g., *HR & Trend*, *Distance/Steps/Time*, *Zone Minutes*, *Terrain & Climb*, *Heading & Pace*, *Clock & Sunset*, *Respiration & HRV*, *Hill Impact*).
4. **Zero Guesswork / Honest `--` States:** Never display fabricated, interpolated, or placeholder physiological numbers. If a metric requires 15 consecutive ECG seconds, 3 completed breaths, a flat baseline, or Garmin Connect post-upload processing, render `--` cleanly until genuinely measured (or omit unsupported Firstbeat estimates altogether).

---

## 2. `454 × 454` Circular Bezel Geometry & Safe-Chord Dictionary

The Forerunner 965 display is a true `454 × 454` circle centered at `(CX, CY) = (227, 227)` with radius `R = 227 px`. Always maintain a **`10–14 px` optical bezel inset** (`R_safe = 213..215 px`) so rounded card corners, thick strokes, and glyph serifs never touch or clip the curved glass edge.

### 2.1 Horizontal Safe-Chord Table (`R_safe = 215 px`)

| Vertical Y (`px`) | Offset `|y - 227|` | Safe Left..Right X (`px`) | Max Usable Width (`px`) | Canonical UI Role |
|---:|---:|---|---:|---|
| `22..25` | `202` | `155 .. 299` | `144` | Top page-carousel indicator dots / active pill |
| `44..46` | `181` | `112 .. 342` | `230` | Top edge of `[ HRM / STRAP ]` and `[ GPS / TIMER ]` status pills |
| `64` | `163` | `87 .. 367` | `280` | Vertical center of top status pills / AAR title line |
| `82..88` | `145` | `69 .. 385` | `316` | Top edge of chart cards (`w <= 354` only with `r >= 16` rounded corners) |
| `108` | `119` | `48 .. 406` | `358` | Cockpit state/guidance banner (`maxPx = 336`) |
| `138..184` | `43..89` | `29 .. 425` | `396` | Giant `128–134 px` center hero readout (`maxPx = 360..380`) |
| `227` | `0` | `12 .. 442` | `430` | Equator / horizontal progress bar (`w = 336`, `x = 59..395`) |
| `280..282` | `55` | `19 .. 435` | `416` | 2-column split labels (`cx = 138` and `cx = 316`) |
| `336..342` | `115` | `45 .. 409` | `364` | 2-column `76 px` split values (`maxPx = 154` per column) |
| `384` | `157` | `80 .. 374` | `294` | Bottom edge of chart cards / vertical split dividers / footer hints |
| `404` | `177` | `105 .. 349` | `244` | Bottom edge of rounded Lobby Start CTA pill (`w = 276, r = 38`) |

### 2.2 Rounded-Rectangle Corner Invariant
For any rounded rectangle `(x, y, w, h, r)`, the center of each corner arc `(cx_c, cy_c)` must satisfy:
$$\sqrt{(cx_c - 227)^2 + (cy_c - 227)^2} + r \le 215\text{ px}$$

### 2.3 Garmin `VectorFont` Right-Justification Workaround
On Connect IQ `VectorFont` handles, `Graphics.TEXT_JUSTIFY_RIGHT` equals `0`, so `Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER` evaluates to `4` (`TEXT_JUSTIFY_VCENTER` alone), causing horizontal drift on several SDK/device builds. **Always right-align vector text explicitly:**
```monkeyc
var tw = dc.getTextWidthInPixels(txt, font);
dc.drawText(rightEdgeX - tw, y, font, txt, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
```

---

## 3. Typography System & Hard Legibility Floors

### 3.1 Font Face Stack
Load scalable firmware vector fonts via `Graphics.getVectorFont` with `RobotoCondensedBold` primary (optical digit cap height is `~0.76–0.815×` nominal pixel size, allowing massive numbers without horizontal clipping):
- **Bold Stack:** `["RobotoCondensedBold", "RobotoBold", "BionicBold"]`
- **Regular Stack (sparingly, secondary units/ticks only):** `["RobotoCondensedRegular", "RobotoRegular"]`

### 3.2 Canonical Moving-Activity Scale (`Walk/Hike`, `4x4`, `Hill Intervals`)
- **Hard Minimum Floor:** **`26 px` Bold** (`24 px` Bold permitted only on multi-row Walk/Hike pill tags; `23 px` Regular permitted only on `0..5` ruler ticks).
- **Permanently Banned in Moving Apps:** `Graphics.FONT_XTINY` and any vector font `< 23 px`.

| Tier | Size (`px`) | Weight | Usage |
|---|---:|---|---|
| **Hero Primary** | `128 – 134` | Bold | Live BPM hero, 4x4 countdown clock, Walk/Hike distance hero |
| **Hero Compact / AOD** | `96 – 112` | Bold | 5-char `MM:SS` / `XX.XX` overflow cascade, AOD center readout, AAR hero |
| **Split Value** | `76` | Bold | 2-column bottom telemetry values (`PACE`, `HR`, `80% / 16M`, `GAIN · FT`) |
| **Deck / Compact Split** | `56 – 60` | Bold | 3-bay horizontal AAR summary deck or 6-char split cascade |
| **Banner / Block CTA** | `38 – 44` | Bold | State/terrain guidance banner, `AVG HR` value, giant binary choice buttons |
| **Section / Subtitle** | `34` | Bold | Mode card subtitle, AAR page title, AOD state header |
| **Label / Status Pill** | `26 – 28` | Bold | Top `[ HRM ]` / `[ GPS ]` pills, split column headers, chart axis bounds |

### 3.3 Stationary & Gym-Floor Monitoring Scale (`Breathing Biofeedback`, `Mobility`)
Stationary indoor viewing uses `84–86 px` Hero / `66–68 px` Pacer & Hold Countdown / `42–52 px` Split Values / `34 px` Titles / `26 px` Phase Commands, with **`23–24 px` Bold** minimum on gym-floor `Mobility` labels (`zero` `FONT_XTINY` fallbacks) and `20–22 px` permitted only on close-eye `Breathing Biofeedback` sub-captions.

### 3.4 Mandatory Dynamic Width-Fit Cascades
Never draw variable-width strings (`"--"`, `"188"`, `"10:45"`, `"-14%"`, `"1:04:22"`) at a fixed large font without a width guard:
- `fitHeroFont(dc, txt, 380)`: `128 px -> 104 px`
- `fitSplitFont(dc, txt, 154)`: `76 px -> 60 px -> 44 px`
- `fitBannerFont(dc, txt, 336)`: `44 px -> 34 px -> 26 px`

---

## 4. Global Semantic AMOLED & AOD Color Dictionary

### 4.1 Pure-Black AMOLED Surface Hierarchy
- **Canvas Background (`Pal.BG`):** Pure `#000000` (`0x000000`) everywhere—zero off-black full-screen fills (`0x050810`), which emit visible glow in dark rooms, waste pixel current, and reveal transition seams.
- **Card Surface (`Pal.CARD`):** `#0A0F17`–`#0B1018`
- **Elevated / Pill Surface (`Pal.CARD_HI`):** `#121B28`–`#131C2A`
- **Structural Hairline / Divider (`Pal.HAIRLINE`):** `#223044` (`2 px` crisp dividers)
- **Ink Hierarchy:** Primary `Pal.INK` `#FFFFFF` (or `#F4F7FB`), Secondary `Pal.SUB` `#A8B6C8`, Label `Pal.LABEL` `#7E90A8`, Inactive Dot `Pal.MUTED` `#4A5A70`.

### 4.2 Strict Semantic Color Invariants
Colors carry operational meaning and MUST NOT cross-contaminate:
1. **Hardware / Strap Health:**
   - **Connected / Locked:** Vivid Emerald `#00E676` (dark card fill, `2 px` green border, green chest-strap glyph `"C"` / satellite glyph `"S"`).
   - **Searching / Reconnecting (`SYNC` / `WAIT`):** Amber `#FFB300` (solid amber pill with black text during active reconnect grace).
   - **Dropped / Degraded Fallback (`NO HRM` / `NO STRAP` / `WRIST`):** Master-Warning Crimson `#FF1744`–`#FF2A4B` (solid red fill with `#000000` or `#FFFFFF` bold text so peripheral vision catches strap drops in `0.2s`).
   - **Inviolable Rule:** **Never color BPM numbers with an HR Zone color (`Z1..Z5`) when the external strap is disconnected**, and **never show a red `WRIST` pill while `hrm.isConnected() == true`** (even if HR is `< Z1` warmup).
2. **Physiological & Terrain States:**
   - **Emerald `#00E676` (`ZONE_OK` / `COH_HI`):** In target `85–95%` work zone, high HRV coherence (`>= 70%`), summit `AT THE TOP`, or workout goal completed (`SET DONE`, `GOAL DONE`).
   - **Electric Cyan `#00E5FF` (`REST_CYAN` / `INHALE` / `SKY`):** Active recovery (`70–84%`), downhill `DESCENDING`, pacer inhalation, or Hike accent.
   - **Coral / Red `#FF5252` / `#FF1744` (`HR_CORAL` / `HIGH_RED`):** Continuous HR trend trace, uphill `ASCENDING` effort, or over-ceiling `> 95% HRmax` redline warning.
   - **Amber / Gold `#FFB300` (`WARN_AMB` / `HOLD`):** Below-target ramp/freeze (`PUSH 158+`, `JOG UP`), breath hold, or final-rep warning (`1 LEFT` / `LAST!`).

### 4.3 Low-Power Always-On Display (AOD) Palette (`~60%` Luminance)
In `System.DISPLAY_MODE_LOW_POWER`:
- Disable antialiasing (`dc.setAntiAlias(false)`), clear `#000000`, draw zero filled cards, keep `< 8%` pixels lit, use dimmed `~60%` luminance inks (`#B0BCCB` ink, `#00A856` green, `#B88200` amber, `#0099AD` cyan, `#B82E3D` red), and shift all coordinates by a 4-point `±3 px` 15-second orbit (`((nowMs & 0x7FFFFFFF) / 15000) % 4`).

---

## 5. Canonical Screen Archetypes (Visual Dictionary)

### 5.1 Pre-Start Gate Lobby
- **Top Row (`y = 46..134`):** Dual sensor lock tiles (`HRM` left, `GPS` right when outdoor). Tapping `HRM` triggers manual reconnect **only when disconnected** (connected tile is protected against accidental reset).
- **Center Card (`y = 144..258`):** Bordered 2-line Mode Carousel Card (`< MODE TITLE / TARGET SUBTITLE >`). Tapping or pressing `UP`/`DOWN` cycles modes **without starting the activity**.
- **Quick-Tap Option Row (`y = 268..318`):** 1–2 bold `50 px`-tall configuration pills (e.g., `MAX 177` -> Tune Menu; `TONES ON` / `BT AUDIO` / `VIBE ONLY`).
- **Bottom Start CTA (`y = 328..404`, `w = 276, h = 76, r = 38`):** Solid emerald `#00E676` (`START 4x4` / `START LAPS`) when gate sensors lock; hollow dark card with crimson/amber border (`WAIT HRM+GPS`) when gated.

### 5.2 Shared Active Header (`y = 22..82`)
- **Carousel Dots (`y = 22..25`):** Centered `R = 4 px` bright active dot (or `16 × 6 px` pill) + `R = 3 px` muted inactive dots.
- **Twin Status Capsules (`y = 44..82`):** Left `[ HRM / STRAP ]` (`x = 108..222`) + Right `[ GPS / CLOCK / SET X/Y ]` (`x = 232..346`; turns solid amber `[ PAUSED ]` when paused).
- **Halo-Free Custom Glyphs:** Render 24 px hardware icons (`"C"` chest strap, `"S"`/`"G"` satellite, `"U"`/`"V"` climb arrows) from an 8-bit grayscale `alphaChnl=1` BMFont (`icons24.fnt` + `icons24.png`) tinted via `dc.setColor(...)`—never RGBA white-matte PNGs.

### 5.3 Active Cockpit (Hero + Horizontal Gauge + 2-Column Split)
- **State Banner (`y = 108`):** Single concise operational command (`R1/4 · RUN TO GO`, `R2/4 · IN ZONE`, `CLIMB #3 · 80%+`, `AT THE TOP`, `GOAL DONE · COOL`).
- **Giant Center Hero (`y = 138..184`):** `128–134 px` Bold primary number, paired with right-stacked `26–38 px` unit/zone badge (and optional `AVG HR` strip at `y = 207` when paired with a lower chart).
- **Horizontal Progress Gauge (`y = 246`, `336 × 12 px`, `r = 6`):** Acts simultaneously as the structural equator divider and a `0–100%` progress bar. **Prefer horizontal progress bars over `R = 220` outer-perimeter circular arcs** whenever top header pills occupy `y = 46..82`, because a clockwise perimeter arc from 12 o'clock collides with the top-left header pill at `~92–96%` sweep.
- **2-Column Bottom Split (`y = 268..384`):** Crisp `2 px` center vertical divider at `x = 227`, labels at `y = 280..282`, giant `76 px` values at `y = 340..342` centered at `x = 138` and `x = 316`. (Reserve 3-column mini-decks strictly for stationary indoor biofeedback/AAR totals.)

### 5.4 Full-Session Time-Series Charts
- **Full Session (`0:00 -> now`) Over Sliding Windows:** Show the whole workout curve so pacing drift, hill repeats, and cardio progression remain visible.
- **True-Range Y-Axis Normalization:** Scale `[lo..hi]` strictly to observed `[minV..maxV]` (with small breathing pad, or `[restLo-10 .. workHi+8]` expanded by actual min/max on target-band charts) so peaks and troughs fill the vertical plot truthfully.
- **Dedicated Right Scale Gutter (`56–74 px`):** Reserve explicit right margin inside the card so the live endpoint beacon (`R = 6` accent circle + `R = 2` white core drawn *over* the curve tip, never a black hole erasing it) never touches 3-digit max/min labels. Apply `>= 30 px` vertical label separation so upper/lower bounds never overlap.
- **5-Point `[1, 4, 6, 4, 1]` Binomial Smoothing & Seam-Free Curtain Fill:** Pre-compute plot vertices into pre-allocated member arrays (`mPlotX`, `mPlotY`); fill area curtains in `2 px` vertical strips with `setAntiAlias(false)` (eliminates dark AA vertical seams), then re-enable `setAntiAlias(true)` for the `3–4 px` curve stroke.

### 5.5 Concentric 15 Hz Biofeedback Pacer Ring
- Driven at `15 Hz` (`66 ms`) **only** while `System.getDisplayMode() == DISPLAY_MODE_HIGH_POWER`.
- Outer `R = 112 px` (`penW = 14`) phase progress ring + inner expanding/contracting diaphragm ring (`R = 76..96 px`, `penW = 3`).
- Keep `rLung >= 76 px` whenever 3 stacked text lines (`Phase Command` at `cy - 32`, `Countdown` at `cy + 8`, and `6 LEFT` / `LAST!` / `0 LEFT` at `cy + 46`) sit inside the ring, and keep the bottom badge `<= 7` characters so `lung = 0.0` contraction retains `>= 18 px` horizontal chord clearance.
- On set-based breathing protocols (IMST), flip the final breath's exhale label immediately from `"RELEASE"` to emerald-green **`"SET DONE"`** (`"ALL DONE"` on the final set) + **`"0 LEFT"`** the instant the final inhalation finishes so the user never braces for a nonexistent extra breath.

### 5.6 Multi-Page After-Action Report (AAR) & Blocky Binary Choice
- **Visually Distinct AAR Pages:** Never render 3 identical text grids. Differentiate each summary page structurally:
  - *Page 1 (Hero Monument):* Giant primary outcome (`104–112 px` Zone Work / Distance / Calibrated Max HR) + structural split or 3-bay mission deck.
  - *Page 2 (Visual Telemetry):* Full-session HR band chart or `0..5` color-segmented Firstbeat Aerobic Training Effect ruler + 2-column physiological summary (`AVG / PEAK`, `RECOVERY`, `CALORIES`).
  - *Page 3 (Decision or Saved Plaque):* Un-boxed top status header + single bordered primary CTA (`[ DONE ]` or `[ NEW RUN ]`).
- **Giant Blocky Binary Choice (`UPDATE MAX HR?`):** Whenever asking the user a post-workout binary question (e.g., updating Max HR from `X -> Y` upward or downward), dedicate the entire screen to two unmistakable full-width blocky buttons (`320 × 98 px`, `r = 20`):
  1. Top solid emerald block: **`SET MAX <Y>`** (`44 px` Bold dark text; also triggered by physical `START`)
  2. Bottom bordered dark block: **`KEEP <X>`** (`44 px` Bold white text; also triggered by physical `BACK`)

### 5.7 Video-Game Stamina / RPM Gauge & Dual Terrain-Strain Correlation Chart
- **Video-Game Stamina Cockpit (`PAGE_STAMINA`):**
  - Always label the hero metric explicitly (`STAMINA` above `XX%` or `STAM` beside it) so cause banners (`HEAT DRIFT · CAP 88%`) are never misread as the hero percentage itself.
  - **2-Layer Continuous RPG Stamina + Durability Ceiling Bar (`Cycling HRM`):** Precision continuous bar (`336 × 24 px`, `r = 8`) rendering exact-proportion current Stamina (`0..stamPct%`) from the left, subtle `25/50/75%` interior quarter notches across the dark open recoverable track, and an exact-proportion right-end crimson hatched **Durability Max-Tank Cap** (`capPct%..100%`) separated by a `3 px` crimson ceiling wall + `2 px` inset gap.
  - **12-Segment Armor / Shift-Light Bar (`Walk/Hike`, `4x4`):** Discrete blocks (`12 × 25 px`, `3 px` gaps) shifting semantic tank color (`>= 55%` Emerald, `22..54%` Amber, `< 22%` Crimson).
  - **2-Column Engine Split (`y = 280..342`):** Giant matched-font **`DFA A1`** (left) | **`BR / MIN`** (right).
- **Dual Terrain-Strain Correlation Card (`PAGE_CLIMB_STRAIN` / `PAGE_CLIMB_POWER` / `PAGE_RUN_ELEV`):**
  - Keep the **Elevation Silhouette** visually recessive (muted slate-charcoal backdrop capped to `<= 65%` of plot height in Cycling so it never collides visually with the `100%` Strain ceiling or competes with the bright foreground trace) and render the **`4 px` Rising Cardiopulmonary Strain Curve** as the sole glowing foreground curve on an explicit **`100%` / `0%`** absolute Y-axis.

---

## 6. Touch, 5-Button, Menu, Audio & Haptic UX Standards

1. **Single-Detent Touch + Pure 5-Button Coexistence:**
   - Every vertical or horizontal swipe steps **exactly 1 page** (`DRAG_SWIPE_THRESHOLD_PX = 68`, `TOUCH_TURN_COOLDOWN_MS = 450 ms`, time-bounded `280 ms` `mDragSuppressUntilMs`) with uniform stickiness across all active and saved pages.
   - Left-edge touchscreen `SWIPE_RIGHT` MUST step backward 1 page and **never** pause, discard, or exit an active session (isolated from hardware `KEY_ESC` via `onKeyPressed()` timestamping).
   - Physical `START` pauses active workouts (opening Pause `Menu2`) and resumes **immediately** with one press if the user is viewing the paused watch screen.
   - Physical `BACK` during an active workout jumps back to Page 1 Cockpit without pausing or adding unwanted `.FIT` laps.
   - `Hold UP` (`onMenu`) during an active workout opens a **non-pausing** Live Options menu (`Audio Alerts`, `Screen Hold`, `Reconnect HRM`).
2. **Context-Aware Pause Menu Ordering:**
   - Item 1: `Resume`
   - Item 2: `Save Run` / `Save Activity` (immediately below `Resume`!)
   - **Hide `Reconnect HRM` whenever `hrm.isConnected() == true`**; show it only when the strap is actually disconnected.
   - `Discard` at the bottom, guarded by `WatchUi.switchToView(new WatchUi.Confirmation(...), ...)`.
3. **Audio & Haptic Discipline:**
   - **Zero Phone Voice Callouts:** Never trigger `Session.addLap()` automatically—the phone must stay 100% silent during workouts.
   - **Pleasant Piezo Frequencies Only (`1950–4200 Hz`):** Use crisp single/double beeps or clean musical arpeggios (e.g., ascending R2-D2 lock-in chirp, descending low alert, `5..1` countdown pips). Never use harsh dual-tone DTMF phone auto-dialer buzzes (`Attention.TONE_KEY` / discordant low square waves), and never pass `0 Hz` to `ToneProfile`.
   - **3 User-Selectable Modes Where Audio Cues Exist:** `Piezo` (custom watch melodies + haptics), `System / BT` (`Attention.TONE_*` routed to Bluetooth earbuds + haptics), and `Vibe Only` (orthogonal `1 / 2 / 3`-pulse haptic patterns so eyes-free cues remain distinguishable without sound).

---

## 7. Mandatory Pre-Release Visual Verification Gate

Before declaring any new screen or UI edit finished:
1. Render high-resolution `454 × 454` FR965 simulator screenshots covering every modified screen, including **worst-case string states** (3-digit BPM `188`, `MM:SS` timers, negative grades `-12%`, disconnected red `[ NO HRM ]` / `[ WRIST ]`, and binary prompt states).
2. Inspect the rendered PNGs through an **uncontaminated blind visual critic** (fresh `research` subagent with `read_file` vision and zero implementation bias) checking for bezel clipping, text/divider collisions, font floor violations, duplicate telemetry, and semantic color ambiguity.
3. Fix every flagged defect and re-verify before delivery.
