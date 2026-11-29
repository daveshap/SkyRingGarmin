#!/usr/bin/env node
// Focused host regression checks for actual Monkey C weather & Sky Ring condition source.
// Strings are distinct objects, including source literals, so identity == does
// not silently pass as JavaScript primitive-string content equality.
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
const view = source('SkyRingView');
function method(name) {
    const prefix = 'function ' + name + '(';
    const start = view.indexOf(prefix);
    assert(start >= 0, 'Missing method: ' + name);
    const code = view.slice(start, view.indexOf('{', start) + 1) + block(view, prefix) + '}';
    return eval('(' + translate(code) + ')');
}

const colors = { c:'SUN',p:'SUN',t:'SUN',n:'MOON',q:'MOON',C:'CLOUD',f:'FOG',r:'RAIN',s:'SNOW',w:'WIND' };
for (const [ch, color] of Object.entries(colors)) {
    assert.equal(ChartColors.condition(mcString(ch)), ChartColors['WEATHER_' + color], ch);
}
for (const ch of ['?', 'future']) assert.equal(ChartColors.condition(mcString(ch)), Pal.DIMMER);
assert.equal(ChartColors.condition(mcString('p')), 0xFFF000);

// Prove that this harness detects the exact former identity-comparison bug.
const mutantBody = block(source('ChartColors'), 'function condition(')
    .replace(/glyph\.equals\(("[^"]+")\)/g, '(glyph == $1)')
    .replace(/\bWEATHER_(\w+)\b/g, 'ChartColors.WEATHER_$1');
const mutant = eval('(function(glyph){' + translate(mutantBody) + '})');
assert.equal(mutant(mcString('p')), Pal.DIMMER);
assert.notEqual(mutant(mcString('p')), ChartColors.WEATHER_SUN);
console.log('PASS weather color routing: distinct strings for all glyphs; former == implementation fails');

for (const [level, expected] of [[0,'GREEN'],[2,'GREEN'],[3,'YELLOW'],[5,'YELLOW'],
    [6,'ORANGE'],[7,'ORANGE'],[8,'RED'],[10,'RED'],[11,'PURPLE'],[15,'PURPLE']]) {
    assert.equal(ChartColors.uvIndex(level), ChartColors[expected]);
}
for (const value of [null,-1,2.5,mcString('2')]) assert.equal(ChartColors.uvIndex(value), Pal.DIMMER);

const fI22 = 'icons28', fN32 = 'numbers32', fN28 = 'numbers28', fL20 = 'labels20';
const aN32 = 30, aN28 = 26, aL20 = 19;
let calls = [];
function glyph(dc,x,y,font,ch,color) { calls.push({kind:'glyph',x,y,glyph:String(ch),color}); }
function text(dc,x,base,font,asc,color,value) { calls.push({kind:'text',x,base,font,value:String(value),color}); }
function tw(dc,value,font) {
    return String(value).length * (font === fN32 ? 12 : (font === fN28 ? 10 : 8));
}
const drawConditionIconScaled = method('drawConditionIconScaled');
const drawConditionIcon = method('drawConditionIcon');
for (const [ch, color] of Object.entries(colors)) {
    calls = [];
    drawConditionIcon({}, 0, 0, mcString(ch));
    const overlay = ['p','q'].includes(ch) ? 'g' : ['r','s','t'].includes(ch) ? 'k' : null;
    assert.deepEqual(calls.map(c => [c.glyph, c.color]), [[ch, ChartColors['WEATHER_' + color]],
        ...(overlay ? [[overlay, ChartColors.WEATHER_CLOUD]] : [])]);

    // Below-horizon scaling on the outer Sky Ring dims both primary and cloud layers.
    calls = [];
    drawConditionIconScaled({}, 0, 0, mcString(ch), 0.55);
    assert.equal(calls[0].color, Pal.scale(ChartColors['WEATHER_' + color], 0.55));
    if (overlay) {
        assert.equal(calls[1].color, Pal.scale(ChartColors.WEATHER_CLOUD, 0.55));
    }
}
console.log('PASS drawConditionIcon & below-horizon ring dimming: yellow sun + silver cloud; vivid precipitation');

// Sky Ring weather-aware Sun marker: never duplicates a moon ("n"/"q") on the solar track.
const ringSunGlyph = method('ringSunGlyph');
for (const [code, expected] of [
    [null, 'c'], [-1, 'c'], [999, 'c'],
    [0, 'c'], [23, 'c'], [40, 'c'],
    [1, 'p'], [22, 'p'], [52, 'p'],
    [2, 'C'], [20, 'C'],
    [3, 'r'], [11, 'r'], [14, 'r'], [25, 'r'], [49, 'r'],
    [6, 't'], [12, 't'], [28, 't'],
    [4, 's'], [18, 's'], [51, 's'],
    [8, 'f'], [38, 'f'],
    [5, 'w'], [41, 'w']
]) {
    const g = String(ringSunGlyph(code));
    assert.equal(g, expected, 'Condition code ' + code);
    assert(g !== 'n' && g !== 'q', 'Ring sun marker must never become a moon glyph');
}
console.log('PASS Sky Ring solar condition marker: weather conditions mapped without duplicating the Moon');

// Static 4-field bottom weather row: Temp | RH | Dew Point | UV (no rotation or timers!)
let mWxAgeMin = 0, mUv = 5, mTempC = 22, mHum = 56, mDewC = 13, mStatuteTemp = true;
const tempStr = method('tempStr'), drawEnv = method('drawEnv');
function env() {
    calls = [];
    drawEnv({}, 227, 227);
    return calls.slice();
}
const glyphCall = (cs, ch) => cs.find(c => c.kind === 'glyph' && c.glyph === ch);
const textCall = (cs, value) => cs.find(c => c.kind === 'text' && c.value === value);

let cs = env();
assert(textCall(cs, '72°'), 'Temperature shown');
assert.equal(textCall(cs, '72°').color, Pal.INK);
assert.equal(glyphCall(cs, 'D').color, ChartColors.WEATHER_HUMIDITY);
assert.equal(textCall(cs, '56%').color, Pal.lerp(ChartColors.WEATHER_HUMIDITY, Pal.INK, 0.65));
assert.equal(glyphCall(cs, 'd').color, Pal.DEW);
assert.equal(textCall(cs, '55°').color, Pal.lerp(Pal.DEW, Pal.INK, 0.65));
assert.equal(textCall(cs, 'UV').color, ChartColors.YELLOW);
assert.equal(textCall(cs, '5').color, Pal.lerp(ChartColors.YELLOW, Pal.INK, 0.65));
assert(textCall(cs, '72°').x < glyphCall(cs, 'D').x);
assert(glyphCall(cs, 'D').x < glyphCall(cs, 'd').x);
assert(glyphCall(cs, 'd').x < textCall(cs, 'UV').x);

// Stale weather softens reading values while keeping fixed vivid icon colors.
mWxAgeMin = 121;
cs = env();
assert.equal(textCall(cs, '72°').color, Pal.DIM);
assert.equal(textCall(cs, '56%').color, Pal.DIM);
assert.equal(textCall(cs, '55°').color, Pal.DIM);
assert.equal(textCall(cs, '5').color, Pal.DIM);
assert.equal(glyphCall(cs, 'D').color, ChartColors.WEATHER_HUMIDITY);
assert.equal(glyphCall(cs, 'd').color, Pal.DEW);

// Zero and negative Celsius dew point remain valid; missing fields show '--' placeholders.
mWxAgeMin = 0;
mDewC = 0;
assert(textCall(env(), '32°'), 'Zero Celsius dew point is valid');
mStatuteTemp = false;
mDewC = -6;
assert(textCall(env(), '-6°'), 'Negative Celsius dew point is valid');

mTempC = null; mHum = null; mDewC = null; mUv = null;
cs = env();
assert.equal(cs.filter(c => c.kind === 'text' && c.value === '--').length, 4,
    'All four weather slots retain placeholders when unavailable');

// Extreme wide values tighten spacing/font rather than dropping any of the 4 fields.
mStatuteTemp = true;
mTempC = -40; mHum = 100; mDewC = -40; mUv = 12;
cs = env();
assert.equal(cs.filter(c => c.kind === 'text' && c.value === '-40°').length, 2);
assert(textCall(cs, '100%'));
assert(textCall(cs, '12'));
console.log('PASS static 4-field weather row: Temp, RH, Dew Point, and UV rendered simultaneously with zero timers');
