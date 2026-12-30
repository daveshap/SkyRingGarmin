#!/usr/bin/env node
// Replay the actual Monkey C arithmetic and rim/phase drawing methods.
// This checks numerical/geometry behavior, not Garmin VM timing or rendering.
// Reference: captured USNO celnav and one-day data, Hillsborough city center,
// 36.075 N, 79.10 W, 2026-09-24. See docs/LUNAR_CALCULATIONS.md.
const fs = require('fs'), path = require('path'), assert = require('assert');
const root = path.resolve(__dirname, '..');
Number.prototype.toDouble = function () { return +this; };
Number.prototype.toFloat = function () { return Math.fround(+this); };
Number.prototype.toLong = Number.prototype.toNumber = function () { return Math.trunc(+this); };
Number.prototype.abs = function () { return Math.abs(+this); };
String.prototype.equals = function (o) { return String(this) === String(o); };
function translate(s) {
    return s.replace(/^import .*;$/gm, '').replace(/\(:test\)/g, '')
        .replace(/\b(\d+(?:\.\d+)?)d\b/g, '$1').replace(/\bprivate /g, '')
        .replace(/ as (?:Toybox\.Lang\.|Graphics\.)?(?:Array|Dictionary|Number|Numeric|Boolean|Float|Double|String|Void|Dc)\b(?:\s*<[^>]+>)?\??/g, '')
        .replace(/\.size\(\)/g, '.length').replace(/:(\w+)\s*=>/g, '$1:')
        .replace(/\[:(\w+)\]/g, '["$1"]');
}
function load(name, exports) {
    const s = translate(fs.readFileSync(path.join(root, 'source', name + '.mc'), 'utf8'))
        .replace('module ' + name + ' {', '(()=>{')
        .replace(/}\s*$/, 'return {' + exports + '};})()');
    return eval(s);
}
const Fmt = { round: x => Math.trunc(x < 0 ? x - 0.5 : x + 0.5) };
const Lunar = load('Lunar', 'coordinates,position,signed');
const Astro = load('Astro', 'compute,w180,moonRingAngle,solarMinuteAt,sabbatName');
const Test = { assert: x => assert.ok(x), assertEqual: (a,b) => assert.strictEqual(a,b) };
const testSource = fs.readFileSync(path.join(root, 'tests/LunarTests.mc'), 'utf8');
const testNames = [...testSource.matchAll(/\(:test\)\s*function\s+(\w+)\(/g)].map(m => m[1]);
eval(translate(testSource) + '\n' + testNames.map(n => n + '(null);').join('\n'));
console.log('PASS ' + testNames.length + ' position-only Monkey C test bodies');

const unix = s => Date.parse(s) / 1000;
const lat = 36.075, lon = -79.10, stamp = unix('2026-09-25T00:00:00Z');
const p = Lunar.position(stamp, lat, lon);
const a = Astro.compute(stamp, lat, lon, -14400);
assert.strictEqual(a.moonH, p.hourAngle);
assert.strictEqual(a.moonRing, Astro.moonRingAngle(p.hourAngle, p.altitude, p.azimuth));
assert.strictEqual(a.moonUp, p.horizon > 0);
assert.strictEqual(a.illum, p.illumination);
assert.strictEqual(a.waxing, p.waxing);
for (const tz of [-43200, 0, 19800, 50400]) {
    const shifted = Astro.compute(stamp, lat, lon, tz);
    for (const k of ['sunH', 'moonH', 'moonRing', 'moonAlt', 'moonUp', 'illum', 'waxing']) {
        assert.strictEqual(shifted[k], a[k], 'Timezone changed physical position: ' + k);
    }
}
// Daily solar approximation should agree to within two minutes with USNO.
assert(Math.abs(a.riseMin - (7*60+6)) <= 2);
assert(Math.abs(a.setMin - (19*60+10)) <= 2);
const transit = Astro.compute(unix('2026-09-24T17:08:00Z'), lat, lon, -14400);
assert(Math.abs(transit.sunH) < 0.5, 'Solar upper transit must be at top');
// Verify exact 1-Hz solar minute rollover mid-civil-minute and non-zero pre-sunset countdown.
assert.strictEqual(Astro.solarMinuteAt(stamp, a.solarOffsetSec), a.trueMin);
assert.strictEqual(Astro.solarMinuteAt(720 * 60 - a.solarOffsetSec - 1, a.solarOffsetSec), 719);
assert.strictEqual(Astro.solarMinuteAt(720 * 60 - a.solarOffsetSec, a.solarOffsetSec), 720);
// 20 seconds before sunset must round to 1m, never 0m while sunUp is still true.
const nearSet = Astro.compute(unix('2026-09-24T23:09:20Z'), lat, lon, -14400);
if (nearSet.sunUp) assert(nearSet.nextMin >= 1, 'Countdown must not show 0m before sunset');
const lunarTransit = Lunar.position(unix('2026-09-25T03:57:00Z'), lat, lon);
assert(Math.abs(lunarTransit.hourAngle) < 0.5, 'Lunar upper transit must be at top');
console.log('PASS USNO solar rise/set/transits, UTC basis, and timezone-independent positions');

// Check only a few known instants around captured USNO rise/set times. There
// is deliberately no production event search or worker state in this build.
for (const [at, rising] of [
    ['2026-09-24T22:07:00Z', true], ['2026-09-24T08:52:00Z', false]
]) {
    const before = Lunar.position(unix(at)-600, lat, lon);
    const after = Lunar.position(unix(at)+600, lat, lon);
    assert.strictEqual(before.horizon > 0, !rising);
    assert.strictEqual(after.horizon > 0, rising);
}
const stillBelow = Lunar.position(unix('2026-09-24T21:57:00Z'), lat, lon);
assert(stillBelow.hourAngle > -90 && stillBelow.hourAngle < 0 && stillBelow.horizon < 0);
console.log('PASS lunar above/below horizon follows lunar altitude independently of the solar horizon');

const view = fs.readFileSync(path.join(root, 'source/SkyRingView.mc'), 'utf8');
function method(name) {
    const at = view.indexOf('function ' + name + '(');
    assert(at >= 0, 'Missing method ' + name);
    let cursor = view.indexOf('{', at), depth = 1;
    while (depth) { cursor++; if (view[cursor] === '{') depth++; if (view[cursor] === '}') depth--; }
    return eval('(' + translate(view.slice(at, cursor+1)) + ')');
}
const polar = method('polar');
for (const [h, expected] of [[0,[0,-214]], [-90,[-214,0]], [90,[214,0]], [180,[0,214]]]) {
    const actual = polar(0,0,214,h);
    assert(Math.hypot(actual[0]-expected[0], actual[1]-expected[1]) < 0.001);
}
const marker = polar(227,227,214,a.moonRing);
assert(marker[0] < 227 && marker[1] < 227);
const nextMarker = Lunar.position(stamp+3600, lat, lon);
assert(Lunar.signed(nextMarker.hourAngle-p.hourAngle) > 10);
assert(Lunar.signed(nextMarker.hourAngle-p.hourAngle) < 16);
assert(/polar\(cx, cy, Lay\.MARKER_R, a\[:moonRing\]/.test(view));
assert(/var moonUp = a\[:moonUp\]/.test(view));
console.log('PASS source rim mapping uses local Moon sky projection; Sun still uses hour angle');

// Reproduce the user's September 30 report: the ephemeris knew the Moon
// was above the horizon while the former hour-angle placement was near 3.
const report = Astro.compute(unix('2026-09-30T14:00:00Z'), lat, lon, -14400);
assert(Math.abs(report.moonAlt - 16.57) < 0.06);
const oldReportMarker = polar(227,227,214,report.moonH);
const reportMarker = polar(227,227,214,report.moonRing);
assert(reportMarker[0] > 227 && reportMarker[1] < 167,
    'Reported Moon must be clearly above the western horizon');
assert(oldReportMarker[1] - reportMarker[1] > 45,
    'Reported case must visibly differ from the old hour-angle mapping');
console.log('PASS reported 10 a.m. case: altitude='+report.moonAlt.toFixed(3)+
    ' deg, old angle='+report.moonH.toFixed(3)+' deg, new angle='+report.moonRing.toFixed(3)+' deg');

// Full-day position sweeps check circle radius, hemisphere, east/west side,
// and finite output across locations/seasons. One present-time ephemeris
// calculation is used per sample; none of this sweep runs on the watch.
for (const day of ['2026-09-30', '2026-12-21']) {
    for (const [placeLat, placeLon] of [[36.075,-79.10],[-33.87,151.21],[0,0],[65,25],[-65,-70]]) {
        let previous = null;
        for (let minute=0; minute<=1440; minute+=5) {
            const sky = Lunar.position(unix(day+'T00:00:00Z')+minute*60, placeLat, placeLon);
            const angle = Astro.moonRingAngle(sky.hourAngle,sky.altitude,sky.azimuth);
            const point = polar(0,0,214,angle);
            assert(Number.isFinite(angle) && point.every(Number.isFinite));
            assert(Math.abs(Math.hypot(...point)-214)<0.001);
            if (Math.abs(sky.altitude)>0.001) {
                assert.strictEqual(point[1]<0,sky.altitude>0,
                    'Moon drawn on wrong side of its horizon: '+JSON.stringify({day,placeLat,minute,sky,angle}));
            }
            const west = -Math.cos(sky.altitude*Math.PI/180)*Math.sin(sky.azimuth*Math.PI/180);
            if (Math.abs(west)>0.001) assert.strictEqual(point[0]>0,west>0);
            if (placeLat===lat && previous!==null) {
                assert(Math.abs(Lunar.signed(angle-previous))<10,
                    'Unexpected jump in the home-location five-minute motion');
            }
            previous=angle;
        }
    }
}
console.log('PASS full-day Moon projection sweeps at five locations in two seasons');

//Software sample of source drawMoon calls. Garmin fillEllipse takes center
// and x/y radii, verified in the bundled SDK Dc reference.
const Graphics = { COLOR_TRANSPARENT: -1 };
const drawMoon = method('drawMoon');
function render(k, waxing, south) {
    let color = 0, clip = null;
    const r = 10, samples = [];
    // Quarter-pixel samples check illumination area without display antialiasing.
    for (let y=-r+0.125;y<r;y+=0.25) for(let x=-r+0.125;x<r;x+=0.25) {
        if (x*x+y*y<=r*r) samples.push({x,y,lit:0});
    }
    const paint = predicate => {
        for(const s of samples) {
            if (clip && (s.x<clip[0] || s.x>=clip[0]+clip[2] || s.y<clip[1] || s.y>=clip[1]+clip[3])) continue;
            if(predicate(s)) s.lit=color;
        }
    };
    const dc = {
        setColor(c) { color=c; },
        fillCircle(x,y,r) { paint(s=>(s.x-x)**2+(s.y-y)**2<=r*r); },
        fillEllipse(x,y,a,b) { paint(s=>((s.x-x)/a)**2+((s.y-y)/b)**2<=1); },
        setClip(...args) { clip=args; }, clearClip() { clip=null; }
    };
    drawMoon(dc,0,0,r,k,waxing,south,1,0);
    return { fraction:samples.reduce((n,s)=>n+s.lit,0)/samples.length,
        left:samples.filter(s=>s.x<0&&s.lit).length, right:samples.filter(s=>s.x>0&&s.lit).length };
}
for(const k of [0,0.05,0.25,0.5,0.75,0.95,1]) {
    for(const waxing of [false,true]) for(const south of [false,true]) {
        const disc=render(k,waxing,south);
        assert(Math.abs(disc.fraction-k)<0.04, 'Phase area wrong: '+JSON.stringify({k,waxing,south,disc}));
        if(k>0&&k<1) assert.strictEqual(disc.right>disc.left, waxing!==south);
    }
}
console.log('PASS source phase disc: new/quarter/gibbous/full, waxing/waning and hemisphere orientation');

// Verify 8-spoke Astronomical Wheel of the Year & Full/New Moon (FULL/NEW ##d) countdowns & multi-year rollovers!
const nov29 = Astro.compute(unix('2026-11-29T18:14:00Z'), lat, lon, -18000);
assert.strictEqual(Astro.sabbatName(nov29.sabbatIdx, false), 'YULE', 'Nov 29 approaches Yule (270 deg)');
assert.strictEqual(Astro.sabbatName(nov29.sabbatIdx, true), 'LITHA', 'Southern Hemisphere Nov 29 approaches Litha');
assert.strictEqual(nov29.sabbatDays, 22, 'Nov 29 is 22d before Dec 21 Yule');
assert.strictEqual(nov29.waxing, false, 'Nov 29 2026 is waning toward Dec 9 New Moon');
assert.strictEqual(nov29.syzygyDays, 9, 'Nov 29 18:14Z is 9.28d (~9d) before Dec 9 New Moon');

// 3 hours before & 3 hours after Dec 21, 2026 20:56Z Yule (270 deg) -> rolls to IMBOLC (315 deg, Feb 4 2027)
const preSol = Astro.compute(unix('2026-12-21T17:50:00Z'), lat, lon, -18000);
const postSol = Astro.compute(unix('2026-12-21T23:50:00Z'), lat, lon, -18000);
assert.strictEqual(Astro.sabbatName(preSol.sabbatIdx, false), 'YULE');
assert.strictEqual(preSol.sabbatDays, 0, 'Yule day <12h before instant displays YULE 0d');
assert.strictEqual(Astro.sabbatName(postSol.sabbatIdx, false), 'IMBOLC', 'Immediately after Yule flips to IMBOLC');
assert.strictEqual(postSol.sabbatDays, 44, 'Dec 21 2026 -> Feb 4 2027 Imbolc is 44d');

// Multi-year leap-year check across all 8 astronomical spokes in 2027 & 2028 (leap year) & 2040!
const expectedOrder = ['IMBOLC', 'OSTARA', 'BELTANE', 'LITHA', 'LAMMAS', 'MABON', 'SAMHAIN', 'YULE'];
for (const yr of [2027, 2028, 2040]) {
    let cursor = unix(`${yr}-01-01T00:00:00Z`);
    const seen = [];
    for (let k = 0; k < 8; k++) {
        const cur = Astro.compute(cursor, lat, lon, -18000);
        const name = Astro.sabbatName(cur.sabbatIdx, false);
        seen.push(name);
        assert(cur.sabbatDays >= 30 && cur.sabbatDays <= 48, `${yr} ${name} span ${cur.sabbatDays}d out of orbital range`);
        // Step past the exact crossing instant (+2 days) so we land cleanly in the next spoke
        cursor += (cur.sabbatDays + 2) * 86400;
    }
    assert.deepStrictEqual(seen, expectedOrder, `All 8 Wheel of the Year spokes must appear in order in ${yr}`);
}

// 3 hours before & 3 hours after Nov 24, 2026 14:53Z Full Moon:
const preFull = Astro.compute(unix('2026-11-24T11:53:00Z'), lat, lon, -18000);
const postFull = Astro.compute(unix('2026-11-24T17:53:00Z'), lat, lon, -18000);
assert.strictEqual(preFull.waxing, true);
assert.strictEqual(preFull.syzygyDays, 0, 'Hours before Full Moon displays FULL 0d');
assert.strictEqual(postFull.waxing, false, 'Immediately after Full Moon flips to NEW');
assert(postFull.syzygyDays >= 14 && postFull.syzygyDays <= 15, 'Full -> New countdown starts ~14-15d');

// 3 hours before & 3 hours after Dec 9, 2026 00:52Z New Moon:
const preNew = Astro.compute(unix('2026-12-08T21:52:00Z'), lat, lon, -18000);
const postNew = Astro.compute(unix('2026-12-09T03:52:00Z'), lat, lon, -18000);
assert.strictEqual(preNew.waxing, false);
assert.strictEqual(preNew.syzygyDays, 0, 'Hours before New Moon displays NEW 0d');
assert.strictEqual(postNew.waxing, true, 'Immediately after New Moon flips to FULL');
assert(postNew.syzygyDays >= 14 && postNew.syzygyDays <= 15, 'New -> Full countdown starts ~15d');
console.log('PASS 8-spoke Wheel of the Year (2026-2040 + leap year) & Full/New Moon countdowns and exact rollovers');

console.log('Reference lunar H='+p.hourAngle.toFixed(5)+' deg, apparent altitude='+p.altitude.toFixed(3)+
    ' deg, illumination='+(100*p.illumination).toFixed(2)+'%, marker x/y='+marker.map(v=>v.toFixed(1)).join('/'));
console.log('All arithmetic/geometry checks passed. Actual Garmin VM/device execution is not measured here.');
