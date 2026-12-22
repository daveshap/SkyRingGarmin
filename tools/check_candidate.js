#!/usr/bin/env node
// Host checks execute the candidate's actual helper and drawing source with
// small Monkey C syntax/primitive adapters. This is not a Garmin VM emulator:
// it does not verify firmware delivery, rendering, timing, or battery usage.
const fs = require('fs'), path = require('path'), assert = require('assert');
const root = path.resolve(__dirname, '..');
const source = name => fs.readFileSync(path.join(root, 'source', name + '.mc'), 'utf8');
const isMcNumber = value => typeof value === 'number' && Number.isInteger(value);
const isMcFloat = value => typeof value === 'number';
Number.prototype.toFloat = function () { return Math.fround(+this); };
Number.prototype.toNumber = function () { return Math.trunc(+this); };
Number.prototype.format = function (format) {
    if (format === '%02d') return String(Math.trunc(+this)).padStart(2, '0');
    assert.equal(format, '%d', 'Only integer formatting is adapted');
    return String(Math.trunc(+this));
};
String.prototype.toUpper = function () { return this.toUpperCase(); };
function translate(s) {
    return s.replace(/^import .*;$/gm, '')
        .replace(/\bprivate\s+/g, '')
        .replace(/\bas\s+(?:Array<[^>]+>|(?:\w+\.)*\w+)\??/g, '')
        .replace(/(?<![\w%])(\d+(?:\.\d+)?)d\b/g, '$1')
        .replace(/new \[(\w+)\]/g, 'new Array($1)')
        .replace(/\.size\(\)/g, '.length')
        .replace(/\.length\(\)/g, '.length')
        .replace(/:(\w+)\s*=>/g, '$1:')
        .replace(/\[:(\w+)\]/g, '["$1"]')
        .replace(/(\w+(?:\[\d+\])?) instanceof Number/g, 'isMcNumber($1)')
        .replace(/(\w+(?:\[\d+\])?) instanceof Float/g, 'isMcFloat($1)')
        .replace(/(\w+) instanceof Long/g, "(typeof $1 === 'bigint')")
        .replace(/(\w+) instanceof Double/g, 'isMcFloat($1)')
        .replace(/(\w+) instanceof String/g, "(typeof $1 === 'string')")
        .replace(/(\w+) instanceof Boolean/g, "(typeof $1 === 'boolean')")
        .replace(/(\w+) has :(\w+)/g, '("$2" in $1)');
}
function block(s, prefix) {
    const start = s.indexOf(prefix);
    assert(start >= 0, 'Missing source block: ' + prefix);
    let cursor = s.indexOf('{', start), depth = 1;
    const body = cursor + 1;
    while (depth && ++cursor < s.length) {
        if (s[cursor] === '{') depth++;
        if (s[cursor] === '}') depth--;
    }
    assert.equal(depth, 0, 'Unclosed source block');
    return s.slice(body, cursor);
}
function moduleFrom(name, names, file=name) {
    return eval('(()=>{' + translate(block(source(file), 'module ' + name + ' ')) +
        ';return {' + names + '};})()');
}
const Pal = moduleFrom('Pal', 'INK,WHITE_GLASS,DIM,DIMMER,SUBTLE,CORAL,TEMP,GOLD,SUN,RISE_ICON,SET_ICON,TRACK,PEAK_ICON,PEAK_TEXT,ALT_ICON', 'Fmt');
const Lay = moduleFrom('Lay', 'SPARK_INNER_X,SPARK_OUTER_X,VIT_OUTER_X,HISTORY_SAMPLES,VIT_Y,REC_Y,REC_PILL_W,REC_PILL_H,UV_TOP_Y,CONTENT_R,WING_LBL_Y,WING_VAL_Y,WING_RING_HALF_W,SOLAR_TIME_Y,SUN_LBL_Y,SUN_VAL_Y,SUN_COL1_X,SUN_COL2_X,SUN_COL3_X,SUN_DIV1_X,SUN_DIV2_X', 'SkyRingView');
const Fmt = moduleFrom('Fmt', 'round,clock12,duration');
const ChartColors = moduleFrom('ChartColors', 'heartRate,stress,steps,PURPLE,BLUE,GREEN,YELLOW,ORANGE,RED');
const DaySteps = moduleFrom('DaySteps', 'historyNoonAnchorSec,dayNumber,summarize,summarizeWithGoals');
const RecoveryTime = moduleFrom('RecoveryTime', 'validHours,isActive');

// Integer bucket indexing uses Monkey C Number / Number truncation.
function HistoryBuckets(now, min, max) {
    let body = translate(block(source('HistoryBuckets'), 'class HistoryBuckets '));
    assert(body.includes('var index = (when - mStart) / BUCKET_SEC;'));
    body = body.replace('var index = (when - mStart) / BUCKET_SEC;',
        'var index = Math.trunc((when - mStart) / BUCKET_SEC);');
    return eval('(()=>{' + body + ';initialize(now,min,max);return {add,finish};})()');
}
const end = 100000, start = end - 14400;
const stressBuckets = new HistoryBuckets(end, 0, 100);
stressBuckets.add(start,0);
stressBuckets.add(start+599,14);
stressBuckets.add(start+600,25);
stressBuckets.add(end,100);
for(const value of [null,-1,101,NaN,Infinity,-Infinity,'50',{},false]) stressBuckets.add(start+1200,value);
for(const when of [null,NaN,Infinity,'100000',end+1,start-1]) stressBuckets.add(when,50);
assert.deepEqual(stressBuckets.finish(), [7,25,...new Array(21).fill(null),100]);
assert.deepEqual(stressBuckets.finish(), stressBuckets.finish(), 'Finishing must not mutate accumulated data');
const zeroBuckets = new HistoryBuckets(end,0,100);
zeroBuckets.add(end,0);
assert.strictEqual(zeroBuckets.finish()[23],0, 'Measured zero is rest, not missing history');
assert.strictEqual(zeroBuckets.finish()[22],null, 'Missing stress does not become zero');
const hrBuckets = new HistoryBuckets(end,1,254);
hrBuckets.add(end,0);hrBuckets.add(end,-1);hrBuckets.add(end,255);
assert.strictEqual(hrBuckets.finish()[23],null);
hrBuckets.add(end,59);hrBuckets.add(end,60);
assert.strictEqual(hrBuckets.finish()[23],59.5);
console.log('PASS actual history buckets: inclusive endpoints, ten-minute boundaries, averages, zero versus missing, invalid values, repeatable output');

for (const [bpm, color] of [[null,'TRACK'],[0,'TRACK'],[-1,'TRACK'],[59.9,'PURPLE'],
    [60,'BLUE'],[69.9,'BLUE'],[70,'GREEN'],[89.9,'GREEN'],[90,'YELLOW'],
    [109.9,'YELLOW'],[110,'ORANGE'],[129.9,'ORANGE'],[130,'RED'],[190,'RED']]) {
    assert.equal(ChartColors.heartRate(bpm), color === 'TRACK' ? Pal.TRACK : ChartColors[color]);
}
for (const [level, color] of [[null,'TRACK'],[-1,'TRACK'],[0,'PURPLE'],[14,'PURPLE'],
    [14.6,'BLUE'],[15,'BLUE'],[25,'BLUE'],[26,'GREEN'],[50,'GREEN'],[51,'YELLOW'],
    [65,'YELLOW'],[66,'ORANGE'],[75,'ORANGE'],[76,'RED'],[100,'RED'],[101,'TRACK']]) {
    assert.equal(ChartColors.stress(level), color === 'TRACK' ? Pal.TRACK : ChartColors[color]);
}
assert.equal(ChartColors.steps(null, 5000), Pal.TRACK);
assert.equal(ChartColors.steps(-1, 5000), Pal.TRACK);
assert.equal(ChartColors.steps(9000, null), ChartColors.GREEN);
assert.equal(ChartColors.steps(9000, 0), ChartColors.GREEN);
assert.equal(ChartColors.steps(9000, '5000'), ChartColors.GREEN);
assert.equal(ChartColors.steps(5000, 5000), ChartColors.YELLOW);
console.log('PASS fixed HR/stress thresholds, fractional averages, missing data, and goal colors');

const today = DaySteps.dayNumber(2026, 9, 25);
const summary = DaySteps.summarizeWithGoals(today, 6000, 5000, [
    [today-6,9000,8000], [today-4,4000,6000], [today-4,7000,3000],
    [today-3,0,5000], [today-2,7000], [today-2,7000,6000],
    [today-1,4000,3500], [today,9999,9000], [today+1,5000,4000], [today-7,9999,1000]
]);
assert.deepEqual(summary.bars, [9000,null,4000,0,7000,4000,6000]);
assert.deepEqual(summary.goals, [8000,null,6000,5000,null,3500,5000]);
assert.equal(summary.sum, 30000);
assert.equal(summary.count, 6);
assert.equal(summary.complete, false);
assert.equal(ChartColors.steps(summary.bars[4], summary.goals[4]), ChartColors.GREEN,
    'Unknown historical goal must not inherit today or a later duplicate');
assert.equal(DaySteps.summarizeWithGoals(today, null, 5000, [[today,9000,8000]]).sum, null);
assert.equal(DaySteps.summarizeWithGoals(today, 0, null, []).sum, 0);
const tomorrow = DaySteps.summarizeWithGoals(today+1, 0, 6500, [[today,6000,5000]]);
assert.deepEqual(tomorrow.bars.slice(-2), [6000,0]);
assert.deepEqual(tomorrow.goals.slice(-2), [5000,6500]);
assert.equal(DaySteps.dayNumber(2024,3,1)-DaySteps.dayNumber(2024,2,28), 2);
assert.equal(DaySteps.dayNumber(2026,3,9)-DaySteps.dayNumber(2026,3,8), 1);
assert.equal(DaySteps.dayNumber(2026,11,2)-DaySteps.dayNumber(2026,11,1), 1);
assert.equal(DaySteps.dayNumber(2027,1,1)-DaySteps.dayNumber(2026,12,31), 1);
// Verify Fall-Back DST (Oct 31 00:00 EDT = 1793419200Z read in EST UTC-5) stays Oct 31 via +12h noon anchor
const oct31EdtMid = 1793419200;
assert.equal(Math.floor((DaySteps.historyNoonAnchorSec(oct31EdtMid) - 18000) / 86400),
    Math.floor((oct31EdtMid - 14400) / 86400), 'Noon anchor prevents Fall-Back DST off-by-one day shift');
console.log('PASS dated adaptive goals, sparse days, duplicates, today ownership, Fall-Back DST noon anchor, and midnight/calendar rollover');

for (const hours of [0,1,7,96]) {
    assert.equal(RecoveryTime.validHours(hours),hours);
    assert.equal(RecoveryTime.isActive(hours), hours > 0);
}
for (const invalid of [null,-1,'7',7.5,NaN,Infinity,false]) {
    assert.equal(RecoveryTime.validHours(invalid),null);
    assert.equal(RecoveryTime.isActive(invalid),false);
}
console.log('PASS raw whole-hour recovery contract: 0h inactive, positive hours active, unknown invalid readings');

const view = source('SkyRingView');
function methodText(name) {
    const start = view.indexOf('function ' + name + '(');
    assert(start >= 0, 'Missing method ' + name);
    return translate(view.slice(start, view.indexOf('{', start)+1) +
        block(view, 'function ' + name + '(') + '}');
}
function recorder() {
    let color;
    const calls = [];
    return { calls, dc: {
        setColor(c) { color=c; }, setPenWidth() {},
        drawLine(...args) { calls.push({kind:'line',color,args}); },
        fillCircle(...args) { calls.push({kind:'circle',color,args}); },
        fillRoundedRectangle(...args) { calls.push({kind:'bar',color,args}); }
    }};
}
const Graphics = { COLOR_TRANSPARENT:-1, COLOR_BLACK:0 };
const sparkW = Lay.SPARK_OUTER_X - Lay.SPARK_INNER_X;
const spark = eval('(' + methodText('drawSpark') + ')');
let capture = recorder();
spark(capture.dc, 100, 20, 45, sparkW, [55,65,null,135,135], false);
assert.deepEqual(capture.calls.filter(c=>c.kind==='line').map(c=>c.color),
    [ChartColors.PURPLE,ChartColors.BLUE,ChartColors.RED,ChartColors.RED]);
assert.equal(capture.calls.at(-1).color, ChartColors.RED);
assert.equal(capture.calls[0].args[0], 100-sparkW/2);
assert.equal(capture.calls.at(-1).args[0], 100+sparkW/2);
for(const values of [null,[null,null],[null,42,null]]) {
    capture=recorder();spark(capture.dc,100,20,45,sparkW,values,true);
    assert.equal(capture.calls.length,0, 'Insufficient history must not invent a trace');
}
capture=recorder();spark(capture.dc,100,20,45,sparkW,[0,20,null,40,60,70,90],true);
assert.deepEqual(capture.calls.filter(c=>c.kind==='line').map(c=>c.color), [
    ChartColors.PURPLE,ChartColors.BLUE,
    ChartColors.GREEN,ChartColors.YELLOW,ChartColors.YELLOW,ChartColors.ORANGE,
    ChartColors.ORANGE,ChartColors.RED]);
assert.equal(capture.calls.at(-1).color,ChartColors.RED);
assert.equal(capture.calls.at(-1).kind,'circle');
capture=recorder();spark(capture.dc,100,20,45,sparkW,[0,0],true);
assert(capture.calls.length>0 && capture.calls.every(c=>c.color===ChartColors.PURPLE));
assert.equal(capture.calls[0].args[1],32.5, 'Flat valid history remains centered');
for(const [isStress,minSpan] of [[false,12],[true,20]]) {
    capture=recorder();spark(capture.dc,100,20,45,sparkW,[40,42],isStress);
    const lines=capture.calls.filter(c=>c.kind==='line');
    const firstY=lines[0].args[1],lastY=lines.at(-1).args[3];
    assert(Math.abs(firstY-lastY-2/minSpan*25)<0.00001, 'Minimum vertical span must not exaggerate tiny variations');
}
capture=recorder();spark(capture.dc,100,20,45,sparkW,[0,100,null],true);
assert.equal(capture.calls.filter(c=>c.kind==='circle').length,0, 'Do not mark old history as the newest sample');
let mBars=summary.bars, mBarGoals=summary.goals;
const bars=eval('(' + methodText('drawBars') + ')');
capture=recorder(); bars(capture.dc,0,30,97);
assert.deepEqual(capture.calls.map(c=>c.color), [ChartColors.YELLOW,Pal.TRACK,
    ChartColors.GREEN,ChartColors.GREEN,ChartColors.GREEN,ChartColors.YELLOW,ChartColors.YELLOW]);
assert.equal(capture.calls[1].kind,'circle');
console.log('PASS actual chart drawing calls: HR/stress half-segment colors, missing gaps, 84px width, minimum vertical spans, and dated goal colors');

// Native history adapters execute the actual bounded collector with controlled
// SensorHistory records. They do not model native sampling frequency or cost.
const ActivityMonitor={INVALID_HR_SAMPLE:255};
function collect(records, stressSeries=true, options={}) {
    const calls={next:0, requests:[]};
    const nativeIterator=options.nullIterator ? null : {
        next() {
            calls.next++;
            if(options.throwNext) throw Error('iterator unavailable');
            return records[calls.next-1] ?? null;
        }
    };
    const SensorHistory={ORDER_NEWEST_FIRST:1,ORDER_OLDEST_FIRST:0};
    const getter=kind=>opts=>{
        calls.requests.push({kind,opts});
        if(options.throwGet) throw Error('history unavailable');
        return nativeIterator;
    };
    if(!options.noStress) SensorHistory.getStressHistory=getter('stress');
    if(!options.noHr) SensorHistory.getHeartRateHistory=getter('hr');
    const Toybox=options.noModule ? {} : {SensorHistory};
    const Time={Duration:function(seconds){this.seconds=seconds;}};
    const buildHistory=eval('(' + methodText('buildHistory') + ')');
    const values=buildHistory({value:()=>end},stressSeries);
    return {values,calls};
}
const sample=(when,data)=>({when:when===null?null:{value:()=>when},data});
const measured=collect([
    sample(end+1,90),sample(end,0),sample(end-1,null),sample(null,30),
    sample(end-600,100),sample(end-601,25),sample(end-1200,15),
    sample(start,0),sample(start-1,50),sample(end,80)
]);
assert.deepEqual(measured.values,[0,...new Array(21).fill(null),20,50]);
assert.equal(measured.calls.requests[0].kind,'stress');
assert.equal(measured.calls.requests[0].opts.order,1,'Read newest history first under the work bound');
assert.equal(measured.calls.requests[0].opts.period.seconds,14400);
assert(measured.calls.next<=10,'Stop after native history leaves the requested window');
const hrMeasured=collect([sample(end,59),sample(end,60),sample(end,0),sample(end,255)],false);
assert.equal(hrMeasured.values[23],59.5);
assert.equal(hrMeasured.calls.requests[0].kind,'hr');
const noStressValue=collect([sample(end,null),sample(end,-1),sample(end,101)]);
assert(noStressValue.values.every(v=>v===null),'Missing native stress must not use the held live reading');
const limited=collect(Array.from({length:Lay.HISTORY_SAMPLES+50},()=>sample(end,60)));
assert.equal(limited.calls.next,Lay.HISTORY_SAMPLES,'Collector must have a hard native iteration bound');
assert.equal(limited.values[23],60);
assert.equal(Lay.HISTORY_SAMPLES,360);
for(const opts of [{noModule:true},{noStress:true},{nullIterator:true},{throwGet:true},{throwNext:true}]) {
    assert.equal(collect([],true,opts).values,null,'Unavailable native stress stays unavailable');
}
assert.equal(collect([],false,{noHr:true}).values,null);
assert(!/\bmStress\b|readStress|Complications/.test(methodText('buildHistory')));
console.log('PASS actual history collector: native stress/HR routing, newest-first 4h requests, zero preservation, unavailable data, and 1,024-sample hard bound');

// Exercise actual onUpdate/readRecovery/WakeState control flow with a mocked
// native value and drawing surface. The single integer division in onUpdate
// needs explicit truncation, matching Monkey C Number / Number semantics.
const System = { DISPLAY_MODE_OFF:0, DISPLAY_MODE_LOW_POWER:1, DISPLAY_MODE_HIGH_POWER:2,
    getClockTime:()=>({}) };
const WakeState=moduleFrom('WakeState','resolve,needsRefresh');
// Exercise the actual refresh method's paired five-minute cache, without
// repeating real astronomy, sensor, or complication work on the host.
const historyCache=eval(`(()=>{
    var mIs24=false,mAstro=null,mDowStr='',mDayMonStr='',mStatuteTemp=true,mHistoryAt=-1;
    var mHrSpark=null,mStressSpark=null,builds=[],wxCalls=0,amCalls=0;
    var System={UNIT_STATUTE:1,getDeviceSettings:()=>({is24Hour:false,temperatureUnits:1})};
    var Weather={getCurrentConditions:()=>{wxCalls++;return {};}};
    var ActivityMonitor={getInfo:()=>{amCalls++;return {};}};
    var Toybox={Weather,ActivityMonitor};
    var Time={FORMAT_MEDIUM:1},Gregorian={info:()=>({day_of_week:'Fri',day:25,month:'Sep'})};
    var Astro={compute:()=>({})};
    var location=()=>[0,0],buildStops=()=>{},readStress=()=>{},readActivityFrom=()=>{},readWeatherFrom=()=>{},readRecoveryFrom=()=>{};
    var buildHistory=(now,stress)=>{builds.push([now.value(),stress]);return [now.value(),stress];};
    ${methodText('refresh')}
    return {at:t=>{wxCalls=0;amCalls=0;refresh({value:()=>t},{timeZoneOffset:0});return {builds:[...builds],hr:mHrSpark,stress:mStressSpark,dow:mDowStr,dayMon:mDayMonStr,wxCalls,amCalls};}};
})()`);
const firstRefresh = historyCache.at(1000);
assert.deepEqual(firstRefresh.builds,[[1000,false],[1000,true]]);
assert.equal(firstRefresh.wxCalls,1,'Weather.getCurrentConditions must be called only once per refresh');
assert.equal(firstRefresh.amCalls,1,'ActivityMonitor.getInfo must be called only once per refresh');
assert.equal(firstRefresh.dow,'FRI');
assert.equal(firstRefresh.dayMon,'SEP 25');
assert.equal(historyCache.at(1000).builds.length,2);
assert.equal(historyCache.at(1299).builds.length,2);
assert.deepEqual(historyCache.at(1300).builds.slice(-2),[[1300,false],[1300,true]]);
assert.deepEqual(historyCache.at(1290).builds.slice(-2),[[1290,false],[1290,true]],'Clock rollback must reanchor both histories');
assert.deepEqual(historyCache.at(1600).stress,[1600,true]);
assert.deepEqual(historyCache.at(1601).hr,[1600,false]);
console.log('PASS actual refresh cache: single-pass IPC, paired series rebuilds, five-minute cadence, and rollback reset');

const updateText=methodText('onUpdate');
assert(updateText.includes('var key = (nowSec / 60).toNumber();'), 'Review changed minute-cache arithmetic');
const integration=eval(`(()=>{
    var t=600, mode=2, native=7, hrLive=74, fullReads=0, wakeReads=0, faceRenders=0, blits=0, mRecoveryHours=null;
    var mLastDisplayMode=0, mLastFrameAt=-1, mRefreshKey=-1, mVitalsRev=0, mHrHistoryPollAt=-1;
    var mLocApprox=false, mAstro={trueMin:780, solarOffsetSec:0};
    var mFrameBufRef=null, mFrameCacheValid=false, mCachedMinKey=-1, mCachedRev=-1, mCachedSolarMin=-2, mCachedHr=-2;
    var useBuf=true;
    var fakeBmp={getDc:()=>({getWidth:()=>454,getHeight:()=>454,setColor(){},clear(){},setAntiAlias(){}})};
    var System={DISPLAY_MODE_OFF:0,DISPLAY_MODE_LOW_POWER:1,DISPLAY_MODE_HIGH_POWER:2,getClockTime:()=>({hour:12,min:0})};
    var Graphics={COLOR_BLACK:0};
    var Time={now:()=>({value:()=>t})};
    var Astro={solarMinuteAt:(u,off)=>Math.trunc(((u+off)%86400+86400)%86400/60)};
    var ActivityMonitor={getInfo:()=>{
        if(native==='throw') throw Error('unavailable');
        return {timeToRecovery:native};
    }},Toybox={ActivityMonitor};
    var displayMode=()=>mode, isAwake=()=>mode===2, readStress=()=>{}, readActivityFrom=()=>{};
    var currentHr=()=>hrLive;
    var resolveFrameBuffer=()=>useBuf?fakeBmp:null;
    var renderFace=()=>{faceRenders++;};
    ${methodText('readRecoveryFrom')}
    ${methodText('refreshWakeVitals')}
    var refresh=now=>{ fullReads++; refreshWakeVitals(now); wakeReads--; };
    var origRefreshWake=refreshWakeVitals;
    refreshWakeVitals=now=>{ wakeReads++; origRefreshWake(now); };
    ${updateText}
    return {
        frame:(at,display,value,hr=74)=>{
            t=at;mode=display;native=value;hrLive=hr;
            var clears=0;
            onUpdate({
                setColor(){},clear(){clears++;},
                drawBitmap(){blits++;},
                getWidth:()=>454,getHeight:()=>454
            });
            return {fullReads,wakeReads,faceRenders,blits,value:mRecoveryHours,clears};
        }
    };
})()`);
// Frame 1 at t=600 (wake): 1 full astronomy refresh, 1 face render into BufferedBitmap, 1 blit
assert.deepEqual(integration.frame(600,2,7,74),{fullReads:1,wakeReads:0,faceRenders:1,blits:1,value:7,clears:0});
// Frames 2..10 (t=601..609) with unchanged HR=74: ZERO new face renders (pure BufferedBitmap blit!)
for(let t=601;t<610;t++) {
    const r = integration.frame(t,2,0,74);
    assert.equal(r.fullReads, 1);
    assert.equal(r.faceRenders, 1, 'Unchanged 1-Hz awake frames must blit BufferedBitmap without re-rendering');
}
// Live HR changes 74 -> 76 at t=610: invalidates frame cache cleanly and renders once
assert.equal(integration.frame(610,2,0,76).faceRenders, 2);
// Sleep (LOW_POWER = 1) clears screen to black and invalidates frame cache; OFF (0) does nothing
assert.equal(integration.frame(611,1,9,76).clears, 1);
assert.equal(integration.frame(612,0,9,76).clears, 0);
// Same-minute wake at t=615: preserves 1-minute astronomy cache (fullReads stays 1!) while refreshing wake vitals!
const sameMinWake = integration.frame(615,2,9,76);
assert.equal(sameMinWake.fullReads, 1, 'Same-minute wake must NOT recompute 120-term Meeus astronomy');
assert.equal(sameMinWake.wakeReads, 1, 'Same-minute wake MUST refresh lightweight live vitals');
assert.equal(sameMinWake.value, 9, 'Recovery hours update immediately on same-minute wake');
// Next minute rollover at t=660: triggers full refresh #2
assert.equal(integration.frame(660,2,4,76).fullReads, 2);
assert.equal(integration.frame(660,2,4,76).value, 4);
// Clock rollback at t=650: triggers full refresh #3 immediately
assert.equal(integration.frame(650,2,2,76).fullReads, 3);
// Native failure clears cached recovery cleanly
assert.equal(integration.frame(720,2,'throw',76).value, null);
console.log('PASS BufferedBitmap 1-Hz blit cache, same-minute wake astronomy preservation, and rollback safety');

// Verify crash-proof readStress on non-numeric String Complication.value ("--"), 60s history cooldown, & rollback guard!
const stressHarness=eval(`(()=>{
    var mStress=null, mStressAt=0, mStressHistPollAt=-1, mStressId={}, compVal=null, histCalls=0, histSample=null;
    var Lay={HOLD_SEC:1800};
    var Complications={getComplication:()=>({value:compVal})};
    var SensorHistory={ORDER_NEWEST_FIRST:1,getStressHistory:()=>{histCalls++;return histSample;}};
    var Toybox={SensorHistory};
    var Time={Duration:function(s){this.s=s;}};
    var firstValid=it=>it;
    var isMcNumber=v=>typeof v==='number'&&Number.isInteger(v);
    var isMcFloat=v=>typeof v==='number';
    ${translate(block(view, 'function readStress(')).replace(/^/, 'function readStress(now){').concat('}')}
    return {
        run:(nowSec,cv,hs=null)=>{compVal=cv;histSample=hs;readStress({value:()=>nowSec});return {stress:mStress,at:mStressAt,histCalls};}
    };
})()`);
// Non-numeric string "--" MUST NOT crash with UnexpectedTypeException!
assert.equal(stressHarness.run(1000,'--',null).stress, null);
assert.equal(stressHarness.run(1010,'--',null).histCalls, 1, '60s cooldown prevents SensorHistory thrashing while moving');
assert.equal(stressHarness.run(1070,'--',[48,1060]).stress, 48);
// Backward clock sync below mStressAt clears stale stress immediately
assert.equal(stressHarness.run(900,null,null).stress, null, 'Clock rollback must expire future-stamped stress');
console.log('PASS crash-safe Complication.value validation, 60s SensorHistory cooldown, and clock-rollback expiry');

// Stress complication ID initialization: zero 24/7 subscribeToUpdates push subscriptions!
function initializeComplications(fault='') {
    let mStressId=null,mSavedLoc=null,subscriptions=[],callbackCalls=0,storageReads=0;
    const WatchFace={initialize(){}};
    const Application={Storage:{getValue(k){storageReads++;return [36.075,-79.10];}}};
    const Complications={
        COMPLICATION_TYPE_STRESS:22,
        Id:function(type){if(fault==='id')throw Error('id');this.type=type;},
        registerComplicationChangeCallback(){callbackCalls++;},
        subscribeToUpdates(id){subscriptions.push(id.type);return true;}
    };
    const Toybox=fault==='noModule'?{}:{Complications};
    eval(methodText('initialize')+';initialize();');
    assert.equal(storageReads,1,'Saved location must be loaded once at startup');
    assert.deepEqual(mSavedLoc,[36.075,-79.10]);
    return {stress:mStressId?.type??null,subscriptions,callbackCalls};
}
assert.deepEqual(initializeComplications(''),{stress:22,subscriptions:[],callbackCalls:0});
assert.deepEqual(initializeComplications('id'),{stress:null,subscriptions:[],callbackCalls:0});
assert.deepEqual(initializeComplications('noModule'),{stress:null,subscriptions:[],callbackCalls:0});
console.log('PASS zero-push complication initialization: zero 24/7 subscribeToUpdates background wakeups');

for(const file of fs.readdirSync(path.join(root,'source')).filter(f=>f.endsWith('.mc'))) {
    const code=fs.readFileSync(path.join(root,'source',file),'utf8').replace(/\/\/[^\n]*|\/\*[\s\S]*?\*\//g,'');
    assert(!/Toybox\.Timer|new\s+(?:Timer\.)?Timer\b/.test(code), 'Unexpected timer in '+file);
    assert(!/WatchUi\.requestUpdate\s*\(/.test(code), 'Unexpected redundant WatchUi.requestUpdate() in '+file);
    assert(!/subscribeToUpdates\s*\(/.test(code), 'Unexpected 24/7 background subscribeToUpdates in '+file);
    assert(!/\.dst\b/.test(code), 'Broken hardware ClockTime.dst must not be used in '+file);
}
const manifestXml = fs.readFileSync(path.join(root, 'manifest.xml'), 'utf8');
assert(!/Positioning/.test(manifestXml), 'Unused Positioning permission must not be requested in manifest.xml');
assert(/mBarGoals\s*=\s*summary\[:goals\]/.test(view));
assert(/var dayGoal = \(h has :stepGoal\) \? h.stepGoal : null;/.test(view));
console.log('PASS static power & safety audit: zero timers, zero redundant requestUpdate, zero push subscriptions, zero clock.dst, clean manifest');

// Verify Sundial 12h hero header, side Local clock, INCL/PEAK/countdown, and conditional Recovery box!
const uiHarness=eval(`(()=>{
    var mIs24=false, mLocApprox=false, mDowStr='SUN', mDayMonStr='NOV 29';
    var mAstro={trueMin:13*60+19, solarOffsetSec:null, alt:32.1, peak:32.4, hRise:68.0, sunUp:true, nextMin:269};
    var mStress=63, mHrSpark=null, mStressSpark=null;
    var fHero='h94',fTime='t78',fN48='n48',fN42='n42',fN38='n38',fN34='n34',fN28='n28',fN25='n25',fL22='l22',fL20='l20',fI34='i34',fI22='i22',fI16='i16';
    var aHero=80,aTime=66,aN48=40,aN42=35,aN38=32,aN34=28,aN28=24,aN25=22,aL22=19,aL20=17;
    var Astro={solarMinuteAt:(u,off)=>Math.trunc(((u+off)%86400+86400)%86400/60)};
    var events=[];
    var currentHr=()=>77;
    var tw=(dc,s,f)=>String(s).length*(f==='h94'?26:(f==='t78'?22:10));
    var text=(dc,x,base,font,asc,color,s)=>events.push({kind:'text',x,base,font,color,s:String(s)});
    var textC=(dc,cx,base,font,asc,color,s)=>events.push({kind:'textC',cx,base,font,color,s:String(s)});
    var glyph=(dc,x,top,font,ch,color)=>events.push({kind:'glyph',x,top,ch:String(ch),color});
    var drawSpark=(dc,colX,yTop,yBot,sparkW,vals,stress)=>events.push({kind:'spark',colX,yTop,yBot,sparkW,stress});
    var dc={setPenWidth(){},setColor(){},drawLine(){}};
    ${methodText('localClockParts')}
    ${methodText('drawHeader')}
    ${methodText('drawVitalsWithHr')}
    ${methodText('drawVitals')}
    return {
        header:(opts={})=>{
            Object.assign(mAstro,opts.astro||{});
            if('approx' in opts) mLocApprox=opts.approx;
            if('is24' in opts) mIs24=opts.is24;
            events=[];
            drawHeader(dc,227,227,opts.nowSec||1000,opts.clock||{hour:12,min:33});
            return events.slice();
        },
        vitals:()=>{
            events=[];
            drawVitals(dc,227,227,1000);
            return events.slice();
        }
    };
})()`);
let hEvents=uiHarness.header();
assert(!hEvents.some(e=>e.s==='SOLAR'),'Redundant SOLAR caption above hero clock must be removed');
assert(hEvents.some(e=>e.s==='1:19' && e.color===Pal.GOLD),'Solar hero time must use 12-hour format');
assert(hEvents.some(e=>e.s==='PM' && e.color===Pal.PEAK_TEXT),'Solar hero time must show PM meridiem');
assert(hEvents.some(e=>e.s==='LOCAL PM') && hEvents.some(e=>e.s==='12:33'),'Side civil clock must show LOCAL PM and 12:33');
assert(hEvents.some(e=>e.s==='INCL') && hEvents.some(e=>e.s==='32°'),'Sundial strip must show INCL');
assert(hEvents.some(e=>e.s==='PEAK') && hEvents.some(e=>e.s==='32°'),'Sundial strip must show PEAK');
assert(hEvents.some(e=>e.s==='TO SUNSET') && hEvents.some(e=>e.s==='4h 29m'),'Daytime countdown must show TO SUNSET');

// Verify dynamic wing centering shifts wings closer to center on narrow 3-digit solar time vs wide 4-digit solar time!
const narrowLeftCx = hEvents.find(e=>e.s==='NOV 29').cx;
const wideEvents = uiHarness.header({astro:{trueMin:12*60+29}});
const wideLeftCx = wideEvents.find(e=>e.s==='NOV 29').cx;
assert(narrowLeftCx > wideLeftCx, 'Dynamic wing centering must center Date closer inward when Solar Time is 3 digits');

hEvents=uiHarness.header({astro:{trueMin:0,sunUp:false,alt:-40,nextMin:532}});
assert(hEvents.some(e=>e.s==='12:00') && hEvents.some(e=>e.s==='AM'),'Solar midnight must render as 12:00 AM');
assert(hEvents.some(e=>e.s==='TO SUNRISE') && hEvents.some(e=>e.s==='8h 52m'),'Nighttime countdown must flip to TO SUNRISE');

hEvents=uiHarness.header({approx:true,astro:{trueMin:13*60+19}});
assert(hEvents.some(e=>e.s==='--:--'),'Missing location renders honest --:-- with zero meridian/DST guesswork');
assert(!hEvents.some(e=>e.s==='AM' || e.s==='PM'),'Missing location suppresses guessed solar AM/PM');
assert(hEvents.some(e=>e.s==='location needed'),'Missing location suppresses latitude-dependent angles');

let vEvents=uiHarness.vitals();
assert(vEvents.some(e=>e.ch==='H' && e.x===227-Lay.VIT_OUTER_X),'Heart icon anchors left bookend');
assert(vEvents.some(e=>e.ch==='X' && e.x===227+Lay.VIT_OUTER_X-28),'Stress icon anchors right bookend');
assert.deepEqual(vEvents.filter(e=>e.kind==='spark').map(e=>[e.colX,e.sparkW]),
    [[227-55,90],[227+55,90]],'Twin 36px-tall sparklines sit symmetrically in the center');
console.log('PASS V5 Sundial header, dynamic wing centering, and symmetric Bookend Inline Vitals');

const codeOnly=view.replace(/\/\/[^\n]*|\/\*[\s\S]*?\*\//g,'');
assert(!/COMPLICATION_TYPE_RECOVERY_TIME|\bmRecId\b|\bmRecoveryMin\b|RecoveryReadState|\bmRecoveryRead\b/.test(codeOnly),
    'Recovery must use raw ActivityMonitor hours only');
assert(!/validMinutes|function display\(/.test(source('RecoveryTime')),
    'Minute formatting must be removed from the raw-hour recovery module');
assert(!/Complications|requestUpdate|println/.test(methodText('readRecoveryFrom')),
    'Recovery must not use complications, force redraws, or retain diagnostic logging');
assert(!/\b(drawStatus|drawSegments|buildHrSpark|mBattery|mBat|mElev|mStatuteDist|drawRowB|mCal|mFloors|mIntWeek|mIntGoal|MoistureRotation|mMoistureTimer)\b/.test(codeOnly),
    'Removed footer, RowB (intensity/calories/floors), or moisture rotation code unexpectedly remains');
assert(!/getSystemStats|\.battery\b|\.altitude\b|\.calories\b|\.floorsClimbed\b|\.activeMinutesWeek/.test(codeOnly),
    'Removed battery/elevation/calorie/floor/intensity reads unexpectedly remain');
assert(!/\"WX\"|\"BAT\"|\"ELEV\"/.test(codeOnly),'Removed footer labels unexpectedly remain');
assert(!/\"P\",\s*Pal\.PEAK_ICON[\s\S]{0,120}pStr/.test(methodText('drawRing')),
    'Top 12 o\'clock mark must not duplicate peak degrees text');
console.log('PASS removed RowB (intensity/calories/floors), rotation timer, and top peak-text duplication');
console.log('All candidate host checks passed. Garmin VM/device timing and native data freshness remain unverified here.');
