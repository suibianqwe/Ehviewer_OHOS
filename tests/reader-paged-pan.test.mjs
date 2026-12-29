import { stripTypeScriptTypes } from 'node:module';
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
  assert.equal(model.pageTurnDirection(0.25, 0), 1);
  assert.equal(model.pageTurnDirection(0.24, 0), 0);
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
  assert.equal(model.pageTurnDirection(0.01, 650), 1);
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
  assert.equal(model.pageTurnDirection(0, 400), 0);
  model.panEnd(false);
  assert.equal(model.currentOffsetX, 90);
  assert.equal(model.currentOffsetY, -150);

  model.panStart();
  model.panUpdate(80, 5);
  assert.equal(model.currentOffsetX, 170);
  assert.equal(model.pageTurnDirection(0.07, 0), 0);
  model.panEnd(false);
  assert.equal(model.currentOffsetX, 100);
  assert.equal(model.currentOffsetY, -145);

  model.panStart();
  model.panUpdate(-220, 0);
  assert.equal(model.pageTurnDirection(0.02, 0), 0);
  model.panUpdate(-470, 0);
  assert.equal(model.pageTurnDirection(0.27, 0), -1);
});

test('a visible page turns on either a forward flick or sufficient exposure', () => {
  for (const d of [-1, 1]) {
    const model = viewport(2);
    model.panStart();
    model.panUpdate(100*d, 0);
    assert.equal(model.pageTurnDirection(0, 5000*d), 0);
    model.panUpdate(170*d, 0);
    assert.equal(model.pageTurnDirection(0, 5000*d), 0);
    assert.equal(model.pageTurnDirection(0.01, 600*d), d);
    assert.equal(model.pageTurnDirection(0.15, 300*d), 0);
    assert.equal(model.pageTurnDirection(0.15, 0), 0);
    assert.equal(model.pageTurnDirection(0.3, -300*d), d);
    assert.equal(model.pageTurnDirection(0.8, -600*d), d);
  }
});

test('coasting is bounded, cancelled gestures never coast and fitted images stay locked vertically', () => {
  const model = viewport(1);
  model.panStart();
  assert.equal(model.pageTurnDirection(0, 600), 0);
  model.panEnd(false, 0, 2000);
  assert.equal(model.currentOffsetY, 0);
  model.setScale(4);
  model.panStart();
  model.panEnd(false, -20000, 20000);
  assert.equal(model.currentOffsetX, -700);
  assert.equal(model.currentOffsetY, 510);
  model.panStart();
  model.panEnd(true, 2000, -2000);
  assert.equal(model.currentOffsetX, -700);
  assert.equal(model.currentOffsetY, 510);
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
  assert.equal(model.pageTurnDirection(0.6, 700), 0);

  model.panStart();
  model.panUpdate(250, 10);
  model.pinchStart(500, 300);
  model.panStart();
  model.panUpdate(500, 0);
  assert.equal(model.currentOffsetX, 330);
  model.pinchEnd();
  assert.equal(model.currentOffsetX, 100);
  assert.equal(model.pageTurnDirection(0.6, 700), 0);
});

const slideCode = readFileSync(new URL(
  '../entry/src/main/ets/components/reader/core/ReaderPageSlide.ets', import.meta.url), 'utf8')
  .replace(/^import .*;\r?$/gm, '').replace('@Observed', '').replace('export class', 'class');
const Slide = Function('FrameCallback', 'READER_PAN_SETTLE_DURATION', stripTypeScriptTypes(slideCode) +
  '\nreturn ReaderPageSlide;')(class {}, 180);

function transition(direction, scale = 1) {
  const pending = [], commits = [];
  const frame = ms => pending.shift().onFrame(ms * 1e6);
  const host = {
    active: () => true, index: () => 2, width: () => 1000,
    neighbor: d => d === direction ? 2 - d*2 : -1,
    commit: i => commits.push(i), isPaired: () => false,
    ui: () => ({ postFrameCallback: callback => pending.push(callback) })
  };
  const slide = new Slide(host);
  const model = viewport(scale), next = viewport();
  next.setImageSize(800, 600);
  slide.mount(2, model, true);
  slide.mount(host.neighbor(direction), next, true);
  model.panStart();
  return { slide, model, next, commits, pending, host, frame };
}

test('narrow pages keep their own margins throughout a single viewport-width slide', () => {
  for (const d of [-1, 1]) {
    const { slide, model, pending, commits, frame, host } = transition(d);
    const neighbor = host.neighbor(d);
    model.panUpdate(300*d, 0);
    slide.drag(model);
    assert.equal(slide.offsetFor(2, 2), 300*d);
    assert.equal(slide.offsetFor(neighbor, 2), 300*d);
    assert.equal(slide.offsetFor(2 + d*2, 2), 0);
    slide.release(model, { offsetX: 300*d, offsetY: 0, velocityX: 0 }, (x, y) => model.setPanFrame(x, y));
    frame(0);
    frame(110);
    assert.equal(slide.offsetFor(2, 2), 825*d);
    assert.equal(slide.offsetFor(neighbor, 2), 825*d);
    assert.deepEqual(commits, []);
    frame(220);
    assert.deepEqual(commits, [neighbor]);
    assert.equal(pending.length, 0, 'no second animation to recenter the incoming image');
    assert.equal(slide.offsetX, 0);
  }
});

test('inertia hits the horizontal boundary without paging while vertical motion continues', () => {
  const { slide, model, pending, commits, frame } = transition(-1, 2);
  model.panUpdate(-30, 0);
  slide.drag(model);
  slide.release(model, { offsetX: -30, offsetY: 0, velocityX: -2000, velocityY: 1000 },
    (x, y) => model.setPanFrame(x, y));
  frame(0);
  frame(75);
  assert.equal(model.currentOffsetX, -100);
  assert.equal(model.currentOffsetY, 52.5);
  frame(300);
  assert.equal(model.currentOffsetX, -100);
  assert.equal(model.currentOffsetY, 120);
  assert.equal(slide.offsetX, 0);
  assert.equal(pending.length, 0);
  assert.deepEqual(commits, []);
});

test('narrow page margins count as exposure and speed or area can independently trigger a turn', () => {
  for (const d of [-1, 1]) {
    for (const [dx, speed, turns] of [[0, 4000, false], [1, 600, true], [100, 2000, true],
      [249, 0, false], [250, 0, true], [500, -800, true], [50, -800, false]]) {
      const { slide, model, commits, frame } = transition(d);
      model.panUpdate(dx*d, 0);
      slide.drag(model);
      slide.release(model, { offsetX: dx*d, offsetY: 0, velocityX: speed*d }, (x, y) => model.setPanFrame(x, y));
      if (dx > 0) { frame(0); frame(300); }
      assert.deepEqual(commits, turns ? [2 - 2*d] : []);
    }
  }
});

test('paired page margins count but a release-only delta cannot initiate a turn', () => {
  for (const dragged of [false, true]) {
    const { slide, model, host, frame, commits } = transition(1);
    host.isPaired = () => true;
    if (dragged) {
      model.panUpdate(20, 0);
      slide.drag(model);
    }
    slide.release(model, { offsetX: 20, offsetY: 0, velocityX: 1000 }, (x, y) => model.setPanFrame(x, y));
    if (dragged) { frame(0); frame(300); }
    assert.deepEqual(commits, dragged ? [0] : []);
  }
});

test('an already exposed wide neighbor aligns to its edge and stale frames cannot commit', () => {
  const { slide, model, next, commits, frame } = transition(-1, 2);
  next.setScale(2);
  model.panUpdate(-120, 0);
  slide.drag(model);
  slide.release(model, { offsetX: -120, offsetY: 0, velocityX: -700 }, (x, y) => model.setPanFrame(x, y));
  assert.equal(next.currentOffsetX, 300);
  frame(0); frame(110);
  assert.equal(slide.offsetX, -755);
  slide.clear();
  frame(220);
  assert.deepEqual(commits, []);
});

test('a short fling or a missing neighbor settles on the current page', () => {
  const { slide, model, pending, commits, frame } = transition(-1, 2);
  slide.release(model, { offsetX: -5, offsetY: 0, velocityX: -600 }, (x, y) => model.setPanFrame(x, y));
  assert.equal(model.currentOffsetX, -5);
  frame(0);
  frame(150);
  assert.equal(model.currentOffsetX, -59);
  frame(300);
  assert.equal(model.currentOffsetX, -77);
  model.panStart();
  slide.release(model, { offsetX: 350, offsetY: 0, velocityX: 1000 }, (x, y) => model.setPanFrame(x, y));
  assert.equal(model.currentOffsetX, 100);
  assert.equal(pending.length, 0);
  assert.deepEqual(commits, []);
});

test('edge calculation respects non-centered placement and paired canvas padding', () => {
  for (const d of [-1, 1]) {
    const { model, slide, host, frame } = transition(d);
    model.setImageSize(600, 600, d === 1 ? 0 : 1);
    host.isPaired = () => true;
    model.panUpdate(90*d, 0);
    slide.drag(model);
    assert.equal(slide.offsetFor(host.neighbor(d), 2), 90*d);
    slide.release(model, undefined, (x, y) => model.setPanFrame(x, y));
    frame(0);
    frame(90);
    assert.equal(slide.offsetX, 22.5*d);
    frame(180);
    assert.equal(slide.offsetFor(host.neighbor(d), 2), 0);
    assert.equal(slide.offsetX, 0);
  }
});

test('physical page steps use the displayed order, with no wrapping at the ends', () => {
  const scene = readFileSync(new URL('../entry/src/main/ets/components/ReaderScenes.ets', import.meta.url), 'utf8');
  const fn = scene.slice(scene.indexOf('  private slideNeighbor('), scene.lastIndexOf('}'));
  const Neighbor = Function(stripTypeScriptTypes('class Scene {' + fn + '}') + ';return Scene;')();
  for (const indices of [[0, 2, 3], [3, 2, 0]]) {
    const subject = Object.assign(new Neighbor(), {
      readerWindowActive: true, readerControlOverlayVisible: () => false,
      swiperAnimating: false, swiperSourceSyncTarget: -1, currentIndex: 2,
      visualIndexForPageIndex: i => indices.indexOf(i),
      readerPageIndexesSource: { totalCount: () => indices.length, getData: i => ({ index: indices[i] }) }
    });
    assert.equal(subject.slideNeighbor(1), indices[0]);
    assert.equal(subject.slideNeighbor(-1), indices[2]);
    subject.currentIndex = indices[0];
    assert.equal(subject.slideNeighbor(1), -1);
    subject.swiperAnimating = true;
    assert.equal(subject.slideNeighbor(-1), -1);
  }
});

test('a new gesture takes over from the visible frame, never from the previous destination', () => {
  const { slide, model, frame, pending } = transition(-1, 2);
  slide.release(model, { offsetX: -5, offsetY: 20, velocityX: -600, velocityY: 1000 }, (x, y) => model.setPanFrame(x, y));
  frame(0);
  frame(150);
  assert.equal(model.currentOffsetY, 110);
  model.panStart();
  model.panUpdate(15, 10);
  frame(220);
  assert.equal(model.currentOffsetX, -44);
  assert.equal(model.currentOffsetY, 120);
  assert.equal(pending.length, 0);
});

test('each intermediate offset is delivered to the component owning the visible image', () => {
  const { slide, model, frame } = transition(-1, 2);
  const rendered = [];
  slide.release(model, { offsetX: -5, offsetY: 10, velocityX: -600, velocityY: 1000 },
    (x, y) => rendered.push([x, y]));
  frame(0);
  frame(150);
  frame(300);
  assert.deepEqual(rendered.at(-2), [-59, 100]);
  assert.deepEqual(rendered.at(-1), [-77, 130]);
  const viewport = readFileSync(new URL(
    '../entry/src/main/ets/components/reader/viewports/ReaderImageViewport.ets', import.meta.url), 'utf8');
  assert.match(viewport, /this\.onPageRelease\(this\.imageModel, event, this\.applyPanFrame\)/);
  assert.match(viewport, /this\.imageModel\.setPanFrame\(x, y\)/);
});

test('left swipes expose the left edge and right swipes the right edge regardless of initial alignment', () => {
  for (const direction of [-1, 1]) {
    for (const align of [0, 0.5, 1]) {
      const { slide, model, next, frame, commits } = transition(direction);
      next.setImageSize(1600, 600, align);
      model.panUpdate(350 * direction, 0);
      slide.drag(model);
      const left = () => (1000 - 1600) * align + next.currentOffsetX;
      assert.equal(left(), direction < 0 ? 0 : -600);
      slide.release(model, { offsetX: 350 * direction, offsetY: 0, velocityX: 0 },
        (x, y) => model.setPanFrame(x, y));
      frame(0); frame(220);
      assert.deepEqual(commits, [2 - 2 * direction]);
      assert.equal(left(), direction < 0 ? 0 : -600);
      next.reset(true);
      next.setImageSize(800, 600);
      assert.equal(next.currentOffsetX, 0);
      next.setScale(2);
      assert.equal(next.currentOffsetX, -direction * 300);
      next.panStart();
      next.panUpdate(direction * 55, 0);
      next.panEnd(false);
      next.setImageSize(800, 600);
      assert.equal(next.currentOffsetX, -direction * 245);
    }
  }
});
