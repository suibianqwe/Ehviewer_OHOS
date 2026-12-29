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
    .replace(/: (?:GalleryPreview|GalleryPage|number|string|boolean|void)\b(?:\[\])?(?: \| null)?/g, '');
}

function createHostModel() {
  const host = read('components/ReaderHostScene.ets');
  const names = ['hasPageContent', 'existingReaderPage', 'hasReadyPageImage', 'syncCachedPageForPreview', 'loadReaderPage'];
  const code = names.map((name) => extractMethod(host, name)).join(',\n');
  const pageCache = new Map();
  const downloaded = new Map();
  const savedPositions = [];
  const methods = Function(
    'cloneGalleryPage', 'readerDisplayImageUrl', 'galleryPageCache', 'readerImageCache',
    'readerPageImageCacheKey', 'ehDownloadFileStore', 'saveGalleryReadPosition', 'createReaderLoadingPage',
    'return {' + code + '};'
  )(
    (p) => ({ ...p }),
    (p) => (p && p.cachedImagePath ? 'file://' + p.cachedImagePath : ''),
    { get: (k) => pageCache.get(k) ?? null, remove: (k) => pageCache.delete(k) },
    { getCachedPath: () => '' },
    () => '',
    { findPageImage: (_ctx, _detail, idx) => downloaded.get(idx) ?? '' },
    (_gid, idx) => savedPositions.push(idx),
    (url) => ({ pageUrl: url, imageUrl: '', skipHathKey: '', originImageUrl: '', showKey: '' })
  );

  const states = [];
  const model = Object.assign(methods, {
    detail: { gid: 123 },
    pageIndex: 0,
    page: { pageUrl: 'https://e-hentai.org/s/a/123-1', imageUrl: 'https://img/1', skipHathKey: '', originImageUrl: '', showKey: '', cachedImagePath: '/cache/1.jpg' },
    readerPages: [
      { index: 0, page: { pageUrl: 'https://e-hentai.org/s/a/123-1', imageUrl: 'https://img/1', skipHathKey: '', originImageUrl: '', showKey: '', cachedImagePath: '/cache/1.jpg' } },
      { index: 1, page: { pageUrl: 'https://e-hentai.org/s/b/123-2', imageUrl: 'https://img/2', skipHathKey: '', originImageUrl: '', showKey: '', cachedImagePath: '/cache/2.jpg' } }
    ],
    readerPreviewMap: new Map(),
    statusText: 'Ready',
    renderVersion: 0,
    readerPreloadRevision: 0,
    readerSceneActive: true,
    comicTranslationActive: false,
    preloadCalls: [],
    continueCalls: [],
    savedPositions,
    pageCache,
    downloaded,
    states,
    readerContext: () => ({}),
    updateReaderImageWindowForIndex() {},
    requestReaderTranslationWindow() {},
    prepareDownloadedSpreadSizes: async () => {},
    preloadReaderPages(idx) { this.preloadCalls.push(idx); },
    persistSession() {},
    tryUseDownloadedPage: async () => false,
    tryUseCloudPage: async () => false,
    continueLoadReaderPage(preview) { this.continueCalls.push(preview.index); },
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
  assert.deepEqual(model.continueCalls, [5]);
});

test('forceReload bypasses existing preloaded page when user explicitly retries or refreshes', async () => {
  const model = createHostModel();
  await model.loadReaderPage({ index: 1, pageUrl: 'https://e-hentai.org/s/b/123-2', imageUrl: 'https://thumb/2' }, true);
  assert.equal(model.pageIndex, 1);
  assert.equal(model.page.cachedImagePath, undefined);
  assert.equal(model.statusText, 'Loading page 2...');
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
