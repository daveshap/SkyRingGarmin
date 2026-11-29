import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Complications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;
import Toybox.Weather;

// Layout in pixels relative to the screen centre (454 px display).
module Lay {
    const RING_R = 220;
    const RING_W = 12;
    const CONTENT_R = 211.0;    // Inner track edge minus 3px clearance.
    const MARKER_R = 214;       // 12px Moon marker remains inside the 227px display.
    const MARKER_R_SUN = 213;   // 28px weather/sun glyph stays inside the 227px bezel at all angles.
    const ICON_MAIN = 28;
    const ICON_SMALL = 22;
    const ICON_ADV = 34;
    const SMALL_ADV = 24;

    // Top solar-noon emblem (de-duplicated: peak degrees live in the Sundial strip).
    const NOON_ICON_Y = -196;

    // Sundial Hero Clock + Left Date Wing + Right Civil ("Atomic") Clock Wing
    const SOLAR_LBL_Y = -134;
    const SOLAR_TIME_Y = -64;
    const WING_LBL_Y = -104;
    const WING_VAL_Y = -72;
    const WING_DX_L = 138;
    const WING_DX_R = 136;

    // 3-Column Sundial Telemetry Strip (INCL | PEAK | TO SUNSET / TO SUNRISE)
    const SUN_LBL_Y = -30;
    const SUN_VAL_Y = -2;
    const SUN_COL1_X = -102;
    const SUN_COL2_X = -12;
    const SUN_COL3_X = 90;
    const SUN_DIV1_X = -58;
    const SUN_DIV2_X = 32;

    // Horizon Sunrise / Sunset markers
    const HORIZ_X = 200;
    const HORIZ_ICON_Y = -46;
    const HORIZ_LABEL_Y = -6;

    // Vitals + 4h Sparklines + Conditional Recovery Notification Box
    const VIT_Y = 48;
    const VIT_DX_IDLE = 72;
    const VIT_HR_REC = -104;
    const VIT_ST_REC = -8;
    const REC_BOX_X = 52;
    const REC_BOX_W = 98;
    const REC_BOX_H = 66;
    const REC_BOX_CX = 101;
    const SPARK_W_IDLE = 96.0;
    const SPARK_W_REC = 82.0;
    const SPARK_TOP = 7;
    const SPARK_BOTTOM = 31;

    // Daily + 7-day Steps Row, and Static 4-Metric Weather Row
    const ROWA_Y = 116;
    const ENV_Y = 154;

    const STALE_MIN = 120;      // soften weather reading text when data is older than this
    const HOLD_SEC = 1800;      // keep the last good stress reading this long
    const HISTORY_SAMPLES = 1024; // per series; preserve gaps if native data exceeds this bound
}

class SkyRingView extends WatchUi.WatchFace {

    // Consolidated native vector font tiers (9 handles instead of 12) + 2 icon atlases.
    private var fHero;
    private var fTime;
    private var fN46;
    private var fN38;
    private var fN32;
    private var fN28;
    private var fL22;
    private var fL20;
    private var fL18;
    private var fI22;
    private var fI16;

    private var aHero as Number = 0;
    private var aTime as Number = 0;
    private var aN46 as Number = 0;
    private var aN38 as Number = 0;
    private var aN32 as Number = 0;
    private var aN28 as Number = 0;
    private var aL22 as Number = 0;
    private var aL20 as Number = 0;
    private var aL18 as Number = 0;

    // Mode and cache control
    private var mRefreshKey as Number = -1;
    private var mVisible as Boolean = false;
    private var mSleeping as Boolean = false;
    private var mLastDisplayMode as Number = System.DISPLAY_MODE_OFF;
    private var mLastFrameAt as Number = -1;
    private var mComplicationsDirty as Boolean = true;
    private var mHrHistory = null;
    private var mHrHistoryPollAt as Number = -1;
    private var mHrHistorySampleAt as Number = 0;

    // Sky & precomputed minute-cached ring slices ([startDeg, endDeg, color, ...])
    private var mAstro as Dictionary? = null;
    private var mStopPos as Array = [];
    private var mStopCol as Array = [];
    private var mRingSlices as Array<Number> = [];
    private var mLocApprox as Boolean = true;
    private var mSavedLoc = null;

    // Settings / device
    private var mIs24 as Boolean = false;
    private var mStatuteTemp as Boolean = true;
    private var mDowStr as String = "";
    private var mDayMonStr as String = "";

    // Metrics & daily-cached step history
    private var mSteps = null;
    private var m7d = null;
    private var m7dComplete as Boolean = false;
    private var mBars = null;
    private var mBarGoals = null;
    private var mPastStepDay as Number = -1;
    private var mPastStepRecords as Array = [];

    private var mStress = null;
    private var mStressAt as Number = 0;
    private var mTempC = null;
    private var mHum = null;
    private var mDewC = null;
    private var mCond = null;
    private var mWxAgeMin = null;
    private var mUv = null;
    private var mStressId = null;
    private var mRecoveryHours = null;
    private var mHrSpark = null;
    private var mStressSpark = null;
    private var mHistoryAt as Number = -1;

    function initialize() {
        WatchFace.initialize();
        // Load persisted fallback coordinates once from flash storage; avoid
        // repeated filesystem reads on every wake and minute refresh.
        try {
            mSavedLoc = Application.Storage.getValue("loc");
        } catch (e) {
            mSavedLoc = null;
        }

        // Only stress uses complications. Recovery reads native ActivityMonitor hours.
        if (Toybox has :Complications) {
            // Direct reads must not depend on notification setup succeeding.
            try {
                mStressId = new Complications.Id(Complications.COMPLICATION_TYPE_STRESS);
            } catch (e) {
            }
            try {
                Complications.registerComplicationChangeCallback(method(:onComplicationChanged));
            } catch (e) {
            }
            if (mStressId != null) {
                try {
                    Complications.subscribeToUpdates(mStressId);
                } catch (e) {
                }
            }
        }
    }

    // Native vector fonts on FR965; text never passes through a custom bitmap atlas.
    private function nativeFont(size as Number) {
        var font = null;
        if (Graphics has :getVectorFont) {
            font = Graphics.getVectorFont({
                :face => ["RobotoCondensedRegular", "RobotoRegular"],
                :size => size
            });
        }
        if (font == null) {
            font = (size <= 18) ? Graphics.FONT_XTINY :
                ((size <= 26) ? Graphics.FONT_TINY : Graphics.FONT_SMALL);
        }
        return font;
    }

    function onLayout(dc as Graphics.Dc) as Void {
        fHero = nativeFont(78);
        fTime = nativeFont(64);
        fN46 = nativeFont(46);
        fN38 = nativeFont(38);
        fN32 = nativeFont(32);
        fN28 = nativeFont(28);
        fL22 = nativeFont(22);
        fL20 = nativeFont(20);
        fL18 = nativeFont(18);

        aHero = Graphics.getFontAscent(fHero);
        aTime = Graphics.getFontAscent(fTime);
        aN46 = Graphics.getFontAscent(fN46);
        aN38 = Graphics.getFontAscent(fN38);
        aN32 = Graphics.getFontAscent(fN32);
        aN28 = Graphics.getFontAscent(fN28);
        aL22 = Graphics.getFontAscent(fL22);
        aL20 = Graphics.getFontAscent(fL20);
        aL18 = Graphics.getFontAscent(fL18);

        // Bundled icon artwork stays as the two small bitmap resources.
        fI22 = WatchUi.loadResource(Rez.Fonts.F_icons22);
        fI16 = WatchUi.loadResource(Rez.Fonts.F_icons16);
    }

    function onShow() as Void {
        mVisible = true;
        mSleeping = false;
        mLastFrameAt = -1;
        mRefreshKey = -1;
        mHrHistoryPollAt = -1;
        WatchUi.requestUpdate();
    }

    function onHide() as Void {
        mVisible = false;
        mLastDisplayMode = System.DISPLAY_MODE_OFF;
        mLastFrameAt = -1;
    }

    function onEnterSleep() as Void {
        mSleeping = true;
        mLastDisplayMode = System.DISPLAY_MODE_LOW_POWER;
        // Clear the last visible frame; there is deliberately no always-on face.
        if (mVisible) {
            WatchUi.requestUpdate();
        }
    }

    function onExitSleep() as Void {
        mSleeping = false;
        mLastFrameAt = -1;
        mRefreshKey = -1;
        mHrHistoryPollAt = -1;
        // Do not gate this on an old visibility flag either.
        WatchUi.requestUpdate();
    }

    private function displayMode() as Number {
        var mode = (System has :getDisplayMode) ? System.getDisplayMode() : null;
        return WakeState.resolve(mode, mSleeping, mVisible);
    }

    private function isAwake() as Boolean {
        return displayMode() == System.DISPLAY_MODE_HIGH_POWER;
    }

    function onComplicationChanged(id as Complications.Id) as Void {
        // Remember changes even while asleep. Read at the next awake frame;
        // native updates must not perform sensor work or wake the display.
        mComplicationsDirty = true;
        if (isAwake()) {
            WatchUi.requestUpdate();
        }
    }

    // ------------------------------------------------------------------ update

    function onUpdate(dc as Graphics.Dc) as Void {
        var mode = displayMode();
        // Let Garmin own the physical display. An OFF update does no drawing
        // or data work. HIGH_POWER overrides stale callback flags.
        if (mode == System.DISPLAY_MODE_OFF) {
            mLastDisplayMode = mode;
            return;
        }
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        // There is no always-on renderer: LOW_POWER is completely black.
        if (mode != System.DISPLAY_MODE_HIGH_POWER) {
            mLastDisplayMode = mode;
            return;
        }
        var cx = dc.getWidth() / 2;
        var cy = dc.getHeight() / 2;
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }

        var clock = System.getClockTime();
        var now = Time.now();
        var nowSec = now.value();
        if (WakeState.needsRefresh(mode, mLastDisplayMode, mLastFrameAt, nowSec)) {
            mRefreshKey = -1;
            mHrHistoryPollAt = -1;
        }
        mLastDisplayMode = mode;
        mLastFrameAt = nowSec;
        // Refresh cached data once per minute while awake, and immediately after waking.
        var key = nowSec / 60;
        if (key != mRefreshKey) {
            refresh(now, clock);
            mRefreshKey = key;
            mComplicationsDirty = false;
        } else if (mComplicationsDirty) {
            readStress(now);
            mComplicationsDirty = false;
        }
        if (mAstro == null) {
            return;
        }

        drawRing(dc, cx, cy);
        drawHeader(dc, cx, cy, nowSec, clock);
        drawVitals(dc, cx, cy, nowSec);
        drawRowA(dc, cx, cy);
        drawEnv(dc, cx, cy);
    }

    private function refresh(now as Time.Moment, clock as System.ClockTime) as Void {
        var ds = System.getDeviceSettings();
        mIs24 = ds.is24Hour;
        mStatuteTemp = ds.temperatureUnits == System.UNIT_STATUTE;

        // Fetch Weather.getCurrentConditions() ONCE per refresh and share the
        // snapshot between location resolution and weather display fields.
        var cc = (Toybox has :Weather) ? Weather.getCurrentConditions() : null;
        var loc = location(clock, cc);
        mAstro = Astro.compute(now.value(), loc[0] as Float, loc[1] as Float, clock.timeZoneOffset);
        buildStops();

        var info = Gregorian.info(now, Time.FORMAT_MEDIUM);
        mDowStr = (info.day_of_week as String).toUpper();
        mDayMonStr = (info.month as String).toUpper() + " " + info.day.format("%d");

        readStress(now);
        readWeatherFrom(now, cc);

        // Fetch ActivityMonitor.getInfo() ONCE per refresh for both steps and recovery.
        var am = null;
        if (Toybox has :ActivityMonitor) {
            try {
                am = ActivityMonitor.getInfo();
            } catch (e) {
                am = null;
            }
        }
        readActivityFrom(now, am);
        readRecoveryFrom(am);

        if (mHistoryAt < 0 || now.value() < mHistoryAt || now.value() - mHistoryAt >= 300) {
            mHrSpark = buildHistory(now, false);
            mStressSpark = buildHistory(now, true);
            mHistoryAt = now.value();
        }
    }

    // ------------------------------------------------------------------ data

    // [lat, lon] in degrees. Order: weather station, recent GPS, in-memory saved, time-zone estimate.
    private function location(clock as System.ClockTime, cc) as Array {
        mLocApprox = false;
        var deg = null;
        if (cc != null) {
            var p = cc.observationLocationPosition;
            if (p != null) {
                deg = p.toDegrees();
            }
        }
        if (!validDeg(deg)) {
            var ai = Activity.getActivityInfo();
            if (ai != null) {
                var p2 = ai.currentLocation;
                if (p2 != null) {
                    deg = p2.toDegrees();
                }
            }
        }
        if (validDeg(deg)) {
            var pair = deg as Array;
            var la2 = pair[0].toFloat();
            var lo2 = pair[1].toFloat();
            // Compare against in-memory cache; write flash Storage only when moved > ~11 km.
            if (!(mSavedLoc instanceof Array) || (mSavedLoc as Array).size() != 2
                    || ((mSavedLoc as Array)[0] - la2).abs() > 0.1
                    || ((mSavedLoc as Array)[1] - lo2).abs() > 0.1) {
                var nextLoc = [la2, lo2];
                mSavedLoc = nextLoc;
                try {
                    Application.Storage.setValue("loc", nextLoc);
                } catch (e) {
                }
            }
            return [la2, lo2];
        }
        if (validDeg(mSavedLoc)) {
            var cached = mSavedLoc as Array;
            return [cached[0].toFloat(), cached[1].toFloat()];
        }
        // Last resort: float longitude from UTC offset (1 degree per 4 minutes = 240 s).
        // Note: on physical Garmin watches clock.dst is often 0 while timeZoneOffset
        // already includes DST; solar time remains explicitly marked '~' approximate.
        mLocApprox = true;
        return [0.0, (clock.timeZoneOffset - clock.dst).toFloat() / 240.0];
    }

    private function validDeg(deg) as Boolean {
        if (!(deg instanceof Array) || deg.size() < 2 || deg[0] == null || deg[1] == null) {
            return false;
        }
        if (!((deg[0] instanceof Number) || (deg[0] instanceof Float) || (deg[0] instanceof Double))
                || !((deg[1] instanceof Number) || (deg[1] instanceof Float) || (deg[1] instanceof Double))) {
            return false;
        }
        var la = deg[0].toFloat();
        var lo = deg[1].toFloat();
        // Some firmware reports 180/180 or 0/0 when it has no fix.
        return la.abs() < 89.9 && lo.abs() < 179.9 && !(la == 0.0 && lo == 0.0);
    }

    // Preserve the observation timestamp: rereading an old sample must not
    // repeatedly renew its freshness. Missing/moving samples are skipped.
    private function firstValid(it, now as Time.Moment) as Array? {
        if (it == null) {
            return null;
        }
        while (true) {
            var s = it.next();
            if (s == null) {
                return null;
            }
            if (s.when == null) { continue; }
            var age = now.value() - s.when.value();
            if (age > Lay.HOLD_SEC) { return null; }
            if (age >= 0 && s.data != null && s.data >= 0 && s.data <= 100) {
                return [s.data, s.when.value()];
            }
        }
        return null;
    }

    // Live stress from Garmin's complication, else the newest valid history sample.
    // The last good value is held for 30 minutes instead of flashing "--"
    // (Garmin can't measure stress while you're moving).
    private function readStress(now as Time.Moment) as Void {
        var v = null;
        var observedAt = now.value();
        if (mStressId != null) {
            try {
                v = Complications.getComplication(mStressId).value;
            } catch (e) {
                v = null;
            }
        }
        if (v != null && (v.toNumber() < 0 || v.toNumber() > 100)) {
            v = null;
        }
        if (v == null && (Toybox has :SensorHistory) && (SensorHistory has :getStressHistory)) {
            var sample = firstValid(SensorHistory.getStressHistory({
                :period => new Time.Duration(Lay.HOLD_SEC),
                :order => SensorHistory.ORDER_NEWEST_FIRST
            }), now);
            if (sample != null) {
                var pair = sample as Array;
                v = pair[0];
                observedAt = pair[1];
            }
        }
        if (v != null) {
            mStress = v;
            mStressAt = observedAt;
        } else if (now.value() - mStressAt > Lay.HOLD_SEC) {
            mStress = null;
        }
    }

    private function readActivityFrom(now as Time.Moment, am) as Void {
        mSteps = (am != null && (am has :steps)) ? am.steps : null;
        var stepGoal = (am != null && (am has :stepGoal)) ? am.stepGoal : null;

        // Historical completed days (yesterday and 5 prior dates) change only
        // across local calendar dates; cache them per serial local day.
        var date = Gregorian.info(now, Time.FORMAT_SHORT);
        var today = DaySteps.dayNumber(date.year, date.month, date.day);
        if (today != mPastStepDay && (Toybox has :ActivityMonitor)) {
            var records = [];
            var hist = ActivityMonitor.getHistory();
            if (hist != null) {
                for (var i = 0; i < hist.size(); i++) {
                    var h = hist[i];
                    if (h != null && h.startOfDay != null && h.steps != null) {
                        var hd = Gregorian.info(h.startOfDay, Time.FORMAT_SHORT);
                        var dayGoal = (h has :stepGoal) ? h.stepGoal : null;
                        records.add([DaySteps.dayNumber(hd.year, hd.month, hd.day), h.steps, dayGoal]);
                    }
                }
            }
            mPastStepRecords = records;
            mPastStepDay = today;
        }
        var summary = DaySteps.summarizeWithGoals(today, mSteps, stepGoal, mPastStepRecords);
        mBars = summary[:bars];
        mBarGoals = summary[:goals];
        m7d = summary[:sum];
        m7dComplete = summary[:complete];
    }

    private function readWeatherFrom(now as Time.Moment, cc) as Void {
        mTempC = null;
        mHum = null;
        mDewC = null;
        mCond = null;
        mWxAgeMin = null;
        mUv = null;
        if (cc == null) {
            return;
        }
        mTempC = cc.temperature;
        mHum = cc.relativeHumidity;
        if (cc has :dewPoint) {
            mDewC = cc.dewPoint; // Native Celsius; null means unavailable. Zero/negative are valid.
        }
        mCond = cc.condition;
        if (cc has :uvIndex) {
            mUv = cc.uvIndex;
        }
        var obs = cc.observationTime;
        if (obs != null) {
            var age = now.compare(obs) / 60;
            mWxAgeMin = (age < 0) ? 0 : age;
        }
    }

    private function readRecoveryFrom(info) as Void {
        mRecoveryHours = null;
        if (info != null && (info has :timeToRecovery)) {
            mRecoveryHours = RecoveryTime.validHours(info.timeToRecovery);
        }
    }

    private function readRecovery() as Void {
        // Standalone entry point retained for direct ActivityMonitor read tests.
        mRecoveryHours = null;
        if (Toybox has :ActivityMonitor) {
            try {
                readRecoveryFrom(ActivityMonitor.getInfo());
            } catch (e) {
                mRecoveryHours = null;
            }
        }
    }

    private function currentHr(nowSec as Number) {
        if (!isAwake()) {
            return null;
        }
        var ai = Activity.getActivityInfo();
        if (ai != null && ai.currentHeartRate != null
                && ai.currentHeartRate > 0 && ai.currentHeartRate < ActivityMonitor.INVALID_HR_SAMPLE) {
            return ai.currentHeartRate;
        }

        // Request at most 8 newest samples (zero Duration allocation), guard
        // against null iterators/exceptions, and throttle fallback scans to 30s.
        if (mHrHistoryPollAt < 0 || nowSec < mHrHistoryPollAt || nowSec - mHrHistoryPollAt >= 30) {
            mHrHistoryPollAt = nowSec;
            mHrHistory = null;
            mHrHistorySampleAt = 0;
            try {
                var it = ActivityMonitor.getHeartRateHistory(8, true);
                if (it != null) {
                    for (var i = 0; i < 8; i++) {
                        var s = it.next();
                        if (s == null) {
                            break;
                        }
                        if (s.when == null) {
                            continue;
                        }
                        var age = nowSec - s.when.value();
                        if (age > 300) {
                            break;
                        }
                        if (age >= 0 && s.heartRate > 0 && s.heartRate < ActivityMonitor.INVALID_HR_SAMPLE) {
                            mHrHistory = s.heartRate;
                            mHrHistorySampleAt = s.when.value();
                            break;
                        }
                    }
                }
            } catch (e) {
                mHrHistory = null;
            }
        }
        if (mHrHistory != null && nowSec >= mHrHistorySampleAt && nowSec - mHrHistorySampleAt <= 300) {
            return mHrHistory;
        }
        return null;
    }

    // Both charts use the same four-hour clock and ten-minute buckets.
    // Read native history only; the current stress value can be held during
    // movement and must never be copied into missing historical buckets.
    private function buildHistory(now as Time.Moment, stress as Boolean) {
        if (!(Toybox has :SensorHistory)) {
            return null;
        }
        var span = 4 * 3600;
        var start = now.value() - span;
        var buckets = new HistoryBuckets(now.value(), stress ? 0 : 1,
            stress ? 100 : ActivityMonitor.INVALID_HR_SAMPLE - 1);
        try {
            var it = null;
            if (stress) {
                if (!(SensorHistory has :getStressHistory)) { return null; }
                it = SensorHistory.getStressHistory({
                    :period => new Time.Duration(span),
                    :order => SensorHistory.ORDER_NEWEST_FIRST
                });
            } else {
                if (!(SensorHistory has :getHeartRateHistory)) { return null; }
                it = SensorHistory.getHeartRateHistory({
                    :period => new Time.Duration(span),
                    :order => SensorHistory.ORDER_NEWEST_FIRST
                });
            }
            // Fixed work limit even if firmware supplies unexpectedly dense
            // history. If capped, older buckets stay gaps; nothing is fabricated.
            for (var i = 0; i < Lay.HISTORY_SAMPLES; i++) {
                var sample = it.next();
                if (sample == null) { break; }
                if (sample.when != null) {
                    var when = sample.when.value();
                    if (when < start) { break; } // Explicit newest-first iterator.
                    buckets.add(when, sample.data);
                }
            }
        } catch (e) {
            return null;
        }
        return buckets.finish();
    }

    // ------------------------------------------------------------------ helpers

    private function tw(dc as Graphics.Dc, s as String, font) as Number {
        return dc.getTextWidthInPixels(s, font);
    }

    // Text with its baseline at `base`.
    private function text(dc as Graphics.Dc, x as Numeric, base as Numeric, font, asc as Number, color as Number, s as String) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, base - asc, font, s, Graphics.TEXT_JUSTIFY_LEFT);
    }

    private function textC(dc as Graphics.Dc, cx as Numeric, base as Numeric, font, asc as Number, color as Number, s as String) as Void {
        text(dc, cx - tw(dc, s, font) / 2, base, font, asc, color, s);
    }

    private function textR(dc as Graphics.Dc, x as Numeric, base as Numeric, font, asc as Number, color as Number, s as String) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, base - asc, font, s, Graphics.TEXT_JUSTIFY_RIGHT);
    }

    // Icon glyph with its top-left corner at (x, top).
    private function glyph(dc as Graphics.Dc, x as Numeric, top as Numeric, font, ch as String, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, top, font, ch, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // Horizon icons: fixed rise/set colors; only ring ticks subdue after passing.
    private function drawHorizonIcon(dc as Graphics.Dc, x as Numeric, top as Numeric, rising as Boolean) as Void {
        glyph(dc, x, top, fI16, rising ? "a" : "z", rising ? Pal.RISE_ICON : Pal.SET_ICON);
        glyph(dc, x, top, fI16, "o", Pal.SUN);
    }

    private function polar(cx as Numeric, cy as Numeric, r as Numeric, theta as Float) as Array {
        var t = theta * 0.0174532925;
        return [cx + r * Math.sin(t), cy - r * Math.cos(t)];
    }

    // Clockwise-from-top degrees -> Garmin arc degrees (counter-clockwise from 3 o'clock), 0..359.
    // Integers on purpose: drawArc truncates its angles, and equal start/end draws a full circle.
    private function gAng(theta as Number) as Number {
        var a = (90 - theta) % 360;
        if (a < 0) {
            a += 360;
        }
        return a;
    }

    // ------------------------------------------------------------------ sky ring

    private function ringColor(t as Float) as Number {
        for (var i = 0; i < 8; i++) {
            var p0 = mStopPos[i] as Float;
            var p1 = mStopPos[i + 1] as Float;
            if (t <= p1) {
                if (p1 - p0 < 0.001) {
                    return mStopCol[i + 1] as Number;
                }
                var f = (t - p0) / (p1 - p0);
                if (f < 0.0) {
                    f = 0.0;
                }
                return Pal.lerp(mStopCol[i] as Number, mStopCol[i + 1] as Number, f);
            }
        }
        return mStopCol[8] as Number;
    }

    private function pushSlice(out as Array<Number>, t1 as Number, t2 as Number, elapsed as Boolean) as Void {
        if (t2 <= t1) {
            return;
        }
        var c = ringColor(((t1 + t2) / 2.0).abs());
        if (elapsed) {
            c = Pal.scale(c, 0.32);   // the part of today already gone
        }
        // Start 1 degree early so neighbouring slices overlap and no seams show.
        var s = gAng(t1 - 1);
        var e = gAng(t2);
        if (s == e) {
            return;                   // equal angles would draw a full circle
        }
        out.add(s);
        out.add(e);
        out.add(c);
    }

    // Precompute the Sky Ring arc slices once per minute so 1-Hz awake frames
    // execute only integer drawArc calls with zero float/color interpolation.
    private function buildStops() as Void {
        var a = mAstro as Dictionary;
        var hg = a[:hGold] as Float;
        var ha = a[:hAstro] as Float;
        mStopPos = [0.0, hg * 0.68, hg, a[:hRise], a[:hCivil], a[:hNaut], ha, ha + (180.0 - ha) * 0.4, 180.0];
        mStopCol = [0xFFE7AE, 0xFFD27A, 0xFFB55A, 0xFF8A45, 0xD0628C, 0x6A4FB8, 0x2E2F74, 0x1A1B45, 0x141536];

        var slices = [] as Array<Number>;
        if (!mLocApprox) {
            var zoneLo = hg - 4.0;
            var zoneHi = ha + 4.0;
            var sunI = Fmt.round(a[:sunH] as Float);
            var t = -180;
            while (t < 180) {
                var at = t.abs();
                var at2 = (t + 6).abs();
                var inZone = (at >= zoneLo && at <= zoneHi) || (at2 >= zoneLo && at2 <= zoneHi);
                var t2 = t + (inZone ? 3 : 6);
                if (t2 > 180) {
                    t2 = 180;
                }
                if (t < sunI && t2 > sunI) {
                    pushSlice(slices, t, sunI, true);
                    pushSlice(slices, sunI, t2, false);
                } else {
                    pushSlice(slices, t, t2, t2 <= sunI);
                }
                t = t2;
            }
        }
        mRingSlices = slices;
    }

    private function tick(dc as Graphics.Dc, cx as Number, cy as Number, theta as Float, color as Number) as Void {
        var p1 = polar(cx, cy, Lay.RING_R - Lay.RING_W / 2 - 9, theta);
        var p2 = polar(cx, cy, Lay.RING_R - Lay.RING_W / 2 - 2, theta);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(p1[0], p1[1], p2[0], p2[1]);
    }

    private function drawRing(dc as Graphics.Dc, cx as Number, cy as Number) as Void {
        if (mLocApprox) {
            // A time zone cannot determine sunrise, sunset, or sun elevation.
            dc.setColor(Pal.TRACK, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(Lay.RING_W);
            dc.drawCircle(cx, cy, Lay.RING_R);
            textC(dc, cx, cy + Lay.NOON_ICON_Y + 20, fL18, aL18, Pal.DIMMER, "LOCATION --");
            return;
        }
        var a = mAstro as Dictionary;
        var sunH = a[:sunH] as Float;
        var hRise = a[:hRise] as Float;
        var sunUp = a[:sunUp] as Boolean;
        var sp = polar(cx, cy, Lay.MARKER_R_SUN, sunH);

        dc.setPenWidth(Lay.RING_W);
        var slices = mRingSlices;
        var nSlices = slices.size();
        for (var i = 0; i < nSlices; i += 3) {
            dc.setColor(slices[i + 2], Graphics.COLOR_TRANSPARENT);
            dc.drawArc(cx, cy, Lay.RING_R, Graphics.ARC_CLOCKWISE, slices[i], slices[i + 1]);
        }

        // Ticks: solar noon, sunrise, sunset, with their horizon labels.
        dc.setPenWidth(2);
        tick(dc, cx, cy, 0.0, Pal.TICK);
        var riseMin = a[:riseMin] as Number;
        if (riseMin >= 0) {
            var riseTick = (sunH > -hRise) ? Pal.TICK : Pal.RISE_ICON;
            var setTick = (sunH > hRise) ? Pal.TICK : Pal.SET_ICON;
            tick(dc, cx, cy, -hRise, riseTick);
            tick(dc, cx, cy, hRise, setTick);

            drawHorizonIcon(dc, cx - Lay.HORIZ_X, cy + Lay.HORIZ_ICON_Y, true);
            text(dc, cx - Lay.HORIZ_X, cy + Lay.HORIZ_LABEL_Y, fL22, aL22, Pal.DIM, Fmt.clock(riseMin, mIs24));
            drawHorizonIcon(dc, cx + Lay.HORIZ_X - Lay.ICON_SMALL, cy + Lay.HORIZ_ICON_Y, false);
            textR(dc, cx + Lay.HORIZ_X, cy + Lay.HORIZ_LABEL_Y, fL22, aL22, Pal.DIM, Fmt.clock(a[:setMin] as Number, mIs24));
        }

        // Solar-noon mark at 12 o'clock (peak degrees moved to Sundial telemetry strip).
        glyph(dc, cx - Lay.ICON_SMALL / 2, cy + Lay.NOON_ICON_Y, fI16, "P", Pal.PEAK_ICON);

        // The Moon uses its local sky projection so the horizontal diameter
        // represents its own horizon, independently of the Sun's hour angle.
        var mp = polar(cx, cy, Lay.MARKER_R, a[:moonRing] as Float);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(mp[0], mp[1], 12);
        var moonUp = a[:moonUp] as Boolean; // Current upper-limb horizon test; independent of the solar ring.
        var moonLit = moonUp ? Pal.MOON_LIT : Pal.scale(Pal.MOON_LIT, 0.6);
        drawMoon(dc, mp[0], mp[1], 10, a[:illum] as Float, a[:waxing] as Boolean, a[:south] as Boolean,
            moonLit, Pal.MOON_DARK);
        // A rim identifies the moon even near new moon; illumination stays phase-accurate.
        dc.setPenWidth(1);
        dc.setColor(Pal.scale(moonLit, 0.65), Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(mp[0], mp[1], 10.5);

        // Weather-aware solar marker: shows current sky condition at the Sun's
        // hour angle on the ring; never substitutes a moon glyph at night.
        var sx = Fmt.round(sp[0]);
        var sy = Fmt.round(sp[1]);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(sx, sy, 14);
        drawConditionIconScaled(dc, sx - 14, sy - 14, ringSunGlyph(mCond), sunUp ? 1.0 : 0.55);
    }

    // Phase-accurate moon disc. Short-circuits near new/full moon to avoid
    // 1-px antialiased fringe bleed from underlying contrasting circles.
    private function drawMoon(dc as Graphics.Dc, xf as Numeric, yf as Numeric, r as Number, k as Float,
            waxing as Boolean, south as Boolean, lit as Number, dark as Number) as Void {
        var x = Fmt.round(xf);
        var y = Fmt.round(yf);
        if (k <= 0.02) {
            dc.setColor(dark, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, y, r);
            return;
        }
        if (k >= 0.98) {
            dc.setColor(lit, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, y, r);
            return;
        }
        dc.setColor(dark, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x, y, r);

        var litRight = (waxing != south);
        dc.setColor(lit, Graphics.COLOR_TRANSPARENT);
        if (litRight) {
            dc.setClip(x, y - r - 1, r + 2, 2 * r + 3);
        } else {
            dc.setClip(x - r - 1, y - r - 1, r + 1, 2 * r + 3);
        }
        dc.fillCircle(x, y, r);
        dc.clearClip();

        // Terminator: a lit ellipse when gibbous, a dark one when crescent.
        var e = 2.0 * k - 1.0;
        var rx = Fmt.round(e.abs() * r);
        if (rx > 0) {
            dc.setColor(e > 0.0 ? lit : dark, Graphics.COLOR_TRANSPARENT);
            dc.fillEllipse(x, y, rx, r);
        }
    }

    // ------------------------------------------------------------------ sundial header

    private function localClockParts(clock as System.ClockTime) as Array<String> {
        if (mIs24) {
            return ["LOCAL", clock.hour.format("%02d") + ":" + clock.min.format("%02d")];
        }
        var lp = Fmt.clock12(clock.hour * 60 + clock.min);
        return ["LOCAL " + lp[1], lp[0]];
    }

    private function drawHeader(dc as Graphics.Dc, cx as Number, cy as Number,
            nowSec as Number, clock as System.ClockTime) as Void {
        var a = mAstro as Dictionary;

        // Left Wing: Day of week + Month/Day
        var leftX = cx - Lay.WING_DX_L;
        textC(dc, leftX, cy + Lay.WING_LBL_Y, fL18, aL18, Pal.SUBTLE, mDowStr);
        textC(dc, leftX, cy + Lay.WING_VAL_Y, fN28, aN28, Pal.DIM, mDayMonStr);

        // Center Hero: 12-hour Apparent Solar Time (rolls over on the exact solar second!)
        var solarMin = (a[:solarOffsetSec] != null)
            ? Astro.solarMinuteAt(nowSec, a[:solarOffsetSec] as Number)
            : (a[:trueMin] as Number);
        var sp = Fmt.clock12(solarMin);
        var solarDigits = (mLocApprox ? "~" : "") + sp[0];
        var solarAmPm = sp[1];

        var lblW = Lay.SMALL_ADV + tw(dc, "SOLAR", fL20);
        var lblX = cx - lblW / 2;
        glyph(dc, lblX, cy + Lay.SOLAR_LBL_Y - 18, fI16, "U", Pal.SUN);
        text(dc, lblX + Lay.SMALL_ADV, cy + Lay.SOLAR_LBL_Y, fL20, aL20, Pal.GOLD, "SOLAR");

        var heroFont = fHero;
        var heroAsc = aHero;
        if (tw(dc, solarDigits, heroFont) > 144) {
            heroFont = fTime;
            heroAsc = aTime;
        }
        if (tw(dc, solarDigits, heroFont) > 148) {
            heroFont = fN46;
            heroAsc = aN46;
        }
        var sdW = tw(dc, solarDigits, heroFont);
        var apW = tw(dc, solarAmPm, fL20);
        var hx = cx - sdW / 2 - (apW * 42) / 100;
        text(dc, hx, cy + Lay.SOLAR_TIME_Y, heroFont, heroAsc, Pal.GOLD, solarDigits);
        text(dc, hx + sdW + 4, cy + Lay.SOLAR_TIME_Y, fL20, aL20, Pal.PEAK_TEXT, solarAmPm);

        // Right Wing: Smaller Civil ("Atomic") Clock
        var rightX = cx + Lay.WING_DX_R;
        var loc = localClockParts(clock);
        textC(dc, rightX, cy + Lay.WING_LBL_Y, fL18, aL18, Pal.SUBTLE, loc[0]);
        textC(dc, rightX, cy + Lay.WING_VAL_Y, fN28, aN28, Pal.INK, loc[1]);

        // Sundial Telemetry Strip: INCL (now) | PEAK (solar noon max) | TO SUNSET / TO SUNRISE
        if (mLocApprox) {
            textC(dc, cx, cy - 10, fN28, aN28, Pal.DIM, "location needed");
            return;
        }

        dc.setPenWidth(1);
        dc.setColor(Pal.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(cx + Lay.SUN_DIV1_X, cy + Lay.SUN_VAL_Y - 26, cx + Lay.SUN_DIV1_X, cy + Lay.SUN_VAL_Y + 2);
        dc.drawLine(cx + Lay.SUN_DIV2_X, cy + Lay.SUN_VAL_Y - 26, cx + Lay.SUN_DIV2_X, cy + Lay.SUN_VAL_Y + 2);

        var altStr = Fmt.round(a[:alt] as Float).format("%d") + "°";
        var peakStr = Fmt.round(a[:peak] as Float).format("%d") + "°";
        textC(dc, cx + Lay.SUN_COL1_X, cy + Lay.SUN_LBL_Y, fL18, aL18, Pal.ALT_ICON, "INCL");
        textC(dc, cx + Lay.SUN_COL1_X, cy + Lay.SUN_VAL_Y, fN28, aN28, Pal.PEAK_TEXT, altStr);

        textC(dc, cx + Lay.SUN_COL2_X, cy + Lay.SUN_LBL_Y, fL18, aL18, Pal.PEAK_ICON, "PEAK");
        textC(dc, cx + Lay.SUN_COL2_X, cy + Lay.SUN_VAL_Y, fN28, aN28, Pal.PEAK_TEXT, peakStr);

        var hRise = a[:hRise] as Float;
        var sunUp = a[:sunUp] as Boolean;
        var cdLbl;
        var cdVal;
        var cdCol;
        var cdFont = fN28;
        var cdAsc = aN28;
        if (hRise >= 180.0) {
            cdLbl = "DAYLIGHT";
            cdVal = "ALL DAY";
            cdCol = Pal.GOLD;
            cdFont = fL22;
            cdAsc = aL22;
        } else if (hRise <= 0.0) {
            cdLbl = "POLAR";
            cdVal = "SUN DOWN";
            cdCol = Pal.SET_ICON;
            cdFont = fL22;
            cdAsc = aL22;
        } else if (sunUp) {
            cdLbl = "TO SUNSET";
            cdVal = Fmt.duration(a[:nextMin] as Number);
            cdCol = Pal.SET_ICON;
        } else {
            cdLbl = "TO SUNRISE";
            cdVal = Fmt.duration(a[:nextMin] as Number);
            cdCol = Pal.RISE_ICON;
        }
        if (tw(dc, cdVal, cdFont) > 104) {
            cdFont = fL22;
            cdAsc = aL22;
        }
        textC(dc, cx + Lay.SUN_COL3_X, cy + Lay.SUN_LBL_Y, fL18, aL18, cdCol, cdLbl);
        textC(dc, cx + Lay.SUN_COL3_X, cy + Lay.SUN_VAL_Y, cdFont, cdAsc, Pal.INK, cdVal);
    }

    // ------------------------------------------------------------------ vitals

    private function drawVitals(dc as Graphics.Dc, cx as Number, cy as Number, nowSec as Number) as Void {
        var base = cy + Lay.VIT_Y;
        var showRec = RecoveryTime.isActive(mRecoveryHours);
        var colHr = showRec ? (cx + Lay.VIT_HR_REC) : (cx - Lay.VIT_DX_IDLE);
        var colSt = showRec ? (cx + Lay.VIT_ST_REC) : (cx + Lay.VIT_DX_IDLE);
        var sparkW = showRec ? Lay.SPARK_W_REC : Lay.SPARK_W_IDLE;

        // Heart rate + 4 h trace
        var hr = currentHr(nowSec);
        vital(dc, colHr, base, "H", (hr != null) ? Fmt.round(hr).format("%d") : "--");
        drawSpark(dc, colHr, base + Lay.SPARK_TOP, base + Lay.SPARK_BOTTOM, sparkW, mHrSpark, false);

        // Current stress + 4 h trace on the same clock as HR
        vital(dc, colSt, base, "X", (mStress != null) ? Fmt.round(mStress).format("%d") : "--");
        drawSpark(dc, colSt, base + Lay.SPARK_TOP, base + Lay.SPARK_BOTTOM, sparkW, mStressSpark, true);

        // Conditional Recovery notification box: completely hidden when 0h or unavailable.
        if (showRec) {
            var boxX = cx + Lay.REC_BOX_X;
            var boxY = base - 36;
            dc.setPenWidth(2);
            dc.setColor(Pal.CORAL, Graphics.COLOR_TRANSPARENT);
            dc.drawRoundedRectangle(boxX, boxY, Lay.REC_BOX_W, Lay.REC_BOX_H, 11);

            var recCx = cx + Lay.REC_BOX_CX;
            var recStr = (mRecoveryHours as Number).format("%d") + "h";
            var recFont = fN28;
            var recAsc = aN28;
            if (30 + tw(dc, recStr, recFont) > Lay.REC_BOX_W - 10) {
                recFont = fL22;
                recAsc = aL22;
            }
            var rw = 30 + tw(dc, recStr, recFont);
            var rx = recCx - rw / 2;
            glyph(dc, rx, base - 27, fI22, "R", Pal.CORAL);
            text(dc, rx + 30, base - 1, recFont, recAsc, Pal.INK, recStr);
            textC(dc, recCx, base + 21, fL18, aL18, Pal.CORAL, "RECOVERY");
        }
    }

    private function vital(dc as Graphics.Dc, colX as Number, base as Number, ic as String, val as String) as Void {
        var font = fN46;
        var asc = aN46;
        var wv = tw(dc, val, font);
        if (Lay.ICON_ADV + wv > 98) {
            font = fN38;
            asc = aN38;
            wv = tw(dc, val, font);
        }
        if (Lay.ICON_ADV + wv > 98) {
            font = fN28;
            asc = aN28;
            wv = tw(dc, val, font);
        }
        var x = colX - (Lay.ICON_ADV + wv) / 2;
        glyph(dc, x, base - Lay.ICON_MAIN, fI22, ic, Pal.CORAL);
        text(dc, x + Lay.ICON_ADV, base, font, asc, Pal.INK, val);
    }

    private function drawSpark(dc as Graphics.Dc, colX as Number, yTop as Number, yBot as Number,
            sparkW as Float, values, stress as Boolean) as Void {
        if (values == null) {
            return;
        }
        var s = values as Array;
        var n = s.size();
        var lo = 999.0;
        var hi = 0.0;
        var cnt = 0;
        for (var i = 0; i < n; i++) {
            if (s[i] != null) {
                var v = s[i] as Float;
                if (v < lo) { lo = v; }
                if (v > hi) { hi = v; }
                cnt += 1;
            }
        }
        if (cnt < 2) {
            return;
        }
        var minimumSpan = stress ? 20.0 : 12.0;
        if (hi - lo < minimumSpan) {
            var mid = (hi + lo) / 2.0;
            lo = mid - minimumSpan / 2.0;
            hi = mid + minimumSpan / 2.0;
        }
        var x0 = colX - sparkW / 2.0;
        var dx = sparkW / (n - 1);
        var hgt = (yBot - yTop).toFloat();
        dc.setPenWidth(2);
        var px = 0.0;
        var py = 0.0;
        var previousColor = Pal.TRACK;
        var started = false;
        for (var j = 0; j < n; j++) {
            if (s[j] != null) {
                var x = x0 + j * dx;
                var y = yBot - ((s[j] as Float) - lo) / (hi - lo) * hgt;
                var color = stress ? ChartColors.stress(s[j]) : ChartColors.heartRate(s[j]);
                if (started) {
                    // Give adjacent buckets their own fixed reading color.
                    // The vertical autoscale never changes these thresholds.
                    var midX = (px + x) / 2.0;
                    var midY = (py + y) / 2.0;
                    dc.setColor(previousColor, Graphics.COLOR_TRANSPARENT);
                    dc.drawLine(px, py, midX, midY);
                    dc.setColor(color, Graphics.COLOR_TRANSPARENT);
                    dc.drawLine(midX, midY, x, y);
                }
                px = x;
                py = y;
                previousColor = color;
                started = true;
            } else {
                started = false; // Missing samples are gaps, not an invented connecting trace.
            }
        }
        if (started) {
            dc.setColor(previousColor, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(px, py, 2.5);
        }
    }

    // ------------------------------------------------------------------ movement

    // Steps today | 7 daily bars (oldest -> today) | 7-day total
    private function drawRowA(dc as Graphics.Dc, cx as Number, cy as Number) as Void {
        var base = cy + Lay.ROWA_Y;
        var sStr = (mSteps != null) ? Fmt.thousands(mSteps as Number) : "--";
        var wStr = (m7d != null) ? Fmt.thousands(m7d as Number) : "--";
        var ws = tw(dc, sStr, fN38);
        var w7 = tw(dc, wStr, fN32);
        var weekLabel = m7dComplete ? "7d" : "7d*";
        var wu = tw(dc, weekLabel, fL20);
        var barsW = 97;
        var gap = 14;
        var edgeY = (Lay.ROWA_Y + 2).toFloat();
        var available = (2.0 * Math.sqrt(Lay.CONTENT_R * Lay.CONTENT_R - edgeY * edgeY)).toNumber() - 16;
        var core = Lay.ICON_ADV + ws + w7 + 3 + wu;
        if (core + 2 * gap + barsW > available) {
            gap = 8;
            barsW = available - core - 2 * gap;
            if (barsW > 97) { barsW = 97; }
        }
        var showBars = barsW >= 35;
        var middle = showBars ? 2 * gap + barsW : 16;
        var x = cx - (core + middle) / 2;

        glyph(dc, x, base - Lay.ICON_MAIN, fI22, "S", Pal.MINT);
        x += Lay.ICON_ADV;
        text(dc, x, base, fN38, aN38, Pal.INK, sStr);
        x += ws;
        if (showBars) {
            x += gap;
            drawBars(dc, x, base, barsW);
            x += barsW + gap;
        } else {
            x += middle;
        }
        text(dc, x, base, fN32, aN32, Pal.INK, wStr);
        text(dc, x + w7 + 3, base, fL20, aL20, Pal.DIMMER, weekLabel);
    }

    private function drawBars(dc as Graphics.Dc, x0 as Number, base as Number, width as Number) as Void {
        if (mBars == null) {
            return;
        }
        var b = mBars as Array;
        var mx = 1;
        for (var i = 0; i < 7; i++) {
            if (b[i] != null && (b[i] as Number) > mx) {
                mx = b[i] as Number;
            }
        }
        var barWidth = (width - 6 * 3.0) / 7.0;
        var stride = barWidth + 3.0;
        for (var j = 0; j < 7; j++) {
            if (b[j] == null) {
                // An absent day is a grey dot, not a zero-step green bar.
                dc.setColor(Pal.TRACK, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(x0 + j * stride + barWidth / 2.0, base - 1, 1);
                continue;
            }
            var h = (b[j] as Number) * 32.0 / mx;
            if (h < 2.0) {
                h = 2.0;
            }
            // Historical bars use that day's goal, never today's auto-goal.
            var goal = (mBarGoals != null) ? (mBarGoals as Array)[j] : null;
            dc.setColor(ChartColors.steps(b[j], goal), Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x0 + j * stride, base - h, barWidth, h, 1.5);
        }
    }

    // ------------------------------------------------------------------ environment

    private function tempStr(c) as String {
        var t = c.toFloat();
        if (mStatuteTemp) {
            t = t * 9.0 / 5.0 + 32.0;
        }
        return Fmt.round(t).format("%d");
    }

    // Static four-field weather row: Temp | RH | Dew Point | UV.
    // Weather condition artwork lives on the Sky Ring's solar marker, eliminating
    // icon duplication and removing the 2-second RH/dew rotation timer.
    private function drawEnv(dc as Graphics.Dc, cx as Number, cy as Number) as Void {
        var base = cy + Lay.ENV_Y;
        var stale = (mWxAgeMin != null) && ((mWxAgeMin as Number) > Lay.STALE_MIN);
        var valCol = stale ? Pal.DIM : Pal.INK;
        var rhValCol = stale ? Pal.DIM : Pal.lerp(ChartColors.WEATHER_HUMIDITY, Pal.INK, 0.65);
        var dpValCol = stale ? Pal.DIM : Pal.lerp(Pal.DEW, Pal.INK, 0.65);

        var uvShown = null;
        if ((mUv instanceof Number || mUv instanceof Float) && mUv >= 0) {
            uvShown = Fmt.round(mUv);
        }
        var uvCol = ChartColors.uvIndex(uvShown);
        var uvValCol = (uvShown != null && !stale) ? Pal.lerp(uvCol, Pal.INK, 0.65) : (stale ? Pal.DIM : uvCol);

        var tStr = (mTempC != null) ? tempStr(mTempC) + "°" : "--";
        var rhStr = (mHum != null) ? Fmt.round(mHum).format("%d") + "%" : "--";
        var dpStr = (mDewC != null) ? tempStr(mDewC) + "°" : "--";
        var uvStr = (uvShown != null) ? uvShown.format("%d") : "--";

        var valFont = fN32;
        var valAsc = aN32;
        var iconAdv = 30;
        var uvLblW = tw(dc, "UV", fL20) + 4;
        var gap = 14;

        var yEdge = (Lay.ENV_Y + 2).toFloat();
        var avail = (2.0 * Math.sqrt(Lay.CONTENT_R * Lay.CONTENT_R - yEdge * yEdge)).toNumber() - 14;

        var wT = tw(dc, tStr, valFont);
        var wRh = iconAdv + tw(dc, rhStr, valFont);
        var wDp = iconAdv + tw(dc, dpStr, valFont);
        var wUv = uvLblW + tw(dc, uvStr, valFont);
        var coreW = wT + wRh + wDp + wUv;

        if (coreW + 3 * gap > avail) {
            gap = 8;
        }
        if (coreW + 3 * gap > avail) {
            valFont = fN28;
            valAsc = aN28;
            gap = 6;
            wT = tw(dc, tStr, valFont);
            wRh = iconAdv + tw(dc, rhStr, valFont);
            wDp = iconAdv + tw(dc, dpStr, valFont);
            wUv = uvLblW + tw(dc, uvStr, valFont);
            coreW = wT + wRh + wDp + wUv;
        }

        var x = cx - (coreW + 3 * gap) / 2;

        // 1. Temperature
        text(dc, x, base, valFont, valAsc, valCol, tStr);
        x += wT + gap;

        // 2. Relative Humidity
        glyph(dc, x, base - 27, fI22, "D", ChartColors.WEATHER_HUMIDITY);
        text(dc, x + iconAdv, base, valFont, valAsc, rhValCol, rhStr);
        x += wRh + gap;

        // 3. Dew Point
        glyph(dc, x, base - 27, fI22, "d", Pal.DEW);
        text(dc, x + iconAdv, base, valFont, valAsc, dpValCol, dpStr);
        x += wDp + gap;

        // 4. UV Index
        text(dc, x, base, fL20, aL20, uvCol, "UV");
        text(dc, x + uvLblW, base, valFont, valAsc, uvValCol, uvStr);
    }

    // Layered condition icon: vivid condition hue + silver cloud overlay where needed.
    private function drawConditionIcon(dc as Graphics.Dc, x as Numeric, y as Numeric,
            ch as String) as Void {
        drawConditionIconScaled(dc, x, y, ch, 1.0);
    }

    private function drawConditionIconScaled(dc as Graphics.Dc, x as Numeric, y as Numeric,
            ch as String, factor as Float) as Void {
        var color = ChartColors.condition(ch);
        var cloudColor = ChartColors.WEATHER_CLOUD;
        if (factor < 1.0) {
            color = Pal.scale(color, factor);
            cloudColor = Pal.scale(cloudColor, factor);
        }
        glyph(dc, x, y, fI22, ch, color);
        if (ch.equals("p") || ch.equals("q")) {
            glyph(dc, x, y, fI22, "g", cloudColor);
        } else if (ch.equals("r") || ch.equals("s") || ch.equals("t")) {
            glyph(dc, x, y, fI22, "k", cloudColor);
        }
    }

    // Weather.CONDITION_* -> Sky Ring solar marker glyph.
    // Never substitutes a moon glyph ("n"/"q") at night because the astronomical
    // Moon marker is already rendered independently at its real lunar position.
    private function ringSunGlyph(cond) as String {
        if (!(cond instanceof Number)) {
            return "c";
        }
        var n = cond as Number;
        if (n == 0 || n == 23 || n == 40) { return "c"; }     // clear, mostly clear, fair
        if (n == 1 || n == 22 || n == 52) { return "p"; }     // partly cloudy, thin clouds
        if (n == 2 || n == 20) { return "C"; }                // mostly cloudy, overcast
        if (n == 6 || n == 12 || n == 28) { return "t"; }     // thunderstorm
        if (n == 4 || n == 7 || n == 10 || (n >= 16 && n <= 19) || n == 21 || n == 34
                || n == 43 || n == 44 || (n >= 46 && n <= 48) || n == 50 || n == 51) { return "s"; }
        if (n == 8 || n == 9 || n == 29 || n == 30 || n == 33 || n == 35 || (n >= 37 && n <= 39)) { return "f"; }
        if (n == 5 || n == 32 || n == 36 || n == 41 || n == 42) { return "w"; }
        if (n == 3 || n == 11 || (n >= 13 && n <= 15) || (n >= 24 && n <= 27)
                || n == 31 || n == 45 || n == 49) { return "r"; } // rain, showers, drizzle
        return "c";                                           // fallback to Sun on the solar track
    }

}
