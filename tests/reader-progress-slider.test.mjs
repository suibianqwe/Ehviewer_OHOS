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
