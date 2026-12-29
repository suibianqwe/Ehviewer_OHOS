import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const root = new URL('../entry/src/main/ets/', import.meta.url);
const read = (path) => readFileSync(new URL(path, root), 'utf8').replaceAll('\r\n', '\n');

function loadPaginationSupport() {
  const source = read('services/DownloadPaginationSupport.ets')
    .replace(/^import .*\n/gm, '')
    .replace(/\bexport /g, '')
    .replace(/<T>/g, '')
    .replace(/: (?:DownloadInfo|string\[\]|T\[\]|number|string|boolean)/g, '');
  const settings = new Map();
  const ehSettingsStore = {
    getValue(key, fallback) { return settings.has(key) ? settings.get(key) : fallback; }
  };
  const api = Function('ehSettingsStore', source +
    '\nreturn { normalizeDownloadListPageSize, isDownloadListPaginationEnabled, isDownloadListPaginationPinned, ' +
    'downloadListPageSize, downloadTotalPages, clampDownloadPageIndex, downloadPageStartOffset, sliceDownloadPage, ' +
    'downloadPaginationTextZh, downloadCardLazyKey, DOWNLOAD_LIST_PAGINATION_KEY, DOWNLOAD_LIST_PAGE_SIZE_KEY, ' +
    'DOWNLOAD_LIST_PAGINATION_PINNED_KEY, DOWNLOAD_LIST_PAGE_SIZE_OPTIONS, DEFAULT_DOWNLOAD_LIST_PAGE_SIZE };')(
    ehSettingsStore);
  return { api, settings };
}

test('download pagination helpers normalize page size, clamp pages, and slice accurately', () => {
  const { api, settings } = loadPaginationSupport();
  assert.equal(api.isDownloadListPaginationEnabled(), true);
  assert.equal(api.isDownloadListPaginationPinned(), false);
  assert.equal(api.downloadListPageSize(), 50);
  assert.equal(api.normalizeDownloadListPageSize('abc'), 50);
  assert.equal(api.normalizeDownloadListPageSize('5'), 50);
  assert.equal(api.normalizeDownloadListPageSize('999'), 500);
  assert.equal(api.normalizeDownloadListPageSize('100'), 100);
  assert.equal(api.downloadPaginationTextZh('Download list pagination'), '下载列表分页');
  assert.equal(api.downloadPaginationTextZh('Galleries per page'), '每页画廊数量');
  assert.equal(api.downloadPaginationTextZh('Pin pagination bar'), '常驻底部分页栏');
  assert.notEqual(
    api.downloadCardLazyKey({ gid: 1, state: 0, title: 'Old', thumb: 'a', label: '' }),
    api.downloadCardLazyKey({ gid: 1, state: 3, title: 'New', thumb: 'a', label: '' })
  );

  settings.set(api.DOWNLOAD_LIST_PAGE_SIZE_KEY, '25');
  settings.set(api.DOWNLOAD_LIST_PAGINATION_PINNED_KEY, 'On');
  assert.equal(api.isDownloadListPaginationPinned(), true);
  assert.equal(api.downloadListPageSize(), 25);
  assert.equal(api.downloadTotalPages(0, 25), 0);
  assert.equal(api.downloadTotalPages(1352, 25), 55);
  assert.equal(api.clampDownloadPageIndex(-3, 1352, 25), 0);
  assert.equal(api.clampDownloadPageIndex(99, 1352, 25), 54);

  const items = Array.from({ length: 60 }, (_, i) => i + 1);
  assert.deepEqual(api.sliceDownloadPage(items, 0, 25, true), items.slice(0, 25));
  assert.deepEqual(api.sliceDownloadPage(items, 2, 25, true), items.slice(50, 60));
  assert.deepEqual(api.sliceDownloadPage(items, 9, 25, true), items.slice(50, 60));
  assert.deepEqual(api.sliceDownloadPage(items, 1, 25, false), items);
  assert.equal(api.downloadPageStartOffset(2, 25, true), 50);
  assert.equal(api.downloadPageStartOffset(2, 25, false), 0);

  settings.set(api.DOWNLOAD_LIST_PAGINATION_KEY, 'Off');
  assert.equal(api.isDownloadListPaginationEnabled(), false);
});

test('DownloadScene uses LazyForEach with generous cachedCount, thumbnail prefetch, and pagination footer', () => {
  const scene = read('components/DownloadScene.ets');
  for (const name of ['downloadStandardList', 'downloadThumbnailWaterFlow']) {
    const start = scene.indexOf('  private ' + name + '(');
    const end = scene.indexOf('\n  }', start);
    const builder = scene.slice(start, end);
    assert.match(builder, /LazyForEach\(this\.downloadListSource,/);
    assert.doesNotMatch(builder, /ForEach\(this\.visibleItems,/);
    assert.match(builder, /\.cachedCount\(GALLERY_THUMBNAIL_CACHE_COUNT, true\)/);
  }
  assert.match(scene, /DownloadPaginationFooter\(/);
  assert.match(scene, /prefetchDownloadThumbnailRange\(/);
  assert.match(scene, /this\.downloadListSource\.setPrefetchCallback\(/);
  assert.match(scene, /downloadCardLazyKey\(item\)/);
  assert.match(scene, /globalIndexForDownloadGid\(item\.gid\)/);
  assert.match(scene, /bottomOffset: this\.showPinnedDownloadPaginationBar\(\) \? DOWNLOAD_PINNED_PAGINATION_BAR_CONTENT_HEIGHT : 0/);
  assert.match(scene, /this\.translationVisibleItems = \[\];/);

  const settingsStore = read('services/EhSettingsStore.ets');
  assert.match(settingsStore, /key: 'download_list_page_size', value: '50'/);
  assert.match(settingsStore, /key: 'download_list_pagination_pinned', value: 'Off'/);
  const shared = read('shared/EhShared.ets');
  assert.match(shared, /const paginationEnabled = settingEntryValue\(entries, 'download_list_pagination', 'On'\) !== 'Off';/);
  assert.match(shared, /if \(paginationEnabled\)\s*\{\s*rows\.push\(\s*optionSettingsRow\('download_list_page_size', 'Galleries per page'[\s\S]*?optionSettingsRow\('download_list_pagination_pinned', 'Pin pagination bar'/);
  assert.match(shared, /export function prefetchThumbnailImage\(/);

  const paginationUi = read('components/DownloadPaginationComponents.ets');
  assert.match(paginationUi, /uiTitleBarBackgroundEffect\(\)/);
  assert.match(paginationUi, /BlendMode\.DST_IN/);
  assert.match(paginationUi, /uiTransparentButtonBackgroundEffect\(\)/);
});

test('GalleryStatusBadges guards cloud-only filesystem scan behind configured downloads profile', () => {
  const cards = read('components/GalleryCards.ets');
  assert.match(cards, /!cloudGalleryPageService\.hasDownloadsProfile\(\)/);
  assert.match(cards, /@StorageProp\(REMOTE_STORAGE_REVISION_KEY\) remoteStorageRevision: number = 0;/);
  const profiles = read('services/RemoteStorageProfiles.ets');
  assert.match(profiles, /isLoaded\(\): boolean \{\s*return this\.loaded;\s*\}/);
  assert.match(cards, /@State private profilesLoaded: boolean = remoteStorageProfileStore\.isLoaded\(\);/);
  const deletion = read('services/RemoteStorageDownloadDeletionService.ets');
  assert.match(deletion, /private directoryByGid: Map<number, string> = new Map\(\);/);
  assert.match(deletion, /if \(!\/\^\\d\+\$\/\.test\(prefix\)\)/);
  assert.match(deletion, /return this\.directoryByGid\.get\(gid\) \?\? '';/);
});

test('download display positions track sorted results, page boundaries and removed entries without scanning cards', () => {
  const source = read('components/DownloadScene.ets');
  const methods = ['globalDownloadIndex', 'globalIndexForDownloadGid', 'updateDownloadPositions'].map(name => {
    const start = source.indexOf('  private ' + name + '(');
    assert.ok(start > 0);
    return source.slice(start, source.indexOf('\n  }', start) + 4)
      .replace('private ', '').replace(/: (?:number|void|DownloadInfo\[\])/g, '');
  });
  const model = Function('downloadPageStartOffset', 'return {' + methods.join(',') + '}')(
    loadPaginationSupport().api.downloadPageStartOffset);
  Object.assign(model, { downloadPositions: new Map(), downloadJumpPageIndex: 1, downloadPageSize: 25,
    downloadPaginationEnabled: true, downloadListSource: { totalCount: () => 5 } });
  const items = Array.from({ length: 30 }, (_, i) => ({ gid: 30 - i }));
  model.updateDownloadPositions(items);
  assert.equal(model.globalIndexForDownloadGid(1), 29);
  assert.equal(model.globalIndexForDownloadGid(6), -1);
  model.downloadPaginationEnabled = false;
  model.updateDownloadPositions([{ gid: 6 }, { gid: 2 }]);
  assert.equal(model.globalIndexForDownloadGid(6), 0);
  assert.equal(model.globalIndexForDownloadGid(1), -1);
  assert.match(read('shared/EhShared.ets'), /cacheThumbnailImage\(url, undefined, undefined, galleryGid\)/);
});
