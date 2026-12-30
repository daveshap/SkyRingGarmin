#!/usr/bin/env node
// Focused host regression checks for V5 weather, top UV, 2-layer thermometer,
// 34px Sky Ring condition icons, and conditional bottom-pocket Recovery pill.
const fs = require('fs'), path = require('path'), assert = require('assert');
const root = path.resolve(__dirname, '..');
const source = name => fs.readFileSync(path.join(root, 'source', name + '.mc'), 'utf8');
class McString extends String {
    equals(other) {
        return (typeof other === 'string' || other instanceof String) && String(this) === String(other);
    }
}
const mcString = value => new McString(value);
const isMcNumber = value => typeof value === 'number' && Number.isInteger(value);
const isMcFloat = value => typeof value === 'number';
Number.prototype.toFloat = function () { return Math.fround(+this); };
Number.prototype.toNumber = function () { return Math.trunc(+this); };
Number.prototype.format = function (format) {
    const f = String(format);
    if (f === '%02d') return mcString(String(Math.trunc(+this)).padStart(2, '0'));
    assert.equal(f, '%d');
    return mcString(String(Math.trunc(+this)));
};
Array.prototype.add = function (value) { this.push(value); };
function clean(s) { return s.replace(/\/\/[^\n]*/g, ''); }
function translate(s) {
    return clean(s).replace(/\bprivate\s+/g, '')
        .replace(/\bas\s+(?:Array<[^>]+>|(?:\w+\.)*\w+)\??/g, '')
        .replace(/\.size\(\)/g, '.length')
        .replace(/:(\w+)\s*=>/g, '$1:')
        .replace(/\[:(\w+)\]/g, '["$1"]')
        .replace(/(\w+) instanceof Number/g, 'isMcNumber($1)')
        .replace(/(\w+) instanceof Float/g, 'isMcFloat($1)')
        .replace(/"(?:\\.|[^"\\])*"/g, literal => 'mcString(' + literal + ')');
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
    assert.equal(depth, 0);
    return s.slice(body, cursor);
}
function moduleFrom(name, file = name) {
    const body = block(source(file), 'module ' + name + ' ');
    const names = [...body.matchAll(/\b(?:const|function)\s+(\w+)/g)].map(m => m[1]);
    return eval('(()=>{' + translate(body) + ';return {' + names.join(',') + '};})()');
}
const Pal = moduleFrom('Pal', 'Fmt'), Fmt = moduleFrom('Fmt');
const ChartColors = moduleFrom('ChartColors'), Lay = moduleFrom('Lay', 'SkyRingView');
const RecoveryTime = moduleFrom('RecoveryTime');
const Astro = {
    SABBAT_NAMES: ['OSTARA', 'BELTANE', 'LITHA', 'LAMMAS', 'MABON', 'SAMHAIN', 'YULE', 'IMBOLC'].map(mcString),
    sabbatName(idx, south) {
        let i = ((idx % 8) + 8) % 8;
        if (south) i = (i + 4) % 8;
        return this.SABBAT_NAMES[i];
    }
};
const Graphics = { COLOR_TRANSPARENT: -1, COLOR_BLACK: 0 };
const view = source('SkyRingView');
function method(name) {
    const prefix = 'function ' + name + '(';
    const start = view.indexOf(prefix);
    assert(start >= 0, 'Missing method: ' + name);
    const code = view.slice(start, view.indexOf('{', start) + 1) + block(view, prefix) + '}';
    return eval('(' + translate(code) + ')');
}

const colors = { c:'SUN',p:'SUN',t:'SUN',C:'CLOUD',f:'FOG',r:'RAIN',s:'SNOW',w:'WIND' };
for (const [ch, color] of Object.entries(colors)) {
    assert.equal(ChartColors.condition(mcString(ch)), ChartColors['WEATHER_' + color], ch);
}
for (const ch of ['?', 'n', 'q', 'future']) assert.equal(ChartColors.condition(mcString(ch)), Pal.DIMMER);

// Prove that this harness detects the former identity-comparison bug.
const mutantBody = block(source('ChartColors'), 'function condition(')
    .replace(/glyph\.equals\(("[^"]+")\)/g, '(glyph == $1)')
    .replace(/\bWEATHER_(\w+)\b/g, 'ChartColors.WEATHER_$1');
const mutant = eval('(function(glyph){' + translate(mutantBody) + '})');
assert.equal(mutant(mcString('p')), Pal.DIMMER);
console.log('PASS weather color routing: distinct strings for all glyphs; former == implementation fails');

const fI34 = 'icons34', fI22 = 'icons28', fN42 = 'n42', fN34 = 'n34', fN28 = 'n28', fN25 = 'n25', fL22 = 'l22', fL20 = 'l20', fL18 = 'l18';
const aN42 = 38, aN34 = 31, aN28 = 26, aN25 = 23, aL22 = 21, aL20 = 19, aL18 = 17;
let calls = [];
function glyph(dc,x,y,font,ch,color) { calls.push({kind:'glyph',x,y,font,glyph:String(ch),color}); }
function text(dc,x,base,font,asc,color,value) { calls.push({kind:'text',x,base,font,value:String(value),color}); }
function tw(dc,value,font) {
    return String(value).length * (font === fN42 ? 14 : (font === fN34 ? 11 : 9));
}
const dcMock = {
    setPenWidth(){}, setColor(){}, drawLine(){},
    drawRoundedRectangle:(...args)=>calls.push({kind:'pill',args})
};

const drawConditionIconScaled = method('drawConditionIconScaled');
for (const [ch, color] of Object.entries(colors)) {
    calls = [];
    drawConditionIconScaled(dcMock, 0, 0, mcString(ch), 1.0);
    const overlay = (ch === 'p') ? 'g' : ['r','s','t'].includes(ch) ? 'k' : null;
    assert(calls.every(c => c.font === fI34), 'Outer-ring condition icons must use upgraded 34x34 fI34 atlas');
    assert.deepEqual(calls.map(c => [c.glyph, c.color]), [[ch, ChartColors['WEATHER_' + color]],
        ...(overlay ? [[overlay, ChartColors.WEATHER_CLOUD]] : [])]);

    calls = [];
    drawConditionIconScaled(dcMock, 0, 0, mcString(ch), 0.55);
    assert.equal(calls[0].color, Pal.scale(ChartColors['WEATHER_' + color], 0.55));
    if (overlay) assert.equal(calls[1].color, Pal.scale(ChartColors.WEATHER_CLOUD, 0.55));
}
assert(/var wxStale = \(mWxAgeMin != null\) && \(\(mWxAgeMin as Number\) > Lay\.STALE_MIN\);/.test(source('SkyRingView')),
    'Sky Ring sun marker must suppress >2h stale weather overlays');
console.log('PASS 34x34 drawConditionIconScaled, stale ring weather suppression & below-horizon ring dimming');

const ringSunGlyph = method('ringSunGlyph');
for (const [code, expected] of [
    [null, 'c'], [-1, 'c'], [999, 'c'],
    [0, 'c'], [23, 'c'], [40, 'c'],
    [1, 'p'], [22, 'p'], [52, 'p'],
    [2, 'C'], [20, 'C'],
    [3, 'r'], [11, 'r'], [49, 'r'],
    [6, 't'], [28, 't'], [4, 's'], [8, 'f'], [5, 'w']
]) {
    const g = String(ringSunGlyph(code));
    assert.equal(g, expected);
    assert(g !== 'n' && g !== 'q', 'Ring sun marker must never become a moon glyph');
}
console.log('PASS Sky Ring solar condition marker: weather conditions mapped without duplicating the Moon');

// Top Celestial Crown (Wheel of the Year ##d | UV # | FULL/NEW ##d) + 3-field bottom weather + conditional Recovery pill!
let mLocApprox = false, mWxAgeMin = 0, mUv = 3, mTempC = 15.6, mHum = 42, mDewC = 2.8, mStatuteTemp = true, mRecoveryHours = 0;
let mAstro = { sabbatIdx: 6, sabbatDays: 22, waxing: true, syzygyDays: 4, south: false };
const tempStr = method('tempStr'), drawThermometerIcon = method('drawThermometerIcon');
const sabbatAccent = method('sabbatAccent'), drawTopUv = method('drawTopUv'), drawTopCrown = method('drawTopCrown'), drawEnv = method('drawEnv');

const glyphCall = (cs, ch) => cs.find(c => c.kind === 'glyph' && c.glyph === ch);
const textCall = (cs, value) => cs.find(c => c.kind === 'text' && c.value === value);

calls = [];
drawTopCrown(dcMock, 227, 227);
assert.equal(textCall(calls, 'YULE').color, Pal.SEASON_ICE);
assert.equal(textCall(calls, '22d').color, Pal.lerp(Pal.SEASON_ICE, Pal.INK, 0.70));
assert.equal(textCall(calls, 'UV').color, ChartColors.YELLOW);
assert.equal(textCall(calls, '3').color, Pal.lerp(ChartColors.YELLOW, Pal.INK, 0.65));
assert.equal(textCall(calls, 'FULL').color, Pal.LUNAR_LABEL);
assert.equal(textCall(calls, '4d').color, Pal.MOON_LIT);

// Post-Yule rollover -> IMBOLC, plus longest 7-letter SAMHAIN / BELTANE clamping inside left crown bay!
mAstro = { sabbatIdx: 7, sabbatDays: 44, waxing: false, syzygyDays: 14, south: false };
calls = [];
drawTopCrown(dcMock, 227, 227);
assert.equal(textCall(calls, 'IMBOLC').color, Pal.SEASON_IMBOLC);
assert(textCall(calls, '44d'));
assert.equal(textCall(calls, 'NEW').color, Pal.LUNAR_LABEL);
assert(textCall(calls, '14d'));

// 7-letter BELTANE / SAMHAIN must never cross the left divider (227 - 30 - 6 = 191) or inner ring (91)!
for (const [idx, south, expLbl, expCol] of [
    [1, false, 'BELTANE', Pal.SEASON_BELTANE],
    [5, false, 'SAMHAIN', Pal.CORAL],
    [0, false, 'OSTARA',  Pal.MINT],
    [3, false, 'LAMMAS',  Pal.SEASON_LAMMAS],
    [5, true,  'BELTANE', Pal.SEASON_BELTANE]
]) {
    mAstro = { sabbatIdx: idx, sabbatDays: 45, waxing: true, syzygyDays: 9, south };
    calls = [];
    drawTopCrown(dcMock, 227, 227);
    const lblC = textCall(calls, expLbl);
    const valC = textCall(calls, '45d');
    assert(lblC && valC, `Expected ${expLbl} 45d`);
    assert.equal(lblC.color, expCol);
    assert(lblC.x >= 91, `${expLbl} left edge ${lblC.x} clipped inner ring`);
    assert(valC.x + tw(dcMock, '45d', valC.font) <= 191, `${expLbl} 45d crossed left crown divider`);
}

// Unlocated state suppresses UV index to honest UV -- and uses neutral gold accent
mLocApprox = true;
mAstro = { sabbatIdx: 0, sabbatDays: 44, waxing: false, syzygyDays: 14, south: true };
calls = [];
drawTopCrown(dcMock, 227, 227);
assert(textCall(calls, '--'), 'Unlocated state must suppress UV to --');
assert.equal(textCall(calls, 'OSTARA').color, Pal.GOLD);
mLocApprox = false;

// Verify brighter Moon palette both above and below horizon!
assert(Pal.MOON_LIT === 0xFAFCFF && Pal.MOON_LIT_DOWN === 0xCDD6F2, 'Moon palette must use brightened pearl/silver tones');
console.log('PASS Top Celestial Crown (8-spoke Wheel of the Year ##d | UV # | FULL/NEW ##d) and brightened Moon palette');

function env(rec = 0) {
    mRecoveryHours = rec;
    calls = [];
    drawEnv(dcMock, 227, 227);
    return calls.slice();
}

let cs = env(0);
// Classic 2-layer white+red thermometer + pale-red temperature digits!
assert.equal(glyphCall(cs, 'P').color, Pal.WHITE_GLASS);
assert.equal(glyphCall(cs, 'm').color, Pal.TEMP);
assert.equal(textCall(cs, '60°').color, Pal.lerp(Pal.TEMP, Pal.INK, 0.65));
// Blue RH & Purple Dew Point
assert.equal(glyphCall(cs, 'D').color, ChartColors.WEATHER_HUMIDITY);
assert.equal(textCall(cs, '42%').color, Pal.lerp(ChartColors.WEATHER_HUMIDITY, Pal.INK, 0.65));
assert.equal(glyphCall(cs, 'd').color, Pal.DEW);
assert.equal(textCall(cs, '37°').color, Pal.lerp(Pal.DEW, Pal.INK, 0.65));
assert(!cs.some(c => c.kind === 'pill' || c.glyph === 'R' || c.value === 'REC'),
    'Zero recovery must leave the bottom pocket completely empty');

// Active recovery (>0h) renders the coral notification pill in the bottom pocket!
cs = env(14);
assert(cs.some(c => c.kind === 'pill'), 'Positive recovery draws bottom-pocket pill');
assert.equal(glyphCall(cs, 'R').color, Pal.CORAL);
assert(textCall(cs, '14h') && textCall(cs, 'REC'));

// Stale weather softens all three readings while retaining vivid icon colors.
mWxAgeMin = 121;
cs = env(0);
assert.equal(textCall(cs, '60°').color, Pal.DIM);
assert.equal(textCall(cs, '42%').color, Pal.DIM);
assert.equal(textCall(cs, '37°').color, Pal.DIM);
assert.equal(glyphCall(cs, 'P').color, Pal.WHITE_GLASS);
assert.equal(glyphCall(cs, 'm').color, Pal.TEMP);
console.log('PASS 2-layer White+Red Thermometer, pale-red Temp, Blue RH, Purple DP, and bottom Recovery pill');
