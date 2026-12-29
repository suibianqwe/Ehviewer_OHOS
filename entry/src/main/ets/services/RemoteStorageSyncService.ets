import { isPendingDownloadFile, needsMirrorUpload } from './DownloadFileNames';
import { PageMark, pageMarks, PAGE_MARK_SECTION, PAGE_MARK_VERSION, syncPageMarksEnabled } from './PageMarkStore';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { deviceInfo, settings } from '@kit.BasicServicesKit';
import { ehBookmarkStore, SearchBookmarkBackupInfo } from './EhBookmarkStore';
import { ehBrowsePositionStore, BrowsePositionsBackupInfo } from './EhBrowsePositionStore';
import { ehCommentBlacklistStore, CommentBlacklistBackupEntry } from './EhCommentBlacklistStore';
import { ehFilterStore } from './EhFilterStore';
import { ehLocalFavoritesStore, LocalFavoriteBackupInfo } from './EhLocalFavoritesStore';
import { ehHistoryStore, ReadingProgressBackupInfo } from './EhHistoryStore';
import { ehSearchHistoryStore } from './EhSearchHistoryStore';
import {
  ehSettingsStore,
  HISTORY_INFO_SIZE_KEY,
  historyInfoSizeLimitFromValue,
  REMOTE_SYNC_WIFI_ONLY_KEY,
  SettingEntry
} from './EhSettingsStore';
import { isDefaultNetworkCellular } from './EhCellularNetworkGuard';
import {
  REMOTE_STORAGE_PURPOSE_BACKUP,
  REMOTE_STORAGE_PURPOSE_DOWNLOADS,
  REMOTE_STORAGE_PURPOSE_SYNC,
  RemoteStorageProfile,
  remoteStorageProfileStore
} from './RemoteStorageProfiles';
import { logRemoteStorageError, logRemoteStorageInfo, logRemoteStorageWarn } from './RemoteStorageLog';
import { RemoteStorageResult, WebDavClient } from './WebDavClient';
import {
  RemoteStorageListEntry,
  SyncTombstoneLike,
  filterTombstoneKey,
  keywordTombstoneKey,
  pruneSyncTombstoneList,
  syncTombstoneShouldDelete
} from './RemoteStorageSupport';
import { syncTombstoneStore } from './SyncTombstoneStore';
import {
  parseCustomReaderPresetProfiles,
  READER_CUSTOM_PRESETS_SETTING_KEY,
  ReaderPresetProfile,
  serializeCustomReaderPresetProfiles
} from './ReaderPresetSupport';
import {
  parseCustomTranslationPromptProfiles,
  serializeCustomTranslationPromptProfiles,
  TranslationPromptProfile
} from './TranslationSupport';
import { ehDownloadFileStore } from './EhDownloadFileStore';
import { DownloadInfo, DownloadState, SYNC_SECTION_DOWNLOADS, ehDownloadStore } from './EhDownloadStore';
import { DownloadManualOrderBackup } from './DownloadManualOrder';
import { remoteStorageDownloadDeletionService } from './RemoteStorageDownloadDeletionService';
import { fileIo as fs } from '@kit.CoreFileKit';
import { GalleryInfo } from '../model/GalleryModels';
import { notifyGalleryTitleChanged, notifyLanguageChanged, notifyThemeChanged, uiText } from '../shared/EhTranslations';

export const REMOTE_SYNC_STATUS_TEXT_KEY: string = 'remoteSyncStatusText';
export const REMOTE_SYNC_STATUS_DETAIL_KEY: string = 'remoteSyncStatusDetail';
export const REMOTE_SYNC_STATUS_REVISION_KEY: string = 'remoteSyncStatusRevision';
export const REMOTE_SYNC_ACTIVE_KEY: string = 'remoteSyncActive';
export const REMOTE_SYNC_PROGRESS_TITLE_KEY: string = 'remoteSyncProgressTitle';
export const REMOTE_SYNC_PROGRESS_DETAIL_KEY: string = 'remoteSyncProgressDetail';
export const REMOTE_SYNC_PROGRESS_PERCENT_KEY: string = 'remoteSyncProgressPercent';
export const REMOTE_SYNC_PROGRESS_SPEED_KEY: string = 'remoteSyncProgressSpeed';
export const REMOTE_SYNC_PROGRESS_BYTES_KEY: string = 'remoteSyncProgressBytes';
export const REMOTE_SYNC_DETAIL_VISIBLE_KEY: string = 'remoteSyncDetailVisible';

const PREFERENCES_NAME: string = 'ehviewer_remote_sync';
const LAST_SYNC_KEY: string = 'lastSyncAt';
const LAST_PULL_KEY: string = 'lastPulledAt';
const FINGERPRINT_KEY: string = 'lastFingerprint';
const SERVER_TIMES_KEY: string = 'serverTimes';
const SHARD_SYNC_VERSION_KEY: string = 'shardSyncVersion';
// 早期版本在应用历史分片之前就把它们的时间戳记了下来，导致分片永远被跳过。
// 提升该版本号会清掉分片的时间戳记录，让它们重新合并一次。
const SHARD_SYNC_VERSION: number = 4;
// 周期性强制走一次拉取，兜底 manifest 竞争导致的"对端更新被覆盖后永远看不到"。
const SHARD_PULL_INTERVAL_MS: number = 10 * 60 * 1000;
const MIRROR_CHECKS_KEY: string = 'mirrorChecks';
const DEVICE_ID_KEY: string = 'deviceId';
const MANIFEST_STAMP_KEY: string = 'manifestStamp';
const MANIFEST_SECTIONS_KEY: string = 'manifestSections';
const SECTION_HASHES_KEY: string = 'sectionHashes';
const DOWNLOAD_MANIFEST_STAMP_KEY: string = 'downloadManifestStamp';
const TOMBSTONES_HASH_KEY: string = 'tombstonesHash';
const SYNC_FOLDER: string = 'sync';
const MANIFEST_FILE: string = SYNC_FOLDER + '/manifest.json';
const FINGERPRINT_INTERVAL_MS: number = 120000;
const DIRTY_DEBOUNCE_MS: number = 15000;
const RETRY_DELAY_MS: number = 90000;
const MAX_SYNC_HISTORY_ITEMS: number = 1000;
const TOMBSTONES_FILE: string = SYNC_FOLDER + '/tombstones.json';
const TOMBSTONE_MAX_AGE_MS: number = 180 * 24 * 60 * 60 * 1000;
const SYNC_SECTION_HISTORY: string = 'history';
const SYNC_SECTION_BOOKMARKS: string = 'bookmarks';
const SYNC_SECTION_LOCAL_FAVORITES: string = 'localFavorites';
const SYNC_SECTION_BLACKLIST: string = 'blacklist';
const SYNC_SECTION_FILTERS: string = 'filters';
const SYNC_SECTION_SEARCH_HISTORY: string = 'searchHistory';
const SYNC_SECTION_READING_PROGRESS: string = 'readingProgress';
const SYNC_SECTION_DOWNLOAD_LABELS: string = 'downloadLabels';
const SYNC_SECTION_DOWNLOAD_ORDER: string = 'downloadOrder';
const SYNC_SECTION_REMOTE_STORAGE: string = 'remoteStorage';
const SYNC_SECTION_READER_PRESETS: string = 'readerPresets';
const SYNC_SECTION_TRANSLATION_PROMPTS: string = 'translationPrompts';
const TRANSLATION_CUSTOM_PROMPTS_KEY: string = 'translation_prompt_custom_profiles';
const DOWNLOADS_FOLDER: string = 'download';
const MAX_MIRROR_GALLERIES_PER_CYCLE: number = 6;
const MAX_MIRROR_FILES_PER_CYCLE: number = 300;
const MIRROR_CONCURRENCY: number = 2;
const MIRROR_TIME_BUDGET_MS: number = 25000;
const MIRROR_POLL_INTERVAL_MS: number = 300000;
 const RECONCILE_INTERVAL_MS: number = 1800000;
const HISTORY_SHARD_MAX_ITEMS: number = 1000;
const HISTORY_SHARD_MAX_BYTES: number = 1048576;
const HISTORY_SHARD_PREFIX: string = 'history~';
const RECONCILE_GALLERIES_PER_CYCLE: number = 3;

interface RemoteSyncManifest {
  version: number;
  updatedAt: number;
  sections: string[];
}

interface RemoteSyncSection {
  name: string;
  data: string;
  hash?: string;
}

interface RemoteSyncServerTime {
  name: string;
  time: number;
}

interface MirrorGalleryPlan {
  name: string;
  localDir: string;
  remoteDir: string;
  files: string[];
  mtime: number;
}

interface MirrorFileSnapshot {
  data: ArrayBuffer;
  mtime: number;
}

interface MirrorCheckRecord {
  name: string;
  mtime: number;
}

interface RemoteFileStamp {
  found: boolean;
  unreachable: boolean;
  stamp: string;
  mtime: number;
}

interface SyncSectionHash {
  name: string;
  hash: string;
}

interface DownloadManifestEntry {
  path: string;
  size: number;
  mtime: number;
  etag?: string;
}

interface DownloadManifest {
  version: number;
  updatedAt: number;
  files: DownloadManifestEntry[];
}

interface DownloadShardMeta {
  path: string;
  time: number;
  dirs?: string[];
}

interface DownloadManifestIndex {
  version: number;
  updatedAt: number;
  scheme?: number;
  shards: DownloadShardMeta[];
}

interface DownloadShardHash {
  path: string;
  hash: string;
}

interface DownloadManifestShard {
  version?: number;
  updatedAt?: number;
  dirs?: string[];
  files?: DownloadManifestEntry[];
}

interface DownloadManifestCache {
  version: number;
  updatedAt: number;
  scheme?: number;
  shardCount?: number;
  shards: DownloadShardMeta[];
  shardHashes: DownloadShardHash[];
  entries: DownloadManifestEntry[];
  indexHash: string;
}

interface SyncSectionEnvelope {
  deviceId?: string;
  deviceName?: string;
  updatedAt?: number;
  payload?: string;
}

export interface RemoteSettingsCandidate {
  file: string;
  deviceId: string;
  deviceName: string;
  updatedAt: number;
}

const DOWNLOAD_MANIFEST_FILE: string = 'download/manifest.json';
const DOWNLOAD_MANIFEST_INDEX: string = 'download/manifests.json';
const DOWNLOAD_SHARDS_FOLDER: string = 'download/manifests';
const DOWNLOAD_MANIFEST_CACHE_FILE: string = 'remote_download_manifest_cache.json';
const MANIFEST_SHARD_MAX_ITEMS: number = 1000;
const MANIFEST_SHARD_MAX_BYTES: number = 1048576;

export class RemoteStorageSyncService {
  private context: common.UIAbilityContext | null = null;
  private timer: number = -1;
  private busy: boolean = false;
  private dirty: boolean = false;
  private started: boolean = false;
  private lastSyncAt: number = 0;
  private lastPulledAt: number = 0;
  private fingerprint: string = '';
  private serverTimes: RemoteSyncServerTime[] = [];
  private mirrorChecks: MirrorCheckRecord[] = [];
  private downloadManifestEntries: DownloadManifestEntry[] = [];
  private downloadManifestStamp: string = '';
  private downloadManifestIndexStamp: string = '';
  private downloadManifestIndexHash: string = '';
  private downloadShardTimes: DownloadShardMeta[] = [];
  private downloadShardHashes: DownloadShardHash[] = [];
  private downloadShardScheme: number = 0;
  private downloadShardCount: number = 0;
  private downloadManifestCacheLoaded: boolean = false;
  private manifestStamp: string = '';
  private manifestSections: string[] = [];
  private sectionHashes: SyncSectionHash[] = [];
  private tombstonesHash: string = '';
  private downloadsDirty: boolean = false;
  private downloadSignature: string = '';
  private downloadStoreUnsubscribe: (() => void) | null = null;
  private lastReconcileAt: number = 0;
  private lastMirrorCheckAt: number = 0;
  private lastShardPullAt: number = 0;
  private reconcileIndex: number = 0;
  private deviceId: string = '';
  private deviceName: string = '';
  private shardSyncVersion: number = 0;

  async initialize(context: common.UIAbilityContext): Promise<void> {
    this.context = context;
    this.started = true;
    this.ensureDownloadStoreSubscription();
    await this.loadState(context);
    await remoteStorageProfileStore.ensureLoaded(context);
    const profile = remoteStorageProfileStore.profileForPurpose(REMOTE_STORAGE_PURPOSE_SYNC);
    if (profile === null) {
      this.setStatus('', '', false);
      return;
    }
    this.publishSyncedOrPending(profile);
    // 立即做一次轻量检查（只探测 manifest 时间戳），随后按轮询间隔运行。
    this.schedule(1);
  }

  pause(): void {
    this.started = false;
    this.clearTimer();
  }

  private ensureDownloadStoreSubscription(): void {
    if (this.downloadStoreUnsubscribe !== null) {
      return;
    }
    this.downloadStoreUnsubscribe = ehDownloadStore.subscribe((items: DownloadInfo[]) => {
      const signature = downloadStoreSignature(items) + '|order:' + ehDownloadStore.manualOrderRevision().toString();
      if (signature === this.downloadSignature) {
        return;
      }
      this.downloadSignature = signature;
      this.downloadsDirty = true;
      this.markDirty();
    }, () => {});
  }

  markDirty(): void {
    this.dirty = true;
    if (!this.started || this.busy) {
      return;
    }
    this.schedule(DIRTY_DEBOUNCE_MS);
  }

  async syncNow(): Promise<void> {
    const context = this.context;
    if (context === null || this.busy) {
      return;
    }
    const profile = remoteStorageProfileStore.profileForPurpose(REMOTE_STORAGE_PURPOSE_SYNC);
    if (profile === null) {
      this.setStatus('', '', false);
      return;
    }
    await this.performSync(context, profile, new WebDavClient(profile), true);
  }

  private async performSync(context: common.UIAbilityContext, profile: RemoteStorageProfile,
    client: WebDavClient, pullRemote: boolean): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.publishStatus(profile, uiText('Syncing...'), '', true);
    try {
      const directory = await client.ensureDirectory(SYNC_FOLDER);
      if (!directory.ok) {
        throw new Error(directory.message);
      }
      let remoteApplied = false;
      let legacyHistorySeen = false;
      const remoteHistoryShards: RemoteSyncServerTime[] = [];
      await ehSettingsStore.ensureLoaded(context);
      if (pullRemote || (syncPageMarksEnabled() && this.serverTimeFor(PAGE_MARK_SECTION) <= 0)) {
        this.lastShardPullAt = Date.now();
        await this.mergeRemoteTombstones(context, client);
        const listing = await client.list(SYNC_FOLDER);
        if (!listing.ok && syncPageMarksEnabled()) throw new Error('Failed to list remote data');
        if (listing.ok) {
          for (let i = 0; i < listing.entries.length; i++) {
            const entry = listing.entries[i];
            if (entry.isDirectory || !entry.name.endsWith('.json') || entry.name === 'manifest.json' ||
              entry.name === 'tombstones.json') {
              continue;
            }
            const sectionName = entry.name.substring(0, entry.name.length - 5);
            if (sectionName.indexOf('settings') === 0) {
              // Settings stay per device: never apply another device's preferences.
              continue;
            }
            if (sectionName.indexOf(HISTORY_SHARD_PREFIX) === 0) {
              // 自己写的分片不需要拉回；其他设备的分片各自保留，互不覆盖。
              if (historyShardOwner(sectionName) !== this.deviceId) {
                remoteHistoryShards.push({ name: sectionName, time: entry.modifiedAt });
              }
              continue;
            }
            if (sectionName === 'history') {
              legacyHistorySeen = true;
            }
            // 远端时间戳不新于记录说明该分区未变化，跳过下载。
            if (sectionName === PAGE_MARK_SECTION && !syncPageMarksEnabled()) continue;
            const recorded = this.serverTimeFor(sectionName);
            if (recorded > 0 && entry.modifiedAt > 0 && entry.modifiedAt <= recorded) {
              continue;
            }
            await this.applySection(context, client, sectionName);
            remoteApplied = true;
          }
        }
        // 历史分片按编号倒序应用（旧分片先入，新分片最后覆盖到最前）。
        remoteHistoryShards.sort((left: RemoteSyncServerTime, right: RemoteSyncServerTime): number =>
          historyShardIndex(right.name) - historyShardIndex(left.name));
        for (let i = 0; i < remoteHistoryShards.length; i++) {
          const shard = remoteHistoryShards[i];
          const recorded = this.serverTimeFor(shard.name);
          if (recorded > 0 && shard.time > 0 && shard.time <= recorded) {
            logRemoteStorageInfo('history shard skipped ' + shard.name);
            continue;
          }
          logRemoteStorageInfo('history shard apply ' + shard.name);
          await this.applySection(context, client, shard.name);
          remoteApplied = true;
        }
        if (listing.ok) {
          // 必须在分片应用之后再记录时间戳，否则分片会被自己的记录挡掉。
          this.recordServerTimes(listing.entries);
        }
        await this.applyTombstones(context);
        const manifestResult = await client.getText(MANIFEST_FILE);
        if (manifestResult.ok && manifestResult.text.length > 0) {
          try {
            const remoteManifest = JSON.parse(manifestResult.text) as RemoteSyncManifest;
            if (Array.isArray(remoteManifest.sections)) {
              this.manifestSections = remoteManifest.sections.slice();
            }
          } catch (error) {
          }
        }
      }
      const sections = await this.buildSections(context);
      const sectionNames: string[] = [];
      let uploadedAny = false;
      let newSectionNames = false;
      for (let i = 0; i < sections.length; i++) {
        const section = sections[i];
        sectionNames.push(section.name);
        if (this.manifestSections.indexOf(section.name) < 0) {
          newSectionNames = true;
        }
        const hash = section.hash !== undefined ? section.hash : simpleTextHash(section.data);
        const knownHash = this.sectionHashFor(section.name);
        const recordedTime = this.serverTimeFor(section.name);
        if (recordedTime > 0 && knownHash.length > 0 && knownHash === hash) {
          continue;
        }
        this.publishProgress(uiText('Syncing configuration…'), this.sectionLabel(section.name),
          Math.round(i * 30 / sections.length));
        const uploaded = await client.putText(SYNC_FOLDER + '/' + section.name + '.json', section.data);
        if (!uploaded.ok) {
          throw new Error(section.name + ': ' + uploaded.message);
        }
        this.rememberSectionHash(section.name, hash);
        uploadedAny = true;
        this.publishProgress(uiText('Syncing configuration…'), this.sectionLabel(section.name),
          Math.round((i + 1) * 30 / sections.length));
      }
      syncTombstoneStore.prune(TOMBSTONE_MAX_AGE_MS);
      let tombstonesChanged = false;
      if (!syncTombstoneStore.isEmpty()) {
        const tombstoneText = syncTombstoneStore.serialize();
        const tombstoneHash = simpleTextHash(syncTombstoneStore.stableText());
        if (tombstoneHash !== this.tombstonesHash) {
          const tombstoneUpload = await client.putText(TOMBSTONES_FILE, tombstoneText);
          if (tombstoneUpload.ok) {
            this.tombstonesHash = tombstoneHash;
            tombstonesChanged = true;
          }
        }
      }
      // 只清理自己的历史分片和旧版分片；其他设备的分片由其自行管理，避免互相删除。
      const ourShardPrefix = this.historyShardPrefix();
      const ourHistoryNames: string[] = [];
      for (let i = 0; i < sections.length; i++) {
        if (sections[i].name.indexOf(ourShardPrefix) === 0) {
          ourHistoryNames.push(sections[i].name);
        }
      }
      const staleNames: string[] = [];
      for (let i = 0; i < this.manifestSections.length; i++) {
        const name = this.manifestSections[i];
        if (name.indexOf(HISTORY_SHARD_PREFIX) !== 0) {
          continue;
        }
        const own = name.indexOf(ourShardPrefix) === 0;
        if (own && ourHistoryNames.indexOf(name) < 0) {
          staleNames.push(name);
        } else if (!own && historyShardOwner(name) === '' && pullRemote) {
          // 旧版 history~数字 分片已并入本地历史，可安全删除。
          staleNames.push(name);
        }
      }
      if (legacyHistorySeen && pullRemote && staleNames.indexOf('history') < 0) {
        staleNames.push('history');
      }
      let sectionsPruned = false;
      if (staleNames.length > 0) {
        for (let i = 0; i < staleNames.length; i++) {
          await client.deleteFile(SYNC_FOLDER + '/' + staleNames[i] + '.json');
          const manifestIndex = this.manifestSections.indexOf(staleNames[i]);
          if (manifestIndex >= 0) {
            this.manifestSections.splice(manifestIndex, 1);
          }
          sectionsPruned = true;
        }
        logRemoteStorageInfo('sync pruned sections=' + staleNames.length.toString());
      }
      // manifest 只在确有内容变化（分区/墓碑上传、新增分区或清理分片）后才重写上传。
      const manifestNeeded = uploadedAny || newSectionNames || sectionsPruned ||
        this.manifestSections.length === 0 || tombstonesChanged;
      let manifestUploadedAt = this.lastSyncAt;
      if (manifestNeeded) {
        for (let i = 0; i < sectionNames.length; i++) {
          if (this.manifestSections.indexOf(sectionNames[i]) < 0) {
            this.manifestSections.push(sectionNames[i]);
          }
        }
        const manifest: RemoteSyncManifest = {
          version: 1,
          updatedAt: Date.now(),
          sections: this.manifestSections.slice()
        };
        const manifestUpload = await client.putText(MANIFEST_FILE, JSON.stringify(manifest));
        if (!manifestUpload.ok) {
          throw new Error(manifestUpload.message);
        }
        manifestUploadedAt = manifest.updatedAt;
        const newStat = await this.remoteFileStamp(client, MANIFEST_FILE);
        if (newStat.found) {
          this.manifestStamp = newStat.stamp;
        }
      } else if (this.manifestStamp.length === 0) {
        const stat = await this.remoteFileStamp(client, MANIFEST_FILE);
        if (stat.found) {
          this.manifestStamp = stat.stamp;
        }
      }
      // 只有真正拉取过远端的分区才能记录它的时间戳；纯上传模式记录会把对方文件
      // 的 mtime 当成"已处理"，导致之后永远跳过它们的合并。
      if ((uploadedAny || remoteApplied || newSectionNames) && pullRemote) {
        const afterListing = await client.list(SYNC_FOLDER);
        if (afterListing.ok) {
          this.recordServerTimes(afterListing.entries);
        }
      }
      this.lastSyncAt = manifestUploadedAt;
      this.lastPulledAt = manifestUploadedAt;
      this.fingerprint = await this.computeFingerprint(context);
      this.lastMirrorCheckAt = Date.now();
      await this.syncDownloadFiles(context, profile, client);
      await this.persistState(context);
      this.busy = false;
      this.dirty = false;
      this.publishProgress('', '', -1);
      logRemoteStorageInfo('sync completed sections=' + sections.length.toString() +
        ' uploaded=' + (uploadedAny ? 'yes' : 'no'));
      this.publishStatus(profile, uiText('Synced at') + ' ' + syncTimeText(this.lastSyncAt), '');
      this.schedule(FINGERPRINT_INTERVAL_MS);
    } catch (error) {
      this.busy = false;
      this.publishProgress('', '', -1);
      const message = error instanceof Error ? error.message : String(error);
      logRemoteStorageWarn('sync failed: ' + message);
      this.publishStatus(profile, uiText('Offline, retrying soon'), message);
      this.schedule(RETRY_DELAY_MS);
    }
  }

  private schedule(delayMs: number): void {
    if (!this.started) {
      return;
    }
    this.clearTimer();
    this.timer = setTimeout(() => {
      this.timer = -1;
      this.tick();
    }, delayMs) as number;
  }

  private clearTimer(): void {
    if (this.timer !== -1) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
  }

  private async tick(): Promise<void> {
    const context = this.context;
    if (context === null || !this.started) {
      return;
    }
    const profile = remoteStorageProfileStore.profileForPurpose(REMOTE_STORAGE_PURPOSE_SYNC);
    if (profile === null) {
      this.setStatus('', '', false);
      return;
    }
    if (!this.networkAllowsSync()) {
      this.publishStatus(profile, uiText('Waiting for Wi-Fi'), '');
      this.schedule(FINGERPRINT_INTERVAL_MS);
      return;
    }
    const client = new WebDavClient(profile);
    // 轮询只探测 sync/manifest.json 的时间戳/ETag，不列目录、不下载。
    const stat = await this.remoteFileStamp(client, MANIFEST_FILE);
    const fingerprint = await this.computeFingerprint(context);
    const localChanged = this.dirty || fingerprint !== this.fingerprint;
    if (stat.unreachable) {
      this.schedule(localChanged ? RETRY_DELAY_MS : FINGERPRINT_INTERVAL_MS);
      return;
    }
    if (!stat.found) {
      // 云端还没有 manifest：做一次上传（并建立初始 manifest）。
      await this.performSync(context, profile, client, false);
      return;
    }
    const remoteChanged = this.manifestStamp.length === 0 || stat.stamp !== this.manifestStamp;
    const periodicPull = Date.now() - this.lastShardPullAt >= SHARD_PULL_INTERVAL_MS;
    if (remoteChanged || periodicPull) {
      await this.performSync(context, profile, client, true);
      return;
    }
    if (localChanged) {
      await this.performSync(context, profile, client, false);
      return;
    }
    // manifest 未变（无人改动）时按较低频次检查下载镜像，避免每次都探测。
    if (this.downloadsDirty || Date.now() - this.lastMirrorCheckAt >= MIRROR_POLL_INTERVAL_MS) {
      this.lastMirrorCheckAt = Date.now();
      await this.syncDownloadFiles(context, profile, client);
    }
    this.publishSyncedOrPending(profile);
    this.schedule(FINGERPRINT_INTERVAL_MS);
  }

  private networkAllowsSync(): boolean {
    if (ehSettingsStore.getValue(REMOTE_SYNC_WIFI_ONLY_KEY, 'Off') !== 'On') {
      return true;
    }
    try {
      return !isDefaultNetworkCellular();
    } catch (error) {
      return true;
    }
  }

  private profileForSettingsRestore(): RemoteStorageProfile | null {
    const syncProfile = remoteStorageProfileStore.profileForPurpose(REMOTE_STORAGE_PURPOSE_SYNC);
    if (syncProfile !== null) {
      return syncProfile;
    }
    const backupProfile = remoteStorageProfileStore.profileForPurpose(REMOTE_STORAGE_PURPOSE_BACKUP);
    if (backupProfile !== null) {
      return backupProfile;
    }
    const profiles = remoteStorageProfileStore.getProfiles();
    return profiles.length > 0 ? profiles[0] : null;
  }

  async listRemoteSettings(context: common.UIAbilityContext): Promise<RemoteSettingsCandidate[]> {
    const profile = this.profileForSettingsRestore();
    if (profile === null) {
      return [];
    }
    const client = new WebDavClient(profile);
    const listing = await client.list(SYNC_FOLDER);
    if (!listing.ok) {
      return [];
    }
    const candidates: RemoteSettingsCandidate[] = [];
    for (let i = 0; i < listing.entries.length; i++) {
      const entry = listing.entries[i];
      if (entry.isDirectory || !entry.name.startsWith('settings_') || !entry.name.endsWith('.json')) {
        continue;
      }
      let deviceId = entry.name.substring('settings_'.length, entry.name.length - 5);
      let deviceName = deviceId;
      let updatedAt = entry.modifiedAt;
      const text = await client.getText(SYNC_FOLDER + '/' + entry.name);
      if (text.ok && text.text.length > 0) {
        try {
          const envelope = JSON.parse(text.text) as SyncSectionEnvelope;
          if (typeof envelope.deviceId === 'string' && typeof envelope.payload === 'string') {
            deviceId = envelope.deviceId;
            if (typeof envelope.deviceName === 'string' && envelope.deviceName.length > 0) {
              deviceName = envelope.deviceName;
            }
            if (typeof envelope.updatedAt === 'number' && envelope.updatedAt > 0) {
              updatedAt = envelope.updatedAt;
            }
          }
        } catch (error) {
        }
      }
      candidates.push({ file: entry.name, deviceId: deviceId, deviceName: deviceName, updatedAt: updatedAt });
    }
    candidates.sort((left: RemoteSettingsCandidate, right: RemoteSettingsCandidate): number =>
      right.updatedAt - left.updatedAt);
    return candidates;
  }

  async applyRemoteSettings(context: common.UIAbilityContext, file: string): Promise<boolean> {
    const profile = this.profileForSettingsRestore();
    if (profile === null) {
      return false;
    }
    const client = new WebDavClient(profile);
    const text = await client.getText(SYNC_FOLDER + '/' + file);
    if (!text.ok || text.text.length === 0) {
      return false;
    }
    let payload = text.text;
    try {
      const envelope = JSON.parse(text.text) as SyncSectionEnvelope;
      if (typeof envelope.payload === 'string') {
        payload = envelope.payload;
      }
    } catch (error) {
    }
    try {
      const entries = JSON.parse(payload) as SettingEntry[];
      const result = ehSettingsStore.importEntries(entries);
      await ehSettingsStore.save(context);
      if (result.languageChanged) {
        notifyLanguageChanged();
      }
      if (result.themeChanged) {
        notifyThemeChanged();
      }
      if (result.titleChanged) {
        notifyGalleryTitleChanged();
      }
      return true;
    } catch (error) {
      logRemoteStorageWarn('apply remote settings failed: ' + (error instanceof Error ? error.message : String(error)));
      return false;
    }
  }

  async restoreCloudGallery(context: common.UIAbilityContext, gid: number): Promise<boolean> {
    const profile = remoteStorageProfileStore.profileForPurpose(REMOTE_STORAGE_PURPOSE_DOWNLOADS);
    if (profile === null) {
      return false;
    }
    const client = new WebDavClient(profile);
    const listing = await client.list(DOWNLOADS_FOLDER);
    if (!listing.ok) {
      return false;
    }
    const prefix = gid.toString() + '-';
    let directoryName = '';
    for (let i = 0; i < listing.entries.length; i++) {
      if (listing.entries[i].isDirectory && listing.entries[i].name.indexOf(prefix) === 0) {
        directoryName = listing.entries[i].name;
        break;
      }
    }
    if (directoryName.length === 0) {
      return false;
    }
    const remoteDir = DOWNLOADS_FOLDER + '/' + directoryName;
    const files = await client.list(remoteDir);
    if (!files.ok) {
      return false;
    }
    const localDir = ehDownloadFileStore.appDownloadRoot(context) + '/' + directoryName;
    try {
      fs.mkdirSync(localDir);
    } catch (error) {
    }
    let total = 0;
    for (let i = 0; i < files.entries.length; i++) {
      if (!files.entries[i].isDirectory) {
        total++;
      }
    }
    let done = 0;
    for (let i = 0; i < files.entries.length; i++) {
      const entry = files.entries[i];
      if (entry.isDirectory) {
        continue;
      }
      const localPath = localDir + '/' + entry.name;
      let exists = false;
      try {
        exists = fs.statSync(localPath).size > 0;
      } catch (error) {
        exists = false;
      }
      if (!exists) {
        const data = await client.getBinary(remoteDir + '/' + entry.name);
        if (data !== null) {
          let fd = -1;
          try {
            fd = fs.openSync(localPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC).fd;
            fs.writeSync(fd, data);
          } catch (error) {
          } finally {
            if (fd >= 0) {
              try {
                fs.closeSync(fd);
              } catch (error) {
              }
            }
          }
        }
      }
      done++;
      this.publishProgress(uiText('Restoring from cloud…'), directoryName + ' · ' + entry.name,
        Math.round(done * 100 / Math.max(1, total)));
    }
    this.publishProgress('', '', -1);
    remoteStorageDownloadDeletionService.invalidateDirectoryCache();
    return true;
  }

  // Periodic ground-truth check: PROPFIND a rotating slice of the remote download tree and
  // repair the manifest for external changes, ghosts and drifted files (ETag/size, no download).
  private async reconcileManifestIfDue(client: WebDavClient): Promise<string[]> {
    const now = Date.now();
    if (now - this.lastReconcileAt < RECONCILE_INTERVAL_MS) {
      return [];
    }
    this.lastReconcileAt = now;
    const galleryListing = await client.list(DOWNLOADS_FOLDER);
    if (!galleryListing.ok) {
      return [];
    }
    const directories: string[] = [];
    for (let i = 0; i < galleryListing.entries.length; i++) {
      if (galleryListing.entries[i].isDirectory && galleryListing.entries[i].name !== 'manifests') {
        directories.push(galleryListing.entries[i].name);
      }
    }
    if (directories.length === 0) {
      return [];
    }
    const checked: string[] = [];
    for (let count = 0; count < RECONCILE_GALLERIES_PER_CYCLE && count < directories.length; count++) {
      checked.push(directories[(this.reconcileIndex + count) % directories.length]);
    }
    this.reconcileIndex = (this.reconcileIndex + RECONCILE_GALLERIES_PER_CYCLE) % directories.length;
    const oldByPath = new Map<string, DownloadManifestEntry>();
    for (let i = 0; i < this.downloadManifestEntries.length; i++) {
      oldByPath.set(this.downloadManifestEntries[i].path, this.downloadManifestEntries[i]);
    }
    const next: DownloadManifestEntry[] = [];
    for (let i = 0; i < this.downloadManifestEntries.length; i++) {
      const entryPath = this.downloadManifestEntries[i].path;
      let belongsToChecked = false;
      for (let j = 0; j < checked.length; j++) {
        if (entryPath.indexOf(checked[j] + '/') === 0) {
          belongsToChecked = true;
          break;
        }
      }
      if (!belongsToChecked) {
        next.push(this.downloadManifestEntries[i]);
      }
    }
    let drift = 0;
    for (let j = 0; j < checked.length; j++) {
      const listing = await client.list(DOWNLOADS_FOLDER + '/' + checked[j]);
      if (!listing.ok) {
        continue;
      }
      for (let k = 0; k < listing.entries.length; k++) {
        const entry = listing.entries[k];
        if (entry.isDirectory) {
          continue;
        }
        const path = checked[j] + '/' + entry.name;
        const known = oldByPath.get(path);
        if (known === undefined || known.size !== entry.size ||
          (entry.etag !== undefined && known.etag !== undefined && known.etag !== entry.etag)) {
          drift++;
        }
        next.push({
          path: path,
            size: entry.size,
          mtime: entry.modifiedAt,
          etag: entry.etag
        });
      }
    }
    if (drift > 0 || checked.length > 0) {
      this.downloadManifestEntries = next;
      logRemoteStorageInfo('manifest reconcile checked=' + checked.length.toString() +
        ' drift=' + drift.toString());
      return checked;
    }
    return [];
  }

  private publishSyncedOrPending(profile: RemoteStorageProfile): void {
    if (this.busy) {
      this.publishStatus(profile, uiText('Syncing...'), '', true);
      return;
    }
    if (this.lastSyncAt > 0) {
      this.publishStatus(profile, uiText('Synced at') + ' ' + syncTimeText(this.lastSyncAt), '');
      return;
    }
    this.publishStatus(profile, uiText('Pending sync'), '');
  }

  private serverTimeFor(name: string): number {
    for (let i = 0; i < this.serverTimes.length; i++) {
      if (this.serverTimes[i].name === name) {
        return this.serverTimes[i].time;
      }
    }
    return 0;
  }

  private recordServerTimes(entries: RemoteStorageListEntry[]): void {
    const next: RemoteSyncServerTime[] = [];
    for (let i = 0; i < entries.length; i++) {
      const entry = entries[i];
      if (entry.isDirectory || !entry.name.endsWith('.json')) {
        continue;
      }
      if (entry.name === PAGE_MARK_SECTION + '.json' && !syncPageMarksEnabled()) continue;
      next.push({ name: entry.name.substring(0, entry.name.length - 5), time: entry.modifiedAt });
    }
    this.serverTimes = next;
  }

  private async buildSections(context: common.UIAbilityContext): Promise<RemoteSyncSection[]> {
    await Promise.all([
      ehSettingsStore.ensureLoaded(context),
      ehBookmarkStore.ensureLoaded(context),
      ehFilterStore.ensureLoaded(context),
      ehCommentBlacklistStore.ensureLoaded(context),
      ehSearchHistoryStore.load(context),
      ehBrowsePositionStore.ensureLoaded(context),
      ehHistoryStore.ensureLoaded(context),
      ehLocalFavoritesStore.ensureLoaded(context),
      ehDownloadStore.ensureLoaded(context)
    ]);
    const history: GalleryInfo[] = ehHistoryStore.getItems();
    const historySlice = history.length > MAX_SYNC_HISTORY_ITEMS ?
      history.slice(0, MAX_SYNC_HISTORY_ITEMS) : history;
    const sections: RemoteSyncSection[] = [
      this.sectionFromPayload('settings_' + this.deviceId, ehSettingsStore.getTransferEntries()),
      this.sectionFromPayload('bookmarks', ehBookmarkStore.getBackupItems()),
      this.sectionFromPayload('localFavorites', ehLocalFavoritesStore.getBackupItems()),
      this.sectionFromPayload('blacklist', ehCommentBlacklistStore.getBackupItems()),
      { name: 'filters', data: JSON.stringify(ehFilterStore.getRules()) },
      { name: 'searchHistory', data: JSON.stringify(ehSearchHistoryStore.getKeywords()) },
      { name: 'browsePositions', data: JSON.stringify(ehBrowsePositionStore.getBackupInfo()) },
      { name: 'readingProgress', data: JSON.stringify(ehHistoryStore.getReadingProgressBackupItems()) },
      this.sectionFromPayload(SYNC_SECTION_DOWNLOADS, ehDownloadStore.getSyncItems()),
      this.sectionFromPayload(SYNC_SECTION_DOWNLOAD_ORDER, ehDownloadStore.getManualOrderBackup()),
      { name: 'downloadLabels', data: JSON.stringify(ehDownloadStore.getLabels()) },
      { name: 'remoteStorage', data: JSON.stringify(profilesWithoutPasswords(remoteStorageProfileStore.getProfiles())) },
      {
        name: SYNC_SECTION_READER_PRESETS,
        data: JSON.stringify(parseCustomReaderPresetProfiles(
          ehSettingsStore.getValue(READER_CUSTOM_PRESETS_SETTING_KEY, '[]')))
      },
      {
        name: SYNC_SECTION_TRANSLATION_PROMPTS,
        data: JSON.stringify(parseCustomTranslationPromptProfiles(
          ehSettingsStore.getValue(TRANSLATION_CUSTOM_PROMPTS_KEY, '[]')))
      }
    ];
    if (syncPageMarksEnabled()) {
      await pageMarks.ready(context);
      sections.push(this.sectionFromPayload(PAGE_MARK_SECTION, pageMarks.exportItems()));
    }
    const historySections = this.buildHistorySections(historySlice);
    for (let i = 0; i < historySections.length; i++) {
      sections.push(historySections[i]);
    }
    await syncTombstoneStore.ensureLoaded(context);
    return sections;
  }

  // 历史按 1000 条或 1MB 分片，文件名带设备标识，避免两台设备互相覆盖对方的分片。
  private buildHistorySections(items: GalleryInfo[]): RemoteSyncSection[] {
    const sections: RemoteSyncSection[] = [];
    let chunk: GalleryInfo[] = [];
    let chunkBytes = 0;
    let shardIndex = 0;
    for (let i = 0; i < items.length; i++) {
      const itemBytes = JSON.stringify(items[i]).length + 1;
      if (chunk.length > 0 &&
        (chunk.length >= HISTORY_SHARD_MAX_ITEMS || chunkBytes + itemBytes > HISTORY_SHARD_MAX_BYTES)) {
        sections.push(this.sectionFromPayload(this.historyShardName(shardIndex), chunk));
        shardIndex++;
        chunk = [];
        chunkBytes = 0;
      }
      chunk.push(items[i]);
      chunkBytes += itemBytes;
    }
    if (chunk.length > 0) {
      sections.push(this.sectionFromPayload(this.historyShardName(shardIndex), chunk));
    }
    return sections;
  }

  // 分区哈希只取决于内容本身：envelope 的 updatedAt 每次都变，不能参与去重比较，
  // 否则两台设备每轮都会重传并互相覆盖。
  private sectionFromPayload(name: string, payload: Object): RemoteSyncSection {
    return {
      name: name,
      data: this.wrapSection(payload),
      hash: simpleTextHash(JSON.stringify(payload))
    };
  }

  private historyShardName(index: number): string {
    return HISTORY_SHARD_PREFIX + this.deviceId + '~' + index.toString();
  }

  private historyShardPrefix(): string {
    return HISTORY_SHARD_PREFIX + this.deviceId + '~';
  }

  // Shared lists are wrapped with the writing device and timestamp: the same device can just
  // overwrite its own copy, while other devices merge before writing back.
  private wrapSection(payload: Object): string {
    const envelope: SyncSectionEnvelope = {
      deviceId: this.deviceId,
      deviceName: this.deviceName,
      updatedAt: Date.now(),
      payload: JSON.stringify(payload)
    };
    return JSON.stringify(envelope);
  }

  // 只做一次 PROPFIND，读取远端文件的时间戳/ETag 作为变更依据。
  private async remoteFileStamp(client: WebDavClient, path: string): Promise<RemoteFileStamp> {
    const listing = await client.list(path);
    if (!listing.ok) {
      return {
        found: false, unreachable: listing.statusCode !== 404, stamp: '', mtime: 0
      };
    }
    if (listing.entries.length === 0) {
      return { found: false, unreachable: false, stamp: '', mtime: 0 };
    }
    const entry = listing.entries[0];
    const etag = entry.etag === undefined ? '' : entry.etag;
    return {
      found: true,
      unreachable: false,
      stamp: etag.length > 0 ? 'e:' + etag : 'm:' + entry.modifiedAt.toString(),
      mtime: entry.modifiedAt
    };
  }

  private sectionHashFor(name: string): string {
    for (let i = 0; i < this.sectionHashes.length; i++) {
      if (this.sectionHashes[i].name === name) {
        return this.sectionHashes[i].hash;
      }
    }
    return '';
  }

  private rememberSectionHash(name: string, hash: string): void {
    const next: SyncSectionHash[] = [];
    for (let i = 0; i < this.sectionHashes.length; i++) {
      if (this.sectionHashes[i].name !== name) {
        next.push(this.sectionHashes[i]);
      }
    }
    next.push({ name: name, hash: hash });
    this.sectionHashes = next;
  }

  private async applySection(context: common.UIAbilityContext, client: WebDavClient, name: string): Promise<void> {
    const file = await client.getText(SYNC_FOLDER + '/' + name + '.json');
    if (!file.ok || file.text.length === 0) {
      if (name === PAGE_MARK_SECTION) throw new Error('Failed to read remote page marks');
      return;
    }
    let content = file.text;
    let remoteDevice = '';
    try {
      const envelope = JSON.parse(content) as SyncSectionEnvelope;
      if (envelope !== null && typeof envelope.deviceId === 'string' && typeof envelope.payload === 'string') {
        remoteDevice = envelope.deviceId;
        content = envelope.payload;
      }
    } catch (error) {
      content = file.text;
    }
    if (remoteDevice.length > 0 && remoteDevice === this.deviceId) {
      // Our own copy: local data is authoritative, the merged result is uploaded afterwards.
      return;
    }
    try {
      if (name === 'settings') {
        ehSettingsStore.importEntries(JSON.parse(content) as SettingEntry[]);
        await ehSettingsStore.save(context);
      } else if (name === PAGE_MARK_SECTION) {
        const marks = JSON.parse(content) as PageMark[];
        if (!Array.isArray(marks)) throw new Error('Invalid page marks');
        await pageMarks.merge(context, marks, true, this.tombstoneRecords(PAGE_MARK_SECTION));
      } else if (name === 'bookmarks') {
        ehBookmarkStore.importBackupItems(JSON.parse(content) as SearchBookmarkBackupInfo[]);
        await ehBookmarkStore.save(context);
      } else if (name === 'filters') {
        const rules = JSON.parse(content) as FilterRuleLike[];
        for (let i = 0; i < rules.length; i++) {
          const ruleMode = rules[i].mode;
          const ruleText = rules[i].text;
          if (typeof ruleText === 'string' && typeof ruleMode === 'number') {
            ehFilterStore.addRule(ruleMode, ruleText, rules[i].enabled !== false, false);
          }
        }
        await ehFilterStore.save(context);
      } else if (name === 'blacklist') {
        ehCommentBlacklistStore.importBackupItems(JSON.parse(content) as CommentBlacklistBackupEntry[]);
        await ehCommentBlacklistStore.save(context);
      } else if (name === 'downloadLabels') {
        const labels = JSON.parse(content) as string[];
        for (let i = 0; i < labels.length; i++) {
          if (typeof labels[i] === 'string') {
            ehDownloadStore.addLabel(labels[i], false);
          }
        }
        await ehDownloadStore.save(context);
      } else if (name === 'remoteStorage') {
        const profiles = JSON.parse(content) as RemoteStorageProfile[];
        for (let i = 0; i < profiles.length; i++) {
          if (remoteStorageProfileStore.getProfile(profiles[i].id) === null) {
            await remoteStorageProfileStore.upsert(context, profiles[i], false);
          }
        }
      } else if (name === SYNC_SECTION_READER_PRESETS) {
        const remoteProfiles = parseCustomReaderPresetProfiles(content);
        const localProfiles = parseCustomReaderPresetProfiles(
          ehSettingsStore.getValue(READER_CUSTOM_PRESETS_SETTING_KEY, '[]'));
        const merged = mergeCustomProfiles(localProfiles, remoteProfiles);
        ehSettingsStore.setValue(READER_CUSTOM_PRESETS_SETTING_KEY, serializeCustomReaderPresetProfiles(merged));
        await ehSettingsStore.save(context);
      } else if (name === SYNC_SECTION_TRANSLATION_PROMPTS) {
        const remoteProfiles = parseCustomTranslationPromptProfiles(content);
        const localProfiles = parseCustomTranslationPromptProfiles(
          ehSettingsStore.getValue(TRANSLATION_CUSTOM_PROMPTS_KEY, '[]'));
        const merged = mergeCustomProfiles(localProfiles, remoteProfiles);
        ehSettingsStore.setValue(TRANSLATION_CUSTOM_PROMPTS_KEY, serializeCustomTranslationPromptProfiles(merged));
        await ehSettingsStore.save(context);
      } else if (name === 'localFavorites') {
        ehLocalFavoritesStore.importBackupItems(JSON.parse(content) as LocalFavoriteBackupInfo[]);
        await ehLocalFavoritesStore.save(context);
      } else if (name === 'searchHistory') {
        ehSearchHistoryStore.importKeywords(JSON.parse(content) as string[]);
        await ehSearchHistoryStore.save(context);
      } else if (name === 'browsePositions') {
        ehBrowsePositionStore.importBackupInfo(JSON.parse(content) as BrowsePositionsBackupInfo);
        await ehBrowsePositionStore.save(context);
      } else if (name === 'readingProgress') {
        ehHistoryStore.importReadingProgressBackupItems(JSON.parse(content) as ReadingProgressBackupInfo[]);
        await ehHistoryStore.save(context);
      } else if (name === 'history' || name.indexOf(HISTORY_SHARD_PREFIX) === 0) {
        const items = JSON.parse(content) as GalleryInfo[];
        const limit = historyInfoSizeLimitFromValue(ehSettingsStore.getValue(HISTORY_INFO_SIZE_KEY, '100'));
        const changed = ehHistoryStore.importHistoryBackupItems(items, limit);
        let timed = 0;
        for (let i = 0; i < items.length; i++) {
          const entry = items[i];
          if (entry !== undefined && typeof entry.historyTime === 'number' && entry.historyTime > 0) {
            timed++;
          }
        }
        logRemoteStorageInfo('history apply ' + name + ' items=' + items.length.toString() +
          ' timed=' + timed.toString() + ' changed=' + changed.toString());
        await ehHistoryStore.save(context);
      } else if (name === SYNC_SECTION_DOWNLOAD_ORDER) {
        await ehDownloadStore.ensureLoaded(context);
        if (ehDownloadStore.mergeManualOrderBackup(JSON.parse(content) as DownloadManualOrderBackup)) {
          await ehDownloadStore.save(context);
        }
      } else if (name === SYNC_SECTION_DOWNLOADS) {
        const items = JSON.parse(content) as DownloadInfo[];
        await ehDownloadStore.ensureLoaded(context);
        ehDownloadStore.mergeSyncItems(items);
        await ehDownloadStore.save(context);
      }
    } catch (error) {
      if (name === PAGE_MARK_SECTION) throw new Error('Failed to merge remote page marks');
      logRemoteStorageError('sync section ' + name + ' apply failed: ' +
        (error instanceof Error ? error.message : String(error)));
    }
  }

  private async mergeRemoteTombstones(context: common.UIAbilityContext, client: WebDavClient): Promise<void> {
    await syncTombstoneStore.ensureLoaded(context);
    const file = await client.getText(TOMBSTONES_FILE);
    if (file.ok && file.text.length > 0) {
      const merged = syncTombstoneStore.mergeRemoteText(file.text);
      if (merged > 0) {
        logRemoteStorageInfo('sync tombstones merged sections=' + merged.toString());
      }
    }
    syncTombstoneStore.prune(TOMBSTONE_MAX_AGE_MS);
  }

  private tombstoneRecords(section: string): SyncTombstoneLike[] {
    const records: SyncTombstoneLike[] = [];
    const all = syncTombstoneStore.list(section);
    for (let i = 0; i < all.length; i++) {
      if (all[i].cleared !== true) {
        records.push(all[i]);
      }
    }
    return records;
  }

  private async applyTombstones(context: common.UIAbilityContext): Promise<void> {
    await syncTombstoneStore.ensureLoaded(context);
    let historyChanged = false;
    const historyRecords = this.tombstoneRecords(SYNC_SECTION_HISTORY);
    if (historyRecords.length > 0) {
      const items = ehHistoryStore.getItems();
      for (let i = 0; i < historyRecords.length; i++) {
        const key = historyRecords[i].key;
        for (let j = 0; j < items.length; j++) {
          const historyTime = typeof items[j].historyTime === 'number' ? items[j].historyTime as number : 0;
          if (items[j].gid.toString() === key && syncTombstoneShouldDelete(historyRecords[i], historyTime)) {
            ehHistoryStore.removeGallery(items[j].gid);
            historyChanged = true;
            break;
          }
        }
      }
    }
    let progressChanged = false;
    const progressRecords = this.tombstoneRecords(SYNC_SECTION_READING_PROGRESS);
    if (progressRecords.length > 0) {
      const positions = ehHistoryStore.getReadingProgressBackupItems();
      for (let i = 0; i < progressRecords.length; i++) {
        const key = progressRecords[i].key;
        for (let j = 0; j < positions.length; j++) {
          if (positions[j].gid.toString() === key &&
            syncTombstoneShouldDelete(progressRecords[i], positions[j].progressUpdatedAt)) {
            ehHistoryStore.removeReadingProgress(positions[j].gid);
            progressChanged = true;
            break;
          }
        }
      }
    }
    if (historyChanged || progressChanged) {
      await ehHistoryStore.save(context);
    }

    let bookmarksChanged = false;
    const markRecords = this.tombstoneRecords(PAGE_MARK_SECTION);
    if (syncPageMarksEnabled() && markRecords.length > 0) await pageMarks.merge(context, [], true, markRecords);
    const bookmarkRecords = this.tombstoneRecords(SYNC_SECTION_BOOKMARKS);
    if (bookmarkRecords.length > 0) {
      const bookmarks = ehBookmarkStore.getBackupItems();
      for (let i = 0; i < bookmarkRecords.length; i++) {
        const key = bookmarkRecords[i].key;
        for (let j = 0; j < bookmarks.length; j++) {
          const id = bookmarks[j].id === undefined ? '' : bookmarks[j].id;
          const time = typeof bookmarks[j].time === 'number' ? bookmarks[j].time as number : 0;
          if (id === key && syncTombstoneShouldDelete(bookmarkRecords[i], time)) {
            ehBookmarkStore.removeBookmark(id);
            bookmarksChanged = true;
            break;
          }
        }
      }
    }
    if (bookmarksChanged) {
      await ehBookmarkStore.save(context);
    }

    let favoritesChanged = false;
    const favoriteRecords = this.tombstoneRecords(SYNC_SECTION_LOCAL_FAVORITES);
    if (favoriteRecords.length > 0) {
      const favorites = ehLocalFavoritesStore.getBackupItems();
      for (let i = 0; i < favoriteRecords.length; i++) {
        const key = favoriteRecords[i].key;
        for (let j = 0; j < favorites.length; j++) {
          const gid = typeof favorites[j].gid === 'number' ? favorites[j].gid as number : 0;
          const time = typeof favorites[j].time === 'number' ? favorites[j].time as number : 0;
          if (gid > 0 && gid.toString() === key && syncTombstoneShouldDelete(favoriteRecords[i], time)) {
            ehLocalFavoritesStore.removeGallery(gid);
            favoritesChanged = true;
            break;
          }
        }
      }
    }
    if (favoritesChanged) {
      await ehLocalFavoritesStore.save(context);
    }

    let blacklistChanged = false;
    const blacklistRecords = this.tombstoneRecords(SYNC_SECTION_BLACKLIST);
    if (blacklistRecords.length > 0) {
      const entries = ehCommentBlacklistStore.getBackupItems();
      for (let i = 0; i < blacklistRecords.length; i++) {
        const key = blacklistRecords[i].key;
        for (let j = 0; j < entries.length; j++) {
          const user = typeof entries[j].user === 'string' ? entries[j].user as string : '';
          const id = typeof entries[j].id === 'string' ? entries[j].id as string : '';
          const addedAt = typeof entries[j].addedAt === 'number' ? entries[j].addedAt as number : 0;
          if (user === key && id.length > 0 && syncTombstoneShouldDelete(blacklistRecords[i], addedAt)) {
            ehCommentBlacklistStore.removeEntry(id);
            blacklistChanged = true;
            break;
          }
        }
      }
    }
    if (blacklistChanged) {
      await ehCommentBlacklistStore.save(context);
    }

    let filtersChanged = false;
    const filterRecords = this.tombstoneRecords(SYNC_SECTION_FILTERS);
    if (filterRecords.length > 0) {
      const rules = ehFilterStore.getRules();
      for (let i = 0; i < filterRecords.length; i++) {
        const key = filterRecords[i].key;
        for (let j = 0; j < rules.length; j++) {
          if (filterTombstoneKey(rules[j].mode, rules[j].text) === key &&
            syncTombstoneShouldDelete(filterRecords[i], 0)) {
            ehFilterStore.removeRule(rules[j].id);
            filtersChanged = true;
            break;
          }
        }
      }
    }
    if (filtersChanged) {
      await ehFilterStore.save(context);
    }

    let searchHistoryChanged = false;
    const searchRecords = this.tombstoneRecords(SYNC_SECTION_SEARCH_HISTORY);
    if (searchRecords.length > 0) {
      const keywords = ehSearchHistoryStore.getKeywords();
      for (let i = 0; i < searchRecords.length; i++) {
        const key = searchRecords[i].key;
        for (let j = 0; j < keywords.length; j++) {
          if (keywordTombstoneKey(keywords[j]) === key && syncTombstoneShouldDelete(searchRecords[i], 0)) {
            ehSearchHistoryStore.removeKeyword(keywords[j]);
            searchHistoryChanged = true;
            break;
          }
        }
      }
    }
    if (searchHistoryChanged) {
      await ehSearchHistoryStore.save(context);
    }

    let downloadsChanged = false;
    const downloadRecords = this.tombstoneRecords(SYNC_SECTION_DOWNLOADS);
    if (downloadRecords.length > 0) {
      const items = ehDownloadStore.getItems();
      for (let i = 0; i < downloadRecords.length; i++) {
        const key = downloadRecords[i].key;
        for (let j = 0; j < items.length; j++) {
          if (items[j].gid.toString() === key && syncTombstoneShouldDelete(downloadRecords[i], items[j].time)) {
            ehDownloadStore.removeGallery(items[j].gid);
            downloadsChanged = true;
            break;
          }
        }
      }
    }
    if (downloadsChanged) {
      await ehDownloadStore.save(context);
    }

    let labelsChanged = false;
    const labelRecords = this.tombstoneRecords(SYNC_SECTION_DOWNLOAD_LABELS);
    if (labelRecords.length > 0) {
      const labels = ehDownloadStore.getLabels();
      for (let i = 0; i < labelRecords.length; i++) {
        const key = labelRecords[i].key;
        for (let j = 0; j < labels.length; j++) {
          if (labels[j].label === key && syncTombstoneShouldDelete(labelRecords[i], labels[j].time)) {
            ehDownloadStore.removeLabel(labels[j].label);
            labelsChanged = true;
            break;
          }
        }
      }
    }
    if (labelsChanged) {
      await ehDownloadStore.save(context);
    }

    const profileRecords = this.tombstoneRecords(SYNC_SECTION_REMOTE_STORAGE);
    for (let i = 0; i < profileRecords.length; i++) {
      const profile = remoteStorageProfileStore.getProfile(profileRecords[i].key);
      if (profile !== null && syncTombstoneShouldDelete(profileRecords[i], profile.updatedAt)) {
        await remoteStorageProfileStore.remove(context, profile.id);
      }
    }

    this.applyCustomProfileTombstones(context, READER_CUSTOM_PRESETS_SETTING_KEY,
      (raw: string): CustomProfileLike[] => parseCustomReaderPresetProfiles(raw),
      (profiles: CustomProfileLike[]): string =>
        serializeCustomReaderPresetProfiles(profiles as ReaderPresetProfile[]),
      SYNC_SECTION_READER_PRESETS);
    this.applyCustomProfileTombstones(context, TRANSLATION_CUSTOM_PROMPTS_KEY,
      (raw: string): CustomProfileLike[] => parseCustomTranslationPromptProfiles(raw),
      (profiles: CustomProfileLike[]): string =>
        serializeCustomTranslationPromptProfiles(profiles as TranslationPromptProfile[]),
      SYNC_SECTION_TRANSLATION_PROMPTS);
  }

  private applyCustomProfileTombstones(context: common.UIAbilityContext, settingKey: string,
    parse: (raw: string) => CustomProfileLike[], serialize: (profiles: CustomProfileLike[]) => string,
    section: string): void {
    const records = this.tombstoneRecords(section);
    if (records.length === 0) {
      return;
    }
    const localProfiles = parse(ehSettingsStore.getValue(settingKey, '[]'));
    const kept: CustomProfileLike[] = [];
    let changed = false;
    for (let i = 0; i < localProfiles.length; i++) {
      let deleted = false;
      for (let j = 0; j < records.length; j++) {
        if (records[j].key === localProfiles[i].id &&
          syncTombstoneShouldDelete(records[j], 0)) {
          deleted = true;
          break;
        }
      }
      if (deleted) {
        changed = true;
      } else {
        kept.push(localProfiles[i]);
      }
    }
    if (changed) {
      ehSettingsStore.setValue(settingKey, serialize(kept));
      ehSettingsStore.save(context).catch(() => {
      });
    }
  }

  private async syncDownloadFiles(context: common.UIAbilityContext, profile: RemoteStorageProfile,
    client: WebDavClient): Promise<void> {
    if (!profile.useForDownloads) {
      return;
    }
    // 先只探测索引时间戳：未被其他设备修改且本机下载没有变化时，镜像整轮跳过。
    this.ensureDownloadManifestCacheLoaded(context);
    const indexStat = await this.remoteFileStamp(client, DOWNLOAD_MANIFEST_INDEX);
    if (indexStat.unreachable) {
      return;
    }
    const legacyStat = indexStat.found ? null : await this.remoteFileStamp(client, DOWNLOAD_MANIFEST_FILE);
    const remoteStamp = indexStat.found ? indexStat.stamp :
      (legacyStat !== null && legacyStat.found ? legacyStat.stamp : '');
    // 索引不存在时必须进入迁移流程（旧版单文件清单不能阻止建索引）。
    const manifestUnchanged = indexStat.found && this.downloadManifestStamp.length > 0 &&
      remoteStamp === this.downloadManifestStamp && !this.downloadsDirty;
    if (manifestUnchanged) {
      return;
    }
    this.downloadsDirty = false;
    let legacyMigrated = false;
    logRemoteStorageInfo('download mirror start profile=' +
      (profile.name.length > 0 ? profile.name : profile.url));
    const root = ehDownloadFileStore.appDownloadRoot(context);
    let galleryNames: string[] = [];
    try {
      galleryNames = await fs.listFile(root);
    } catch (error) {
      return;
    }
    logRemoteStorageInfo('download mirror scan root=' + root + ' entries=' + galleryNames.length.toString());
    const startedAt = Date.now();
    this.publishStatus(profile, uiText('Syncing...'), '', true);
    this.publishProgress(uiText('Scanning download files…'), '', -1);
    this.downloadManifestStamp = remoteStamp;
    // 镜像清单按画廊分片存储：索引变化时只拉取时间戳变化的画廊分片。
    if (indexStat.found && indexStat.stamp !== this.downloadManifestIndexStamp) {
      await this.pullDownloadManifestShards(client);
      this.downloadManifestIndexStamp = indexStat.stamp;
      this.saveDownloadManifestCache(context);
    } else if (!indexStat.found && legacyStat !== null && legacyStat.found &&
      this.downloadManifestEntries.length === 0) {
      // 迁移旧版单文件清单（只读取，不再回写旧文件）。
      const legacyText = await client.getText(DOWNLOAD_MANIFEST_FILE);
      if (legacyText.ok && legacyText.text.length > 0) {
        try {
          const parsed = JSON.parse(legacyText.text) as DownloadManifest;
          this.downloadManifestEntries = Array.isArray(parsed.files) ? parsed.files : [];
          legacyMigrated = this.downloadManifestEntries.length > 0;
        } catch (error) {
          this.downloadManifestEntries = [];
        }
      }
      this.saveDownloadManifestCache(context);
    }
    // 保证旧清单里的每个画廊都有远端分片（首次升级时一次性迁移）。
    const uncoveredDirs: string[] = [];
    for (let i = 0; i < this.downloadManifestEntries.length; i++) {
      const dir = galleryDirOfPath(this.downloadManifestEntries[i].path);
      if (dir.length === 0 || uncoveredDirs.indexOf(dir) >= 0) {
        continue;
      }
      const shard0 = DOWNLOAD_SHARDS_FOLDER + '/' + dir + '~0.json';
      if (this.downloadShardTimeFor(shard0) < 0) {
        uncoveredDirs.push(dir);
      }
    }
    const manifestByPath = new Map<string, DownloadManifestEntry>();
    for (let i = 0; i < this.downloadManifestEntries.length; i++) {
      manifestByPath.set(this.downloadManifestEntries[i].path, this.downloadManifestEntries[i]);
    }
    // Pending cloud deletions first, then other devices' deletion tombstones; both run even when
    // nothing new needs to be mirrored.
    await remoteStorageDownloadDeletionService.processPendingWithClient(context, client, profile);
    await remoteStorageDownloadDeletionService.applyRemoteTombstones(context, client);
    const reconciledDirs = await this.reconcileManifestIfDue(client);
    // Plan first so the total progress bar and transfer rate cover the whole batch.
    const plan: MirrorGalleryPlan[] = [];
    const uploadedUpdates: DownloadManifestEntry[] = [];
    const galleryComplete: boolean[] = [];
    let totalFiles = 0;
    let totalBytes = 0;
    const updatingGids = new Set<number>(ehDownloadStore.getUpdatingGalleryIds());
    for (let i = 0; i < galleryNames.length; i++) {
      if (plan.length >= MAX_MIRROR_GALLERIES_PER_CYCLE || totalFiles >= MAX_MIRROR_FILES_PER_CYCLE ||
        Date.now() - startedAt >= MIRROR_TIME_BUDGET_MS) {
        break;
      }
      const galleryName = galleryNames[i];
      if (updatingGids.has(Number.parseInt(galleryName, 10))) continue;
      const localDir = root + '/' + galleryName;
      let directory = false;
      let dirMtime = 0;
      try {
        const dirStat = await fs.stat(localDir);
        directory = dirStat.isDirectory();
        dirMtime = dirStat.mtime;
      } catch (error) {
        directory = false;
      }
      if (!directory) {
        continue;
      }
      this.publishProgress(uiText('Scanning download files…'), galleryName, -1);
      const remoteDir = DOWNLOADS_FOLDER + '/' + galleryName;
      let fileNames: string[] = [];
      try {
        fileNames = await fs.listFile(localDir);
      } catch (error) {
        continue;
      }
      const pending: string[] = [];
      let pendingBytes = 0;
      for (let j = 0; j < fileNames.length; j++) {
        if (totalFiles + pending.length >= MAX_MIRROR_FILES_PER_CYCLE) {
          break;
        }
        const fileName = fileNames[j];
        if (isPendingDownloadFile(fileName)) continue;
        const localPath = localDir + '/' + fileName;
        let size = 0;
        let mtime = 0;
        let isFile = false;
        try {
          const fileStat = await fs.stat(localPath);
          isFile = fileStat.isFile();
          size = fileStat.size;
          mtime = Math.round(fileStat.mtime * 1000);
        } catch (error) {
          isFile = false;
        }
        if (!isFile) {
          continue;
        }
        const remoteEntry = manifestByPath.get(galleryName + '/' + fileName);
        if (remoteEntry !== undefined && !needsMirrorUpload(fileName, size, mtime, remoteEntry.size, remoteEntry.mtime)) {
          continue;
        }
        pending.push(fileName);
        pendingBytes += size;
      }
      if (pending.length > 0) {
        plan.push({
          name: galleryName, localDir: localDir, remoteDir: remoteDir, files: pending, mtime: dirMtime
        });
        totalFiles += pending.length;
        totalBytes += pendingBytes;
      }
    }
    const needsReshard = this.downloadShardScheme < 2 && this.downloadManifestEntries.length > 0;
    if (totalFiles === 0 && reconciledDirs.length === 0 && uncoveredDirs.length === 0 && !legacyMigrated &&
      !needsReshard) {
      this.publishProgress('', '', -1);
      return;
    }
    let uploadedFiles = 0;
    let uploadedBytes = 0;
    let speedSampleAt = startedAt;
    let speedSampleBytes = 0;
    let speedText = '';
    for (let i = 0; i < plan.length; i++) {
      const gallery = plan[i];
      let uploadedHere = 0;
      for (let j = 0; j < gallery.files.length; j += MIRROR_CONCURRENCY) {
        if (Date.now() - startedAt >= MIRROR_TIME_BUDGET_MS) {
          break;
        }
        const batch: string[] = gallery.files.slice(j, j + MIRROR_CONCURRENCY);
        const results = await Promise.all(batch.map(async (fileName: string): Promise<DownloadManifestEntry | null> => {
          const snapshot = await readMirrorFileSnapshot(gallery.localDir + '/' + fileName);
          if (snapshot === null) {
            return null;
          }
          const result = await client.putBinaryResumable(gallery.remoteDir + '/' + fileName, snapshot.data);
          return result.ok ? { path: gallery.name + '/' + fileName, size: snapshot.data.byteLength,
            mtime: snapshot.mtime } : null;
        }));
        for (let k = 0; k < results.length; k++) {
          const uploaded = results[k];
          if (uploaded !== null) {
            uploadedFiles++;
            uploadedHere++;
            uploadedBytes += uploaded.size;
            uploadedUpdates.push(uploaded);
          }
        }
        const now = Date.now();
        const sampleElapsed = now - speedSampleAt;
        if (sampleElapsed >= 1000) {
          speedText = formatTransferRate((uploadedBytes - speedSampleBytes) / (sampleElapsed / 1000));
          speedSampleAt = now;
          speedSampleBytes = uploadedBytes;
        }
        const percent = 30 + Math.round(70 * uploadedFiles / Math.max(1, totalFiles));
        const progressDetail = gallery.name + ' · ' + batch[batch.length - 1];
        const byteText = formatTransferBytes(uploadedBytes) + ' / ' + formatTransferBytes(totalBytes) +
          ' · ' + uploadedFiles.toString() + '/' + totalFiles.toString();
        this.publishProgress(uiText('Downloading files'), progressDetail, percent, speedText, byteText);
        await new Promise<void>((resolve: () => void) => {
          setTimeout(resolve, 30);
        });
      }
      galleryComplete.push(uploadedHere >= gallery.files.length);
      if (uploadedHere < gallery.files.length) {
        // A changing/temporarily unreadable file or a failed upload must be
        // reconsidered even when the remote index remains unchanged.
        this.downloadsDirty = true;
      }
    }
    if (uploadedFiles > 0) {
      logRemoteStorageInfo('download mirror uploaded files=' + uploadedFiles.toString() +
        ' bytes=' + uploadedBytes.toString());
    }
    const etagByPath = new Map<string, string>();
    for (let i = 0; i < plan.length; i++) {
      const galleryListing = await client.list(plan[i].remoteDir);
      if (!galleryListing.ok) {
        continue;
      }
      for (let j = 0; j < galleryListing.entries.length; j++) {
        const galleryEntry = galleryListing.entries[j];
        if (galleryEntry.etag !== undefined && galleryEntry.etag.length > 0) {
          etagByPath.set(plan[i].name + '/' + galleryEntry.name, galleryEntry.etag);
        }
      }
    }
    for (let i = 0; i < uploadedUpdates.length; i++) {
      const entryEtag = etagByPath.get(uploadedUpdates[i].path);
      if (entryEtag !== undefined) {
        uploadedUpdates[i].etag = entryEtag;
      }
    }
    if (uploadedUpdates.length > 0) {
      const merged = this.mergeManifestEntries(uploadedUpdates);
      this.downloadManifestEntries = merged;
    }
    // 只重写受影响画廊的分片，并更新小索引；旧版单文件清单在索引建立后删除。
    const changedDirs: string[] = [];
    for (let i = 0; i < uploadedUpdates.length; i++) {
      const dir = galleryDirOfPath(uploadedUpdates[i].path);
      if (dir.length > 0 && changedDirs.indexOf(dir) < 0) {
        changedDirs.push(dir);
      }
    }
    for (let i = 0; i < reconciledDirs.length; i++) {
      if (changedDirs.indexOf(reconciledDirs[i]) < 0) {
        changedDirs.push(reconciledDirs[i]);
      }
    }
    for (let i = 0; i < uncoveredDirs.length; i++) {
      if (changedDirs.indexOf(uncoveredDirs[i]) < 0) {
        changedDirs.push(uncoveredDirs[i]);
      }
    }
    if (legacyMigrated) {
      for (let i = 0; i < this.downloadManifestEntries.length; i++) {
        const dir = galleryDirOfPath(this.downloadManifestEntries[i].path);
        if (dir.length > 0 && changedDirs.indexOf(dir) < 0) {
          changedDirs.push(dir);
        }
      }
    }
    const indexChanged = await this.writeDownloadShardsForGalleries(client, changedDirs);
    if (indexChanged) {
      await this.uploadDownloadManifestIndex(client);
    }
    // 分片索引生效后删除旧版单文件清单，避免两端状态分叉。
    if (indexStat.found || indexChanged || (legacyStat !== null && legacyStat.found)) {
      await client.deleteFile(DOWNLOAD_MANIFEST_FILE);
    }
    this.saveDownloadManifestCache(context);
    if (ehSettingsStore.getValue('download_location', 'App files') === 'Remote server') {
      for (let i = 0; i < plan.length; i++) {
        if (galleryComplete[i]) {
          try {
            fs.rmdirSync(plan[i].localDir);
          } catch (error) {
          }
        }
      }
      remoteStorageDownloadDeletionService.invalidateDirectoryCache();
    }
  }

  private mergeManifestEntries(updates: DownloadManifestEntry[]): DownloadManifestEntry[] {
    const merged: DownloadManifestEntry[] = [];
    const indexByPath = new Map<string, number>();
    for (let i = 0; i < this.downloadManifestEntries.length; i++) {
      indexByPath.set(this.downloadManifestEntries[i].path, merged.length);
      merged.push(this.downloadManifestEntries[i]);
    }
    for (let i = 0; i < updates.length; i++) {
      const index = indexByPath.get(updates[i].path);
      if (index === undefined) {
        indexByPath.set(updates[i].path, merged.length);
        merged.push(updates[i]);
      } else {
        merged[index] = updates[i];
      }
    }
    return merged;
  }

  private downloadShardTimeFor(path: string): number {
    for (let i = 0; i < this.downloadShardTimes.length; i++) {
      if (this.downloadShardTimes[i].path === path) {
        return this.downloadShardTimes[i].time;
      }
    }
    return -1;
  }

  private downloadShardDirsFor(path: string): string[] {
    for (let i = 0; i < this.downloadShardTimes.length; i++) {
      if (this.downloadShardTimes[i].path === path) {
        const dirs = this.downloadShardTimes[i].dirs;
        return Array.isArray(dirs) ? dirs : [];
      }
    }
    return [];
  }

  private rememberDownloadShard(path: string, time: number, hash: string, dirs: string[] = []): void {
    const nextTimes: DownloadShardMeta[] = [];
    for (let i = 0; i < this.downloadShardTimes.length; i++) {
      if (this.downloadShardTimes[i].path !== path) {
        nextTimes.push(this.downloadShardTimes[i]);
      }
    }
    nextTimes.push({ path: path, time: time, dirs: dirs });
    this.downloadShardTimes = nextTimes;
    const nextHashes: DownloadShardHash[] = [];
    for (let i = 0; i < this.downloadShardHashes.length; i++) {
      if (this.downloadShardHashes[i].path !== path) {
        nextHashes.push(this.downloadShardHashes[i]);
      }
    }
    nextHashes.push({ path: path, hash: hash });
    this.downloadShardHashes = nextHashes;
  }

  private forgetDownloadShard(path: string): void {
    const nextTimes: DownloadShardMeta[] = [];
    for (let i = 0; i < this.downloadShardTimes.length; i++) {
      if (this.downloadShardTimes[i].path !== path) {
        nextTimes.push(this.downloadShardTimes[i]);
      }
    }
    this.downloadShardTimes = nextTimes;
    const nextHashes: DownloadShardHash[] = [];
    for (let i = 0; i < this.downloadShardHashes.length; i++) {
      if (this.downloadShardHashes[i].path !== path) {
        nextHashes.push(this.downloadShardHashes[i]);
      }
    }
    this.downloadShardHashes = nextHashes;
  }

  private downloadShardHashFor(path: string): string {
    for (let i = 0; i < this.downloadShardHashes.length; i++) {
      if (this.downloadShardHashes[i].path === path) {
        return this.downloadShardHashes[i].hash;
      }
    }
    return '';
  }

  // 拉取时间戳变化的画廊分片，只替换受影响画廊的清单条目。
  private async pullDownloadManifestShards(client: WebDavClient): Promise<void> {
    const indexText = await client.getText(DOWNLOAD_MANIFEST_INDEX);
    if (!indexText.ok || indexText.text.length === 0) {
      return;
    }
    let index: DownloadManifestIndex;
    try {
      index = JSON.parse(indexText.text) as DownloadManifestIndex;
    } catch (error) {
      return;
    }
    const scheme = typeof index.scheme === 'number' ? index.scheme : 1;
    if (scheme < 2) {
      await this.pullLegacyPerGalleryShards(client, index);
      return;
    }
    const shards = Array.isArray(index.shards) ? index.shards : [];
    const knownPaths: string[] = [];
    for (let i = 0; i < shards.length; i++) {
      knownPaths.push(shards[i].path);
    }
    const nextTimes: DownloadShardMeta[] = [];
    for (let i = 0; i < this.downloadShardTimes.length; i++) {
      if (knownPaths.indexOf(this.downloadShardTimes[i].path) >= 0) {
        nextTimes.push(this.downloadShardTimes[i]);
      }
    }
    this.downloadShardTimes = nextTimes;
    for (let i = 0; i < shards.length; i++) {
      const shard = shards[i];
      if (this.downloadShardTimeFor(shard.path) === shard.time) {
        continue;
      }
      const oldDirs = this.downloadShardDirsFor(shard.path);
      const text = await client.getText(shard.path);
      const removedDirs: string[] = oldDirs.slice();
      if (text.ok && text.text.length > 0) {
        try {
          const parsed = JSON.parse(text.text) as DownloadManifestShard;
          const newDirs: string[] = Array.isArray(parsed.dirs) ? parsed.dirs : [];
          for (let d = 0; d < newDirs.length; d++) {
            if (removedDirs.indexOf(newDirs[d]) < 0) {
              removedDirs.push(newDirs[d]);
            }
          }
          const kept: DownloadManifestEntry[] = [];
          for (let e = 0; e < this.downloadManifestEntries.length; e++) {
            if (removedDirs.indexOf(galleryDirOfPath(this.downloadManifestEntries[e].path)) < 0) {
              kept.push(this.downloadManifestEntries[e]);
            }
          }
          if (Array.isArray(parsed.files)) {
            for (let f = 0; f < parsed.files.length; f++) {
              kept.push(parsed.files[f]);
            }
          }
          this.downloadManifestEntries = kept;
          this.rememberDownloadShard(shard.path, shard.time, simpleTextHash(text.text), newDirs);
          logRemoteStorageInfo('download manifest shard pulled path=' + shard.path.substring(shard.path.lastIndexOf('/') + 1) +
            ' entries=' + (Array.isArray(parsed.files) ? parsed.files.length.toString() : '0'));
        } catch (error) {
        }
      } else {
        const kept: DownloadManifestEntry[] = [];
        for (let e = 0; e < this.downloadManifestEntries.length; e++) {
          if (removedDirs.indexOf(galleryDirOfPath(this.downloadManifestEntries[e].path)) < 0) {
            kept.push(this.downloadManifestEntries[e]);
          }
        }
        this.downloadManifestEntries = kept;
        this.forgetDownloadShard(shard.path);
      }
    }
  }

  private async pullLegacyPerGalleryShards(client: WebDavClient, index: DownloadManifestIndex): Promise<void> {
    const shards = Array.isArray(index.shards) ? index.shards : [];
    const knownPaths: string[] = [];
    for (let i = 0; i < shards.length; i++) {
      knownPaths.push(shards[i].path);
    }
    const nextTimes: DownloadShardMeta[] = [];
    for (let i = 0; i < this.downloadShardTimes.length; i++) {
      if (knownPaths.indexOf(this.downloadShardTimes[i].path) >= 0) {
        nextTimes.push(this.downloadShardTimes[i]);
      }
    }
    this.downloadShardTimes = nextTimes;
    const affectedDirs: string[] = [];
    for (let i = 0; i < shards.length; i++) {
      const dir = shardDirOfPath(shards[i].path);
      if (this.downloadShardTimeFor(shards[i].path) !== shards[i].time && affectedDirs.indexOf(dir) < 0) {
        affectedDirs.push(dir);
      }
    }
    for (let d = 0; d < affectedDirs.length; d++) {
      const dir = affectedDirs[d];
      const dirShards: DownloadShardMeta[] = [];
      for (let i = 0; i < shards.length; i++) {
        if (shardDirOfPath(shards[i].path) === dir) {
          dirShards.push(shards[i]);
        }
      }
      const entries: DownloadManifestEntry[] = [];
      let missing = false;
      for (let s = 0; s < dirShards.length; s++) {
        const text = await client.getText(dirShards[s].path);
        if (!text.ok || text.text.length === 0) {
          missing = true;
          break;
        }
        try {
          const parsed = JSON.parse(text.text) as DownloadManifestShard;
          if (Array.isArray(parsed.files)) {
            for (let f = 0; f < parsed.files.length; f++) {
              entries.push(parsed.files[f]);
            }
          }
        } catch (error) {
        }
        this.rememberDownloadShard(dirShards[s].path, dirShards[s].time, simpleTextHash(text.text));
      }
      const kept: DownloadManifestEntry[] = [];
      for (let i = 0; i < this.downloadManifestEntries.length; i++) {
        if (galleryDirOfPath(this.downloadManifestEntries[i].path) !== dir) {
          kept.push(this.downloadManifestEntries[i]);
        }
      }
      if (!missing) {
        for (let i = 0; i < entries.length; i++) {
          kept.push(entries[i]);
        }
        logRemoteStorageInfo('download manifest shard pulled dir=' + dir +
          ' entries=' + entries.length.toString());
      }
      this.downloadManifestEntries = kept;
    }
  }

  // 按条目数量分片：每片 ≤1000 条且 ≤1MB；画廊按名称哈希固定落在某个桶，改动只重写所在桶。
  private async writeDownloadShardsForGalleries(client: WebDavClient, dirs: string[]): Promise<boolean> {
    const totalEntries = this.downloadManifestEntries.length;
    const targetCount = Math.max(1, Math.ceil(totalEntries / MANIFEST_SHARD_MAX_ITEMS));
    const reshard = this.downloadShardScheme < 2 || targetCount !== this.downloadShardCount;
    const previousMetas = this.downloadShardTimes.slice();
    if (reshard) {
      this.downloadShardTimes = [];
      this.downloadShardHashes = [];
    }
    const bucketSet: number[] = [];
    if (reshard) {
      for (let i = 0; i < totalEntries; i++) {
        const dir = galleryDirOfPath(this.downloadManifestEntries[i].path);
        if (dir.length === 0) {
          continue;
        }
        const bucket = dirBucket(dir, targetCount);
        if (bucketSet.indexOf(bucket) < 0) {
          bucketSet.push(bucket);
        }
      }
    } else {
      for (let i = 0; i < dirs.length; i++) {
        if (dirs[i].length === 0) {
          continue;
        }
        const bucket = dirBucket(dirs[i], targetCount);
        if (bucketSet.indexOf(bucket) < 0) {
          bucketSet.push(bucket);
        }
      }
    }
    let indexChanged = false;
    const now = Date.now();
    for (let b = 0; b < bucketSet.length; b++) {
      const bucket = bucketSet[b];
      const bucketEntries: DownloadManifestEntry[] = [];
      for (let i = 0; i < totalEntries; i++) {
        const dir = galleryDirOfPath(this.downloadManifestEntries[i].path);
        if (dir.length > 0 && dirBucket(dir, targetCount) === bucket) {
          bucketEntries.push(this.downloadManifestEntries[i]);
        }
      }
      bucketEntries.sort((left: DownloadManifestEntry, right: DownloadManifestEntry): number => {
        if (left.path !== right.path) {
          return left.path < right.path ? -1 : 1;
        }
        return 0;
      });
      const partTexts: string[] = [];
      const partDirs: string[][] = [];
      let chunk: DownloadManifestEntry[] = [];
      let chunkDirs: string[] = [];
      let chunkBytes = 0;
      for (let i = 0; i < bucketEntries.length; i++) {
        const size = JSON.stringify(bucketEntries[i]).length + 1;
        if (chunk.length > 0 && (chunk.length >= MANIFEST_SHARD_MAX_ITEMS ||
          chunkBytes + size > MANIFEST_SHARD_MAX_BYTES)) {
          partTexts.push(JSON.stringify({ version: 2, updatedAt: now, dirs: chunkDirs, files: chunk }));
          partDirs.push(chunkDirs);
          chunk = [];
          chunkDirs = [];
          chunkBytes = 0;
        }
        const dir = galleryDirOfPath(bucketEntries[i].path);
        if (dir.length > 0 && chunkDirs.indexOf(dir) < 0) {
          chunkDirs.push(dir);
        }
        chunk.push(bucketEntries[i]);
        chunkBytes += size;
      }
      if (chunk.length > 0) {
        partTexts.push(JSON.stringify({ version: 2, updatedAt: now, dirs: chunkDirs, files: chunk }));
        partDirs.push(chunkDirs);
      }
      const existingTimes: DownloadShardMeta[] = [];
      for (let i = 0; i < this.downloadShardTimes.length; i++) {
        if (shardBucketOfPath(this.downloadShardTimes[i].path) === bucket) {
          existingTimes.push(this.downloadShardTimes[i]);
        }
      }
      for (let i = 0; i < partTexts.length; i++) {
        const path = shardPathForBucket(bucket, i);
        const hash = simpleTextHash(partTexts[i]);
        const knownHash = this.downloadShardHashFor(path);
        let listed = false;
        for (let j = 0; j < existingTimes.length; j++) {
          if (existingTimes[j].path === path) {
            listed = true;
            break;
          }
        }
        if (knownHash === hash && listed) {
          continue;
        }
        const uploaded = await client.putText(path, partTexts[i]);
        if (uploaded.ok) {
          this.rememberDownloadShard(path, now, hash, partDirs[i]);
          indexChanged = true;
        }
      }
      for (let i = 0; i < existingTimes.length; i++) {
        if (shardPartIndex(existingTimes[i].path) >= partTexts.length) {
          await client.deleteFile(existingTimes[i].path);
          this.forgetDownloadShard(existingTimes[i].path);
          indexChanged = true;
        }
      }
    }
    if (reshard) {
      const newPaths: string[] = [];
      for (let i = 0; i < this.downloadShardTimes.length; i++) {
        newPaths.push(this.downloadShardTimes[i].path);
      }
      for (let i = 0; i < previousMetas.length; i++) {
        if (newPaths.indexOf(previousMetas[i].path) < 0) {
          await client.deleteFile(previousMetas[i].path);
        }
      }
      indexChanged = true;
    }
    this.downloadShardScheme = 2;
    this.downloadShardCount = targetCount;
    return indexChanged;
  }

  private async uploadDownloadManifestIndex(client: WebDavClient): Promise<void> {
    const index: DownloadManifestIndex = {
      version: 2,
      updatedAt: Date.now(),
      scheme: 2,
      shards: this.downloadShardTimes.slice()
    };
    const text = JSON.stringify(index);
    const hash = simpleTextHash(text);
    if (hash !== this.downloadManifestIndexHash) {
      const uploaded = await client.putText(DOWNLOAD_MANIFEST_INDEX, text);
      if (uploaded.ok) {
        this.downloadManifestIndexHash = hash;
      }
    }
    const stat = await this.remoteFileStamp(client, DOWNLOAD_MANIFEST_INDEX);
    if (stat.found) {
      this.downloadManifestIndexStamp = stat.stamp;
      this.downloadManifestStamp = stat.stamp;
    }
  }

  private ensureDownloadManifestCacheLoaded(context: common.UIAbilityContext): void {
    if (this.downloadManifestCacheLoaded) {
      return;
    }
    this.downloadManifestCacheLoaded = true;
    try {
      const text = fs.readTextSync(context.filesDir + '/' + DOWNLOAD_MANIFEST_CACHE_FILE);
      const parsed = JSON.parse(text) as DownloadManifestCache;
      this.downloadShardTimes = Array.isArray(parsed.shards) ? parsed.shards : [];
      this.downloadShardHashes = Array.isArray(parsed.shardHashes) ? parsed.shardHashes : [];
      this.downloadManifestEntries = Array.isArray(parsed.entries) ? parsed.entries : [];
      this.downloadManifestIndexHash = typeof parsed.indexHash === 'string' ? parsed.indexHash : '';
      this.downloadShardScheme = typeof parsed.scheme === 'number' ? parsed.scheme : 0;
      this.downloadShardCount = typeof parsed.shardCount === 'number' ? parsed.shardCount : 0;
    } catch (error) {
    }
  }

  private saveDownloadManifestCache(context: common.UIAbilityContext): void {
    const payload: DownloadManifestCache = {
      version: 2,
      updatedAt: Date.now(),
      scheme: this.downloadShardScheme,
      shardCount: this.downloadShardCount,
      shards: this.downloadShardTimes,
      shardHashes: this.downloadShardHashes,
      entries: this.downloadManifestEntries,
      indexHash: this.downloadManifestIndexHash
    };
    writeTextFileQuietly(context.filesDir + '/' + DOWNLOAD_MANIFEST_CACHE_FILE, JSON.stringify(payload));
  }

  private mirrorCheckFor(name: string): MirrorCheckRecord | null {
    for (let i = 0; i < this.mirrorChecks.length; i++) {
      if (this.mirrorChecks[i].name === name) {
        return this.mirrorChecks[i];
      }
    }
    return null;
  }

  private rememberMirrorCheck(name: string, mtime: number): void {
    const next: MirrorCheckRecord[] = [];
    for (let i = 0; i < this.mirrorChecks.length; i++) {
      if (this.mirrorChecks[i].name !== name) {
        next.push(this.mirrorChecks[i]);
      }
    }
    if (mtime > 0) {
      next.push({ name: name, mtime: mtime });
    }
    this.mirrorChecks = next;
  }

  private async computeFingerprint(context: common.UIAbilityContext): Promise<string> {
    const historyLength = ehHistoryStore.getItems().length;
    const parts: string[] = [
      ehSettingsStore.getTransferEntries().length.toString(),
      ehBookmarkStore.getBackupItems().length.toString(),
      syncPageMarksEnabled() ? (AppStorage.get<number>(PAGE_MARK_VERSION) ?? 0).toString() : 'off',
      ehFilterStore.getRules().length.toString(),
      ehCommentBlacklistStore.getBackupItems().length.toString(),
      ehSearchHistoryStore.getKeywords().length.toString(),
      historyLength.toString(),
      ehDownloadStore.manualOrderRevision().toString(),
      remoteStorageProfileStore.getProfiles().length.toString()
    ];
    return parts.join(':');
  }

  private async loadState(context: common.UIAbilityContext): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(context, { name: PREFERENCES_NAME });
      const lastSync = await prefs.get(LAST_SYNC_KEY, 0);
      const lastPull = await prefs.get(LAST_PULL_KEY, 0);
      const fingerprint = await prefs.get(FINGERPRINT_KEY, '');
      const serverTimes = await prefs.get(SERVER_TIMES_KEY, '[]');
      const mirrorChecks = await prefs.get(MIRROR_CHECKS_KEY, '[]');
      const deviceId = await prefs.get(DEVICE_ID_KEY, '');
      const manifestStamp = await prefs.get(MANIFEST_STAMP_KEY, '');
      const manifestSections = await prefs.get(MANIFEST_SECTIONS_KEY, '[]');
      const sectionHashes = await prefs.get(SECTION_HASHES_KEY, '[]');
      const downloadManifestStamp = await prefs.get(DOWNLOAD_MANIFEST_STAMP_KEY, '');
      const tombstonesHash = await prefs.get(TOMBSTONES_HASH_KEY, '');
      const shardSyncVersion = await prefs.get(SHARD_SYNC_VERSION_KEY, 0);
      this.manifestStamp = typeof manifestStamp === 'string' ? manifestStamp : '';
      this.downloadManifestStamp = typeof downloadManifestStamp === 'string' ? downloadManifestStamp : '';
      this.tombstonesHash = typeof tombstonesHash === 'string' ? tombstonesHash : '';
      if (typeof manifestSections === 'string') {
        try {
          this.manifestSections = JSON.parse(manifestSections) as string[];
        } catch (parseError) {
          this.manifestSections = [];
        }
      }
      if (typeof sectionHashes === 'string') {
        try {
          this.sectionHashes = JSON.parse(sectionHashes) as SyncSectionHash[];
        } catch (parseError) {
          this.sectionHashes = [];
        }
      }
      this.lastSyncAt = typeof lastSync === 'number' ? lastSync : 0;
      this.lastPulledAt = typeof lastPull === 'number' ? lastPull : 0;
      this.fingerprint = typeof fingerprint === 'string' ? fingerprint : '';
      if (typeof serverTimes === 'string') {
        try {
          this.serverTimes = JSON.parse(serverTimes) as RemoteSyncServerTime[];
        } catch (parseError) {
          this.serverTimes = [];
        }
      }
      if (typeof mirrorChecks === 'string') {
        try {
          this.mirrorChecks = JSON.parse(mirrorChecks) as MirrorCheckRecord[];
        } catch (parseError) {
          this.mirrorChecks = [];
        }
      }
      this.shardSyncVersion = typeof shardSyncVersion === 'number' ? shardSyncVersion : 0;
      if (this.shardSyncVersion < SHARD_SYNC_VERSION) {
        const nextTimes: RemoteSyncServerTime[] = [];
        for (let i = 0; i < this.serverTimes.length; i++) {
          if (this.serverTimes[i].name.indexOf(HISTORY_SHARD_PREFIX) !== 0) {
            nextTimes.push(this.serverTimes[i]);
          }
        }
        this.serverTimes = nextTimes;
        this.shardSyncVersion = SHARD_SYNC_VERSION;
        // 强制下一次同步走拉取流程，立刻补上此前被跳过合并的历史分片。
        this.manifestStamp = '';
      }
      const nameId = resolveDeviceIdentity(context);
      this.deviceName = resolveDeviceDisplayName(context);
      this.deviceId = nameId.length > 0 ? nameId :
        (typeof deviceId === 'string' && deviceId.length > 0 ? deviceId :
          ('device_' + Date.now().toString() + '_' + Math.floor(Math.random() * 100000).toString()));
    } catch (error) {
    }
  }

  private async persistState(context: common.UIAbilityContext): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(context, { name: PREFERENCES_NAME });
      await prefs.put(LAST_SYNC_KEY, this.lastSyncAt);
      await prefs.put(LAST_PULL_KEY, this.lastPulledAt);
      await prefs.put(FINGERPRINT_KEY, this.fingerprint);
      await prefs.put(SERVER_TIMES_KEY, JSON.stringify(this.serverTimes));
      await prefs.put(MIRROR_CHECKS_KEY, JSON.stringify(this.mirrorChecks));
      await prefs.put(DEVICE_ID_KEY, this.deviceId);
      await prefs.put(MANIFEST_STAMP_KEY, this.manifestStamp);
      await prefs.put(MANIFEST_SECTIONS_KEY, JSON.stringify(this.manifestSections));
      await prefs.put(SECTION_HASHES_KEY, JSON.stringify(this.sectionHashes));
      await prefs.put(DOWNLOAD_MANIFEST_STAMP_KEY, this.downloadManifestStamp);
      await prefs.put(TOMBSTONES_HASH_KEY, this.tombstonesHash);
      await prefs.put(SHARD_SYNC_VERSION_KEY, this.shardSyncVersion);
      await prefs.flush();
    } catch (error) {
    }
  }

  refreshConfiguration(): void {
    const profile = remoteStorageProfileStore.profileForPurpose(REMOTE_STORAGE_PURPOSE_SYNC);
    if (profile === null) {
      this.setStatus(uiText('Sync disabled'), uiText('Enable a sync folder in Download settings'), false);
      return;
    }
    this.publishStatus(profile, uiText('Pending sync'), '');
    this.dirty = true;
    if (this.started && !this.busy) {
      this.schedule(DIRTY_DEBOUNCE_MS);
    }
  }

  private publishStatus(profile: RemoteStorageProfile, text: string, detail: string,
    active: boolean = false): void {
    const serverDetail = detail.length > 0 ? detail :
      (uiText('Server: ') + (profile.name.length > 0 ? profile.name + ' · ' : '') + profile.url);
    this.setStatus(text, serverDetail, active);
  }

  private publishProgress(title: string, detail: string, percent: number, speed: string = '',
    bytes: string = ''): void {
    AppStorage.setOrCreate<string>(REMOTE_SYNC_PROGRESS_TITLE_KEY, title);
    AppStorage.setOrCreate<string>(REMOTE_SYNC_PROGRESS_DETAIL_KEY, detail);
    AppStorage.setOrCreate<number>(REMOTE_SYNC_PROGRESS_PERCENT_KEY, percent);
    AppStorage.setOrCreate<string>(REMOTE_SYNC_PROGRESS_SPEED_KEY, speed);
    AppStorage.setOrCreate<string>(REMOTE_SYNC_PROGRESS_BYTES_KEY, bytes);
  }

  private sectionLabel(name: string): string {
    if (name === 'settings') {
      return uiText('Settings');
    }
    if (name === 'bookmarks') {
      return uiText('Bookmarks');
    }
    if (name === 'filters') {
      return uiText('Filter rules');
    }
    if (name === 'blacklist') {
      return uiText('Comment blacklist');
    }
    if (name === 'searchHistory') {
      return uiText('Search history');
    }
    if (name === PAGE_MARK_SECTION) return uiText('Marked pages');
    if (name === 'browsePositions') {
      return uiText('Browse positions');
    }
    if (name === 'readingProgress') {
      return uiText('Reading progress');
    }
    if (name === SYNC_SECTION_DOWNLOADS) {
      return uiText('Downloads');
    }
    if (name === 'history' || name.indexOf(HISTORY_SHARD_PREFIX) === 0) {
      return uiText('History');
    }
    return name;
  }

  private setStatus(text: string, detail: string, active: boolean = false): void {
    const revision = AppStorage.get<number>(REMOTE_SYNC_STATUS_REVISION_KEY) ?? 0;
    AppStorage.setOrCreate<string>(REMOTE_SYNC_STATUS_TEXT_KEY, text);
    AppStorage.setOrCreate<string>(REMOTE_SYNC_STATUS_DETAIL_KEY, detail);
    AppStorage.setOrCreate<boolean>(REMOTE_SYNC_ACTIVE_KEY, active);
    AppStorage.setOrCreate<number>(REMOTE_SYNC_STATUS_REVISION_KEY, revision + 1);
  }
}

interface CustomProfileLike {
  id: string;
}

interface FilterRuleLike {
  mode?: number;
  text?: string;
  enabled?: boolean;
}

function mergeCustomProfiles<T extends CustomProfileLike>(local: T[], remote: T[]): T[] {
  const localIds: string[] = [];
  for (let i = 0; i < local.length; i++) {
    localIds.push(local[i].id);
  }
  const merged: T[] = local.slice();
  for (let i = 0; i < remote.length; i++) {
    const id = remote[i].id;
    if (typeof id === 'string' && id.length > 0 && localIds.indexOf(id) < 0) {
      merged.push(remote[i]);
      localIds.push(id);
    }
  }
  return merged;
}

function syncTimeText(timestamp: number): string {
  if (timestamp <= 0) {
    return '';
  }
  const date = new Date(timestamp);
  const hours = date.getHours();
  const minutes = date.getMinutes();
  return (hours < 10 ? '0' + hours.toString() : hours.toString()) + ':' +
    (minutes < 10 ? '0' + minutes.toString() : minutes.toString());
}

// Device name is user visible and stable across reinstalls (renaming produces a new identity and
// one extra merge). Falls back to the market/model pair when the setting is not readable.
function resolveDeviceDisplayName(context: common.UIAbilityContext): string {
  let name = '';
  try {
    name = settings.getValueSync(context, settings.general.DEVICE_NAME, '');
  } catch (error) {
    name = '';
  }
  if (name.length === 0) {
    name = deviceInfo.marketName;
  }
  const model = deviceInfo.productModel.length > 0 ? deviceInfo.productModel : deviceInfo.hardwareModel;
  const parts: string[] = [];
  if (name.length > 0) {
    parts.push(name);
  }
  if (model.length > 0) {
    parts.push(model);
  }
  return parts.join(' ');
}

function resolveDeviceIdentity(context: common.UIAbilityContext): string {
  const display = resolveDeviceDisplayName(context);
  if (display.length === 0) {
    return '';
  }
  const model = deviceInfo.productModel.length > 0 ? deviceInfo.productModel : deviceInfo.hardwareModel;
  let name = '';
  try {
    name = settings.getValueSync(context, settings.general.DEVICE_NAME, '');
  } catch (error) {
    name = '';
  }
  if (name.length === 0) {
    name = deviceInfo.marketName;
  }
  if (name.length === 0) {
    name = display;
  }
  return 'device_' + sanitizeDeviceToken(name) + '_' + sanitizeDeviceToken(model);
}

function sanitizeDeviceToken(value: string): string {
  const trimmed = value.trim().replace(/\s+/g, '-');
  const safe = trimmed.replace(/[^A-Za-z0-9_-]/g, '');
  return safe.length > 0 ? safe.substring(0, 48) : 'unknown';
}

function profilesWithoutPasswords(profiles: RemoteStorageProfile[]): RemoteStorageProfile[] {
  const result: RemoteStorageProfile[] = [];
  for (let i = 0; i < profiles.length; i++) {
    const profile = profiles[i];
    result.push({
      id: profile.id,
      name: profile.name,
      kind: profile.kind,
      url: profile.url,
      port: profile.port,
      username: profile.username,
      password: '',
      basePath: profile.basePath,
      useForBackup: profile.useForBackup,
      useForSync: profile.useForSync,
      useForDownloads: profile.useForDownloads,
      ignoreCertificate: profile.ignoreCertificate,
      updatedAt: profile.updatedAt
    });
  }
  return result;
}

function formatTransferBytes(bytes: number): string {
  if (bytes >= 1024 * 1024 * 1024) {
    return (bytes / (1024 * 1024 * 1024)).toFixed(2) + ' GB';
  }
  if (bytes >= 1024 * 1024) {
    return (bytes / (1024 * 1024)).toFixed(1) + ' MB';
  }
  if (bytes >= 1024) {
    return (bytes / 1024).toFixed(0) + ' KB';
  }
  return Math.max(0, Math.round(bytes)).toString() + ' B';
}

function formatTransferRate(bytesPerSecond: number): string {
  if (bytesPerSecond <= 0) {
    return '';
  }
  return formatTransferBytes(bytesPerSecond) + '/s';
}

async function readMirrorFileSnapshot(path: string): Promise<MirrorFileSnapshot | null> {
  let fd = -1;
  try {
    fd = (await fs.open(path, fs.OpenMode.READ_ONLY)).fd;
    const before = await fs.stat(fd);
    const size = before.size;
    if (!before.isFile() || !Number.isSafeInteger(size) || size <= 0) {
      return null;
    }
    const buffer = new ArrayBuffer(size);
    const output = new Uint8Array(buffer);
    const chunk = new ArrayBuffer(Math.min(size, 512 * 1024));
    let read = 0;
    while (read < size) {
      const count = await fs.read(fd, chunk, { length: Math.min(chunk.byteLength, size - read) });
      if (count <= 0) return null;
      output.set(new Uint8Array(chunk, 0, count), read);
      read += count;
    }
    const after = await fs.stat(path);
    if (after.ino !== before.ino || after.size !== size || after.mtime !== before.mtime) return null;
    // Keep the timestamp of the uploaded bytes even if the file changes while
    // the network request is in flight.
    return { data: buffer, mtime: before.mtime > 0 ? Math.round(before.mtime * 1000) : 0 };
  } catch (error) {
    return null;
  } finally {
    if (fd >= 0) {
      try {
        await fs.close(fd);
      } catch (error) {
      }
    }
  }
}

function dirBucket(dir: string, count: number): number {
  let hash = 5381;
  for (let i = 0; i < dir.length; i++) {
    hash = ((hash << 5) + hash + dir.charCodeAt(i)) | 0;
  }
  const unsigned = hash >>> 0;
  return count > 0 ? unsigned % count : 0;
}

function shardPathForBucket(bucket: number, part: number): string {
  return DOWNLOAD_SHARDS_FOLDER + '/shard~' + bucket.toString() + '~' + part.toString() + '.json';
}

function shardBucketOfPath(path: string): number {
  const name = path.substring(path.lastIndexOf('/') + 1);
  const parts = name.split('~');
  if (parts.length < 3) {
    return -1;
  }
  const parsed = Number.parseInt(parts[1]);
  return Number.isNaN(parsed) ? -1 : parsed;
}

function galleryDirOfPath(path: string): string {
  const index = path.indexOf('/');
  return index > 0 ? path.substring(0, index) : '';
}

function shardDirOfPath(path: string): string {
  const slash = path.lastIndexOf('/');
  const name = slash >= 0 ? path.substring(slash + 1) : path;
  const dot = name.lastIndexOf('.');
  const base = dot > 0 ? name.substring(0, dot) : name;
  const tilde = base.lastIndexOf('~');
  return tilde > 0 ? base.substring(0, tilde) : base;
}

function shardPartIndex(path: string): number {
  const slash = path.lastIndexOf('/');
  const name = slash >= 0 ? path.substring(slash + 1) : path;
  const dot = name.lastIndexOf('.');
  const base = dot > 0 ? name.substring(0, dot) : name;
  const tilde = base.lastIndexOf('~');
  if (tilde < 0) {
    return 0;
  }
  const parsed = Number.parseInt(base.substring(tilde + 1));
  return Number.isNaN(parsed) ? 0 : parsed;
}

function writeTextFileQuietly(path: string, value: string): void {
  let file: fs.File | null = null;
  try {
    file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.READ_WRITE);
    fs.writeSync(file.fd, value);
  } catch (error) {
  } finally {
    if (file !== null) {
      try {
        fs.closeSync(file);
      } catch (error) {
      }
    }
  }
}

function historyShardOwner(name: string): string {
  const rest = name.substring(HISTORY_SHARD_PREFIX.length);
  const tilde = rest.lastIndexOf('~');
  return tilde < 0 ? '' : rest.substring(0, tilde);
}

function historyShardIndex(name: string): number {
  const rest = name.substring(HISTORY_SHARD_PREFIX.length);
  const tilde = rest.lastIndexOf('~');
  const suffix = tilde < 0 ? rest : rest.substring(tilde + 1);
  const parsed = Number.parseInt(suffix);
  return Number.isNaN(parsed) ? 0 : parsed;
}

function simpleTextHash(value: string): string {
  let hash = 5381;
  for (let i = 0; i < value.length; i++) {
    hash = ((hash << 5) + hash + value.charCodeAt(i)) | 0;
  }
  return (hash >>> 0).toString(16) + ':' + value.length.toString();
}

function downloadStoreSignature(items: DownloadInfo[]): string {
  let hash = 5381;
  for (let i = 0; i < items.length; i++) {
    const text = items[i].gid.toString() + ':' + items[i].time.toString() + ':' + items[i].state +
      ':' + items[i].label;
    for (let j = 0; j < text.length; j++) {
      hash = ((hash << 5) + hash + text.charCodeAt(j)) | 0;
    }
  }
  return items.length.toString() + ':' + (hash >>> 0).toString(16);
}

export const remoteStorageSyncService = new RemoteStorageSyncService();
