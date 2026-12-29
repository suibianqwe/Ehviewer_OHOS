import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const root = new URL('../entry/src/main/ets/', import.meta.url);
const read = (path) => readFileSync(new URL(path, root), 'utf8').replaceAll('\r\n', '\n');

test('offline detail status translations map previews and tags unavailability', () => {
  const source = read('shared/GalleryRequestStatusText.ets');
  const start = source.indexOf('function galleryRequestStatusZh(');
  assert.ok(start >= 0);
  const body = source.slice(start, source.indexOf('\n}', start) + 2)
    .replace(/: string/g, '');
  const galleryRequestStatusZh = Function(body + '\nreturn galleryRequestStatusZh;')();
  assert.equal(galleryRequestStatusZh('Comments unavailable'), '评论暂时无法加载');
  assert.equal(galleryRequestStatusZh('Previews unavailable'), '预览暂时无法加载');
  assert.equal(galleryRequestStatusZh('Tags unavailable'), '标签暂时无法加载');
});

test('DetailTags renders saved tags offline and stops showing loading state on failure', () => {
  const tagsSource = read('components/detail/DetailTags.ets');
  assert.match(tagsSource, /@Prop statusText: string = '';/);
  const visibleIdx = tagsSource.indexOf('if (this.visibleTags.length > 0)');
  const loadingIdx = tagsSource.indexOf("Text(uiText('Loading tags...'))");
  assert.ok(visibleIdx > 0 && loadingIdx > visibleIdx,
    'visibleTags must be rendered before falling back to Loading tags...');
  assert.match(tagsSource, /else if \(this\.statusText\.length > 0\)\s*\{\s*Text\(uiStatusText\(this\.statusText\)\)/);
});

test('DetailPreviews stops loading spinner on failure and DetailHost blocks offline preview requests', () => {
  const previewsSource = read('components/detail/DetailPreviews.ets');
  assert.match(previewsSource, /@Prop statusText: string = '';/);
  assert.match(previewsSource,
    /!this\.isDetailLoaded && this\.previews\.length === 0 && this\.statusText\.length === 0/);
  assert.match(previewsSource,
    /this\.statusText\.length > 0 \? uiStatusText\(this\.statusText\) : uiText\('Loading previews\.\.\.'\)/);

  const scenesSource = read('components/GalleryDetailScenes.ets');
  assert.match(scenesSource, /statusText: this\.detailLoadFailed\(\) \? 'Previews unavailable' : ''/);
  assert.match(scenesSource, /statusText: this\.detailLoadFailed\(\) \? 'Tags unavailable' : ''/);
  assert.match(scenesSource, /detailLoadFailed: this\.detailLoadFailed\(\)/);

  const hostSource = read('components/GalleryDetailHostScene.ets');
  assert.match(hostSource, /private async loadNextDetailPreviewPage\(\): Promise<void> \{\s*if \(!this\.detailLoaded \|\| this\.previewJumpLoading\)/);
  assert.match(hostSource, /private jumpPreviewPage\(pageIndex: number\): void \{\s*if \(!this\.detailLoaded\)/);
});

test('DetailInfoBlock and RatingSummary show persisted size/rating offline instead of Loading...', () => {
  const infoSource = read('components/detail/DetailInfo.ets');
  assert.match(infoSource, /private sizeText\(\): string \{\s*if \(this\.detail\.size\.length > 0\)\s*\{\s*return this\.detail\.size;/);
  assert.match(infoSource, /if \(this\.isDetailLoaded \|\| this\.detailLoadFailed\)\s*\{\s*return '-';/);
  assert.match(infoSource, /return this\.detailLoadFailed \? '-' : uiText\('Loading\.\.\.'\);/);

  const actionsSource = read('components/detail/DetailActions.ets');
  assert.match(actionsSource, /if \(this\.detailLoadFailed\)\s*\{\s*return this\.ratingLabel\(\);/);
});

test('detailSize is persisted across GalleryModels, EhShared, EhDownloadStore and EhDownloadFileStore', () => {
  assert.match(read('model/GalleryModels.ets'), /detailSize\?: string;/);

  const sharedSource = read('shared/EhShared.ets');
  assert.match(sharedSource, /detail\.detailSize = galleryDetailSize\(gallery\);/);
  assert.match(sharedSource, /if \(detail\.detailSize !== undefined && detail\.detailSize\.length > 0\)\s*\{\s*detail\.size = detail\.detailSize;/);
  assert.match(sharedSource, /detailSize: galleryDetailSize\(gallery\),/);

  const storeSource = read('services/EhDownloadStore.ets');
  assert.match(storeSource, /detailSize\?: string;/);
  assert.match(storeSource, /const size = galleryDetailSize\(gallery\);[\s\S]*detailSize: size,/);
  assert.match(storeSource, /preserveDownloadDetailMetadata\(updated, previous\);/);

  const fileStoreSource = read('services/EhDownloadFileStore.ets');
  assert.match(fileStoreSource, /detailSize\?: string;\s*size\?: string;/);
  assert.match(fileStoreSource, /detailSize: metadata\.detailSize === undefined \? metadata\.size : metadata\.detailSize/);

  const supportSource = read('services/GalleryDetailSupport.ets');
  assert.match(supportSource, /applyLocalMetadataFallback\(detail, download, download\.fileSize\)/);
  assert.match(supportSource, /ehDownloadFileStore\.refreshGalleryMetadataAsync\(context, detail, item\.archiveUri\)/);
});

test('per-gallery .thumb cover persistence never touches page images and prefers local .thumb', () => {
  const fileStoreSource = read('services/EhDownloadFileStore.ets');
  assert.match(fileStoreSource, /export const GALLERY_THUMBNAIL_FILENAME: string = '\.thumb';/);
  assert.match(fileStoreSource, /async findGalleryThumbnailAsync\(/);
  assert.match(fileStoreSource, /async saveGalleryThumbnailAsync\(/);
  assert.match(fileStoreSource, /if \(names\[i\] === GALLERY_THUMBNAIL_FILENAME\)/);

  // Verify .thumb is not treated as a numbered gallery page image.
  const extMatch = /const SUPPORTED_IMAGE_EXTENSIONS: string\[\] = (\[[^\]]+\]);/.exec(fileStoreSource);
  assert.ok(extMatch);
  const extensions = JSON.parse(extMatch[1].replaceAll("'", '"'));
  assert.equal(extensions.some((ext) => '.thumb'.endsWith(ext)), false);

  const sharedSource = read('shared/EhShared.ets');
  const loadThumbFn = sharedSource.slice(
    sharedSource.indexOf('async function loadThumbnailPath('),
    sharedSource.indexOf('export function persistDownloadedGalleryThumbQuietly(')
  );
  assert.match(loadThumbFn, /ehDownloadFileStore\.findGalleryThumbnailAsync\(context, downloadItem\)/);
  assert.match(loadThumbFn, /ehDownloadFileStore\.saveGalleryThumbnailAsync\(context, downloadItem, cachedPath\)/);
  assert.doesNotMatch(loadThumbFn, /findPageImage|listPageImages|00000001/);

  const cardsSource = read('components/GalleryCards.ets');
  assert.match(cardsSource, /@Prop @Watch\('onUrlChange'\) galleryGid: number = 0;/);
  assert.match(cardsSource, /acquireThumbnailImage\(url, gid\)/);
  assert.match(read('components/DownloadRow.ets'), /galleryGid: this\.item\.gid/);
  assert.match(read('components/detail/DetailHeader.ets'), /galleryGid: this\.detail\.gid/);
  assert.match(read('services/EhDownloadManager.ets'), /persistDownloadedGalleryThumbQuietly\(context, detail, downloadDirectory\)/);
  assert.match(read('services/GalleryDetailSupport.ets'), /persistDownloadedGalleryThumbQuietly\(context, detail, item\.archiveUri\)/);
  assert.match(read('services/DownloadMetadataRestore.ets'), /persistDownloadedGalleryThumbQuietly\(context, gallery, restored\[i\]\.directory\)/);

  // Verify thumbnail cache key isolates downloaded galleries from unkeyed online URL misses.
  assert.match(sharedSource, /function thumbnailDecodeCacheKey\(url: string, galleryGid: number = 0\): string/);
  assert.match(sharedSource, /if \(galleryGid > 0 && ehDownloadStore\.getItem\(galleryGid\) !== null\)/);
  assert.match(sharedSource, /export function cacheThumbnailImage\(url: string, onReady\?: \(path: string\) => void, onError\?: \(\) => void,\s*galleryGid: number = 0\): void/);
});

test('writeTextFileAtomicAsync handles short writes and cleans up temporary file on failure', async () => {
  const source = read('services/EhDownloadFileStore.ets');
  const start = source.indexOf('async function writeTextFileAtomicAsync(');
  const end = source.indexOf('\n}\n', start);
  assert.ok(start > 0 && end > start);
  const fnCode = source.slice(start, end + 2)
    .replace(/: (?:fs\.File \| undefined|string|void|number)\b/g, '')
    .replace(/: Promise<void>/g, '');

  const files = new Map();
  const unlinked = [];
  let maxChunk = 5;
  let failWrite = false;
  const openFds = new Map();
  let nextFd = 1;
  const mockFs = {
    OpenMode: { CREATE: 1, TRUNC: 2, READ_WRITE: 4 },
    async open(path) {
      const fd = nextFd++;
      openFds.set(fd, { path, chunks: [] });
      return { fd };
    },
    async write(fd, buf) {
      if (failWrite) return 0;
      const bytes = new Uint8Array(buf);
      const take = Math.min(maxChunk, bytes.byteLength);
      openFds.get(fd).chunks.push(Buffer.from(bytes.slice(0, take)));
      return take;
    },
    async close(file) {
      const entry = openFds.get(file.fd);
      if (entry) {
        files.set(entry.path, Buffer.concat(entry.chunks).toString('utf8'));
        openFds.delete(file.fd);
      }
    },
    async rename(from, to) {
      files.set(to, files.get(from));
      files.delete(from);
    },
    async unlink(path) {
      unlinked.push(path);
      files.delete(path);
    }
  };
  const mockUtil = { TextEncoder: class { encodeInto(str) { return new TextEncoder().encode(str); } } };
  const writeAtomic = Function('fs', 'util', 'let atomicTempFileSequence = 0;\n' + fnCode + '\nreturn writeTextFileAtomicAsync;')(mockFs, mockUtil);

  const payload = JSON.stringify({ title: '测试中文🙂', size: '12.3 MiB' });
  await writeAtomic('/dir/.ehviewer.json', payload);
  assert.equal(files.get('/dir/.ehviewer.json'), payload);
  assert.equal(unlinked.length, 0);

  failWrite = true;
  await assert.rejects(() => writeAtomic('/dir/.ehviewer.json', '{"broken":true}'));
  assert.equal(files.get('/dir/.ehviewer.json'), payload, 'failed write must preserve previous committed file');
  assert.equal(unlinked.length, 1, 'failed write must unlink temporary file');

  // Also verify metadata write serialization and strict GID directory prefix matching exist.
  assert.match(source, /private async runSerializedMetadataWrite<T>\(/);
  assert.match(source, /if \(!\/\^\\d\+\$\/\.test\(prefix\)\)/);
  assert.match(source, /if \(this\.gidDirectoryCacheGeneration !== generation \|\| this\.gidDirectoryCacheRoot !== root\)/);
});
