import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const root = new URL('../entry/src/main/ets/', import.meta.url);
const read = (path) => readFileSync(new URL(path, root), 'utf8').replaceAll('\r\n', '\n');

function extractMethod(source, name) {
  const start = source.search(new RegExp('^  (?:private )?(?:async )?' + name + '\\(', 'm'));
  const end = source.indexOf('\n  }', start);
  assert.ok(start > 0 && end > start, name);
  return source.slice(start, end + 4)
    .replace(/\bprivate /g, '')
    .replace(/: Promise<void>\[\]/g, '')
    .replace(/: Promise<void>/g, '')
    .replace(/: (?:GalleryPageLoadResult|GalleryPreview|GalleryPage|Error|number|string|boolean|void)\b(?:\[\])?(?: \| null)?/g, '');
}

function createHostModel(options = {}) {
  const host = read('components/ReaderHostScene.ets');
  const names = [
    'hasPageContent', 'normalizeReaderPageUrl', 'hasDownloadedSpreadSizesReady',
    'existingReaderPage', 'hasReadyPageImage', 'syncCachedPageForPreview', 'loadReaderPage',
    'continueLoadReaderPage'
  ];
  const code = names.map((name) => extractMethod(host, name)).join(',\n');
  const pageCache = new Map();
  const downloaded = new Map();
  const cachedDiskPaths = new Map();
  const savedPositions = [];
  const requestedPages = [];
  let adaptiveDualPage = options.adaptiveDualPage ? 'On' : 'Off';
  const methods = Function(
    'cloneGalleryPage', 'readerDisplayImageUrl', 'galleryPageCache', 'readerImageCache',
    'readerPageImageCacheKey', 'ehDownloadFileStore', 'saveGalleryReadPosition', 'createReaderLoadingPage',
    'ehSettingsStore',
    'return {' + code + '};'
  )(
    (p) => ({ ...p }),
    (p) => (p && p.cachedImagePath ? 'file://' + p.cachedImagePath : ''),
    {
      get: (k) => pageCache.get(k) ?? null,
      put: (k, v) => pageCache.set(k, v),
      remove: (k) => pageCache.delete(k)
    },
    { getCachedPath: (_ctx, imgUrl) => cachedDiskPaths.get(imgUrl) ?? '' },
    () => '',
    { findPageImage: (_ctx, _detail, idx) => downloaded.get(idx) ?? '' },
    (_gid, idx) => savedPositions.push(idx),
    (url) => ({ pageUrl: url, imageUrl: '', skipHathKey: '', originImageUrl: '', showKey: '' }),
    { getValue: (key, fallback) => key === 'adaptive_dual_page' ? adaptiveDualPage : fallback }
  );

  const states = [];
  const previews = new Map([
    [0, { index: 0, pageUrl: 'https://e-hentai.org/s/a/123-1', imageUrl: 'https://thumb/1', width: 800, height: 1200 }],
    [1, { index: 1, pageUrl: 'https://e-hentai.org/s/b/123-2', imageUrl: 'https://thumb/2', width: 800, height: 1200 }]
  ]);
  const model = Object.assign(methods, {
    detail: { gid: 123 },
    pageIndex: 0,
    page: { pageUrl: 'https://e-hentai.org/s/a/123-1', imageUrl: 'https://img/1', skipHathKey: '', originImageUrl: '', showKey: '', cachedImagePath: '/cache/1.jpg' },
    readerPages: [
      { index: 0, page: { pageUrl: 'https://e-hentai.org/s/a/123-1', imageUrl: 'https://img/1', skipHathKey: '', originImageUrl: '', showKey: '', cachedImagePath: '/cache/1.jpg' } },
      { index: 1, page: { pageUrl: 'https://e-hentai.org/s/b/123-2', imageUrl: 'https://img/2', skipHathKey: '', originImageUrl: '', showKey: '', cachedImagePath: '/cache/2.jpg' } }
    ],
    readerPreviewMap: new Map(),
    validatedReaderImagePaths: new Set(['/cache/1.jpg', '/cache/2.jpg']),
    statusText: 'Ready',
    renderVersion: 0,
    readerPreloadRevision: 0,
    readerSceneActive: true,
    comicTranslationActive: false,
    preloadCalls: [],
    continueCalls: [],
    tryUseDownloadedCalls: [],
    requestedPages,
    savedPositions,
    pageCache,
    downloaded,
    cachedDiskPaths,
    previews,
    states,
    setAdaptiveDualPage(v) { adaptiveDualPage = v; },
    readerContext: () => ({}),
    readerTotalPages: () => 10,
    readerPreviewForIndex: (idx) => previews.get(idx) ?? null,
    isReaderPageWanted: () => true,
    updateReaderImageWindowForIndex() {},
    requestReaderTranslationWindow() {},
    prepareDownloadedSpreadSizes: async () => {},
    preloadReaderPages(idx) { this.preloadCalls.push(idx); },
    persistSession() {},
    tryUseDownloadedPage: async (idx) => { model.tryUseDownloadedCalls.push(idx); return false; },
    tryUseCloudPage: async () => false,
    cacheReaderImage() {},
    requestReaderPage: async (preview) => { requestedPages.push(preview.index); return { ok: false, page: null, message: 'mock' }; },
    setReaderPage(index, page) {
      const filtered = this.readerPages.filter((it) => it.index !== index);
      filtered.push({ index, page: { ...page } });
      this.readerPages = filtered;
      this.states.push({ index, status: this.statusText, path: page.cachedImagePath || '' });
    }
  });
  return model;
}

test('turning to a preloaded page switches to the target page without overwriting it with the previous page or flashing loading', async () => {
  const model = createHostModel();
  await model.loadReaderPage({ index: 1, pageUrl: 'https://e-hentai.org/s/b/123-2', imageUrl: 'https://thumb/2' });
  assert.equal(model.pageIndex, 1);
  assert.equal(model.page.cachedImagePath, '/cache/2.jpg', 'must display page 2, never stale page 1');
  assert.equal(model.statusText, 'Page loaded from cache');
  assert.deepEqual(model.states, [{ index: 1, status: 'Page loaded from cache', path: '/cache/2.jpg' }]);
  assert.deepEqual(model.continueCalls, []);
  assert.deepEqual(model.preloadCalls, [1]);

  // Turning back to page 0 also restores page 0 cleanly.
  await model.loadReaderPage({ index: 0, pageUrl: 'https://e-hentai.org/s/a/123-1', imageUrl: 'https://thumb/1' });
  assert.equal(model.pageIndex, 0);
  assert.equal(model.page.cachedImagePath, '/cache/1.jpg');
});

test('turning to an un-preloaded page never copies the previous page and loads the new page normally', async () => {
  const model = createHostModel();
  await model.loadReaderPage({ index: 5, pageUrl: 'https://e-hentai.org/s/f/123-6', imageUrl: 'https://thumb/6' });
  assert.equal(model.pageIndex, 5);
  assert.equal(model.page.cachedImagePath, undefined);
  assert.equal(model.page.pageUrl, 'https://e-hentai.org/s/f/123-6');
  assert.equal(model.statusText, 'Loading page 6...');
  await Promise.resolve();
  await Promise.resolve();
  assert.deepEqual(model.requestedPages, [5]);
});

test('forceReload bypasses existing preloaded page and galleryPageCache on retry/refresh', async () => {
  const model = createHostModel();
  model.pageCache.set('https://e-hentai.org/s/b/123-2', {
    pageUrl: 'https://e-hentai.org/s/b/123-2', imageUrl: 'https://img/2', skipHathKey: '', originImageUrl: '', showKey: ''
  });
  await model.loadReaderPage({ index: 1, pageUrl: 'https://e-hentai.org/s/b/123-2', imageUrl: 'https://thumb/2' }, true);
  assert.equal(model.pageIndex, 1);
  assert.equal(model.page.cachedImagePath, undefined);
  assert.equal(model.statusText, 'Loading page 2...');
  await Promise.resolve();
  await Promise.resolve();
  assert.equal(model.pageCache.has('https://e-hentai.org/s/b/123-2'), false);
  assert.deepEqual(model.requestedPages, [1]);
});

test('nl-reloaded page URL still matches base preview URL, unvalidated disk cache stays guarded, and downloaded spread awaits sizes', async () => {
  const model = createHostModel({ adaptiveDualPage: true });
  model.readerPages.push({
    index: 2,
    page: {
      pageUrl: 'https://e-hentai.org/s/c/123-3?nl=12345-67890',
      imageUrl: 'https://img/3',
      skipHathKey: '',
      originImageUrl: '',
      showKey: '',
      cachedImagePath: '/cache/3.jpg'
    }
  });
  const matched = model.existingReaderPage(2, 'https://e-hentai.org/s/c/123-3');
  assert.ok(matched !== null && matched.cachedImagePath === '/cache/3.jpg', 'nl query param must not break cache match');

  // Unvalidated disk cache path must not be treated as ready until ReaderPageSourceGuard validates it.
  model.pageCache.set('https://e-hentai.org/s/d/123-4', {
    pageUrl: 'https://e-hentai.org/s/d/123-4', imageUrl: 'https://img/4', skipHathKey: '', originImageUrl: '', showKey: ''
  });
  model.cachedDiskPaths.set('https://img/4', '/cache/unvalidated-4.jpg');
  const unvalidated = model.syncCachedPageForPreview({ index: 3, pageUrl: 'https://e-hentai.org/s/d/123-4', imageUrl: 'https://thumb/4' });
  assert.equal(unvalidated.cachedImagePath, undefined, 'unvalidated disk cache must not bypass preview-sprite guard');
  model.validatedReaderImagePaths.add('/cache/unvalidated-4.jpg');
  const validated = model.syncCachedPageForPreview({ index: 3, pageUrl: 'https://e-hentai.org/s/d/123-4', imageUrl: 'https://thumb/4' });
  assert.equal(validated.cachedImagePath, '/cache/unvalidated-4.jpg');

  // Downloaded book with adaptive dual page ON and unknown dimensions must defer to tryUseDownloadedPage.
  model.previews.set(4, { index: 4, pageUrl: 'ehviewer://local/123/4', imageUrl: '', width: 0, height: 0 });
  model.downloaded.set(4, '/downloads/00000005.jpg');
  model.validatedReaderImagePaths.add('/downloads/00000005.jpg');
  await model.loadReaderPage({ index: 4, pageUrl: 'ehviewer://local/123/4', imageUrl: '' });
  assert.deepEqual(model.tryUseDownloadedCalls, [4], 'must await spread size preparation via tryUseDownloadedPage');
});

test('preloadReaderPages uses a sliding worker pool so one slow page cannot stall later pages', async () => {
  const host = read('components/ReaderHostScene.ets');
  const method = extractMethod(host, 'preloadReaderPages');

  const started = [];
  const resolvers = new Map();
  const readySet = new Set([1, 2]);
  const model = Function('downloadThreadLimit', 'return {' + method + '};')(() => 2);
  Object.assign(model, {
    readerPreloadRevision: 0,
    detail: { gid: 100 },
    readerSceneActive: true,
    readerPreloadForwardCount: () => 5,
    readerTotalPages: () => 10,
    existingReaderPage: (idx) => readySet.has(idx) ? { cachedImagePath: '/' + idx } : null,
    hasReadyPageImage: (page) => page !== null && Boolean(page.cachedImagePath),
    preloadReaderPage: (idx) => {
      started.push(idx);
      return new Promise((resolve) => { resolvers.set(idx, resolve); });
    }
  });

  const run = model.preloadReaderPages(0);
  await Promise.resolve();
  assert.deepEqual(started, [3, 4]);
  resolvers.get(4)();
  await Promise.resolve();
  await Promise.resolve();
  assert.deepEqual(started, [3, 4, 5]);
  resolvers.get(3)();
  resolvers.get(5)();
  await run;
});

test('delayed preview preserves force reload and ignores a previous gallery', async () => {
  const method = extractMethod(read('components/ReaderHostScene.ets'), 'resolveReaderPreviewAndLoad');
  const model = Function('return {' + method + '}')();
  const loads = [];
  Object.assign(model, { readerSceneActive: true, detail: { gid: 7 }, pageIndex: 2,
    ensureReaderPreview: async index => ({ index }), loadReaderPage: (...args) => loads.push(args) });
  model.resolveReaderPreviewAndLoad(2, true);
  await Promise.resolve();
  model.resolveReaderPreviewAndLoad(2, false);
  model.detail.gid++;
  await Promise.resolve();
  assert.deepEqual(loads, [[{ index: 2 }, true]]);
});

test('reader limits a preload window and continues past a failed preview', async () => {
  const method = extractMethod(read('components/ReaderHostScene.ets'), 'preloadReaderPages');
  const model = Function('downloadThreadLimit', 'return {' + method + '}')(() => 8);
  const started = [];
  let active = 0, peak = 0;
  Object.assign(model, { readerPreloadRevision: 0, detail: { gid: 7 }, readerSceneActive: true,
    readerPreloadForwardCount: () => 10, readerTotalPages: () => 8, existingReaderPage: () => null,
    preloadReaderPage: async index => {
      started.push(index);
      peak = Math.max(peak, ++active);
      await Promise.resolve();
      active--;
      if (index === 1) throw new Error('failure');
    } });
  await model.preloadReaderPages(0);
  assert.equal(peak, 3);
  assert.deepEqual(started, [1, 2, 3, 4, 5, 6, 7]);
});
