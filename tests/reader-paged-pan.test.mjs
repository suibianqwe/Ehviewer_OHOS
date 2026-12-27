import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const source = readFileSync(new URL(
  '../entry/src/main/ets/components/reader/core/ReaderCore.ets', import.meta.url), 'utf8').replaceAll('\r\n', '\n');
const modelCode = source.slice(source.indexOf('@Observed\nexport class ReaderPreviewModel'))
  .replace(/^@Observed\n/, '')
  .replace(/\b(?:export|private) /g, '')
  .replace(/: (?:number|boolean|void|\[number, number\])(?=[\s,)=;{])/g, '');
const PreviewModel = Function(
  'READER_BASE_SCALE', 'READER_MIN_SCALE', 'READER_MAX_SCALE', 'READER_DOUBLE_TAP_SCALE',
  'READER_PAN_OVERFLOW_TOLERANCE', 'READER_PAGE_FLICK_SPEED',
  modelCode + '\nreturn ReaderPreviewModel;')(1, 0.25, 4, 2.25, 2, 600);

function viewport(scale = 1) {
  const model = new PreviewModel();
  model.setComponentSize(1000, 600);
  model.setImageSize(600, 600);
  model.setScale(scale);
  return model;
}

test('fitted images lock vertical offset during drag and center again when released', () => {
  const model = viewport();
  model.panStart();
  model.panUpdate(140, -120);
  assert.equal(model.currentOffsetX, 140);
  assert.equal(model.currentOffsetY, 0);
  assert.equal(model.pageTurnDirection(140, -120, 0), 1);
  assert.equal(model.pageTurnDirection(140, -140, 0), 0);
  model.panEnd(false);
  assert.equal(model.currentOffsetX, 0);
  assert.equal(Math.abs(model.currentOffsetY), 0);
});

test('small zoom allows unclamped vertical and horizontal drag past edges for detail browsing and flick turns', () => {
  const model = viewport(1.1);
  model.panStart();
  model.panUpdate(90, -120);
  assert.equal(model.currentOffsetX, 90);
  assert.equal(model.currentOffsetY, -120);
  assert.equal(model.pageTurnDirection(90, -120, 650), 1);
  model.panEnd(false);
  assert.equal(model.currentOffsetX, 0);
  assert.equal(model.currentOffsetY, -30);
});

test('wide landscape images zoomed horizontally still lock vertical offset while panning horizontally', () => {
  const model = new PreviewModel();
  model.setComponentSize(1000, 600);
  model.setImageSize(1000, 400);
  model.setScale(1.2);
  model.panStart();
  model.panUpdate(160, -90);
  assert.equal(model.currentOffsetX, 160);
  assert.equal(model.currentOffsetY, 0);
  model.panEnd(false);
  assert.equal(model.currentOffsetX, 100);
  assert.equal(model.currentOffsetY, 0);
});

test('vertical dragging follows actual height and clears stale offsets after resizing', () => {
  const model = viewport();
  model.setImageSize(600, 800);
  model.panStart();
  model.panUpdate(0, -75);
  model.panEnd(false);
  assert.equal(model.currentOffsetY, -75);
  model.panStart();
  model.setComponentSize(1000, 800);
  model.panUpdate(55, -30);
  assert.equal(model.currentOffsetY, 0);
  assert.equal(model.currentOffsetX, 55);
  model.panEnd(true);
  assert.equal(Math.abs(model.currentOffsetY), 0);
});

test('slow drags keep a valid zoomed position and count only edge overshoot for turning', () => {
  const model = viewport(2);
  model.panStart();
  model.panUpdate(90, -150);
  assert.equal(model.pageTurnDirection(90, -150, 400), 0);
  model.panEnd(false);
  assert.equal(model.currentOffsetX, 90);
  assert.equal(model.currentOffsetY, -150);

  model.panStart();
  model.panUpdate(80, 5);
  assert.equal(model.currentOffsetX, 170);
  assert.equal(model.pageTurnDirection(80, 5, 0), 0);
  model.panEnd(false);
  assert.equal(model.currentOffsetX, 100);
  assert.equal(model.currentOffsetY, -145);

  model.panStart();
  assert.equal(model.pageTurnDirection(-220, 0, 0), 0);
  assert.equal(model.pageTurnDirection(-320, 0, 0), -1);
  assert.equal(model.pageTurnDirection(-5, 0, 0), 0);
});

test('release speed turns the page without a minimum displacement or reaching the image edge', () => {
  for (const scale of [1, 2]) {
    const model = viewport(scale);
    model.panStart();
    assert.equal(model.pageTurnDirection(5, -60, 599), 0);
    assert.equal(model.pageTurnDirection(5, -60, 600), 1);
    assert.equal(model.pageTurnDirection(5, -60, -600), -1);
    assert.equal(model.pageTurnDirection(0, -240, 0), 0);
  }
});

test('cancelled drags restore their starting position, and a pinch cancels pending paging', () => {
  const model = viewport(2);
  model.panStart();
  model.panUpdate(80, -50);
  model.panEnd(false);

  model.panStart();
  model.panUpdate(250, 10);
  model.panEnd(true);
  assert.equal(model.currentOffsetX, 80);
  assert.equal(model.currentOffsetY, -50);
  assert.equal(model.pageTurnDirection(250, 10, 700), 0);

  model.panStart();
  model.panUpdate(250, 10);
  model.pinchStart(500, 300);
  model.panStart();
  model.panUpdate(500, 0);
  assert.equal(model.currentOffsetX, 330);
  model.pinchEnd();
  assert.equal(model.currentOffsetX, 100);
  assert.equal(model.pageTurnDirection(250, 10, 700), 0);
});

test('a release animates the Swiper before committing the bound page index', () => {
  const scene = readFileSync(new URL('../entry/src/main/ets/components/ReaderScenes.ets', import.meta.url), 'utf8')
    .replaceAll('\r\n', '\n');
  const method = scene.match(/  private (animatePageSwipe\(direction: number\): void \{[\s\S]*?\n  \})/)[1]
    .replace(': number', '').replace(': void', '');
  const handler = Function('return ({' + method + '}).animatePageSwipe;')();
  const calls = [];
  const context = {
    currentIndex: 4,
    readerWindowActive: true,
    swiperAnimating: false,
    swiperSourceSyncTarget: -1,
    readerControlOverlayVisible: () => false,
    // Double-page groups can have non-consecutive physical page numbers.
    visualIndexForPageIndex: index => [0, 2, 4].indexOf(index),
    readerPageIndexesSource: { totalCount: () => 3 },
    swiperController: {
      showNext: () => calls.push('next'),
      showPrevious: () => calls.push('previous')
    }
  };
  handler.call(context, -1);
  assert.deepEqual(calls, []);
  handler.call(context, 1);
  assert.deepEqual(calls, ['previous']);
  assert.equal(context.currentIndex, 4);
  context.currentIndex = 2;
  handler.call(context, -1);
  assert.deepEqual(calls, ['previous', 'next']);
  context.swiperAnimating = true;
  handler.call(context, -1);
  assert.deepEqual(calls, ['previous', 'next']);
  assert.equal(context.currentIndex, 2);
});
