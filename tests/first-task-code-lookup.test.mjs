import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';
const source = readFileSync(new URL('../js/app.js', import.meta.url), 'utf8');
const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
const fn = name => source.match(new RegExp(`^function ${name}\\([^]*?^}`, 'm'))[0];

test('first-use code lookup reaches a focused input without claiming a task was completed or started', () => {
  const calls = [];
  const context = { trackSplashLensEvent:(...args)=>calls.push(args),
    trackFirstActionStarted:()=>calls.push(['first_action_started']), getSplashLensRole:()=> 'tech',
    focusErrorSearch:()=>calls.push(['focused_code_input']) };
  vm.runInNewContext(fn('openFirstStart'), context);
  context.openFirstStart('code');
  assert.deepEqual(calls.map(c=>c[0]), ['first_open_start_selected', 'focused_code_input']);
  const starts = html.slice(html.indexOf('id="first-open-starts"'), html.indexOf('id="stop-flow-mount"'));
  assert.match(starts, /openFirstStart\('code'\)/);
  assert.ok(starts.indexOf("openFirstStart('code')") < starts.indexOf("openFirstStart('partsnap')"));
});

test('opening a calculator does not consume first-action attribution before any input', () => {
  const events = [];
  const context = { trackSplashLensEvent:name=>events.push(name),
    trackFirstActionStarted:()=>events.push('first_action_started'), getSplashLensRole:()=> 'tech',
    showTab:()=>{}, document:{getElementById:()=>null}, onParamChange:()=>{} };
  vm.runInNewContext(fn('openFirstStart'), context);
  context.openFirstStart('chlorine');
  assert.deepEqual(events, ['first_open_start_selected']);
});

test('a homepage challenge routes to work without claiming an action before input', () => {
  const calls=[];
  const context={cleanAttributionValue:value=>value,setFieldChallengeContext:()=>({}),
    trackSplashLensEvent:name=>calls.push(name),trackFirstActionStarted:()=>calls.push('first_action_started'),
    getSplashLensRole:()=> 'tech',enterSplashLensApp:()=>{},setTimeout:()=>{}};
  vm.runInNewContext(fn('startFieldChallenge'),context);
  context.startFieldChallenge('code');
  assert.deepEqual(calls,['field_challenge_started','field_challenge_routed']);
});
