import assert from 'node:assert/strict';
import test from 'node:test';
import { stripTypeScriptTypes } from 'node:module';
import { readFileSync } from 'node:fs';

const read = path => readFileSync(new URL('../entry/src/main/ets/components/' + path, import.meta.url), 'utf8');
const source = read('reader/core/ReaderContinuousZoom.ets').replace(/^import .*;\r?$/gm, '')
  .replace('@Observed', '').replace('export class', 'class');
const Zoom = Function('READER_BASE_SCALE', 'READER_DOUBLE_TAP_SCALE', 'READER_MIN_SCALE', 'READER_MAX_SCALE',
  'ScrollAlign', 'LengthMetrics', stripTypeScriptTypes(source) + '\nreturn ReaderContinuousZoom;')(
  1, 2.25, 0.25, 4, { START: 0 }, { vp: n => n });

test('only the continuous List owns pinch and every lazy page renders the shared transform', () => {
  const item = read('reader/viewports/ReaderContinuousImageItem.ets');
  const scene = read('ReaderScenes.ets');
  assert.doesNotMatch(item, /PinchGesture|ReaderPreviewModel|onZoomCommit/);
  assert.match(item, /@ObjectLink zoom: ReaderContinuousZoom/);
  assert.match(item, /displayImageWidth \* this.zoom.scale/);
  assert.match(item, /displayImageHeight \* this.zoom.scale/);
  assert.match(scene, /ReaderContinuousImageItem\(\{[\s\S]*?zoom: this.continuousZoom,[\s\S]*?\.priorityGesture\(\s*PinchGesture/);
});

test('pinching across a seam keeps the same content point under the moving midpoint', () => {
  const zoom = new Zoom(), scrolls = [];
  const list = {
    getItemIndex: () => 9,
    getItemRect: () => ({y: 210, height: 1000}),
    scrollToIndex: (i, smooth, align, options) => scrolls.push([i, options.extraOffset])
  };
  zoom.begin(list, 600, 380, 260);
  zoom.update(list, 600, 1.5, 380, 260);
  zoom.update(list, 600, 2, 360, 280);
  assert.equal(zoom.scale, 2);
  assert.equal(zoom.offsetX, -100);
  assert.deepEqual(scrolls, [[9, -185], [9, -180]]);
  zoom.end();
  zoom.update(list, 600, 3, 330, 250);
  assert.equal(zoom.scale, 2);
  zoom.command(list, 600, 300, 260, 'double_zoom');
  assert.equal(zoom.scale, 1);
  assert.equal(Math.abs(zoom.offsetX), 0);
});

test('zoomed vertical gestures and slight drift stay with the list, horizontal panning is bounded', () => {
  const zoom = new Zoom();
  assert.equal(zoom.shouldHandleContinuousImagePan(25, 1, 0), false);
  for (const [x,y] of [[0,20],[1,-30],[-3,14],[12,12],[0.1,-5],[0,0]]) {
    assert.equal(zoom.shouldHandleContinuousImagePan(x,y,300), false);
  }
  assert.equal(zoom.shouldHandleContinuousImagePan(30,-3,300), true);
  assert.equal(zoom.shouldHandleContinuousImagePan(-30,3,300), true);
  zoom.startDrag(300);
  zoom.drag(500,300);
  assert.equal(zoom.offsetX,300);
  const list = { getItemIndex: () => -1 };
  zoom.begin(list, 600, 300, 450);
  assert.equal(zoom.shouldHandleContinuousImagePan(30,1,300), false);
  zoom.update(list, 600, 9, 300, 450);
  assert.equal(zoom.scale, 4);
  zoom.update(list, 600, 0.01, 300, 450);
  assert.equal(zoom.scale, 0.25);
  assert.equal(zoom.offsetX, 0);
});
