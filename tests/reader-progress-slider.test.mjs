import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const source = readFileSync(new URL('../entry/src/main/ets/components/ReaderScenes.ets', import.meta.url), 'utf8')
  .replaceAll('\r\n', '\n');
const SliderChangeMode = { Begin: 0, Moving: 1, End: 2, Click: 3 };
function method(name) {
  const start = source.indexOf('  private ' + name + '(');
  const end = source.indexOf('\n  }', start);
  assert.ok(start >= 0 && end > start);
  const body = source.slice(start, end + 4).replace('private ', '')
    .replace(/: (?:number|boolean|void|SliderChangeMode)\b/g, '');
  return Function('SliderChangeMode', 'return ({' + body + '})')(SliderChangeMode)[name];
}
const jumpTo = method('jumpTo');
function reader(vertical = false, paired = false) {
  const events = [];
  const state = {
    events, totalPages: 100, currentIndex: 0, sliderLiveIndex: 0, sliderDragging: false,
    autoTransferPlaying: false, continuousZoom: { scale: 1.75 },
    clampReaderPageIndex: value => Math.max(0, Math.min(99, Math.round(value))),
    pageGroupAnchorForPageIndex: index => paired ? index - index % 2 : index,
    resetPairedViewport() {}, resetActiveImageSize() {}, isFixedScaleMode: () => false,
    syncPairedViewport() {}, isContinuousVerticalMode: () => vertical,
    visualIndexForPageIndex: index => index,
    swiperController: { changeIndex: (index, smooth) => events.push(['swiper', index, smooth]) },
    scheduleContinuousPageSync: (index, smooth) => events.push(['scroll', index, smooth]),
    onJump(index) { events.push(['load', index]); },
    clearSliderTimer() {}, stopAutoTransferPlayback() { this.autoTransferPlaying = false; },
    scheduleSliderHide() { events.push(['hide']); },
    jumpTo,
  };
  return state;
}

test('moving updates displayed pages before release and release does not reload the same page', () => {
  const state = reader();
  const change = method('onProgressSliderChange');
  state.autoTransferPlaying = true;
  change.call(state, 0, SliderChangeMode.Begin);
  change.call(state, 20, SliderChangeMode.Moving);
  assert.equal(state.currentIndex, 20);
  assert.equal(state.sliderDragging, true);
  assert.equal(state.autoTransferPlaying, false);
  change.call(state, 45, SliderChangeMode.Moving);
  change.call(state, 45, SliderChangeMode.End);
  assert.deepEqual(state.events, [['swiper', 20, false], ['load', 20],
    ['swiper', 45, false], ['load', 45], ['hide']]);
  assert.equal(state.sliderDragging, false);
});

test('dual-page dragging keeps the thumb at the requested page and loads each spread once', () => {
  const state = reader(false, true), change = method('onProgressSliderChange');
  change.call(state, 20, SliderChangeMode.Moving);
  change.call(state, 21, SliderChangeMode.Moving);
  assert.equal(state.currentIndex, 20);
  assert.equal(state.sliderLiveIndex, 21);
  assert.deepEqual(state.events, [['swiper', 20, false], ['load', 20]]);
  change.call(state, 21, SliderChangeMode.End);
  assert.equal(state.sliderLiveIndex, 20);
});

test('continuous reading follows moving directly and ordinary page changes retain animation', () => {
  const state = reader(true), change = method('onProgressSliderChange');
  change.call(state, 30, SliderChangeMode.Moving);
  assert.deepEqual(state.events, [['scroll', 30, false], ['load', 30]]);
  state.sliderDragging = false;
  state.jumpTo(31);
  assert.equal(state.zoomPercent, 175);
  assert.deepEqual(state.events.slice(-2), [['scroll', 31, true], ['load', 31]]);
});

test('progress slider direction and drag bubble align with right-to-left reading mode', () => {
  const support = readFileSync(new URL('../entry/src/main/ets/components/ReaderSceneSupport.ets', import.meta.url), 'utf8')
    .replaceAll('\r\n', '\n');
  const overlays = readFileSync(new URL('../entry/src/main/ets/components/reader/overlays/ReaderOverlays.ets', import.meta.url), 'utf8')
    .replaceAll('\r\n', '\n');
  const fnStart = support.indexOf('export function readerSliderBubbleX(');
  const fnEnd = support.indexOf('\n}', fnStart);
  assert.ok(fnStart >= 0 && fnEnd > fnStart);
  const bubbleFn = Function(support.slice(fnStart, fnEnd + 2)
    .replace('export ', '')
    .replace(/: (?:number|boolean)\b/g, '') + '\nreturn readerSliderBubbleX;')();

  assert.equal(bubbleFn(216, 0, 100, false), 8);
  assert.equal(bubbleFn(216, 99, 100, false), 208);
  assert.equal(bubbleFn(216, 0, 100, true), 208);
  assert.equal(bubbleFn(216, 99, 100, true), 8);
  assert.equal(bubbleFn(216, 0, 1, true), 208);
  assert.match(overlays, /reverse:\s*this\.reversed/);
  assert.match(source, /reversed:\s*this\.swiperReversed/);
});

test('volume key repeater intercepts repeats and matches Android continuous paging cadence', () => {
  const support = readFileSync(new URL('../entry/src/main/ets/components/ReaderSceneSupport.ets', import.meta.url), 'utf8')
    .replaceAll('\r\n', '\n');
  const start = support.indexOf('export const READER_VOLUME_REPEAT_DELAY');
  const end = support.indexOf('\nexport function mediaAssetTitle', start);
  assert.ok(start >= 0 && end > start);
  const code = support.slice(start, end)
    .replace(/\bexport |\bprivate /g, '')
    .replace(/:\s*\([^)]*\)\s*=>\s*void/g, '')
    .replace(/ as number/g, '')
    .replace(/: (?:number|boolean|void)\b(?:\[\])?/g, '');
  const timeouts = [];
  const intervals = [];
  let nextTimerId = 1;
  const { ReaderVolumeKeyRepeater, READER_VOLUME_REPEAT_DELAY, READER_VOLUME_REPEAT_INTERVAL } = Function(
    'setTimeout', 'clearTimeout', 'setInterval', 'clearInterval',
    code + '\nreturn { ReaderVolumeKeyRepeater, READER_VOLUME_REPEAT_DELAY, READER_VOLUME_REPEAT_INTERVAL };'
  )(
    (fn, ms) => { const id = nextTimerId++; timeouts.push({ id, fn, ms, cleared: false }); return id; },
    id => { const item = timeouts.find(t => t.id === id); if (item) item.cleared = true; },
    (fn, ms) => { const id = nextTimerId++; intervals.push({ id, fn, ms, cleared: false }); return id; },
    id => { const item = intervals.find(t => t.id === id); if (item) item.cleared = true; }
  );

  assert.equal(READER_VOLUME_REPEAT_DELAY, 400);
  assert.equal(READER_VOLUME_REPEAT_INTERVAL, 50);
  assert.match(source, /isRepeat:\s*true/);

  const repeater = new ReaderVolumeKeyRepeater();
  const steps = [];
  // Native OS repeat cancels fallback timer and turns pages without animation at >=50ms cadence.
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 1000);
  assert.deepEqual(steps, [[17, true]]);
  assert.equal(timeouts.length, 1);
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 1450);
  assert.equal(timeouts[0].cleared, true);
  assert.deepEqual(steps, [[17, true], [17, false]]);
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 1480);
  assert.equal(steps.length, 2, 'jitter below 50ms is debounced');
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 1500);
  assert.deepEqual(steps, [[17, true], [17, false], [17, false]]);
  repeater.handleEvent(17, 2, true, (k, smooth) => steps.push([k, smooth]), 1520);

  // Fallback timer drives continuous paging when OS does not emit native repeat events, and stops on key release.
  steps.length = 0;
  repeater.handleEvent(16, 1, true, (k, smooth) => steps.push([k, smooth]), 2000);
  assert.deepEqual(steps, [[16, true]]);
  timeouts[timeouts.length - 1].fn();
  intervals[intervals.length - 1].fn();
  assert.deepEqual(steps, [[16, true], [16, false], [16, false]]);
  repeater.handleEvent(16, 2, true, (k, smooth) => steps.push([k, smooth]), 2500);
  assert.equal(intervals[intervals.length - 1].cleared, true);

  const intervalCount = intervals.length;
  repeater.handleEvent(16, 1, true, (_, smooth) => {
    if (!smooth) repeater.stop();
  }, 2700);
  timeouts.at(-1).fn();
  assert.equal(intervals.length, intervalCount, 'stopping during a step must not restart repeat');

  // CANCEL stops active timers, interleaved key press switches cleanly, and API 20 works without release.
  steps.length = 0;
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 3000);
  const cancelTimer = timeouts[timeouts.length - 1];
  repeater.handleEvent(17, 0, true, (k, smooth) => steps.push([k, smooth]), 3100);
  assert.equal(cancelTimer.cleared, true);

  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 4000);
  const firstTimer = timeouts[timeouts.length - 1];
  repeater.handleEvent(16, 1, true, (k, smooth) => steps.push([k, smooth]), 4100);
  assert.equal(firstTimer.cleared, true);
  assert.deepEqual(steps.slice(-2), [[17, true], [16, true]]);
  repeater.stop();

  steps.length = 0;
  repeater.handleEvent(17, 1, false, (k, smooth) => steps.push([k, smooth]), 5000);
  repeater.handleEvent(17, 1, false, (k, smooth) => steps.push([k, smooth]), 5500);
  repeater.handleEvent(17, 1, false, (k, smooth) => steps.push([k, smooth]), 5550);
  repeater.handleEvent(17, 1, false, (k, smooth) => steps.push([k, smooth]), 6500);
  assert.deepEqual(steps, [[17, true], [17, false], [17, false], [17, true]]);

  // HarmonyOS MMI combo-key buffering can flush UP before DOWN with the same pressedTime on quick taps.
  // The trailing DOWN must step once without arming the fallback repeat timer.
  repeater.stop();
  steps.length = 0;
  const timersBeforeQuickTap = timeouts.length;
  repeater.handleEvent(17, 2, true, (k, smooth) => steps.push([k, smooth]), 7000, 453647980742);
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 7001, 453647980742);
  assert.deepEqual(steps, [[17, true]]);
  assert.equal(timeouts.length, timersBeforeQuickTap, 'out-of-order UP-before-DOWN must not arm fallback repeat');

  // A subsequent normal hold on the same key (new pressedTime) must still arm repeat and stop on UP.
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 7200, 453648200000);
  assert.equal(timeouts.length, timersBeforeQuickTap + 1);
  repeater.handleEvent(17, 2, true, (k, smooth) => steps.push([k, smooth]), 7400, 453648200000);
  assert.equal(timeouts[timeouts.length - 1].cleared, true);

  // An out-of-order quick tap on the opposite key stops any previously held key and steps once without repeat.
  steps.length = 0;
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 8000, 453650000000);
  const heldTimer = timeouts[timeouts.length - 1];
  const timersBeforeOppositeTap = timeouts.length;
  repeater.handleEvent(16, 2, true, (k, smooth) => steps.push([k, smooth]), 8100, 453659450345);
  repeater.handleEvent(16, 1, true, (k, smooth) => steps.push([k, smooth]), 8100, 453659450345);
  assert.equal(heldTimer.cleared, true);
  assert.deepEqual(steps, [[17, true], [16, true]]);
  assert.equal(timeouts.length, timersBeforeOppositeTap);

  // A stale OS repeat DOWN flushed after UP for the same long-press pressedTime must be ignored
  // (must neither step again nor arm a runaway fallback repeat timer).
  steps.length = 0;
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 9000, 453660000000);
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 9240, 453660000000);
  repeater.handleEvent(17, 2, true, (k, smooth) => steps.push([k, smooth]), 9480, 453660000000);
  const timersAfterLongRelease = timeouts.length;
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 9485, 453660000000);
  assert.deepEqual(steps, [[17, true], [17, false]]);
  assert.equal(timeouts.length, timersAfterLongRelease, 'stale DOWN after UP must not arm fallback repeat');

  // Cross-key out-of-order UP(A,T1)->UP(B,T2)->DOWN(A,T1)->DOWN(B,T2) must not clobber A or arm runaway repeat.
  repeater.stop();
  steps.length = 0;
  const timersBeforeCrossOut = timeouts.length;
  repeater.handleEvent(17, 2, true, (k, smooth) => steps.push([k, smooth]), 11000, 453670000001);
  repeater.handleEvent(16, 2, true, (k, smooth) => steps.push([k, smooth]), 11002, 453670000002);
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 11003, 453670000001);
  repeater.handleEvent(16, 1, true, (k, smooth) => steps.push([k, smooth]), 11004, 453670000002);
  assert.deepEqual(steps, [[17, true], [16, true]]);
  assert.equal(timeouts.length, timersBeforeCrossOut, 'cross-key out-of-order taps must not arm fallback repeat');

  // Same-key double out-of-order UP(A,T1)->UP(A,T2)->DOWN(A,T1)->DOWN(A,T2) must fire both short steps without repeat.
  steps.length = 0;
  repeater.handleEvent(17, 2, true, (k, smooth) => steps.push([k, smooth]), 12000, 453680000001);
  repeater.handleEvent(17, 2, true, (k, smooth) => steps.push([k, smooth]), 12005, 453680000002);
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 12006, 453680000001);
  repeater.handleEvent(17, 1, true, (k, smooth) => steps.push([k, smooth]), 12007, 453680000002);
  assert.deepEqual(steps, [[17, true], [17, true]]);
  assert.equal(timeouts.length, timersBeforeCrossOut, 'double out-of-order taps must not arm fallback repeat');

  assert.match(source, /!this\.readerControlOverlayVisible\(\)/);
  assert.match(source, /this\.readerWindowFocused/);
  assert.match(source, /win\.on\('windowEvent'/);
  assert.match(source, /event\.key\.pressedTime/);
});
