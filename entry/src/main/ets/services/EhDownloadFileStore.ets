import { isPendingDownloadFile } from './DownloadFileNames';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { zlib } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { GalleryDetail, GalleryInfo, GalleryPage, GalleryPreview, GalleryTagGroup } from '../model/GalleryModels';
import {
  ReaderPageTranslation,
  cloneReaderPageTranslation,
  cloneReaderPageTranslations
} from '../model/ReaderTranslationModels';
import { parseGalleryPageUrl } from './GalleryPageParser';
import { planDownloadPageReuse, spiderPreviewIdentities } from './DownloadPageReuse';
import { ehSettingsStore } from './EhSettingsStore';

interface GalleryMetadata {
  version: number;
  gid: number;
  token: string;
  title: string;
  titleJpn: string;
  thumb: string;
  category: number;
  posted: string;
  uploader: string;
  rating: number;
  pages: number;
  previewPages: number;
  savedAt: number;
  simpleLanguage?: string;
  simpleTags?: string[];
  tagList?: string[];
  detailTags?: GalleryTagGroup[];
  detailLanguage?: string;
  language?: string;
  detailSize?: string;
  size?: string;
  previewSet?: GalleryPreview[];
  readerTranslations?: ReaderPageTranslation[];
}

interface AndroidSpiderInfo {
  gid: number;
  token: string;
  pages: number;
  previewPages: number;
  previewPerPage: number;
}

interface RestoredGalleryData {
  gallery: GalleryInfo;
  total: number;
}

interface PageImageRenamePlan {
  temporaryPath: string;
  pageIndex: number;
  extension: string;
}

export interface RestoredDownloadGallery {
  gallery: GalleryInfo;
  directory: string;
  sourceDirectory?: string;
  fileSize: number;
  finished: number;
  total: number;
  migrated?: boolean;
}

export interface DownloadDirectoryScanResult {
  directories: number;
  files: number;
  bytes: number;
}

export interface DownloadMigrationResult extends DownloadDirectoryScanResult {
  cleanupIncomplete: boolean;
}

interface MigratedDownloadFile {
  source: string;
  target: string;
  size: number;
  mtime: number;
}

export type DownloadMigrationPhase = 'scanning' | 'copying' | 'cleaning';

export interface DownloadMigrationProgress {
  phase: DownloadMigrationPhase;
  files: number;
  bytes: number;
  totalFiles: number;
  totalBytes: number;
}

interface DownloadMigrationProgressState {
  files: number;
  bytes: number;
  totalFiles: number;
  totalBytes: number;
  lastReportedAt: number;
  copiedFiles: MigratedDownloadFile[];
  copiedDirectories: string[];
  onProgress?: (progress: DownloadMigrationProgress) => void;
}

export interface DownloadZipExportResult {
  path: string;
  folders: number;
  files: number;
  bytes: number;
}

export const DOWNLOAD_LOCATION_APP_FILES: string = 'App files';
export const DOWNLOAD_LOCATION_DOWNLOADS: string = 'Downloads';

const SUPPORTED_IMAGE_EXTENSIONS: string[] = ['.jpg', '.jpeg', '.png', '.webp', '.gif'];
const ANDROID_SPIDER_INFO_FILENAME: string = '.ehviewer';
const OHOS_METADATA_FILENAME: string = '.ehviewer.json';
export const GALLERY_THUMBNAIL_FILENAME: string = '.thumb';
const GID_DIRECTORY_CACHE_TTL_MS: number = 30000;
let atomicTempFileSequence: number = 0;

export class EhDownloadFileStore {
  private gidDirectoryCache: Map<number, string> = new Map();
  private gidDirectoryCacheRoot: string = '';
  private gidDirectoryCacheTime: number = 0;
  private gidDirectoryCacheGeneration: number = 0;
  private gidDirectoryScanPromise: Promise<void> | null = null;
  private inFlightThumbSaves: Set<string> = new Set();
  private metadataWriteChains: Map<string, Promise<void>> = new Map();
  appDownloadRoot(context: common.UIAbilityContext): string {
    return context.filesDir + '/downloads';
  }

  rootForLocation(context: common.UIAbilityContext, location: string): string {
    if (normalizeDownloadLocation(location) === DOWNLOAD_LOCATION_DOWNLOADS) {
      return this.publicDownloadRoot(context);
    }
    return this.appDownloadRoot(context);
  }

  publicDownloadRoot(_context: common.UIAbilityContext): string {
    const pickedRoot = ehSettingsStore.getValue('download_public_root_path', '');
    if (pickedRoot.length > 0) {
      const normalized = normalizePublicDownloadRoot(pickedRoot);
      if (normalized !== pickedRoot) {
        if (migrateDuplicatePublicDownloadRoot(pickedRoot, normalized)) {
          ehSettingsStore.setValue('download_public_root_path', normalized);
          return normalized;
        }
        return pickedRoot;
      }
      return normalized;
    }
    throw new Error('Download directory access needs picker selection');
  }

  publicArchiveDownloadRoot(context: common.UIAbilityContext): string {
    const galleryRoot = this.publicDownloadRoot(context);
    if (pathBaseName(galleryRoot).toLowerCase() !== 'ehviewer') {
      return galleryRoot;
    }
    const root = parentPath(galleryRoot);
    return root.length > 0 ? root : galleryRoot;
  }

  rememberPublicDownloadRoot(root: string): void {
    const normalized = normalizePublicDownloadRoot(root);
    if (normalized.length > 0) {
      ehSettingsStore.setValue('download_public_root_path', normalized);
      this.invalidateDirectoryCache();
    }
  }

  canUseLocation(context: common.UIAbilityContext, location: string): boolean {
    try {
      ensureDirectory(this.rootForLocation(context, location));
      return true;
    } catch (error) {
      return false;
    }
  }

  async migrateDownloadLocation(context: common.UIAbilityContext, fromLocation: string,
    toLocation: string, onProgress?: (progress: DownloadMigrationProgress) => void):
    Promise<DownloadMigrationResult> {
    const source = normalizePath(this.rootForLocation(context, fromLocation));
    const target = normalizePath(this.rootForLocation(context, toLocation));
    if (source.length === 0 || target.length === 0 || source === '/' || target === '/') {
      throw new Error('Invalid download migration directory');
    }
    if (source === target || !exists(source)) {
      ensureDirectory(target);
      return { directories: 0, files: 0, bytes: 0, cleanupIncomplete: false };
    }
    if (source.startsWith(target + '/') || target.startsWith(source + '/')) {
      throw new Error('Download migration directories must not overlap');
    }
    ensureDirectory(target);
    if (onProgress !== undefined) {
      onProgress({ phase: 'scanning', files: 0, bytes: 0, totalFiles: 0, totalBytes: 0 });
    }
    const total = await scanDirectoryTreeAsync(source);
    const progressState: DownloadMigrationProgressState = {
      files: 0,
      bytes: 0,
      totalFiles: total.files,
      totalBytes: total.bytes,
      lastReportedAt: 0,
      copiedFiles: [],
      copiedDirectories: [],
      onProgress: onProgress
    };
    reportDownloadMigrationProgress(progressState, true);
    const copied = await copyDirectoryTreeAsync(source, target, progressState);
    if (onProgress !== undefined) {
      onProgress({
        phase: 'cleaning',
        files: copied.files,
        bytes: copied.bytes,
        totalFiles: total.files,
        totalBytes: total.bytes
      });
    }
    // Picker grants access to the contents, not necessarily deletion of the selected root.
    // Cleanup failures must not invalidate a fully copied destination or keep the old location active.
    const cleanupIncomplete = await cleanupMigratedDownloadFiles(progressState, source);
    return { directories: copied.directories, files: copied.files, bytes: copied.bytes,
      cleanupIncomplete: cleanupIncomplete };
  }

  galleryDirectory(context: common.UIAbilityContext, gallery: GalleryInfo): string {
    const root = this.downloadRoot(context);
    return root + '/' + sanitizePathSegment(gallery.gid.toString() + '-' + gallery.title);
  }

  downloadedGalleryDirectory(context: common.UIAbilityContext, gallery: GalleryInfo): string {
    const archiveUri = galleryArchiveUri(gallery);
    if (archiveUri.length > 0 && exists(archiveUri)) {
      return archiveUri;
    }
    const directory = this.galleryDirectory(context, gallery);
    if (exists(directory)) {
      return directory;
    }
    return this.findGalleryDirectoryByGid(context, gallery.gid);
  }

  async exportGalleriesZip(context: common.UIAbilityContext, galleries: GalleryInfo[],
    outputPath: string = ''): Promise<DownloadZipExportResult> {
    if (galleries.length <= 0) {
      throw new Error('No downloads selected');
    }

    const zipPath = outputPath.length > 0 ? outputPath :
      uniqueZipPath(this.zipExportRoot(context), 'EhViewer_downloads_' + zipTimestamp() + '.zip');
    const zipRoot = parentPath(zipPath);
    if (zipRoot.length > 0) {
      ensureDirectory(zipRoot);
    }
    const stagingRoot = context.cacheDir + '/download_zip_export_' + Date.now().toString();
    removeDirectoryTree(stagingRoot);
    ensureDirectory(stagingRoot);

    let folders = 0;
    let files = 0;
    try {
      for (let i = 0; i < galleries.length; i++) {
        const source = this.downloadedGalleryDirectory(context, galleries[i]);
        if (source.length === 0 || !isDirectory(source)) {
          throw new Error('Selected downloaded folders are missing');
        }
        const target = uniqueChildPath(stagingRoot, pathBaseName(source));
        const copied = await copyDirectoryTreeAsync(source, target, null);
        if (copied.files > 0) {
          folders++;
          files += copied.files;
        } else {
          throw new Error('Selected download folder is empty');
        }
      }

      if (folders <= 0 || files <= 0) {
        throw new Error('Selected downloaded folders are missing');
      }

      const options: zlib.Options = {
        level: zlib.CompressLevel.COMPRESS_LEVEL_DEFAULT_COMPRESSION,
        memLevel: zlib.MemLevel.MEM_LEVEL_DEFAULT,
        strategy: zlib.CompressStrategy.COMPRESS_STRATEGY_DEFAULT_STRATEGY
      };
      try {
        removeFileQuietly(zipPath);
        await zlib.compressFile(stagingRoot, zipPath, options);
      } catch (error) {
        removeFileQuietly(zipPath);
        throw new Error('Zip compression failed: ' + String(error));
      }
      const bytes = this.statFileSize(zipPath);
      return {
        path: zipPath,
        folders: folders,
        files: files,
        bytes: bytes
      };
    } finally {
      await removeDirectoryTreeAsync(stagingRoot).catch(() => {});
    }
  }

  findExistingGalleryDirectory(context: common.UIAbilityContext, gallery: GalleryInfo): string {
    const candidates: string[] = [];
    const archiveUri = galleryArchiveUri(gallery);
    appendDirectoryCandidate(candidates, archiveUri);
    appendDirectoryCandidate(candidates, this.galleryDirectory(context, gallery));

    const root = this.downloadRoot(context);
    const prefix = gallery.gid.toString() + '-';
    try {
      const names = fs.listFileSync(root);
      for (let i = 0; i < names.length; i++) {
        if (names[i].startsWith(prefix)) {
          appendDirectoryCandidate(candidates, root + '/' + names[i]);
        }
      }
    } catch (error) {
    }

    let best = '';
    let bestImages = -1;
    let bestBytes = -1;
    for (let i = 0; i < candidates.length; i++) {
      const images = countImageFiles(candidates[i]);
      const bytes = this.directorySizeByPath(candidates[i]);
      if (images > bestImages || (images === bestImages && bytes > bestBytes)) {
        best = candidates[i];
        bestImages = images;
        bestBytes = bytes;
      }
    }
    return best;
  }

  prepareGallery(context: common.UIAbilityContext, detail: GalleryDetail, existingDirectory: string = ''): string {
    const root = this.downloadRoot(context);
    ensureDirectory(root);
    const target = this.galleryDirectory(context, detail);
    const source = existingDirectory.length > 0 && isDirectory(existingDirectory) ? existingDirectory : target;
    const directory = this.moveGalleryToCurrentDirectory(root, detail.gid, source, target);
    ensureDirectory(directory);
    normalizeKnownGalleryImageNames(directory);
    this.rewriteGalleryMetadataByDirectory(directory, detail);
    this.recordDirectoryCacheEntry(detail.gid, directory);
    return directory;
  }

  rewriteGalleryMetadata(context: common.UIAbilityContext, detail: GalleryDetail): string {
    const root = this.downloadRoot(context);
    ensureDirectory(root);
    const directory = this.galleryDirectory(context, detail);
    ensureDirectory(directory);
    this.rewriteGalleryMetadataByDirectory(directory, detail);
    this.recordDirectoryCacheEntry(detail.gid, directory);
    return directory;
  }

  private rewriteGalleryMetadataByDirectory(directory: string, detail: GalleryDetail): void {
    this.rewriteGalleryMetadataForDirectory(directory, detail);
  }

  rewriteGalleryMetadataForDirectory(directory: string, gallery: GalleryInfo): void {
    const previous = readMetadata(directory + '/' + OHOS_METADATA_FILENAME);
    const metadata = buildMergedMetadata(gallery, previous);
    writeTextFile(directory + '/' + OHOS_METADATA_FILENAME, JSON.stringify(metadata));
    writeTextFile(directory + '/' + ANDROID_SPIDER_INFO_FILENAME, createAndroidSpiderInfoFromMetadata(metadata));
  }

  async readGalleryMetadataAsync(context: common.UIAbilityContext, gallery: GalleryInfo,
    archiveUri: string = ''): Promise<GalleryInfo | null> {
    const directory = await this.resolveDownloadedGalleryDirectoryAsync(context, gallery, archiveUri);
    if (directory.length === 0) {
      return null;
    }
    try {
      const metadata = parseMetadata(await fs.readText(directory + '/' + OHOS_METADATA_FILENAME));
      return metadata === null ? null : metadataToGallery(metadata);
    } catch (_error) {
      return null;
    }
  }

  async refreshGalleryMetadataAsync(context: common.UIAbilityContext, gallery: GalleryInfo,
    archiveUri: string = ''): Promise<boolean> {
    const directory = await this.resolveDownloadedGalleryDirectoryAsync(context, gallery, archiveUri);
    if (directory.length === 0) {
      return false;
    }
    return await this.runSerializedMetadataWrite(directory, async (): Promise<boolean> => {
      let previous: GalleryMetadata | null = null;
      try {
        previous = parseMetadata(await fs.readText(directory + '/' + OHOS_METADATA_FILENAME));
      } catch (_error) {
      }
      const metadata = buildMergedMetadata(gallery, previous);
      try {
        await writeTextFileAtomicAsync(directory + '/' + OHOS_METADATA_FILENAME, JSON.stringify(metadata));
        await writeTextFileAtomicAsync(directory + '/' + ANDROID_SPIDER_INFO_FILENAME,
          createAndroidSpiderInfoFromMetadata(metadata));
        return true;
      } catch (_error) {
        return false;
      }
    });
  }

  private async runSerializedMetadataWrite<T>(directory: string, task: () => Promise<T>): Promise<T> {
    const key = normalizePath(directory);
    const previous = this.metadataWriteChains.get(key) ?? Promise.resolve();
    let releaseLock: () => void = () => {};
    const current = new Promise<void>((resolve: () => void) => {
      releaseLock = resolve;
    });
    const chained = previous.then(() => current);
    this.metadataWriteChains.set(key, chained);
    await previous;
    try {
      return await task();
    } finally {
      releaseLock();
      if (this.metadataWriteChains.get(key) === chained) {
        this.metadataWriteChains.delete(key);
      }
    }
  }

  async findGalleryThumbnailAsync(context: common.UIAbilityContext, gallery: GalleryInfo,
    downloadDirectory: string = ''): Promise<string> {
    const directory = downloadDirectory.length > 0 && await isDirectoryAsync(downloadDirectory) ?
      normalizePath(downloadDirectory) : await this.resolveDownloadedGalleryDirectoryAsync(context, gallery);
    if (directory.length === 0) {
      return '';
    }
    const thumbPath = directory + '/' + GALLERY_THUMBNAIL_FILENAME;
    return await isUsableFileAsync(thumbPath) ? thumbPath : '';
  }

  async saveGalleryThumbnailAsync(context: common.UIAbilityContext, gallery: GalleryInfo, sourcePath: string,
    downloadDirectory: string = '', overwrite: boolean = false): Promise<string> {
    if (sourcePath.length === 0 || !await isUsableFileAsync(sourcePath)) {
      return '';
    }
    const directory = downloadDirectory.length > 0 && await isDirectoryAsync(downloadDirectory) ?
      normalizePath(downloadDirectory) : await this.resolveDownloadedGalleryDirectoryAsync(context, gallery);
    if (directory.length === 0) {
      return '';
    }
    const target = directory + '/' + GALLERY_THUMBNAIL_FILENAME;
    if (!overwrite && await isUsableFileAsync(target)) {
      return target;
    }
    if (this.inFlightThumbSaves.has(target)) {
      return '';
    }
    this.inFlightThumbSaves.add(target);
    atomicTempFileSequence++;
    const temporary = target + '.tmp.' + Date.now().toString() + '.' + atomicTempFileSequence.toString();
    try {
      await fs.copyFile(sourcePath, temporary);
      if (!await isUsableFileAsync(temporary)) {
        await fs.unlink(temporary).catch(() => {});
        return '';
      }
      await fs.rename(temporary, target);
      return await isUsableFileAsync(target) ? target : '';
    } catch (_error) {
      await fs.unlink(temporary).catch(() => {});
      return '';
    } finally {
      this.inFlightThumbSaves.delete(target);
    }
  }

  async resolveDownloadedGalleryDirectoryAsync(context: common.UIAbilityContext, gallery: GalleryInfo,
    archiveUriOverride: string = ''): Promise<string> {
    const archiveUri = archiveUriOverride.length > 0 ? archiveUriOverride : galleryArchiveUri(gallery);
    if (archiveUri.length > 0 && await isDirectoryAsync(archiveUri)) {
      const normalized = normalizePath(archiveUri);
      this.recordDirectoryCacheEntry(gallery.gid, normalized);
      return normalized;
    }
    let root = '';
    try {
      root = normalizePath(this.downloadRoot(context));
    } catch (_error) {
      return '';
    }
    const expected = normalizePath(root + '/' + sanitizePathSegment(gallery.gid.toString() + '-' + gallery.title));
    if (await isDirectoryAsync(expected)) {
      this.recordDirectoryCacheEntry(gallery.gid, expected);
      return expected;
    }
    if (gallery.gid <= 0) {
      return '';
    }
    if (this.gidDirectoryCacheRoot === root && Date.now() - this.gidDirectoryCacheTime < GID_DIRECTORY_CACHE_TTL_MS) {
      const cached = this.gidDirectoryCache.get(gallery.gid);
      if (cached !== undefined && await isDirectoryAsync(cached)) {
        return cached;
      }
      if (cached === undefined) {
        return '';
      }
    }
    await this.refreshDirectoryCacheAsync(root);
    const found = this.gidDirectoryCache.get(gallery.gid);
    return found !== undefined && await isDirectoryAsync(found) ? found : '';
  }

  private invalidateDirectoryCache(): void {
    this.gidDirectoryCacheGeneration++;
    this.gidDirectoryCache.clear();
    this.gidDirectoryCacheRoot = '';
    this.gidDirectoryCacheTime = 0;
    this.gidDirectoryScanPromise = null;
  }

  private recordDirectoryCacheEntry(gid: number, directory: string): void {
    if (gid > 0 && directory.length > 0) {
      this.gidDirectoryCache.set(gid, normalizePath(directory));
    }
  }

  private refreshDirectoryCacheAsync(root: string): Promise<void> {
    if (this.gidDirectoryScanPromise !== null && this.gidDirectoryCacheRoot === root) {
      return this.gidDirectoryScanPromise;
    }
    this.gidDirectoryCacheRoot = root;
    const generation = this.gidDirectoryCacheGeneration;
    const scan: Promise<void> = this.scanDirectoryCacheNowAsync(root, generation);
    this.gidDirectoryScanPromise = scan;
    return scan.finally(() => {
      if (this.gidDirectoryScanPromise === scan) {
        this.gidDirectoryScanPromise = null;
      }
    });
  }

  private async scanDirectoryCacheNowAsync(root: string, generation: number): Promise<void> {
    const next: Map<number, string> = new Map();
    try {
      const names = await fs.listFile(root);
      for (let i = 0; i < names.length; i++) {
        const name = names[i];
        const dash = name.indexOf('-');
        if (dash <= 0) {
          continue;
        }
        const prefix = name.substring(0, dash);
        if (!/^\d+$/.test(prefix)) {
          continue;
        }
        const gid = Number.parseInt(prefix, 10);
        if (!Number.isSafeInteger(gid) || gid <= 0) {
          continue;
        }
        const fullPath = root + '/' + name;
        if (!await isDirectoryAsync(fullPath)) {
          continue;
        }
        const existing = next.get(gid);
        if (existing === undefined || fullPath.length > existing.length) {
          next.set(gid, fullPath);
        }
      }
    } catch (_error) {
    }
    if (this.gidDirectoryCacheGeneration !== generation || this.gidDirectoryCacheRoot !== root) {
      return;
    }
    this.gidDirectoryCache = next;
    this.gidDirectoryCacheRoot = root;
    this.gidDirectoryCacheTime = Date.now();
  }

  async savedGalleryPreviews(directory: string, gid: number): Promise<GalleryPreview[]> {
    try {
      const metadata = parseMetadata(await fs.readText(directory + '/' + OHOS_METADATA_FILENAME));
      if (metadata !== null && (metadata.previewSet?.length ?? 0) > 0) return metadata.previewSet ?? [];
    } catch (_error) {}
    try {
      return spiderPreviewIdentities(await fs.readText(directory + '/' + ANDROID_SPIDER_INFO_FILENAME), gid);
    } catch (_error) {
      return [];
    }
  }

  async reuseGalleryPages(sourceDirectory: string, sourcePreviews: GalleryPreview[],
    targetDirectory: string, targetPreviews: GalleryPreview[], stopped: () => boolean): Promise<number> {
    const files = new Map<number, string>();
    let sourceNames: string[] = [];
    try { sourceNames = await fs.listFile(sourceDirectory); } catch (_error) { return 0; }
    for (const name of sourceNames) {
      const match = /^(\d+)\.(jpg|jpeg|png|webp|gif)$/i.exec(name);
      if (match !== null) files.set(Number(match[1]) - 1, name);
    }
    const existing = new Set<number>();
    for (const name of await fs.listFile(targetDirectory)) {
      const match = /^(\d+)\.(jpg|jpeg|png|webp|gif)$/i.exec(name);
      if (match !== null) existing.add(Number(match[1]) - 1);
    }
    let reused = 0;
    for (const copy of planDownloadPageReuse(sourcePreviews, targetPreviews)) {
      if (stopped()) break;
      const name = files.get(copy.sourceIndex);
      if (name === undefined || existing.has(copy.targetIndex)) continue;
      const source = sourceDirectory + '/' + name;
      const extension = name.substring(name.lastIndexOf('.')).toLowerCase();
      const destination = targetDirectory + '/' + pageFileName(copy.targetIndex, extension);
      const temporary = destination + '.reuse';
      try {
        if ((await fs.stat(source)).size <= 0) continue;
        await fs.copyFile(source, temporary);
        await fs.rename(temporary, destination);
        existing.add(copy.targetIndex);
        reused++;
      } catch (_error) {
        try { await fs.unlink(temporary); } catch (_cleanupError) {}
        // A missing or unreadable old page is downloaded normally by the queue.
      }
    }
    return reused;
  }

  getReaderTranslation(context: common.UIAbilityContext, gallery: GalleryInfo,
    pageIndex: number): ReaderPageTranslation | null {
    const directory = this.findExistingGalleryDirectory(context, gallery);
    if (directory.length === 0) {
      return null;
    }
    const metadata = readMetadata(directory + '/' + OHOS_METADATA_FILENAME);
    if (metadata === null || metadata.readerTranslations === undefined) {
      return null;
    }
    const translations = cloneReaderPageTranslations(metadata.readerTranslations);
    for (let i = 0; i < translations.length; i++) {
      if (translations[i].pageIndex === pageIndex) {
        return cloneReaderPageTranslation(translations[i]);
      }
    }
    return null;
  }

  setReaderTranslation(context: common.UIAbilityContext, gallery: GalleryInfo,
    translation: ReaderPageTranslation): boolean {
    const directory = this.findExistingGalleryDirectory(context, gallery);
    if (directory.length === 0) {
      return false;
    }
    const metadataPath = directory + '/' + OHOS_METADATA_FILENAME;
    const metadata = readMetadata(metadataPath);
    if (metadata === null) {
      return false;
    }
    const current = cloneReaderPageTranslations(metadata.readerTranslations);
    const next: ReaderPageTranslation[] = [];
    let replaced = false;
    for (let i = 0; i < current.length; i++) {
      if (current[i].pageIndex === translation.pageIndex) {
        next.push(cloneReaderPageTranslation(translation));
        replaced = true;
      } else {
        next.push(cloneReaderPageTranslation(current[i]));
      }
    }
    if (!replaced) {
      next.push(cloneReaderPageTranslation(translation));
    }
    next.sort((left: ReaderPageTranslation, right: ReaderPageTranslation) => left.pageIndex - right.pageIndex);
    metadata.readerTranslations = next;
    metadata.savedAt = Date.now();
    writeTextFile(metadataPath, JSON.stringify(metadata));
    return true;
  }

  async savePageImage(page: GalleryPage, index: number, cachedPath: string, directory: string,
    stopped: () => boolean): Promise<string> {
    // prepareGallery already created this directory. Do not recreate it after deletion.
    const destination = directory + '/' + pageFileName(index, imageExtension(page, cachedPath));
    const temporary = destination + '.part';
    try {
      await fs.copyFile(cachedPath, temporary);
      if (stopped()) {
        await fs.unlink(temporary).catch(() => {});
        return '';
      }
      await fs.rename(temporary, destination);
    } catch (error) {
      try { await fs.unlink(temporary); } catch (_cleanupError) {}
      throw new Error(String(error));
    }
    return destination;
  }

  findPageImage(context: common.UIAbilityContext, gallery: GalleryInfo, index: number,
    downloadDirectory: string = ''): string {
    const directory = downloadDirectory.length > 0 && isDirectory(downloadDirectory) ?
      downloadDirectory : this.downloadedGalleryDirectory(context, gallery);
    for (let i = 0; i < SUPPORTED_IMAGE_EXTENSIONS.length; i++) {
      const path = directory + '/' + pageFileName(index, SUPPORTED_IMAGE_EXTENSIONS[i]);
      if (exists(path)) {
        return path;
      }
    }
    return '';
  }

  removePageImage(context: common.UIAbilityContext, gallery: GalleryInfo, index: number): DownloadDirectoryScanResult {
    const path = this.findPageImage(context, gallery, index);
    if (path.length === 0) {
      return { directories: 0, files: 0, bytes: 0 };
    }
    return removeDirectoryTree(path);
  }

  listPageImages(context: common.UIAbilityContext, gallery: GalleryInfo): string[] {
    const directory = this.downloadedGalleryDirectory(context, gallery);
    const images: string[] = [];
    try {
      const names = fs.listFileSync(directory);
      names.sort();
      for (let i = 0; i < names.length; i++) {
        if (isSupportedImageFile(names[i])) {
          images.push(directory + '/' + names[i]);
        }
      }
    } catch (error) {
    }
    return images;
  }

  prepareTransferredGallery(context: common.UIAbilityContext, gallery: GalleryInfo): string {
    const root = this.downloadRoot(context);
    ensureDirectory(root);
    const directory = this.galleryDirectory(context, gallery);
    ensureDirectory(directory);
    this.rewriteGalleryMetadataForDirectory(directory, gallery);
    return directory;
  }

  writeTransferredImageChunk(directory: string, fileName: string, offset: number, data: ArrayBuffer): number {
    const safeName = pathBaseName(fileName);
    if (safeName !== fileName || (!isSupportedImageFile(safeName) && safeName !== GALLERY_THUMBNAIL_FILENAME) || offset < 0) {
      throw new Error('Invalid transferred image path');
    }
    ensureDirectory(directory);
    const mode = offset === 0 ?
      fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.READ_WRITE :
      fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE;
    let fd = -1;
    try {
      const file = fs.openSync(directory + '/' + safeName, mode);
      fd = file.fd;
      return fs.writeSync(fd, data, { offset: offset, length: data.byteLength });
    } catch (error) {
      throw new Error('Unable to write transferred image');
    } finally {
      if (fd >= 0) {
        try {
          fs.closeSync(fd);
        } catch (error) {
        }
      }
    }
  }

  listPageImageSlots(context: common.UIAbilityContext, gallery: GalleryInfo, total: number): string[] {
    const count = Math.max(0, total);
    const images: string[] = [];
    for (let i = 0; i < count; i++) {
      images.push(this.findPageImage(context, gallery, i));
    }
    return images;
  }

  directorySize(context: common.UIAbilityContext, gallery: GalleryInfo): number {
    const directory = this.downloadedGalleryDirectory(context, gallery);
    return this.directorySizeByPath(directory);
  }

  restoreDownloadedGalleries(context: common.UIAbilityContext): RestoredDownloadGallery[] {
    const currentLocation = normalizeDownloadLocation(ehSettingsStore.getValue('download_location', DOWNLOAD_LOCATION_APP_FILES));
    if (currentLocation === DOWNLOAD_LOCATION_APP_FILES) {
      return this.restoreAppFileDownloads(context);
    }
    return this.scanRestoredDownloadRoot(this.downloadRoot(context));
  }

  inspectRestoredGalleryDirectory(directory: string): RestoredDownloadGallery | null {
    return this.restoredItemFromDirectory(directory, false, '');
  }

  importGalleryDirectory(context: common.UIAbilityContext, source: string, gallery: GalleryInfo): string {
    const root = this.downloadRoot(context);
    ensureDirectory(root);
    const target = this.galleryDirectory(context, gallery);
    ensureDirectory(target);
    removeGalleryImages(target);
    copyDirectoryTree(source, target);
    normalizeGalleryImageNames(target);
    this.rewriteGalleryMetadataForDirectory(target, gallery);
    return target;
  }

  removeFiles(paths: string[]): number {
    let removed = 0;
    for (let i = 0; i < paths.length; i++) {
      if (!exists(paths[i]) || isDirectory(paths[i])) {
        continue;
      }
      try {
        fs.unlinkSync(paths[i]);
        removed++;
      } catch (error) {
      }
    }
    return removed;
  }

  removeGalleryDirectory(context: common.UIAbilityContext, gallery: GalleryInfo): DownloadDirectoryScanResult {
    this.gidDirectoryCache.delete(gallery.gid);
    return removeDirectoryTree(this.downloadedGalleryDirectory(context, gallery));
  }

  async removeGalleryDirectoryAsync(context: common.UIAbilityContext,
    gallery: GalleryInfo): Promise<DownloadDirectoryScanResult> {
    this.gidDirectoryCache.delete(gallery.gid);
    const directory = this.downloadedGalleryDirectory(context, gallery);
    if (!await fs.access(directory)) {
      return { directories: 0, files: 0, bytes: 0 };
    }
    return await removeDirectoryTreeAsync(directory);
  }

  scanRedundantDirectories(context: common.UIAbilityContext, keepGids: number[]): DownloadDirectoryScanResult {
    return scanRedundantDownloadDirectories(this.downloadRoot(context), keepGids, false);
  }

  async scanRedundantDirectoriesAsync(context: common.UIAbilityContext,
    keepGids: number[]): Promise<DownloadDirectoryScanResult> {
    const root = this.downloadRoot(context);
    let directories = 0;
    let files = 0;
    let bytes = 0;
    const retained = new Set<number>(keepGids);
    try {
      const names = await fs.listFile(root);
      for (let i = 0; i < names.length; i++) {
        const directory = root + '/' + names[i];
        const restored = await readRestoredGalleryAsync(directory, names[i]);
        if (restored === null || retained.has(restored.gallery.gid)) {
          continue;
        }
        try {
          const result = await scanDirectoryTreeAsync(directory);
          directories += result.directories;
          files += result.files;
          bytes += result.bytes;
        } catch (_error) {
          // Downloads can be moved or removed while their size is being refreshed.
        }
      }
    } catch (_error) {
    }
    return { directories: directories, files: files, bytes: bytes };
  }

  cleanRedundantDirectories(context: common.UIAbilityContext, keepGids: number[]): DownloadDirectoryScanResult {
    return scanRedundantDownloadDirectories(this.downloadRoot(context), keepGids, true);
  }

  directorySizeByPath(directory: string): number {
    let total = 0;
    try {
      const names = fs.listFileSync(directory);
      for (let i = 0; i < names.length; i++) {
        const path = directory + '/' + names[i];
        total += this.statFileSize(path);
      }
    } catch (error) {
    }
    return total;
  }

  statFileSize(path: string): number {
    try {
      return fs.statSync(path).size;
    } catch (error) {
      return 0;
    }
  }

  private downloadRoot(context: common.UIAbilityContext): string {
    return this.rootForLocation(context, ehSettingsStore.getValue('download_location', DOWNLOAD_LOCATION_APP_FILES));
  }

  private moveGalleryToCurrentDirectory(root: string, gid: number, source: string, target: string): string {
    const normalizedSource = normalizePath(source);
    const normalizedTarget = normalizePath(target);
    if (normalizedSource !== normalizedTarget && isDirectory(normalizedSource)) {
      normalizeKnownGalleryImageNames(normalizedSource);
      if (isDirectory(normalizedTarget) && countImageFiles(normalizedTarget) === 0 &&
        countImageFiles(normalizedSource) > 0) {
        removeDirectoryTree(normalizedTarget);
      }
      if (!isDirectory(normalizedTarget) && !renameDirectory(normalizedSource, normalizedTarget)) {
        ensureDirectory(normalizedTarget);
        mergeGalleryDirectory(normalizedSource, normalizedTarget);
      } else if (isDirectory(normalizedTarget) && isDirectory(normalizedSource)) {
        mergeGalleryDirectory(normalizedSource, normalizedTarget);
      }
    }

    ensureDirectory(normalizedTarget);
    normalizeKnownGalleryImageNames(normalizedTarget);
    this.mergeOtherGalleryDirectories(root, gid, normalizedTarget);
    return normalizedTarget;
  }

  private mergeOtherGalleryDirectories(root: string, gid: number, target: string): void {
    const prefix = gid.toString() + '-';
    try {
      const names = fs.listFileSync(root);
      for (let i = 0; i < names.length; i++) {
        const candidate = normalizePath(root + '/' + names[i]);
        if (!names[i].startsWith(prefix) || candidate === target || !isDirectory(candidate)) {
          continue;
        }
        normalizeKnownGalleryImageNames(candidate);
        mergeGalleryDirectory(candidate, target);
      }
    } catch (error) {
    }
  }

  private zipExportRoot(context: common.UIAbilityContext): string {
    try {
      return this.publicArchiveDownloadRoot(context);
    } catch (error) {
      throw new Error('Zip export needs Downloads access. Set Settings > EH > Download location to Downloads first.');
    }
  }

  private findGalleryDirectoryByGid(context: common.UIAbilityContext, gid: number): string {
    const root = this.downloadRoot(context);
    const prefix = gid.toString() + '-';
    try {
      const names = fs.listFileSync(root);
      let best = '';
      for (let i = 0; i < names.length; i++) {
        const path = root + '/' + names[i];
        if (names[i].startsWith(prefix) && isDirectory(path) && names[i].length > best.length) {
          best = path;
        }
      }
      return best;
    } catch (error) {
      return '';
    }
  }

  private restoreAppFileDownloads(context: common.UIAbilityContext): RestoredDownloadGallery[] {
    const appRoot = this.appDownloadRoot(context);
    ensureDirectory(appRoot);
    const appItems = this.scanRestoredDownloadRoot(appRoot);
    const publicItems = this.scanPublicDownloadedGalleries(context);
    if (publicItems.length <= 0) {
      return appItems;
    }

    const merged: RestoredDownloadGallery[] = [];
    for (let i = 0; i < appItems.length; i++) {
      merged.push(appItems[i]);
    }

    for (let i = 0; i < publicItems.length; i++) {
      this.mergePublicDownloadIntoApp(appRoot, merged, publicItems[i]);
    }
    return merged;
  }

  private scanPublicDownloadedGalleries(context: common.UIAbilityContext): RestoredDownloadGallery[] {
    try {
      const publicRoot = this.publicDownloadRoot(context);
      return this.scanRestoredDownloadRoot(publicRoot);
    } catch (error) {
      return [];
    }
  }

  private mergePublicDownloadIntoApp(appRoot: string, appItems: RestoredDownloadGallery[],
    publicItem: RestoredDownloadGallery): void {
    const existingIndex = restoredIndexByGid(appItems, publicItem.gallery.gid);
    if (existingIndex >= 0 && appItems[existingIndex].fileSize >= publicItem.fileSize) {
      removeDirectoryTree(publicItem.directory);
      return;
    }

    const target = uniqueChildPath(appRoot, pathBaseName(publicItem.directory));

    const copied = copyDirectoryTree(publicItem.directory, target);
    if (copied.files <= 0) {
      return;
    }
    removeDirectoryTree(publicItem.directory);
    if (existingIndex >= 0) {
      removeDirectoryTree(appItems[existingIndex].directory);
    }
    const migrated = this.restoredItemFromDirectory(target, true, publicItem.directory);
    if (migrated === null) {
      return;
    }
    if (existingIndex >= 0) {
      appItems[existingIndex] = migrated;
    } else {
      appItems.push(migrated);
    }
  }

  private scanRestoredDownloadRoot(root: string): RestoredDownloadGallery[] {
    const restored: RestoredDownloadGallery[] = [];
    try {
      const names = fs.listFileSync(root);
      for (let i = 0; i < names.length; i++) {
        const item = this.restoredItemFromDirectory(root + '/' + names[i], false, '');
        if (item !== null) {
          restored.push(item);
        }
      }
    } catch (error) {
    }
    return restored;
  }

  private restoredItemFromDirectory(directory: string, migrated: boolean,
    sourceDirectory: string): RestoredDownloadGallery | null {
    const restoredGallery = readRestoredGallery(directory, pathBaseName(directory));
    if (restoredGallery === null) {
      return null;
    }
    return {
      gallery: restoredGallery.gallery,
      directory: directory,
      sourceDirectory: sourceDirectory.length > 0 ? sourceDirectory : undefined,
      fileSize: this.directorySizeByPath(directory),
      finished: countImageFiles(directory),
      total: Math.max(0, restoredGallery.total),
      migrated: migrated
    };
  }
}

function normalizePublicDownloadRoot(path: string): string {
  const normalized = normalizePath(path);
  const duplicateSuffix = '/ehviewer/ehviewer';
  if (normalized.toLowerCase().endsWith(duplicateSuffix)) {
    return normalized.substring(0, normalized.length - '/EhViewer'.length);
  }
  return normalized;
}

function migrateDuplicatePublicDownloadRoot(source: string, target: string): boolean {
  if (source === target || !isDirectory(source)) {
    return true;
  }
  try {
    ensureDirectory(target);
    const names = fs.listFileSync(source);
    for (let i = 0; i < names.length; i++) {
      const sourcePath = source + '/' + names[i];
      const targetPath = uniqueChildPath(target, names[i]);
      if (isDirectory(sourcePath)) {
        fs.moveDirSync(sourcePath, targetPath);
      } else {
        fs.moveFileSync(sourcePath, targetPath);
      }
    }
    fs.rmdirSync(source);
    return true;
  } catch (error) {
    return false;
  }
}

function restoredIndexByGid(items: RestoredDownloadGallery[], gid: number): number {
  for (let i = 0; i < items.length; i++) {
    if (items[i].gallery.gid === gid) {
      return i;
    }
  }
  return -1;
}

function scanRedundantDownloadDirectories(root: string, keepGids: number[], shouldRemove: boolean): DownloadDirectoryScanResult {
  let directories = 0;
  let files = 0;
  let bytes = 0;
  try {
    const names = fs.listFileSync(root);
    for (let i = 0; i < names.length; i++) {
      const directory = root + '/' + names[i];
      const restoredGallery = readRestoredGallery(directory, names[i]);
      if (restoredGallery === null || containsNumber(keepGids, restoredGallery.gallery.gid)) {
        continue;
      }
      const result = shouldRemove ? removeDirectoryTree(directory) : scanDirectoryTree(directory);
      directories += result.directories;
      files += result.files;
      bytes += result.bytes;
    }
  } catch (error) {
  }
  return { directories: directories, files: files, bytes: bytes };
}

function normalizeDownloadLocation(location: string): string {
  return location === DOWNLOAD_LOCATION_DOWNLOADS ? DOWNLOAD_LOCATION_DOWNLOADS : DOWNLOAD_LOCATION_APP_FILES;
}

function createMetadata(gallery: GalleryInfo,
  readerTranslations: ReaderPageTranslation[] | undefined = undefined): GalleryMetadata {
  const detail = gallery as GalleryDetail;
  const tags = galleryDetailTags(gallery);
  const language = galleryDetailLanguage(gallery);
  const size = galleryDetailSize(gallery);
  return {
    version: 1,
    gid: gallery.gid,
    token: gallery.token,
    title: gallery.title,
    titleJpn: gallery.titleJpn === undefined ? '' : gallery.titleJpn,
    thumb: gallery.thumb === undefined ? '' : gallery.thumb,
    category: gallery.category,
    posted: gallery.posted === undefined ? '' : gallery.posted,
    uploader: gallery.uploader === undefined ? '' : gallery.uploader,
    rating: gallery.rating,
    pages: gallery.pages,
    previewPages: detail.previewPages === undefined ? 0 : detail.previewPages,
    savedAt: Date.now(),
    simpleLanguage: gallery.simpleLanguage,
    simpleTags: cloneStringArray(gallery.simpleTags),
    tagList: cloneStringArray(gallery.tagList),
    detailTags: cloneGalleryTagGroups(tags),
    detailLanguage: language,
    language: detail.language,
    detailSize: size,
    size: detail.size !== undefined && detail.size.length > 0 ? detail.size : size,
    previewSet: cloneGalleryPreviews(detail.previewSet),
    readerTranslations: cloneReaderPageTranslations(readerTranslations)
  };
}

function buildMergedMetadata(gallery: GalleryInfo, previous: GalleryMetadata | null): GalleryMetadata {
  const metadata = createMetadata(gallery, previous === null ? undefined : previous.readerTranslations);
  if (previous !== null) {
    if (metadata.titleJpn.length === 0 && previous.titleJpn.length > 0) metadata.titleJpn = previous.titleJpn;
    if (metadata.thumb.length === 0 && previous.thumb.length > 0) metadata.thumb = previous.thumb;
    if (metadata.posted.length === 0 && previous.posted.length > 0) metadata.posted = previous.posted;
    if (metadata.uploader.length === 0 && previous.uploader.length > 0) metadata.uploader = previous.uploader;
    if (metadata.pages <= 0) metadata.pages = previous.pages;
    if (metadata.previewPages <= 0) metadata.previewPages = previous.previewPages;
    if ((metadata.detailTags === undefined || metadata.detailTags.length === 0) &&
      previous.detailTags !== undefined && previous.detailTags.length > 0) {
      metadata.detailTags = cloneGalleryTagGroups(previous.detailTags);
    }
    if ((metadata.detailLanguage === undefined || metadata.detailLanguage.length === 0)) {
      const previousLanguage = previous.detailLanguage === undefined ? previous.language : previous.detailLanguage;
      if (previousLanguage !== undefined && previousLanguage.length > 0) {
        metadata.detailLanguage = previousLanguage;
        if (metadata.language === undefined || metadata.language.length === 0) {
          metadata.language = previousLanguage;
        }
      }
    }
    if ((metadata.detailSize === undefined || metadata.detailSize.length === 0)) {
      const previousSize = previous.detailSize === undefined ? previous.size : previous.detailSize;
      if (previousSize !== undefined && previousSize.length > 0) {
        metadata.detailSize = previousSize;
        if (metadata.size === undefined || metadata.size.length === 0) {
          metadata.size = previousSize;
        }
      }
    }
  }
  const previews = new Map<number, GalleryPreview>();
  for (const preview of (previous?.previewSet ?? []).concat(metadata.previewSet ?? [])) {
    if (metadata.pages <= 0 || preview.index < metadata.pages) previews.set(preview.index, preview);
  }
  metadata.previewSet = Array.from(previews.values()).sort((a: GalleryPreview, b: GalleryPreview) => a.index - b.index);
  return metadata;
}

function readRestoredGallery(directory: string, directoryName: string): RestoredGalleryData | null {
  const metadata = readMetadata(directory + '/' + OHOS_METADATA_FILENAME);
  if (metadata !== null) {
    writeTextFileQuietly(directory + '/' + ANDROID_SPIDER_INFO_FILENAME, createAndroidSpiderInfoFromMetadata(metadata));
    return {
      gallery: metadataToGallery(metadata),
      total: metadata.pages
    };
  }

  const oldJsonMetadata = readMetadata(directory + '/' + ANDROID_SPIDER_INFO_FILENAME);
  if (oldJsonMetadata !== null) {
    writeTextFileQuietly(directory + '/' + ANDROID_SPIDER_INFO_FILENAME, createAndroidSpiderInfoFromMetadata(oldJsonMetadata));
    writeTextFileQuietly(directory + '/' + OHOS_METADATA_FILENAME, JSON.stringify(oldJsonMetadata));
    return {
      gallery: metadataToGallery(oldJsonMetadata),
      total: oldJsonMetadata.pages
    };
  }

  const spiderInfo = readAndroidSpiderInfo(directory + '/' + ANDROID_SPIDER_INFO_FILENAME);
  if (spiderInfo === null) {
    return null;
  }
  return {
    gallery: spiderInfoToGallery(spiderInfo, directoryName),
    total: spiderInfo.pages
  };
}

// Statistics must neither migrate metadata nor block the UI with synchronous reads/writes.
async function readRestoredGalleryAsync(directory: string, directoryName: string): Promise<RestoredGalleryData | null> {
  for (const name of [OHOS_METADATA_FILENAME, ANDROID_SPIDER_INFO_FILENAME]) {
    try {
      const metadata = parseMetadata(await fs.readText(directory + '/' + name));
      if (metadata !== null) {
        return { gallery: metadataToGallery(metadata), total: metadata.pages };
      }
    } catch (_error) {
    }
  }
  try {
    const spiderInfo = parseAndroidSpiderInfo(await fs.readText(directory + '/' + ANDROID_SPIDER_INFO_FILENAME));
    return spiderInfo === null ? null : {
      gallery: spiderInfoToGallery(spiderInfo, directoryName), total: spiderInfo.pages
    };
  } catch (_error) {
    return null;
  }
}

function createAndroidSpiderInfoFromMetadata(metadata: GalleryMetadata): string {
  const lines: string[] = [];
  lines.push('VERSION2');
  lines.push('00000000');
  lines.push(metadata.gid.toString());
  lines.push(metadata.token);
  lines.push('1');
  lines.push(Math.max(0, metadata.previewPages).toString());
  lines.push(Math.ceil((metadata.previewSet?.length ?? 0) / Math.max(1, metadata.previewPages)).toString());
  lines.push(Math.max(0, metadata.pages).toString());
  for (const preview of metadata.previewSet ?? []) {
    const page = parseGalleryPageUrl(preview.pageUrl);
    if (page !== null) lines.push(preview.index.toString() + ' ' + page.pageToken);
  }
  return lines.join('\n') + '\n';
}

function readMetadata(path: string): GalleryMetadata | null {
  try {
    return parseMetadata(fs.readTextSync(path));
  } catch (error) {
    return null;
  }
}

function parseMetadata(text: string): GalleryMetadata | null {
  try {
    const parsed = JSON.parse(text) as GalleryMetadata;
    if (parsed.gid <= 0 || parsed.token === undefined || parsed.token.length === 0 ||
      parsed.title === undefined || parsed.title.length === 0) {
      return null;
    }
    return parsed;
  } catch (error) {
    return null;
  }
}

function readAndroidSpiderInfo(path: string): AndroidSpiderInfo | null {
  try {
    return parseAndroidSpiderInfo(fs.readTextSync(path));
  } catch (error) {
    return null;
  }
}

function parseAndroidSpiderInfo(text: string): AndroidSpiderInfo | null {
  try {
    const lines = text.split(/\r?\n/);
    if (lines.length < 7) {
      return null;
    }
    let offset = 0;
    let version = 1;
    if (lines[0].startsWith('VERSION')) {
      version = parseInteger(lines[0].substring('VERSION'.length), -1);
      offset = 1;
    }
    if (version !== 1 && version !== 2) {
      return null;
    }
    if (lines.length <= offset + 6) {
      return null;
    }

    const gid = parseInteger(lines[offset + 1], -1);
    const token = lines[offset + 2];
    const previewPages = parseInteger(lines[offset + 4], 0);
    const previewPerPage = version === 2 ? parseInteger(lines[offset + 5], 0) : 0;
    const pages = parseInteger(lines[offset + 6], -1);
    if (gid <= 0 || token.length === 0 || pages <= 0) {
      return null;
    }
    return {
      gid: gid,
      token: token,
      pages: pages,
      previewPages: previewPages,
      previewPerPage: previewPerPage
    };
  } catch (error) {
    return null;
  }
}

function metadataToGallery(metadata: GalleryMetadata): GalleryInfo {
  return {
    gid: metadata.gid,
    token: metadata.token,
    title: metadata.title,
    titleJpn: metadata.titleJpn,
    thumb: metadata.thumb,
    category: metadata.category,
    posted: metadata.posted,
    uploader: metadata.uploader,
    rating: metadata.rating,
    rated: false,
    simpleLanguage: metadata.simpleLanguage,
    simpleTags: cloneStringArray(metadata.simpleTags),
    pages: metadata.pages,
    thumbWidth: 0,
    thumbHeight: 0,
    favoriteSlot: -1,
    favoriteName: '',
    tagList: cloneStringArray(metadata.tagList),
    detailTags: cloneGalleryTagGroups(metadata.detailTags),
    detailLanguage: metadata.detailLanguage === undefined ? metadata.language : metadata.detailLanguage,
    detailSize: metadata.detailSize === undefined ? metadata.size : metadata.detailSize
  };
}

function galleryDetailTags(item: GalleryInfo): GalleryTagGroup[] | undefined {
  const detail = item as GalleryDetail;
  if (detail.tags !== undefined && Array.isArray(detail.tags) && detail.tags.length > 0) {
    return detail.tags;
  }
  return item.detailTags;
}

function galleryDetailLanguage(item: GalleryInfo): string | undefined {
  const detail = item as GalleryDetail;
  if (detail.language !== undefined && detail.language.length > 0) {
    return detail.language;
  }
  return item.detailLanguage;
}

function galleryDetailSize(item: GalleryInfo): string | undefined {
  const detail = item as GalleryDetail;
  if (detail.size !== undefined && detail.size.length > 0) {
    return detail.size;
  }
  if (item.detailSize !== undefined && item.detailSize.length > 0) {
    return item.detailSize;
  }
  return undefined;
}

function cloneStringArray(values: string[] | undefined): string[] | undefined {
  if (values === undefined || !Array.isArray(values)) {
    return undefined;
  }
  const cloned: string[] = [];
  for (let i = 0; i < values.length; i++) {
    cloned.push(values[i]);
  }
  return cloned;
}

function cloneGalleryTagGroups(groups: GalleryTagGroup[] | undefined): GalleryTagGroup[] | undefined {
  if (groups === undefined || !Array.isArray(groups)) {
    return undefined;
  }
  const cloned: GalleryTagGroup[] = [];
  for (let i = 0; i < groups.length; i++) {
    cloned.push({
      namespace: groups[i].namespace,
      tags: cloneStringArray(groups[i].tags) ?? []
    });
  }
  return cloned;
}

function cloneGalleryPreviews(previews: GalleryPreview[] | undefined): GalleryPreview[] | undefined {
  if (previews === undefined || !Array.isArray(previews)) {
    return undefined;
  }
  const cloned: GalleryPreview[] = [];
  for (let i = 0; i < previews.length; i++) {
    cloned.push({
      index: previews[i].index,
      pageUrl: previews[i].pageUrl,
      imageUrl: previews[i].imageUrl,
      width: previews[i].width,
      height: previews[i].height,
      xOffset: previews[i].xOffset,
      yOffset: previews[i].yOffset
    });
  }
  return cloned;
}

function spiderInfoToGallery(info: AndroidSpiderInfo, directoryName: string): GalleryInfo {
  return {
    gid: info.gid,
    token: info.token,
    title: titleFromDirectoryName(directoryName, info.gid),
    titleJpn: '',
    thumb: '',
    category: 0,
    posted: '',
    uploader: '',
    rating: 0,
    rated: false,
    pages: info.pages,
    thumbWidth: 0,
    thumbHeight: 0,
    favoriteSlot: -1,
    favoriteName: ''
  };
}

function titleFromDirectoryName(name: string, gid: number): string {
  const prefix = gid.toString() + '-';
  if (name.startsWith(prefix) && name.length > prefix.length) {
    return name.substring(prefix.length);
  }
  return name.length > 0 ? name : gid.toString();
}

function parseInteger(value: string, fallback: number): number {
  const parsed = Number.parseInt(value);
  return Number.isNaN(parsed) ? fallback : parsed;
}

function countImageFiles(directory: string): number {
  let count = 0;
  try {
    const names = fs.listFileSync(directory);
    for (let i = 0; i < names.length; i++) {
      if (isSupportedImageFile(names[i])) {
        count++;
      }
    }
  } catch (error) {
  }
  return count;
}

function isSupportedImageFile(name: string): boolean {
  const lower = name.toLowerCase();
  for (let i = 0; i < SUPPORTED_IMAGE_EXTENSIONS.length; i++) {
    if (lower.endsWith(SUPPORTED_IMAGE_EXTENSIONS[i])) {
      return true;
    }
  }
  return false;
}

function containsNumber(values: number[], value: number): boolean {
  for (let i = 0; i < values.length; i++) {
    if (values[i] === value) {
      return true;
    }
  }
  return false;
}

function appendDirectoryCandidate(candidates: string[], path: string): void {
  if (path.length === 0 || !isDirectory(path)) {
    return;
  }
  for (let i = 0; i < candidates.length; i++) {
    if (candidates[i] === path) {
      return;
    }
  }
  candidates.push(path);
}

function renameDirectory(source: string, target: string): boolean {
  if (source === target && isDirectory(source)) {
    return true;
  }
  try {
    fs.renameSync(source, target);
    return isDirectory(target);
  } catch (error) {
    return false;
  }
}

function mergeGalleryDirectory(source: string, target: string): boolean {
  if (source === target || !isDirectory(source)) {
    return true;
  }
  ensureDirectory(target);
  normalizeKnownGalleryImageNames(source);
  normalizeKnownGalleryImageNames(target);
  let complete = true;
  try {
    const names = fs.listFileSync(source);
    for (let i = 0; i < names.length; i++) {
      const sourcePath = source + '/' + names[i];
      if (names[i] === ANDROID_SPIDER_INFO_FILENAME || names[i] === OHOS_METADATA_FILENAME) {
        continue;
      }
      if (names[i] === GALLERY_THUMBNAIL_FILENAME) {
        const thumbTarget = target + '/' + GALLERY_THUMBNAIL_FILENAME;
        if (!exists(thumbTarget) || fileSize(thumbTarget) <= 0) {
          if (!copyFileVerified(sourcePath, thumbTarget)) {
            complete = false;
          }
        }
        continue;
      }
      if (isDirectory(sourcePath)) {
        const childTarget = uniqueChildPath(target, names[i]);
        const sourceScan = scanDirectoryTree(sourcePath);
        const copied = copyDirectoryTree(sourcePath, childTarget);
        if (copied.files < sourceScan.files) {
          complete = false;
        }
        continue;
      }
      if (isSupportedImageFile(names[i])) {
        if (!mergeGalleryImageFile(sourcePath, target, names[i])) {
          complete = false;
        }
        continue;
      }
      const targetPath = exists(target + '/' + names[i]) ? uniqueChildPath(target, names[i]) : target + '/' + names[i];
      if (!copyFileVerified(sourcePath, targetPath)) {
        complete = false;
      }
    }
  } catch (error) {
    complete = false;
  }
  if (complete) {
    removeDirectoryTree(source);
  }
  return complete;
}

function mergeGalleryImageFile(sourcePath: string, targetDirectory: string, sourceName: string): boolean {
  const pageIndex = canonicalPageImageIndex(sourceName);
  let targetPath = targetDirectory + '/' + sourceName;
  if (pageIndex >= 0) {
    const existing = findCanonicalPageImage(targetDirectory, pageIndex);
    if (existing.length > 0) {
      if (fileSize(sourcePath) <= fileSize(existing)) {
        return true;
      }
      targetPath = targetDirectory + '/' + pageFileName(pageIndex, supportedImageExtension(sourceName));
      if (!copyFileVerified(sourcePath, targetPath)) {
        return false;
      }
      if (existing !== targetPath) {
        removeFileQuietly(existing);
      }
      return true;
    }
  } else if (exists(targetPath) && fileSize(sourcePath) <= fileSize(targetPath)) {
    return true;
  }
  return copyFileVerified(sourcePath, targetPath);
}

function copyFileVerified(source: string, target: string): boolean {
  try {
    fs.copyFileSync(source, target);
    return exists(target) && fileSize(target) === fileSize(source);
  } catch (error) {
    return false;
  }
}

function fileSize(path: string): number {
  try {
    return fs.statSync(path).size;
  } catch (error) {
    return 0;
  }
}

function normalizeKnownGalleryImageNames(directory: string): void {
  try {
    const names = fs.listFileSync(directory).filter((name: string) => isSupportedImageFile(name));
    const numericNames: string[] = [];
    let zeroBasedPadded = false;
    let zeroBasedUnpadded = false;
    for (let i = 0; i < names.length; i++) {
      const number = numericImageFileNumber(names[i]);
      if (number < 0) {
        continue;
      }
      numericNames.push(names[i]);
      if (number === 0) {
        if (numericImageStemLength(names[i]) === 8) {
          zeroBasedPadded = true;
        } else {
          zeroBasedUnpadded = true;
        }
      }
    }

    const plans: PageImageRenamePlan[] = [];
    const marker = '.__ehviewer_normalize_' + Date.now().toString() + '_';
    for (let i = 0; i < numericNames.length; i++) {
      const number = numericImageFileNumber(numericNames[i]);
      const padded = numericImageStemLength(numericNames[i]) === 8;
      const zeroBased = padded ? zeroBasedPadded : zeroBasedUnpadded;
      const pageIndex = zeroBased ? number : number - 1;
      if (pageIndex < 0) {
        continue;
      }
      const extension = supportedImageExtension(numericNames[i]);
      const targetName = pageFileName(pageIndex, extension);
      if (numericNames[i] === targetName) {
        continue;
      }
      const temporaryPath = directory + '/' + marker + i.toString() + extension;
      try {
        fs.renameSync(directory + '/' + numericNames[i], temporaryPath);
        plans.push({ temporaryPath: temporaryPath, pageIndex: pageIndex, extension: extension });
      } catch (error) {
      }
    }

    for (let i = 0; i < plans.length; i++) {
      storeNormalizedPageImage(directory, plans[i]);
    }
  } catch (error) {
  }
}

function storeNormalizedPageImage(directory: string, plan: PageImageRenamePlan): void {
  const existing = findCanonicalPageImage(directory, plan.pageIndex);
  if (existing.length > 0 && fileSize(existing) >= fileSize(plan.temporaryPath)) {
    removeFileQuietly(plan.temporaryPath);
    return;
  }
  const target = directory + '/' + pageFileName(plan.pageIndex, plan.extension);
  try {
    if (existing === target) {
      if (copyFileVerified(plan.temporaryPath, target)) {
        removeFileQuietly(plan.temporaryPath);
      }
      return;
    }
    if (exists(target)) {
      removeFileQuietly(target);
    }
    fs.renameSync(plan.temporaryPath, target);
    if (existing.length > 0) {
      removeFileQuietly(existing);
    }
  } catch (error) {
    if (copyFileVerified(plan.temporaryPath, target)) {
      removeFileQuietly(plan.temporaryPath);
      if (existing.length > 0 && existing !== target) {
        removeFileQuietly(existing);
      }
    }
  }
}

function numericImageFileNumber(name: string): number {
  const extension = supportedImageExtension(name);
  const stem = name.substring(0, name.length - extension.length);
  if (!/^\d+$/.test(stem)) {
    return -1;
  }
  const value = Number.parseInt(stem, 10);
  return Number.isFinite(value) ? value : -1;
}

function numericImageStemLength(name: string): number {
  const extension = supportedImageExtension(name);
  return Math.max(0, name.length - extension.length);
}

function canonicalPageImageIndex(name: string): number {
  const extension = supportedImageExtension(name);
  const stem = name.substring(0, name.length - extension.length);
  if (!/^\d{8}$/.test(stem)) {
    return -1;
  }
  const value = Number.parseInt(stem, 10);
  return Number.isFinite(value) && value > 0 ? value - 1 : -1;
}

function findCanonicalPageImage(directory: string, pageIndex: number): string {
  for (let i = 0; i < SUPPORTED_IMAGE_EXTENSIONS.length; i++) {
    const path = directory + '/' + pageFileName(pageIndex, SUPPORTED_IMAGE_EXTENSIONS[i]);
    if (exists(path)) {
      return path;
    }
  }
  return '';
}

function normalizeGalleryImageNames(directory: string): void {
  try {
    const names = fs.listFileSync(directory).filter((name: string) => isSupportedImageFile(name));
    names.sort((left: string, right: string) => left.localeCompare(right, undefined, { numeric: true }));
    const temporaryPaths: string[] = [];
    const extensions: string[] = [];
    const marker = '.__ehviewer_import_' + Date.now().toString() + '_';
    for (let i = 0; i < names.length; i++) {
      const extension = supportedImageExtension(names[i]);
      const temporary = directory + '/' + marker + i.toString() + extension;
      fs.moveFileSync(directory + '/' + names[i], temporary);
      temporaryPaths.push(temporary);
      extensions.push(extension);
    }
    for (let i = 0; i < temporaryPaths.length; i++) {
      const target = directory + '/' + pageFileName(i, extensions[i]);
      removeFileQuietly(target);
      fs.moveFileSync(temporaryPaths[i], target);
    }
  } catch (error) {
  }
}

function removeGalleryImages(directory: string): void {
  try {
    const names = fs.listFileSync(directory);
    for (let i = 0; i < names.length; i++) {
      if (isSupportedImageFile(names[i])) {
        removeFileQuietly(directory + '/' + names[i]);
      }
    }
  } catch (error) {
  }
}

function supportedImageExtension(name: string): string {
  const lower = name.toLowerCase();
  for (let i = 0; i < SUPPORTED_IMAGE_EXTENSIONS.length; i++) {
    if (lower.endsWith(SUPPORTED_IMAGE_EXTENSIONS[i])) {
      return SUPPORTED_IMAGE_EXTENSIONS[i];
    }
  }
  return '.jpg';
}

function galleryArchiveUri(gallery: GalleryInfo): string {
  const downloadInfo = gallery as DownloadArchiveLocation;
  if (downloadInfo.archiveUri !== undefined && downloadInfo.archiveUri.length > 0) {
    return downloadInfo.archiveUri;
  }
  return '';
}

interface DownloadArchiveLocation extends GalleryInfo {
  archiveUri?: string;
}

function sanitizePathSegment(value: string): string {
  let result = value
    .replace(/[\\/:*?"<>|]/g, '_')
    .replace(/\s+/g, ' ')
    .trim();
  if (result.length === 0) {
    result = 'gallery';
  }
  if (result.length > 120) {
    result = result.substring(0, 120).trim();
  }
  return result;
}

function pathBaseName(path: string): string {
  const normalized = normalizePath(path);
  const index = normalized.lastIndexOf('/');
  if (index >= 0 && index < normalized.length - 1) {
    return normalized.substring(index + 1);
  }
  return normalized.length > 0 ? normalized : 'downloads';
}

function uniqueChildPath(parent: string, childName: string): string {
  const safeName = sanitizePathSegment(childName);
  let candidate = parent + '/' + safeName;
  let index = 2;
  while (exists(candidate)) {
    candidate = parent + '/' + safeName + '-' + index.toString();
    index++;
  }
  return candidate;
}

function uniqueZipPath(parent: string, fileName: string): string {
  const dot = fileName.toLowerCase().endsWith('.zip') ? fileName.length - 4 : fileName.length;
  const base = sanitizePathSegment(fileName.substring(0, dot));
  let candidate = parent + '/' + base + '.zip';
  let index = 2;
  while (exists(candidate)) {
    candidate = parent + '/' + base + '-' + index.toString() + '.zip';
    index++;
  }
  return candidate;
}

function parentPath(path: string): string {
  const slash = path.lastIndexOf('/');
  if (slash <= 0) {
    return '';
  }
  return path.substring(0, slash);
}

function removeFileQuietly(path: string): void {
  try {
    fs.unlinkSync(path);
  } catch (error) {
  }
}

function zipTimestamp(): string {
  const date = new Date();
  return date.getFullYear().toString() + padTwoDigits(date.getMonth() + 1) + padTwoDigits(date.getDate()) + '_' +
    padTwoDigits(date.getHours()) + padTwoDigits(date.getMinutes()) + padTwoDigits(date.getSeconds());
}

function padTwoDigits(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

function pageFileName(index: number, extension: string): string {
  let value = Math.max(0, index + 1).toString();
  while (value.length < 8) {
    value = '0' + value;
  }
  return value + extension;
}

function imageExtension(page: GalleryPage, cachedPath: string): string {
  const source = cachedPath.length > 0 ? cachedPath : (page.originImageUrl.length > 0 ? page.originImageUrl : page.imageUrl);
  const clean = source.split('?')[0].toLowerCase();
  const dot = clean.lastIndexOf('.');
  if (dot >= 0) {
    const extension = clean.substring(dot);
    for (let i = 0; i < SUPPORTED_IMAGE_EXTENSIONS.length; i++) {
      if (extension === SUPPORTED_IMAGE_EXTENSIONS[i]) {
        return extension;
      }
    }
  }
  return '.jpg';
}

function ensureDirectory(path: string): void {
  if (exists(path)) {
    return;
  }
  try {
    fs.mkdirSync(path);
  } catch (error) {
  }
}

function writeTextFile(path: string, value: string): void {
  let fd = -1;
  try {
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.READ_WRITE);
    fd = file.fd;
    fs.writeSync(fd, value);
  } catch (error) {
    throw new Error(String(error));
  } finally {
    if (fd >= 0) {
      try {
        fs.closeSync(fd);
      } catch (error) {
      }
    }
  }
}

function writeTextFileQuietly(path: string, value: string): void {
  try {
    writeTextFile(path, value);
  } catch (error) {
  }
}

function exists(path: string): boolean {
  try {
    return fs.accessSync(path);
  } catch (error) {
    return false;
  }
}

function isDirectory(path: string): boolean {
  try {
    return fs.statSync(path).isDirectory();
  } catch (error) {
    return false;
  }
}

async function isDirectoryAsync(path: string): Promise<boolean> {
  if (path.length === 0) {
    return false;
  }
  try {
    return (await fs.stat(path)).isDirectory();
  } catch (_error) {
    return false;
  }
}

async function isUsableFileAsync(path: string): Promise<boolean> {
  if (path.length === 0) {
    return false;
  }
  try {
    const stat = await fs.stat(path);
    return stat.isFile() && stat.size > 0;
  } catch (_error) {
    return false;
  }
}

async function writeTextFileAtomicAsync(path: string, value: string): Promise<void> {
  atomicTempFileSequence++;
  const temporary = path + '.tmp.' + Date.now().toString() + '.' + atomicTempFileSequence.toString();
  let file: fs.File | undefined = undefined;
  try {
    file = await fs.open(temporary, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.READ_WRITE);
    const encoder = new util.TextEncoder();
    for (let start = 0; start < value.length;) {
      let end = Math.min(value.length, start + 32768);
      if (end < value.length && /[\uD800-\uDBFF]/.test(value.charAt(end - 1))) {
        end--;
      }
      const bytes = encoder.encodeInto(value.substring(start, end));
      let written = 0;
      while (written < bytes.byteLength) {
        const chunk = written === 0 ? bytes.buffer : bytes.buffer.slice(written);
        const count = await fs.write(file.fd, chunk);
        if (count <= 0 || count > chunk.byteLength) {
          throw new Error('Incomplete atomic metadata write');
        }
        written += count;
      }
      start = end;
    }
    await fs.close(file);
    file = undefined;
    await fs.rename(temporary, path);
  } catch (error) {
    if (file !== undefined) {
      await fs.close(file).catch(() => {});
    }
    await fs.unlink(temporary).catch(() => {});
    throw new Error(String(error));
  }
}

function scanDirectoryTree(path: string): DownloadDirectoryScanResult {
  let directories = 0;
  let files = 0;
  let bytes = 0;
  try {
    const stat = fs.statSync(path);
    if (!stat.isDirectory()) {
      return { directories: 0, files: 1, bytes: stat.size };
    }
    directories++;
    const names = fs.listFileSync(path);
    for (let i = 0; i < names.length; i++) {
      const child = scanDirectoryTree(path + '/' + names[i]);
      directories += child.directories;
      files += child.files;
      bytes += child.bytes;
    }
  } catch (error) {
  }
  return { directories: directories, files: files, bytes: bytes };
}

function removeDirectoryTree(path: string): DownloadDirectoryScanResult {
  let directories = 0;
  let files = 0;
  let bytes = 0;
  try {
    const stat = fs.statSync(path);
    if (!stat.isDirectory()) {
      const size = stat.size;
      fs.unlinkSync(path);
      return { directories: 0, files: 1, bytes: size };
    }
    const names = fs.listFileSync(path);
    for (let i = 0; i < names.length; i++) {
      const removed = removeDirectoryTree(path + '/' + names[i]);
      directories += removed.directories;
      files += removed.files;
      bytes += removed.bytes;
    }
    fs.rmdirSync(path);
    directories++;
  } catch (error) {
  }
  return { directories: directories, files: files, bytes: bytes };
}

function copyDirectoryTree(source: string, target: string): DownloadDirectoryScanResult {
  let directories = 0;
  let files = 0;
  let bytes = 0;
  try {
    const stat = fs.statSync(source);
    if (!stat.isDirectory()) {
      if (exists(target)) {
        removeDirectoryTree(target);
      }
      fs.copyFileSync(source, target);
      return { directories: 0, files: 1, bytes: stat.size };
    }
    ensureDirectory(target);
    directories++;
    const names = fs.listFileSync(source);
    for (let i = 0; i < names.length; i++) {
      const copied = copyDirectoryTree(source + '/' + names[i], target + '/' + names[i]);
      directories += copied.directories;
      files += copied.files;
      bytes += copied.bytes;
    }
  } catch (error) {
  }
  return { directories: directories, files: files, bytes: bytes };
}

async function scanDirectoryTreeAsync(path: string): Promise<DownloadDirectoryScanResult> {
  try {
    const stat = await fs.stat(path);
    if (!stat.isDirectory()) {
      return { directories: 0, files: 1, bytes: stat.size };
    }
    let directories = 1;
    let files = 0;
    let bytes = 0;
    const names = await fs.listFile(path);
    for (let i = 0; i < names.length; i++) {
      const child = await scanDirectoryTreeAsync(path + '/' + names[i]);
      directories += child.directories;
      files += child.files;
      bytes += child.bytes;
    }
    return { directories: directories, files: files, bytes: bytes };
  } catch (error) {
    throw new Error('Download migration scan failed at ' + path + ': ' + String(error));
  }
}

async function copyDirectoryTreeAsync(source: string, target: string,
  progress: DownloadMigrationProgressState | null): Promise<DownloadDirectoryScanResult> {
  try {
    const stat = await fs.stat(source);
    if (!stat.isDirectory()) {
      if (exists(target)) {
        await removeDirectoryTreeAsync(target);
      }
      await fs.copyFile(source, target);
      const copiedStat = await fs.stat(target);
      const sourceAfterCopy = await fs.stat(source);
      if (copiedStat.size !== stat.size || sourceAfterCopy.size !== stat.size || sourceAfterCopy.mtime !== stat.mtime) {
        throw new Error('Download file changed or copy is incomplete');
      }
      if (progress !== null) {
        progress.copiedFiles.push({ source: source, target: target, size: stat.size, mtime: stat.mtime });
        progress.files++;
        progress.bytes += stat.size;
        reportDownloadMigrationProgress(progress, progress.files >= progress.totalFiles);
      }
      return { directories: 0, files: 1, bytes: stat.size };
    }
    if (exists(target) && !isDirectory(target)) {
      await removeDirectoryTreeAsync(target);
    }
    ensureDirectory(target);
    if (progress !== null) progress.copiedDirectories.push(source);
    let directories = 1;
    let files = 0;
    let bytes = 0;
    const names = await fs.listFile(source);
    for (let i = 0; i < names.length; i++) {
      if (progress === null && isPendingDownloadFile(names[i])) continue;
      const copied = await copyDirectoryTreeAsync(source + '/' + names[i], target + '/' + names[i], progress);
      directories += copied.directories;
      files += copied.files;
      bytes += copied.bytes;
    }
    return { directories: directories, files: files, bytes: bytes };
  } catch (error) {
    if (progress === null) throw new Error('Incomplete download archive: ' + pathBaseName(source));
    throw new Error('Download migration copy failed at ' + source + ': ' + String(error));
  }
}

async function removeDirectoryTreeAsync(path: string): Promise<DownloadDirectoryScanResult> {
  try {
    const stat = await fs.stat(path);
    if (!stat.isDirectory()) {
      await fs.unlink(path);
      return { directories: 0, files: 1, bytes: stat.size };
    }
    let directories = 1;
    let files = 0;
    let bytes = 0;
    const names = await fs.listFile(path);
    for (let i = 0; i < names.length; i++) {
      const removed = await removeDirectoryTreeAsync(path + '/' + names[i]);
      directories += removed.directories;
      files += removed.files;
      bytes += removed.bytes;
    }
    await fs.rmdir(path);
    return { directories: directories, files: files, bytes: bytes };
  } catch (error) {
    throw new Error('Download migration cleanup failed at ' + path + ': ' + String(error));
  }
}

async function cleanupMigratedDownloadFiles(progress: DownloadMigrationProgressState, sourceRoot: string): Promise<boolean> {
  let incomplete = false;
  // Only remove files from the verified copy snapshot, never new downloads created during migration.
  for (let i = 0; i < progress.copiedFiles.length; i++) {
    const file = progress.copiedFiles[i];
    try {
      const source = await fs.stat(file.source);
      const target = await fs.stat(file.target);
      if (source.size !== file.size || source.mtime !== file.mtime || target.size !== file.size) {
        incomplete = true;
        continue;
      }
      await fs.unlink(file.source);
    } catch (_error) {
      incomplete = true;
    }
  }
  for (let i = progress.copiedDirectories.length - 1; i >= 0; i--) {
    const directory = progress.copiedDirectories[i];
    try {
      const remaining = await fs.listFile(directory);
      if (remaining.length > 0) {
        incomplete = true;
      } else if (directory !== sourceRoot) {
        await fs.rmdir(directory);
      }
    } catch (_error) {
      incomplete = true;
    }
  }
  return incomplete;
}

function reportDownloadMigrationProgress(progress: DownloadMigrationProgressState, force: boolean): void {
  if (progress.onProgress === undefined) {
    return;
  }
  const now = Date.now();
  if (!force && now - progress.lastReportedAt < 100) {
    return;
  }
  progress.lastReportedAt = now;
  progress.onProgress({
    phase: 'copying',
    files: progress.files,
    bytes: progress.bytes,
    totalFiles: progress.totalFiles,
    totalBytes: progress.totalBytes
  });
}

function normalizePath(path: string): string {
  let result = path.trim();
  while (result.endsWith('/') && result.length > 1) {
    result = result.substring(0, result.length - 1);
  }
  return result;
}

export const ehDownloadFileStore: EhDownloadFileStore = new EhDownloadFileStore();
