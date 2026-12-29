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
    autoTransferPlaying: false, pageSlide: { clear() {} }, continuousZoom: { scale: 1.75 },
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

const overlay = readFileSync(new URL('../entry/src/main/ets/components/reader/overlays/ReaderOverlays.ets', import.meta.url), 'utf8')
  .replaceAll('\r\n', '\n');
const track = overlay.slice(overlay.indexOf('struct ReaderSliderTrack'), overlay.indexOf('struct ReaderSliderBar'));
function trackModel(timers) {
  const methods = ['fraction', 'thumbOffset', 'clearTipTimer', 'handleChange', 'aboutToDisappear'].map(name => {
    const start = track.search(new RegExp('^  (?:private )?' + name + '\\(', 'm'));
    assert.ok(start >= 0);
    return track.slice(start, track.indexOf('\n  }', start) + 4)
      .replace('private ', '').replace(/: (number|void|SliderChangeMode)\b/g, '');
  });
  const model = Function('SliderChangeMode', 'setTimeout', 'clearTimeout', 'return {' + methods.join(',') + '}')(
    SliderChangeMode, fn => { timers.set(1, fn); return 1; }, id => timers.delete(id));
  return Object.assign(model, { travel: 200, totalPages: 101, tipTimer: -1, tipVisible: false,
    onSliderChange(value) { this.sliderLiveIndex = value; } });
}

test('visible native slider handles touch and the animated page label follows both reading directions', () => {
  const model = trackModel(new Map());
  for (const reversed of [false, true]) {
    model.reversed = reversed;
    for (const index of [0, 1, 50, 99, 100]) {
      model.sliderLiveIndex = index;
      assert.equal(109 + model.thumbOffset(), reversed ? 209 - index * 2 : 9 + index * 2);
    }
  }
  assert.equal(track.match(/\bSlider\(/g)?.length, 1);
  const slider = track.slice(track.indexOf('Slider({'), track.indexOf('Text(('));
  assert.match(slider, /style: SliderStyle.OutSet/);
  assert.match(slider, /\.systemMaterial\(uiSegmentMaterial\(\)\)/);
  assert.match(slider, /\.onChange\(/);
  assert.doesNotMatch(slider, /\.opacity\(|\.hitTestBehavior\(|\.blockStyle\(|\.blockSize\(/);
  assert.match(track, /Text\(\(this.sliderLiveIndex \+ 1\)[\s\S]*\.translate\(\{ x: this.thumbOffset\(\) \}\)\s*\.animation[\s\S]*\.hitTestBehavior\(HitTestMode.None\)/);
  assert.doesNotMatch(track, /\.showTips\(|\.clip\(true\)/);
  assert.match(track, /reverse:\s*this\.reversed/);
  assert.match(source, /reversed:\s*this\.swiperReversed/);
});

test('page tip survives final animation and a new drag cancels its pending dismissal', () => {
  const timers = new Map(), model = trackModel(timers);
  model.handleChange(20, SliderChangeMode.Click);
  assert.equal(model.tipVisible, true);
  assert.equal(timers.size, 1);
  model.handleChange(35, SliderChangeMode.Moving);
  assert.equal(timers.size, 0);
  model.handleChange(40, SliderChangeMode.End);
  assert.equal(model.tipVisible, true);
  timers.get(1)();
  assert.equal(model.tipVisible, false);
  model.handleChange(10, SliderChangeMode.Click);
  model.aboutToDisappear();
  assert.equal(timers.size, 0);
});

test('volume paging only responds to native downs, including double taps and missing releases', () => {
  const support = readFileSync(new URL('../entry/src/main/ets/components/ReaderSceneSupport.ets', import.meta.url), 'utf8')
    .replaceAll('\r\n', '\n');
  const start = support.indexOf('export class ReaderVolumeKeyHandler');
  const end = support.indexOf('\nexport function mediaAssetTitle', start);
  assert.ok(start >= 0 && end > start);
  const code = support.slice(start, end)
    .replace(/\bexport |\bprivate /g, '')
    .replace(/:\s*\([^)]*\)\s*=>\s*void/g, '')
    .replace(/: (?:number|boolean|void)\b/g, '');
  const noTimer = () => assert.fail('volume keys must not schedule synthetic page turns');
  const Handler = Function('setInterval', 'setTimeout', code + '\nreturn ReaderVolumeKeyHandler;')(noTimer, noTimer);
  const handler = new Handler();
  const steps = [];
  const send = (code, action, at, release = true) =>
    handler.handleEvent(code, action, release, (k, smooth) => steps.push([k, smooth]), at);
  send(17, 1, 1000);
  send(17, 2, 1100);
  send(17, 1, 1200); // missing second release
  assert.deepEqual(steps, [[17, true], [17, true]]);
  send(17, 1, 1700);
  send(17, 1, 1749);
  send(17, 0, 1750);
  send(17, 1, 1900);
  send(16, 1, 2000);
  send(17, 2, 2010);
  send(16, 1, 2050);
  assert.deepEqual(steps.slice(2), [[17, false], [17, false], [17, true], [16, true], [16, false]]);
  handler.reset();
  send(16, 1, 2100, false);
  send(16, 1, 2150, false);
  send(16, 1, 3200, false);
  assert.deepEqual(steps.slice(-3), [[16, true], [16, false], [16, true]]);
  assert.match(source, /isRepeat:\s*true/);
  assert.match(source, /!this\.readerControlOverlayVisible\(\)/);
  assert.match(source, /this\.readerWindowFocused/);
  assert.match(source, /win\.on\('windowEvent'/);
});
