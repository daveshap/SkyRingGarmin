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
    const MARKER_R = 212;       // +20% larger Moon disc (r=12, 14px cutout) stays inside 227px bezel.
    const MARKER_R_SUN = 211;   // +21.5% larger 34x34 weather/sun glyph (16px cutout) stays inside 227px bezel.
    const MOON_DISC_R = 12;     // 24px diameter (+20% size, +44% area).
    const ICON_RING = 34;
    const ICON_MAIN = 28;
    const ICON_SMALL = 26;      // Upgraded 26x26 horizon & solar-noon icons (+18% larger).
    const ICON_ADV = 34;

    // Top 12 o'clock Celestial Crown: Solar Noon + [Wheel of the Year ##d | UV # | FULL/NEW ##d]
    const NOON_ICON_Y = -192;
    const UV_TOP_Y = -141;
    const CROWN_LEFT_X = -82;
    const CROWN_RIGHT_X = 78;
    const CROWN_DIV_X = 30;
    const CROWN_LEFT_MIN_X = -136; // >= 8px clear of inner CONTENT_R=211 Sky Ring at y=72

    // Sundial Hero Clock + Dynamically Centered Left Date & Right Civil ("Atomic") Wings
    const SOLAR_TIME_Y = -72;
    const WING_LBL_Y = -106;
    const WING_VAL_Y = -74;
    const WING_RING_HALF_W = 172; // Precomputed sqrt(CONTENT_R^2 - 98^2) - 14px Moon-rim cushion.

    // 3-Column Sundial Telemetry Strip (INCL | PEAK | TO SUNSET / TO SUNRISE)
    const SUN_LBL_Y = -34;
    const SUN_VAL_Y = 4;
    const SUN_COL1_X = -104;
    const SUN_COL2_X = -20;
    const SUN_COL3_X = 84;
    const SUN_DIV1_X = -64;
    const SUN_DIV2_X = 22;

    // Horizon Sunrise / Sunset markers (+18% larger icons & +23% larger times)
    const HORIZ_X = 197;
    const HORIZ_ICON_Y = -49;
    const HORIZ_LABEL_Y = -4;

    // Symmetric "Bookend" Inline Vitals: [Heart 77] [tall HR trace] | [tall Stress trace] [63 Stress]
    const VIT_Y = 60;
    const VIT_OUTER_X = 178;
    const SPARK_INNER_X = 10;
    const SPARK_OUTER_X = 100;
    const SPARK_TOP = -34;      // 36px tall traces alongside 48px numbers
    const SPARK_BOTTOM = 2;

    // Daily + 7-day Steps Row, Static 3-Metric Weather Row, and Bottom Recovery Pocket
    const ROWA_Y = 112;
    const ENV_Y = 152;
    const REC_Y = 189;
    const REC_PILL_W = 124;
    const REC_PILL_H = 34;

    const STALE_MIN = 120;      // soften weather reading text & suppress stale ring weather after 2h
    const HOLD_SEC = 1800;      // keep the last good stress reading this long
    const HISTORY_SAMPLES = 360; // 6h of 1-min samples; tight bound for 4h window
}

class SkyRingView extends WatchUi.WatchFace {

    // Native vector font tiers + 3 bundled icon atlases (34px ring, 28px dash, 26px horizon/noon).
    private var fHero;
    private var fTime;
    private var fN48;
    private var fN42;
    private var fN38;
    private var fN34;
    private var fN28;
    private var fN25;
    private var fL22;
    private var fL20;
    private var fL18;
    private var fI34;
    private var fI22;
    private var fI16;

    private var aHero as Number = 0;
    private var aTime as Number = 0;
    private var aN48 as Number = 0;
    private var aN42 as Number = 0;
    private var aN38 as Number = 0;
    private var aN34 as Number = 0;
    private var aN28 as Number = 0;
    private var aN25 as Number = 0;
    private var aL22 as Number = 0;
    private var aL20 as Number = 0;
    private var aL18 as Number = 0;

    // Mode, wake vitals, and graphics-pool BufferedBitmap 1-Hz frame cache
    private var mRefreshKey as Number = -1;
    private var mVitalsRev as Number = 0;
    private var mVisible as Boolean = false;
    private var mSleeping as Boolean = false;
    private var mLastDisplayMode as Number = System.DISPLAY_MODE_OFF;
    private var mLastFrameAt as Number = -1;
    private var mHrHistory as Number? = null;
    private var mHrHistoryPollAt as Number = -1;
    private var mHrHistorySampleAt as Number = 0;
    private var mStressHistPollAt as Number = -1;

    private var mFrameBufRef as Graphics.BufferedBitmapReference? = null;
    private var mFrameCacheValid as Boolean = false;
    private var mCachedMinKey as Number = -1;
    private var mCachedRev as Number = -1;
    private var mCachedSolarMin as Number = -2;
    private var mCachedHr as Number = -2;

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

        // Query stress complication ID on demand during wake/minute refreshes ONLY.
        // Do NOT call subscribeToUpdates() so Garmin's Complications broker never wakes
        // the Connect IQ VM asynchronously 24/7 during sleep, glances, or activities.
        if (Toybox has :Complications) {
            try {
                mStressId = new Complications.Id(Complications.COMPLICATION_TYPE_STRESS);
            } catch (e) {
                mStressId = null;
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
            font = (size <= 20) ? Graphics.FONT_XTINY :
                ((size <= 28) ? Graphics.FONT_TINY : Graphics.FONT_SMALL);
        }
        return font;
    }

    function onLayout(dc as Graphics.Dc) as Void {
        fHero = nativeFont(94);
        fTime = nativeFont(78);
        fN48 = nativeFont(48);
        fN42 = nativeFont(42);
        fN38 = nativeFont(38);
        fN34 = nativeFont(34);
        fN28 = nativeFont(28);
        fN25 = nativeFont(25);
        fL22 = nativeFont(22);
        fL20 = nativeFont(20);
        fL18 = nativeFont(18);

        aHero = Graphics.getFontAscent(fHero);
        aTime = Graphics.getFontAscent(fTime);
        aN48 = Graphics.getFontAscent(fN48);
        aN42 = Graphics.getFontAscent(fN42);
        aN38 = Graphics.getFontAscent(fN38);
        aN34 = Graphics.getFontAscent(fN34);
        aN28 = Graphics.getFontAscent(fN28);
        aN25 = Graphics.getFontAscent(fN25);
        aL22 = Graphics.getFontAscent(fL22);
        aL20 = Graphics.getFontAscent(fL20);
        aL18 = Graphics.getFontAscent(fL18);

        fI34 = WatchUi.loadResource(Rez.Fonts.F_icons34);
        fI22 = WatchUi.loadResource(Rez.Fonts.F_icons22);
        fI16 = WatchUi.loadResource(Rez.Fonts.F_icons16);
    }

    function onShow() as Void {
        mVisible = true;
        mSleeping = false;
        mLastFrameAt = -1;
        mFrameCacheValid = false;
    }

    function onHide() as Void {
        mVisible = false;
        mLastDisplayMode = System.DISPLAY_MODE_OFF;
        mLastFrameAt = -1;
        mFrameCacheValid = false;
        mFrameBufRef = null;
    }

    function onEnterSleep() as Void {
        mSleeping = true;
        mLastDisplayMode = System.DISPLAY_MODE_LOW_POWER;
        mFrameCacheValid = false;
    }

    function onExitSleep() as Void {
        mSleeping = false;
        mLastFrameAt = -1;
        mFrameCacheValid = false;
    }

    private function displayMode() as Number {
        var mode = (System has :getDisplayMode) ? System.getDisplayMode() : null;
        return WakeState.resolve(mode, mSleeping, mVisible);
    }

    private function isAwake() as Boolean {
        return displayMode() == System.DISPLAY_MODE_HIGH_POWER;
    }

    private function resolveFrameBuffer(w as Number, h as Number) as Graphics.BufferedBitmap? {
        if (!(Graphics has :createBufferedBitmap) || w <= 0 || h <= 0) {
            return null;
        }
        try {
            if (mFrameBufRef == null) {
                mFrameBufRef = Graphics.createBufferedBitmap({
                    :width => w,
                    :height => h
                });
                mFrameCacheValid = false;
            }
            if (mFrameBufRef != null) {
                var res = (mFrameBufRef as Graphics.BufferedBitmapReference).get();
                if (res instanceof Graphics.BufferedBitmap) {
                    return res as Graphics.BufferedBitmap;
                }
            }
        } catch (e) {
            mFrameBufRef = null;
            mFrameCacheValid = false;
        }
        return null;
    }

    // ------------------------------------------------------------------ update

    function onUpdate(dc as Graphics.Dc) as Void {
        var mode = displayMode();
        if (mode == System.DISPLAY_MODE_OFF) {
            mLastDisplayMode = mode;
            return;
        }
        if (mode != System.DISPLAY_MODE_HIGH_POWER) {
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
            dc.clear();
            mLastDisplayMode = mode;
            mFrameCacheValid = false;
            return;
        }

        var clock = System.getClockTime();
        var now = Time.now();
        var nowSec = now.value();
        var wokeOrGap = WakeState.needsRefresh(mode, mLastDisplayMode, mLastFrameAt, nowSec);
        var clockRolledBack = (mLastFrameAt >= 0 && nowSec < mLastFrameAt);
        mLastDisplayMode = mode;
        mLastFrameAt = nowSec;

        var key = (nowSec / 60).toNumber();
        if (key != mRefreshKey || clockRolledBack || mAstro == null) {
            refresh(now, clock);
            mRefreshKey = key;
            mVitalsRev += 1;
        } else if (wokeOrGap) {
            // Same-minute wrist wake: keep 1-minute Meeus astronomy, Sky Ring slices, Weather & Date cached,
            // and only poll lightweight live Steps, Recovery, and Stress!
            refreshWakeVitals(now);
            mVitalsRev += 1;
        }
        if (mAstro == null) {
            return;
        }

        var a = mAstro as Dictionary;
        var solarMin = mLocApprox
            ? -1
            : ((a[:solarOffsetSec] != null)
                ? Astro.solarMinuteAt(nowSec, a[:solarOffsetSec] as Number)
                : (a[:trueMin] as Number));
        var hrVal = currentHr(nowSec);
        var hrKey = (hrVal != null) ? Fmt.round(hrVal) : -1;

        var w = dc.getWidth();
        var h = dc.getHeight();
        var bmp = resolveFrameBuffer(w, h);
        if (bmp != null) {
            if (!mFrameCacheValid
                    || mCachedMinKey != key
                    || mCachedRev != mVitalsRev
                    || mCachedSolarMin != solarMin
                    || mCachedHr != hrKey) {
                var bdc = bmp.getDc();
                renderFace(bdc, w / 2, h / 2, nowSec, clock, hrVal);
                mCachedMinKey = key;
                mCachedRev = mVitalsRev;
                mCachedSolarMin = solarMin;
                mCachedHr = hrKey;
                mFrameCacheValid = true;
            }
            dc.drawBitmap(0, 0, bmp);
            return;
        }

        renderFace(dc, w / 2, h / 2, nowSec, clock, hrVal);
    }

    private function renderFace(
        dc as Graphics.Dc,
        cx as Number,
        cy as Number,
        nowSec as Number,
        clock as System.ClockTime,
        hrVal
    ) as Void {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
        drawRing(dc, cx, cy);
        drawHeader(dc, cx, cy, nowSec, clock);
        drawVitalsWithHr(dc, cx, cy, hrVal);
        drawRowA(dc, cx, cy);
        drawEnv(dc, cx, cy);
    }

    private function refreshWakeVitals(now as Time.Moment) as Void {
        readStress(now);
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
    }

    private function refresh(now as Time.Moment, clock as System.ClockTime) as Void {
        var ds = System.getDeviceSettings();
        mIs24 = ds.is24Hour;
        mStatuteTemp = ds.temperatureUnits == System.UNIT_STATUTE;

        var cc = (Toybox has :Weather) ? Weather.getCurrentConditions() : null;
        var loc = location(clock, cc);
        mAstro = Astro.compute(now.value(), loc[0] as Float, loc[1] as Float, clock.timeZoneOffset);
        buildStops();

        var info = Gregorian.info(now, Time.FORMAT_MEDIUM);
        mDowStr = (info.day_of_week as String).toUpper();
        mDayMonStr = (info.month as String).toUpper() + " " + info.day.format("%d");

        readStress(now);
        readWeatherFrom(now, cc);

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
        // Strictly no guessed Equator / time-zone-meridian solar coordinates or broken clock.dst math!
        mLocApprox = true;
        return [0.0, 0.0];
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
        return la.abs() < 89.9 && lo.abs() <= 180.0 && !(la == 0.0 && lo == 0.0);
    }

    private function firstValid(it, now as Time.Moment) as Array? {
        if (it == null) {
            return null;
        }
        for (var i = 0; i < Lay.HISTORY_SAMPLES; i++) {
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

    private function readStress(now as Time.Moment) as Void {
        var nowSec = now.value();
        var v = null;
        var observedAt = nowSec;
        if (mStressId != null) {
            try {
                var comp = Complications.getComplication(mStressId);
                var raw = (comp != null) ? comp.value : null;
                if (raw instanceof Number || raw instanceof Float || raw instanceof Double || raw instanceof Long) {
                    var num = (raw as Numeric).toFloat();
                    if (num >= 0.0 && num <= 100.0) {
                        v = num;
                    }
                }
            } catch (e) {
                v = null;
            }
        }
        if (v == null && (Toybox has :SensorHistory) && (SensorHistory has :getStressHistory)) {
            // Throttle SensorHistory fallback scan to once per 60s when live stress is null (e.g. while walking)
            if (mStressHistPollAt < 0 || nowSec < mStressHistPollAt || nowSec - mStressHistPollAt >= 60) {
                mStressHistPollAt = nowSec;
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
        }
        if (v != null) {
            mStress = v;
            mStressAt = observedAt;
        } else if (nowSec < mStressAt || nowSec - mStressAt > Lay.HOLD_SEC) {
            mStress = null;
        }
    }

    private function readActivityFrom(now as Time.Moment, am) as Void {
        mSteps = (am != null && (am has :steps)) ? am.steps : null;
        var stepGoal = (am != null && (am has :stepGoal)) ? am.stepGoal : null;

        var date = Gregorian.info(now, Time.FORMAT_SHORT);
        var today = DaySteps.dayNumber(date.year, date.month, date.day);
        if (today != mPastStepDay && (Toybox has :ActivityMonitor)) {
            var records = [];
            var hist = ActivityMonitor.getHistory();
            if (hist != null) {
                for (var i = 0; i < hist.size(); i++) {
                    var h = hist[i];
                    if (h != null && h.startOfDay != null && h.steps != null) {
                        // Anchor historical midnight +12h to local noon so Fall-Back DST / westward travel
                        // never rolls 00:00 backward into 23:00 of the previous calendar date!
                        var noonAnchor = new Time.Moment(DaySteps.historyNoonAnchorSec(h.startOfDay.value()));
                        var hd = Gregorian.info(noonAnchor, Time.FORMAT_SHORT);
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
            mDewC = cc.dewPoint;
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

    private function currentHr(nowSec as Number) {
        if (!isAwake()) {
            return null;
        }
        var ai = Activity.getActivityInfo();
        if (ai != null && ai.currentHeartRate != null
                && ai.currentHeartRate > 0 && ai.currentHeartRate < ActivityMonitor.INVALID_HR_SAMPLE) {
            return ai.currentHeartRate;
        }

        if (mHrHistoryPollAt < 0 || nowSec < mHrHistoryPollAt || nowSec - mHrHistoryPollAt >= 30) {
            mHrHistoryPollAt = nowSec;
            mHrHistory = null;
            mHrHistorySampleAt = 0;
            try {
                var it = ActivityMonitor.getHeartRateHistory(8, true);
                if (it != null) {
                    for (var i = 0; i < 8; i++) {
                        var s = it.next();
                        if (s == null) { break; }
                        if (s.when == null) { continue; }
                        var age = nowSec - s.when.value();
                        if (age > 300) { break; }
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
            for (var i = 0; i < Lay.HISTORY_SAMPLES; i++) {
                var sample = it.next();
                if (sample == null) { break; }
                if (sample.when != null) {
                    var when = sample.when.value();
                    if (when < start) { break; }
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

    private function glyph(dc as Graphics.Dc, x as Numeric, top as Numeric, font, ch as String, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, top, font, ch, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // Upgraded 26x26 horizon sunrise/sunset artwork.
    private function drawHorizonIcon(dc as Graphics.Dc, x as Numeric, top as Numeric, rising as Boolean) as Void {
        glyph(dc, x, top, fI16, rising ? "a" : "z", rising ? Pal.RISE_ICON : Pal.SET_ICON);
        glyph(dc, x, top, fI16, "o", Pal.SUN);
    }

    // Classic two-layer thermometer: white glass outline + ticks over vivid red mercury bulb/stem.
    private function drawThermometerIcon(dc as Graphics.Dc, x as Numeric, top as Numeric) as Void {
        glyph(dc, x, top, fI22, "P", Pal.WHITE_GLASS);
        glyph(dc, x, top, fI22, "m", Pal.TEMP);
    }

    private function polar(cx as Numeric, cy as Numeric, r as Numeric, theta as Float) as Array {
        var t = theta * 0.0174532925;
        return [cx + r * Math.sin(t), cy - r * Math.cos(t)];
    }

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
            c = Pal.scale(c, 0.32);
        }
        var s = gAng(t1 - 1);
        var e = gAng(t2);
        if (s == e) {
            return;
        }
        out.add(s);
        out.add(e);
        out.add(c);
    }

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
        var p1 = polar(cx, cy, Lay.RING_R - Lay.RING_W / 2 - 10, theta);
        var p2 = polar(cx, cy, Lay.RING_R - Lay.RING_W / 2 - 2, theta);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(p1[0], p1[1], p2[0], p2[1]);
    }

    private function drawRing(dc as Graphics.Dc, cx as Number, cy as Number) as Void {
        if (mLocApprox) {
            dc.setColor(Pal.TRACK, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(Lay.RING_W);
            dc.drawCircle(cx, cy, Lay.RING_R);
            drawTopCrown(dc, cx, cy);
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

        // Ticks + larger 26px Sunrise/Sunset icons and 28px times.
        dc.setPenWidth(2);
        tick(dc, cx, cy, 0.0, Pal.TICK);
        var riseMin = a[:riseMin] as Number;
        if (riseMin >= 0) {
            var riseTick = (sunH > -hRise) ? Pal.TICK : Pal.RISE_ICON;
            var setTick = (sunH > hRise) ? Pal.TICK : Pal.SET_ICON;
            tick(dc, cx, cy, -hRise, riseTick);
            tick(dc, cx, cy, hRise, setTick);

            drawHorizonIcon(dc, cx - Lay.HORIZ_X, cy + Lay.HORIZ_ICON_Y, true);
            text(dc, cx - Lay.HORIZ_X, cy + Lay.HORIZ_LABEL_Y, fN28, aN28, Pal.DIM, Fmt.clock(riseMin, mIs24));
            drawHorizonIcon(dc, cx + Lay.HORIZ_X - Lay.ICON_SMALL, cy + Lay.HORIZ_ICON_Y, false);
            textR(dc, cx + Lay.HORIZ_X, cy + Lay.HORIZ_LABEL_Y, fN28, aN28, Pal.DIM, Fmt.clock(a[:setMin] as Number, mIs24));
        }

        // Top 12 o'clock Solar Noon emblem (26x26) + 3-part Celestial Crown directly beneath.
        glyph(dc, cx - Lay.ICON_SMALL / 2, cy + Lay.NOON_ICON_Y, fI16, "P", Pal.PEAK_ICON);
        drawTopCrown(dc, cx, cy);

        // Brightened 24px Moon disc (r=12) on its local sky projection (integer-aligned cutout, disc & limb).
        var mp = polar(cx, cy, Lay.MARKER_R, a[:moonRing] as Float);
        var mx = Fmt.round(mp[0]);
        var my = Fmt.round(mp[1]);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(mx, my, Lay.MOON_DISC_R + 2);
        var moonUp = a[:moonUp] as Boolean;
        var moonLit = moonUp ? Pal.MOON_LIT : Pal.MOON_LIT_DOWN;
        var moonRim = moonUp ? Pal.MOON_RIM : Pal.MOON_RIM_DOWN;
        drawMoon(dc, mx, my, Lay.MOON_DISC_R, a[:illum] as Float, a[:waxing] as Boolean, a[:south] as Boolean,
            moonLit, Pal.MOON_DARK);
        dc.setPenWidth(1);
        dc.setColor(moonRim, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(mx, my, Lay.MOON_DISC_R + 0.5);

        // +21.5% Larger (34x34) weather-aware solar marker on the Sky Ring (reverts to plain Sun when weather >2h stale).
        var sx = Fmt.round(sp[0]);
        var sy = Fmt.round(sp[1]);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(sx, sy, 16);
        var wxStale = (mWxAgeMin != null) && ((mWxAgeMin as Number) > Lay.STALE_MIN);
        var sunGlyph = wxStale ? "c" : ringSunGlyph(mCond);
        drawConditionIconScaled(dc, sx - 17, sy - 17, sunGlyph, sunUp ? 1.0 : 0.55);
    }

    // 8-spoke Wheel of the Year seasonal accents (flips +4 mod 8 in Southern Hemisphere)
    private function sabbatAccent(idx as Number, south as Boolean) as Number {
        var s = ((idx % 8) + 8) % 8;
        if (south) { s = (s + 4) % 8; }
        if (s == 0) { return Pal.MINT; }           // Ostara (Vernal Equinox)
        if (s == 1) { return Pal.SEASON_BELTANE; } // Beltane (45 deg)
        if (s == 2) { return Pal.GOLD; }           // Litha (Summer Solstice)
        if (s == 3) { return Pal.SEASON_LAMMAS; }  // Lammas (135 deg)
        if (s == 4) { return Pal.RISE_ICON; }      // Mabon (Autumnal Equinox)
        if (s == 5) { return Pal.CORAL; }          // Samhain (225 deg)
        if (s == 6) { return Pal.SEASON_ICE; }     // Yule (Winter Solstice)
        return Pal.SEASON_IMBOLC;                  // Imbolc (315 deg)
    }

    // 3-part Top Celestial Crown: [Wheel of the Year ##d] | [UV #] | [FULL/NEW ##d]
    private function drawTopCrown(dc as Graphics.Dc, cx as Number, cy as Number) as Void {
        var crownY = cy + Lay.UV_TOP_Y;
        drawTopUv(dc, cx, cy);

        if (mAstro == null) {
            return;
        }
        var a = mAstro as Dictionary;

        dc.setPenWidth(1);
        dc.setColor(Pal.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(cx - Lay.CROWN_DIV_X, crownY - 20, cx - Lay.CROWN_DIV_X, crownY - 2);
        dc.drawLine(cx + Lay.CROWN_DIV_X, crownY - 20, cx + Lay.CROWN_DIV_X, crownY - 2);

        // Left: Astronomical Wheel of the Year countdown (full Sabbat name + ##d, dynamically fitted
        // inside the left crown bay so even 7-letter BELTANE / SAMHAIN clear both ring and divider)
        var sIdx = a[:sabbatIdx] as Number;
        var isSouth = (!mLocApprox) && (a[:south] as Boolean);
        var sLbl = Astro.sabbatName(sIdx, isSouth);
        var sVal = (a[:sabbatDays] as Number).format("%d") + "d";
        var sCol = mLocApprox ? Pal.GOLD : sabbatAccent(sIdx, isSouth);
        var sValCol = Pal.lerp(sCol, Pal.INK, 0.70);

        var maxLeftW = (cx - Lay.CROWN_DIV_X - 6) - (cx + Lay.CROWN_LEFT_MIN_X);
        var sValFont = fN25;
        var sValAsc = aN25;
        var sGap = 4;
        var sw1 = tw(dc, sLbl, fL18);
        var sw2 = tw(dc, sVal, sValFont);
        if (sw1 + sGap + sw2 > maxLeftW) {
            sValFont = fL22;
            sValAsc = aL22;
            sGap = 3;
            sw2 = tw(dc, sVal, sValFont);
        }
        var sTotW = sw1 + sGap + sw2;
        var sx = (cx + Lay.CROWN_LEFT_X) - (sTotW / 2);
        var maxRight = cx - Lay.CROWN_DIV_X - 6;
        var minLeft = cx + Lay.CROWN_LEFT_MIN_X;
        if (sx + sTotW > maxRight) { sx = maxRight - sTotW; }
        if (sx < minLeft) { sx = minLeft; }
        text(dc, sx, crownY, fL18, aL18, sCol, sLbl);
        text(dc, sx + sw1 + sGap, crownY, sValFont, sValAsc, sValCol, sVal);

        // Right: Next Full / New Moon countdown (FULL ##d / NEW ##d)
        var mLbl = (a[:waxing] as Boolean) ? "FULL" : "NEW";
        var mVal = (a[:syzygyDays] as Number).format("%d") + "d";
        var mw1 = tw(dc, mLbl, fL18);
        var mw2 = tw(dc, mVal, fN25);
        var mx = (cx + Lay.CROWN_RIGHT_X) - (mw1 + 4 + mw2) / 2;
        text(dc, mx, crownY, fL18, aL18, Pal.LUNAR_LABEL, mLbl);
        text(dc, mx + mw1 + 4, crownY, fN25, aN25, Pal.MOON_LIT, mVal);
    }

    private function drawTopUv(dc as Graphics.Dc, cx as Number, cy as Number) as Void {
        var stale = (mWxAgeMin != null) && ((mWxAgeMin as Number) > Lay.STALE_MIN);
        var uvShown = null;
        if (!mLocApprox && (mUv instanceof Number || mUv instanceof Float) && mUv >= 0) {
            uvShown = Fmt.round(mUv);
        }
        var uvCol = ChartColors.uvIndex(uvShown);
        var uvValCol = (uvShown != null && !stale) ? Pal.lerp(uvCol, Pal.INK, 0.65) : (stale ? Pal.DIM : uvCol);
        var uvStr = (uvShown != null) ? uvShown.format("%d") : "--";
        var lblW = tw(dc, "UV", fL22);
        var valW = tw(dc, uvStr, fN34);
        var ux = cx - (lblW + 5 + valW) / 2;
        text(dc, ux, cy + Lay.UV_TOP_Y, fL22, aL22, uvCol, "UV");
        text(dc, ux + lblW + 5, cy + Lay.UV_TOP_Y + ((uvShown == null) ? 4 : 0), fN34, aN34, uvValCol, uvStr);
    }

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

        // Center Hero: 12-hour Apparent Solar Time (strictly "--:--" when location is unknown—zero meridian/DST guesses!)
        var solarDigits = "--:--";
        var solarAmPm = "";
        if (!mLocApprox) {
            var solarMin = (a[:solarOffsetSec] != null)
                ? Astro.solarMinuteAt(nowSec, a[:solarOffsetSec] as Number)
                : (a[:trueMin] as Number);
            var sp = Fmt.clock12(solarMin);
            solarDigits = sp[0];
            solarAmPm = sp[1];
        }

        var useHero = mLocApprox || (solarDigits.length() <= 4);
        var heroFont = useHero ? fHero : fTime;
        var heroAsc = useHero ? aHero : aTime;
        if (tw(dc, solarDigits, heroFont) > 152) {
            heroFont = fTime;
            heroAsc = aTime;
        }
        if (tw(dc, solarDigits, heroFont) > 162) {
            heroFont = fN48;
            heroAsc = aN48;
        }
        var sdW = tw(dc, solarDigits, heroFont);
        var hasAmPm = (solarAmPm.length() > 0);
        var apW = hasAmPm ? tw(dc, solarAmPm, fL22) : 0;
        var totSolarW = hasAmPm ? (sdW + 4 + apW) : sdW;
        var hx = cx - totSolarW / 2 + (hasAmPm ? 2 : 0);
        var solarLeft = hx;
        var solarRight = hx + totSolarW;
        var solarBaseY = cy + Lay.SOLAR_TIME_Y + (mLocApprox ? 10 : 0);
        text(dc, hx, solarBaseY, heroFont, heroAsc, mLocApprox ? Pal.SUBTLE : Pal.GOLD, solarDigits);
        if (hasAmPm) {
            text(dc, hx + sdW + 4, cy + Lay.SOLAR_TIME_Y, fL22, aL22, Pal.PEAK_TEXT, solarAmPm);
        }

        // Dynamically center Date (left) and Civil/Atomic Clock (right) in the
        // exact free space between the Solar Time block and the Sky Ring!
        var ringHalfW = Lay.WING_RING_HALF_W;
        var leftCx = ((cx - ringHalfW) + solarLeft) / 2;
        var rightCx = (solarRight + (cx + ringHalfW)) / 2;

        textC(dc, leftCx, cy + Lay.WING_LBL_Y, fL20, aL20, Pal.SUBTLE, mDowStr);
        var dateFont = fN28;
        var dateAsc = aN28;
        if (tw(dc, mDayMonStr, dateFont) > (solarLeft - (cx - ringHalfW) - 8)) {
            dateFont = fL22;
            dateAsc = aL22;
        }
        textC(dc, leftCx, cy + Lay.WING_VAL_Y, dateFont, dateAsc, Pal.DIM, mDayMonStr);

        var loc = localClockParts(clock);
        textC(dc, rightCx, cy + Lay.WING_LBL_Y, fL20, aL20, Pal.SUBTLE, loc[0]);
        textC(dc, rightCx, cy + Lay.WING_VAL_Y, fN34, aN34, Pal.INK, loc[1]);

        // Sundial Telemetry Strip: INCL (now) | PEAK (solar noon max) | TO SUNSET / TO SUNRISE
        if (mLocApprox) {
            textC(dc, cx, cy - 4, fN25, aN25, Pal.SUBTLE, "location needed");
            return;
        }

        dc.setPenWidth(1);
        dc.setColor(Pal.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(cx + Lay.SUN_DIV1_X, cy + Lay.SUN_VAL_Y - 36, cx + Lay.SUN_DIV1_X, cy + Lay.SUN_VAL_Y + 2);
        dc.drawLine(cx + Lay.SUN_DIV2_X, cy + Lay.SUN_VAL_Y - 36, cx + Lay.SUN_DIV2_X, cy + Lay.SUN_VAL_Y + 2);

        var altStr = Fmt.round(a[:alt] as Float).format("%d") + "°";
        var peakStr = Fmt.round(a[:peak] as Float).format("%d") + "°";
        textC(dc, cx + Lay.SUN_COL1_X, cy + Lay.SUN_LBL_Y, fL20, aL20, Pal.ALT_ICON, "INCL");
        textC(dc, cx + Lay.SUN_COL1_X, cy + Lay.SUN_VAL_Y, fN48, aN48, Pal.PEAK_TEXT, altStr);

        textC(dc, cx + Lay.SUN_COL2_X, cy + Lay.SUN_LBL_Y, fL20, aL20, Pal.PEAK_ICON, "PEAK");
        textC(dc, cx + Lay.SUN_COL2_X, cy + Lay.SUN_VAL_Y, fN48, aN48, Pal.PEAK_TEXT, peakStr);

        var hRise = a[:hRise] as Float;
        var sunUp = a[:sunUp] as Boolean;
        var cdLbl;
        var cdVal;
        var cdCol;
        var cdFont = fN42;
        var cdAsc = aN42;
        if (hRise >= 180.0) {
            cdLbl = "DAYLIGHT";
            cdVal = "ALL DAY";
            cdCol = Pal.GOLD;
            cdFont = fN28;
            cdAsc = aN28;
        } else if (hRise <= 0.0) {
            cdLbl = "POLAR";
            cdVal = "SUN DOWN";
            cdCol = Pal.SET_ICON;
            cdFont = fN28;
            cdAsc = aN28;
        } else if (sunUp) {
            cdLbl = "TO SUNSET";
            cdVal = Fmt.duration(a[:nextMin] as Number);
            cdCol = Pal.SET_ICON;
        } else {
            cdLbl = "TO SUNRISE";
            cdVal = Fmt.duration(a[:nextMin] as Number);
            cdCol = Pal.RISE_ICON;
        }
        if (tw(dc, cdVal, cdFont) > 122) {
            cdFont = fN34;
            cdAsc = aN34;
        }
        textC(dc, cx + Lay.SUN_COL3_X, cy + Lay.SUN_LBL_Y, fL20, aL20, cdCol, cdLbl);
        textC(dc, cx + Lay.SUN_COL3_X, cy + Lay.SUN_VAL_Y, cdFont, cdAsc, Pal.INK, cdVal);
    }

    // ------------------------------------------------------------------ vitals

    // Symmetric Bookend Inline Vitals: [Heart 77] [tall HR trace] | [tall Stress trace] [63 Stress]
    private function drawVitals(dc as Graphics.Dc, cx as Number, cy as Number, nowSec as Number) as Void {
        drawVitalsWithHr(dc, cx, cy, currentHr(nowSec));
    }

    private function drawVitalsWithHr(dc as Graphics.Dc, cx as Number, cy as Number, hr) as Void {
        var base = cy + Lay.VIT_Y;
        var sparkW = (Lay.SPARK_OUTER_X - Lay.SPARK_INNER_X).toFloat();
        var hrSparkCx = cx - (Lay.SPARK_OUTER_X + Lay.SPARK_INNER_X) / 2;
        var stSparkCx = cx + (Lay.SPARK_OUTER_X + Lay.SPARK_INNER_X) / 2;

        dc.setPenWidth(1);
        dc.setColor(Pal.TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(cx, base - 36, cx, base + 4);

        // Left Bookend: Heart icon + BPM + tall 36px 4-hour trace
        var hrStr = (hr != null) ? Fmt.round(hr).format("%d") : "--";
        var hrFont = fN48;
        var hrAsc = aN48;
        if (32 + tw(dc, hrStr, hrFont) > 74) {
            hrFont = fN38;
            hrAsc = aN38;
        }
        glyph(dc, cx - Lay.VIT_OUTER_X, base - 30, fI22, "H", Pal.CORAL);
        text(dc, cx - Lay.VIT_OUTER_X + 32, base, hrFont, hrAsc, Pal.INK, hrStr);
        drawSpark(dc, hrSparkCx, base + Lay.SPARK_TOP, base + Lay.SPARK_BOTTOM, sparkW, mHrSpark, false);

        // Right Bookend: tall 36px 4-hour trace + Stress score + gauge icon
        var stStr = (mStress != null) ? Fmt.round(mStress).format("%d") : "--";
        var stFont = fN48;
        var stAsc = aN48;
        if (30 + tw(dc, stStr, stFont) > 74) {
            stFont = fN38;
            stAsc = aN38;
        }
        var stW = tw(dc, stStr, stFont);
        var rightEdge = cx + Lay.VIT_OUTER_X;
        drawSpark(dc, stSparkCx, base + Lay.SPARK_TOP, base + Lay.SPARK_BOTTOM, sparkW, mStressSpark, true);
        text(dc, rightEdge - 30 - stW, base, stFont, stAsc, Pal.INK, stStr);
        glyph(dc, rightEdge - 28, base - 30, fI22, "X", Pal.CORAL);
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
                started = false;
            }
        }
        if (started) {
            dc.setColor(previousColor, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(px, py, 2.5);
        }
    }

    // ------------------------------------------------------------------ movement

    private function drawRowA(dc as Graphics.Dc, cx as Number, cy as Number) as Void {
        var base = cy + Lay.ROWA_Y;
        var sStr = (mSteps != null) ? Fmt.thousands(mSteps as Number) : "--";
        var wStr = (m7d != null) ? Fmt.thousands(m7d as Number) : "--";
        var ws = tw(dc, sStr, fN38);
        var w7 = tw(dc, wStr, fN34);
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
        text(dc, x, base, fN34, aN34, Pal.INK, wStr);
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
                dc.setColor(Pal.TRACK, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(x0 + j * stride + barWidth / 2.0, base - 1, 1);
                continue;
            }
            var h = (b[j] as Number) * 32.0 / mx;
            if (h < 2.0) {
                h = 2.0;
            }
            var goal = (mBarGoals != null) ? (mBarGoals as Array)[j] : null;
            dc.setColor(ChartColors.steps(b[j], goal), Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x0 + j * stride, base - h, barWidth, h, 1.5);
        }
    }

    // ------------------------------------------------------------------ environment & bottom recovery pocket

    private function tempStr(c) as String {
        var t = c.toFloat();
        if (mStatuteTemp) {
            t = t * 9.0 / 5.0 + 32.0;
        }
        return Fmt.round(t).format("%d");
    }

    // Static three-field color-coded weather row:
    //   [White+Red Thermometer + pale-red Temp] | [Blue Drop + pale-blue RH] | [Violet Dew + pale-violet DP]
    // Plus conditional Recovery countdown pill in the bottom 6 o'clock pocket when > 0h!
    private function drawEnv(dc as Graphics.Dc, cx as Number, cy as Number) as Void {
        var base = cy + Lay.ENV_Y;
        var stale = (mWxAgeMin != null) && ((mWxAgeMin as Number) > Lay.STALE_MIN);
        var tempValCol = stale ? Pal.DIM : Pal.lerp(Pal.TEMP, Pal.INK, 0.65);
        var rhValCol = stale ? Pal.DIM : Pal.lerp(ChartColors.WEATHER_HUMIDITY, Pal.INK, 0.65);
        var dpValCol = stale ? Pal.DIM : Pal.lerp(Pal.DEW, Pal.INK, 0.65);

        var tStr = (mTempC != null) ? tempStr(mTempC) + "°" : "--";
        var rhStr = (mHum != null) ? Fmt.round(mHum).format("%d") + "%" : "--";
        var dpStr = (mDewC != null) ? tempStr(mDewC) + "°" : "--";

        var valFont = fN42;
        var valAsc = aN42;
        var iconAdv = 30;
        var gap = 16;

        var yEdge = (Lay.ENV_Y + 2).toFloat();
        var avail = (2.0 * Math.sqrt(Lay.CONTENT_R * Lay.CONTENT_R - yEdge * yEdge)).toNumber() - 14;

        var wT = iconAdv + tw(dc, tStr, valFont);
        var wRh = iconAdv + tw(dc, rhStr, valFont);
        var wDp = iconAdv + tw(dc, dpStr, valFont);
        var coreW = wT + wRh + wDp;

        if (coreW + 2 * gap > avail) {
            gap = 10;
        }
        if (coreW + 2 * gap > avail) {
            valFont = fN34;
            valAsc = aN34;
            gap = 8;
            wT = iconAdv + tw(dc, tStr, valFont);
            wRh = iconAdv + tw(dc, rhStr, valFont);
            wDp = iconAdv + tw(dc, dpStr, valFont);
            coreW = wT + wRh + wDp;
        }

        var x = cx - (coreW + 2 * gap) / 2;

        // 1. Temperature (classic white+red thermometer + pale-red digits)
        drawThermometerIcon(dc, x, base - 28);
        text(dc, x + iconAdv, base, valFont, valAsc, tempValCol, tStr);
        x += wT + gap;

        // 2. Relative Humidity (blue droplet + pale-blue digits)
        glyph(dc, x, base - 28, fI22, "D", ChartColors.WEATHER_HUMIDITY);
        text(dc, x + iconAdv, base, valFont, valAsc, rhValCol, rhStr);
        x += wRh + gap;

        // 3. Dew Point (violet thermometer+drop + pale-violet digits)
        glyph(dc, x, base - 28, fI22, "d", Pal.DEW);
        text(dc, x + iconAdv, base, valFont, valAsc, dpValCol, dpStr);

        // Conditional Recovery Notification Pill in the bottom pocket (hidden at 0h / null)
        if (RecoveryTime.isActive(mRecoveryHours)) {
            var recBase = cy + Lay.REC_Y;
            var pillX = cx - Lay.REC_PILL_W / 2;
            var pillY = recBase - 26;
            dc.setPenWidth(2);
            dc.setColor(Pal.CORAL, Graphics.COLOR_TRANSPARENT);
            dc.drawRoundedRectangle(pillX, pillY, Lay.REC_PILL_W, Lay.REC_PILL_H, 11);

            var recStr = (mRecoveryHours as Number).format("%d") + "h";
            var rw = 29 + tw(dc, recStr, fN28) + 4 + tw(dc, "REC", fL20);
            var rx = cx - rw / 2;
            glyph(dc, rx, recBase - 23, fI22, "R", Pal.CORAL);
            text(dc, rx + 29, recBase, fN28, aN28, Pal.INK, recStr);
            text(dc, rx + 29 + tw(dc, recStr, fN28) + 4, recBase, fL20, aL20, Pal.CORAL, "REC");
        }
    }

    // Layered 34x34 outer-ring condition icon: vivid condition hue + silver cloud overlay.
    private function drawConditionIconScaled(dc as Graphics.Dc, x as Numeric, y as Numeric,
            ch as String, factor as Float) as Void {
        var color = ChartColors.condition(ch);
        var cloudColor = ChartColors.WEATHER_CLOUD;
        if (factor < 1.0) {
            color = Pal.scale(color, factor);
            cloudColor = Pal.scale(cloudColor, factor);
        }
        glyph(dc, x, y, fI34, ch, color);
        if (ch.equals("p")) {
            glyph(dc, x, y, fI34, "g", cloudColor);
        } else if (ch.equals("r") || ch.equals("s") || ch.equals("t")) {
            glyph(dc, x, y, fI34, "k", cloudColor);
        }
    }

    private function ringSunGlyph(cond) as String {
        if (!(cond instanceof Number)) {
            return "c";
        }
        var n = cond as Number;
        if (n == 0 || n == 23 || n == 40) { return "c"; }
        if (n == 1 || n == 22 || n == 52) { return "p"; }
        if (n == 2 || n == 20) { return "C"; }
        if (n == 6 || n == 12 || n == 28) { return "t"; }
        if (n == 4 || n == 7 || n == 10 || (n >= 16 && n <= 19) || n == 21 || n == 34
                || n == 43 || n == 44 || (n >= 46 && n <= 48) || n == 50 || n == 51) { return "s"; }
        if (n == 8 || n == 9 || n == 29 || n == 30 || n == 33 || n == 35 || (n >= 37 && n <= 39)) { return "f"; }
        if (n == 5 || n == 32 || n == 36 || n == 41 || n == 42) { return "w"; }
        if (n == 3 || n == 11 || (n >= 13 && n <= 15) || (n >= 24 && n <= 27)
                || n == 31 || n == 45 || n == 49) { return "r"; }
        return "c";
    }

}
