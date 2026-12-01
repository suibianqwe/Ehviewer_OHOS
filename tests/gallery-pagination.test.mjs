import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const read = path => readFileSync(new URL('../entry/src/main/ets/' + path, import.meta.url), 'utf8')
  .replaceAll('\r\n', '\n');
const erase = source => source.replace(/^import .*;\n/gm, '').replace(/\b(?:export|private) /g, '')
  .replace(/: (?:GalleryListLoadResult|GalleryInfo|RegExpExecArray|RegExp|Set<string>|number|string|boolean|void)\b(?:\[\])?(?: \| null)?/g, '')
  .replace(/: Set<string>/g, '');
const pagination = erase(read('services/GalleryListPagination.ets'));
const { isLastGalleryPage, repeatsGalleryPage, isWithinGalleryAppendRange } = Function(pagination +
  '\nreturn { isLastGalleryPage, repeatsGalleryPage, isWithinGalleryAppendRange };')();
const result = overrides => ({
  ok: true, url: 'https://example.org/feed', statusCode: 200, message: 'loaded',
  pages: -1, nextUrl: '', nextPage: -1, resultCount: '', galleries: [], ...overrides
});

test('a failed request or unknown count is distinct from a confirmed last page', () => {
  assert.equal(isLastGalleryPage(result({ ok: false, statusCode: 503, pages: 0 }), 2, false), false);
  assert.equal(isLastGalleryPage(result({ ok: false, pages: 0 }), 2, false), false);
  assert.equal(isLastGalleryPage(result(), 2, false), false);
  assert.equal(isLastGalleryPage(result({ endReached: true, ok: false }), 2, false), true);
  assert.equal(isLastGalleryPage(result({ endReached: true, nextUrl: '/?next=1234' }), 2, false), false);
  assert.equal(isLastGalleryPage(result({ pages: 3 }), 2, false), true);
  assert.equal(isLastGalleryPage(result({ pages: 3 }), 1, false), false);
  assert.equal(isLastGalleryPage(result({ pages: 0 }), 0, true), true);
});

test('nonadvancing cursors and repeated pages are detected without blocking new cursors', () => {
  const cursors = new Set(['A', 'B']);
  assert.equal(repeatsGalleryPage('1,2', '2,3', 'A', cursors), true);
  assert.equal(repeatsGalleryPage('1,2', '1,2', '', cursors), true);
  assert.equal(repeatsGalleryPage('1,2', '1,2', 'C', cursors), false);
  assert.equal(repeatsGalleryPage('1,2', '2,3', '', cursors), false);
});

function parser() {
  const source = read('services/GalleryListParser.ets');
  const names = ['parsePages', 'parseNextUrl', 'galleryNextHrefIsUsable', 'nextControlIsDisabled', 'hasDisabledNextControl'];
  const functions = names.map(name => {
    const start = source.indexOf('function ' + name + '(');
    return source.slice(start, source.indexOf('\n}', start) + 2);
  }).join('\n');
  return Function('parseAttribute', 'cleanText', 'hasClass', 'parseIntSafe', erase(functions) +
    '\nreturn { parsePages, parseNextUrl, hasDisabledNextControl };')(
    (attrs, key) => new RegExp('(?:^|\\s)' + key + '=["\']([^"\']*)["\']', 'i').exec(attrs)?.[1] ?? '',
    text => text.trim(), (classes, value) => classes.split(/\s+/).includes(value), Number.parseInt);
}

test('only actual pager metadata identifies a terminal remote page', () => {
  const { parsePages, parseNextUrl, hasDisabledNextControl } = parser();
  assert.equal(parsePages('<table class="itg"></table>'), -1);
  assert.equal(parsePages('<table class="ptt"><tr><td>1</td><td>3</td></tr></table>'), 3);
  const active = '<a id="unext" href="?next=abc">Next</a>';
  const disabled = '<a id="unext" aria-disabled="true" href="?next=abc">Next</a>';
  assert.equal(parseNextUrl(active), '?next=abc');
  assert.equal(hasDisabledNextControl(active), false);
  assert.equal(parseNextUrl(disabled), '');
  assert.equal(hasDisabledNextControl(disabled), true);
  assert.equal(hasDisabledNextControl('<a id="dnext" href="#">Next</a>'), true);
  assert.equal(hasDisabledNextControl('<a id="unext" href="#" onclick="goNext()">Next</a>'), false);
});

function scene() {
  const source = read('components/GalleryScenes.ets');
  const names = ['loadAppendPage', 'canAppendPage', 'cancelScheduledAppend',
    'scheduleAppendRetry', 'applyAppendResult', 'rememberAppendPage', 'applyAppendFailure'];
  const methods = names.map(name => {
    const start = source.indexOf('  private ' + name + '(');
    return source.slice(start, source.indexOf('\n  }', start) + 4);
  }).join('\n');
  const timers = new Map();
  let id = 0;
  const Scene = Function('setTimeout', 'clearTimeout', pagination + '\nreturn class {\n' + erase(methods) + '\n}')(
    (func, delay) => { timers.set(++id, { func, delay }); return id; },
    timer => timers.delete(timer));
  const model = new Scene();
  Object.assign(model, {
    listMounted: true, appendPageReady: true, appendExhausted: false, appendFailed: false,
    appendFailureCount: 0, appendTimer: -1, isLoadingMore: false, pageIndex: 0, totalPages: -1,
    nextUrl: '?next=first', galleries: [], appendPageSignature: '1',
    appendCursors: new Set(['?next=first']), listRequestGate: { isCurrent: generation => generation === 1 },
    absoluteListUrl: value => value,
    uniqueAppendGalleries: input => input,
    visibleRemoteGalleries: input => input.filter(gallery => gallery.visible),
    updateFavoriteCategories() {},
    saveListCache() {}
  });
  const requests = [];
  model.requestAppendPage = force => {
    model.isLoadingMore = true;
    requests.push({ page: model.pageIndex + 1, cursor: model.nextUrl, force });
  };
  return { model, requests, tick() {
    const next = timers.entries().next().value;
    assert.ok(next, 'expected scheduled request');
    timers.delete(next[0]);
    next[1].func();
    return next[1].delay;
  } };
}

function listView(model) {
  const source = read('components/GalleryListContent.ets');
  const names = ['private canAutoAppend', 'queueAutoAppendCheck', 'private triggerLoadMoreByOffset'];
  const methods = names.map(name => {
    const start = source.indexOf('  ' + name + '(');
    return source.slice(start, source.indexOf('\n  }', start) + 4);
  }).join('\n');
  let queued;
  const View = Function('setTimeout', 'normalizeGalleryListScrollOffset', pagination +
    '\nreturn class {\n' + erase(methods) + '\n}')(
    callback => { queued = callback; return 1; }, offset => offset);
  const view = new View();
  Object.assign(view, {
    autoAppendTimer: -1, lastVisibleGalleryIndex: -1, contentHeight: 0, offset: 0,
    listViewportHeight: () => 800,
    galleryColumnCount: () => 4,
    estimateContentHeight: () => view.contentHeight,
    shouldShowSearchSuggestions: () => false,
    listScroller: { currentOffset: () => ({ yOffset: view.offset }) },
    onLoadMore: retry => model.loadAppendPage(retry)
  });
  for (const key of ['appendPageReady', 'isLoadingMore', 'appendFailed', 'appendExhausted', 'galleries']) {
    Object.defineProperty(view, key, { get: () => model[key] });
  }
  return { view, flush() { assert.ok(queued); queued(); queued = undefined; } };
}

test('the shared scroll threshold uses 2.5 viewports with a 1500 vp minimum', () => {
  assert.equal(isWithinGalleryAppendRange(2800, 0, 800), true);
  assert.equal(isWithinGalleryAppendRange(2801, 0, 800), false);
  assert.equal(isWithinGalleryAppendRange(2801, 1, 800), true);
  assert.equal(isWithinGalleryAppendRange(1900, 0, 400), true);
  assert.equal(isWithinGalleryAppendRange(1901, 0, 400), false);
  assert.equal(isWithinGalleryAppendRange(0, 0, 0), false);
});

test('filtered-out pages advance, and layout and scrolling use the same height-based threshold', () => {
  const { model, requests } = scene();
  const { view, flush } = listView(model);
  view.queueAutoAppendCheck();
  flush();
  model.applyAppendResult(1, result({ nextUrl: '?next=second', galleries: [{ gid: 2, visible: false }] }), 1, true);
  assert.equal(model.galleries.length, 0);
  assert.equal(model.pageIndex, 1);
  assert.equal(model.appendExhausted, false);
  view.queueAutoAppendCheck();
  flush();
  model.applyAppendResult(1, result({ nextUrl: '?next=third',
    galleries: Array.from({ length: 5 }, (_, index) => ({ gid: 3 + index, visible: true })) }), 2, true);
  view.contentHeight = 3100;
  view.queueAutoAppendCheck();
  flush();
  assert.equal(model.isLoadingMore, false);
  assert.deepEqual(requests.map(request => request.cursor), ['?next=first', '?next=second']);
  view.triggerLoadMoreByOffset(300);
  assert.equal(requests.at(-1).cursor, '?next=third');
});

test('a wide, short list can append even when it contains more than 24 items', () => {
  const { model, requests } = scene();
  model.galleries = Array.from({ length: 30 }, (_, gid) => ({ gid }));
  const { view, flush } = listView(model);
  view.contentHeight = 2760;
  view.lastVisibleGalleryIndex = 22;
  view.queueAutoAppendCheck();
  flush();
  assert.equal(requests.length, 1);
});

test('retries are bounded on the same page and a swipe resumes pagination', () => {
  const { model, requests, tick } = scene();
  model.loadAppendPage(false);
  const failure = result({ ok: false, statusCode: 503, pages: 0 });
  model.applyAppendResult(1, failure, 1, true);
  assert.equal(tick(), 600);
  model.applyAppendResult(1, failure, 1, true);
  assert.equal(tick(), 1600);
  model.applyAppendResult(1, failure, 1, true);
  assert.equal(model.appendFailed, true);
  assert.equal(model.appendExhausted, false);
  assert.equal(model.nextUrl, '?next=first');
  assert.equal(model.pageIndex, 0);
  model.loadAppendPage(false);
  assert.equal(requests.length, 3);
  model.loadAppendPage(true);
  assert.equal(model.appendFailed, false);
  assert.deepEqual(requests.map(request => request.page), [1, 1, 1, 1]);
  assert.deepEqual(requests.map(request => request.force), [false, true, true, true]);
  model.applyAppendResult(1, result({ endReached: true, ok: false }), 1, true);
  assert.equal(model.appendExhausted, true);
  assert.equal(model.isLoadingMore, false);
});

test('upward gestures retry only a failed footer at the end or an empty list', () => {
  const source = read('components/GalleryListContent.ets');
  const start = source.indexOf('  private retryAppendAfterSwipe(');
  const method = source.slice(start, source.indexOf('\n  }', start) + 4);
  const model = Function('return {' + erase(method) + '}')();
  const requests = [];
  Object.assign(model, {
    appendFailed: true, isLoadingMore: false, galleries: [{ gid: 1 }],
    listScroller: { isAtEnd: () => false }, onLoadMore: retry => requests.push(retry)
  });
  model.retryAppendAfterSwipe();
  assert.deepEqual(requests, []);
  model.listScroller.isAtEnd = () => true;
  model.retryAppendAfterSwipe();
  model.listScroller.isAtEnd = () => false;
  model.galleries = [];
  model.retryAppendAfterSwipe();
  model.isLoadingMore = true;
  model.retryAppendAfterSwipe();
  assert.deepEqual(requests, [true, true]);
});
