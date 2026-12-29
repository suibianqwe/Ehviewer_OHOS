import { common } from '@kit.AbilityKit';
import { galleryStatusStore } from './GalleryStatusStore';
import { preferences } from '@kit.ArkData';
import { GalleryCategory, GalleryDetail, GalleryInfo, GalleryTagGroup } from '../model/GalleryModels';

import { syncTombstoneStore } from './SyncTombstoneStore';
import { completeDownloadManualOrder, moveDownloadInOrder, DownloadManualOrderBackup,
  normalizeDownloadOrderBackup, newerDownloadOrder } from './DownloadManualOrder';

const PREFERENCES_NAME: string = 'ehviewer_downloads';
const SYNC_SECTION_DOWNLOAD_LABELS: string = 'downloadLabels';
export const SYNC_SECTION_DOWNLOADS: string = 'downloads';
const VALUES_KEY: string = 'items';
const LABELS_KEY: string = 'labels';
const MANUAL_ORDER_KEY: string = 'manual_order';
const MANUAL_ORDER_TIME_KEY: string = 'manual_order_time';
const DOWNLOAD_NOTIFY_DEBOUNCE_MS: number = 50;
const DOWNLOAD_SAVE_DEBOUNCE_MS: number = 500;

export enum DownloadState {
  Invalid = 'invalid',
  None = 'none',
  Wait = 'wait',
  Downloading = 'downloading',
  Finish = 'finish',
  Failed = 'failed',
  Update = 'update'
}

export interface DownloadInfo extends GalleryInfo {
  updateSourceGid?: number;
  state: DownloadState;
  legacy: number;
  time: number;
  label: string;
  archiveUri: string;
  speed: number;
  remaining: number;
  finished: number;
  downloaded: number;
  total: number;
  fileSize: number;
}

export interface DownloadLabel {
  label: string;
  time: number;
}

type DownloadStoreListener = (items: DownloadInfo[], labels: DownloadLabel[]) => void;

export interface DownloadProgress {
  gid: number;
  finished: number;
  downloaded: number;
  total: number;
  speed: number;
  remaining: number;
  fileSize: number;
  archiveUri: string;
}

type DownloadProgressListener = (updates: DownloadProgress[]) => void;

interface DownloadStoreSubscription {
  listener: DownloadStoreListener;
  onProgress?: DownloadProgressListener;
}

interface StoredDownloadInfo {
  updateSourceGid?: number;
  gid?: number;
  token?: string;
  title?: string;
  titleJpn?: string;
  thumb?: string;
  category?: number;
  posted?: string;
  uploader?: string;
  rating?: number;
  rated?: boolean;
  simpleLanguage?: string;
  simpleTags?: string[];
  pages?: number;
  thumbWidth?: number;
  thumbHeight?: number;
  favoriteSlot?: number;
  favoriteName?: string;
  tagList?: string[];
  detailTags?: StoredGalleryTagGroup[];
  detailLanguage?: string;
  detailSize?: string;
  state?: string;
  legacy?: number;
  time?: number;
  label?: string;
  archiveUri?: string;
  speed?: number;
  remaining?: number;
  finished?: number;
  downloaded?: number;
  total?: number;
  fileSize?: number;
}

interface StoredGalleryTagGroup {
  namespace?: string;
  tags?: string[];
}

interface StoredDownloadLabel {
  label?: string;
  time?: number;
}

export class EhDownloadStore {
  private context: common.UIAbilityContext | undefined = undefined;
  private items: DownloadInfo[] = [];
  private labels: DownloadLabel[] = [];
  private manualOrder: number[] = [];
  private manualOrderTime: number = 0;
  private loaded: boolean = false;
  private loadPromise: Promise<void> | null = null;
  private listeners: DownloadStoreSubscription[] = [];
  private pendingProgress: Map<number, DownloadInfo> = new Map();
  private indexedItemCount: number = -1;
  private cachedItemIndexes: Map<number, number> = new Map();
  private notifyTimer: number = -1;
  private saveRevision: number = 0;
  private savePromise: Promise<void> | null = null;

  subscribe(listener: DownloadStoreListener, onProgress?: DownloadProgressListener): () => void {
    const subscription: DownloadStoreSubscription = { listener: listener, onProgress: onProgress };
    this.listeners.push(subscription);
    listener(this.getItems(), this.getLabels());
    return () => {
      const next: DownloadStoreSubscription[] = [];
      for (let i = 0; i < this.listeners.length; i++) {
        if (this.listeners[i] !== subscription) {
          next.push(this.listeners[i]);
        }
      }
      this.listeners = next;
    };
  }

  getItems(): DownloadInfo[] {
    return cloneDownloadInfos(this.items);
  }

  getGalleryIds(): number[] {
    return this.items.map((item: DownloadInfo) => item.gid);
  }

  getUpdatingGalleryIds(): number[] {
    return this.items.filter((item: DownloadInfo): boolean => item.updateSourceGid !== undefined)
      .map((item: DownloadInfo): number => item.gid);
  }

  getManualOrder(): number[] {
    return completeDownloadManualOrder(this.manualOrder, this.getGalleryIds());
  }

  getManualOrderBackup(): DownloadManualOrderBackup {
    return { updatedAt: this.manualOrderTime,
      gids: completeDownloadManualOrder(this.manualOrder, this.manualOrder.concat(this.getGalleryIds())) };
  }

  manualOrderRevision(): number {
    return this.manualOrderTime;
  }

  mergeManualOrderBackup(value: DownloadManualOrderBackup): boolean {
    const incoming = normalizeDownloadOrderBackup(value);
    if (incoming === null || !newerDownloadOrder(this.getManualOrderBackup(), incoming)) {
      return false;
    }
    this.manualOrder = incoming.gids;
    this.manualOrderTime = incoming.updatedAt;
    this.notifyChanged();
    return true;
  }

  seedManualOrder(visibleGids: number[]): void {
    if (this.manualOrder.length === 0) {
      this.manualOrder = completeDownloadManualOrder(visibleGids, this.getGalleryIds());
      this.manualOrderTime = Math.max(Date.now(), this.manualOrderTime + 1);
    }
  }

  moveInManualOrder(sourceGid: number, targetGid: number): boolean {
    const order = this.getManualOrder();
    if (!moveDownloadInOrder(order, sourceGid, targetGid)) {
      return false;
    }
    this.manualOrder = order;
    this.manualOrderTime = Math.max(Date.now(), this.manualOrderTime + 1);
    this.notifyChanged();
    return true;
  }

  commitVisibleManualOrder(visibleGids: number[]): boolean {
    const order = this.getManualOrder();
    const available = new Set<number>(order);
    const visible = new Set<number>(visibleGids);
    if (visible.size !== visibleGids.length || visibleGids.some((gid: number): boolean => !available.has(gid))) {
      return false;
    }
    let index = 0;
    const next = order.map((gid: number): number => visible.has(gid) ? visibleGids[index++] : gid);
    if (next.every((gid: number, position: number): boolean => gid === order[position])) return false;
    this.manualOrder = next;
    this.manualOrderTime = Math.max(Date.now(), this.manualOrderTime + 1);
    this.notifyChanged();
    return true;
  }

  getLabels(): DownloadLabel[] {
    return cloneDownloadLabels(this.labels);
  }

  contains(gid: number): boolean {
    return this.findIndex(gid) >= 0;
  }

  getItem(gid: number): DownloadInfo | null {
    const index = this.findIndex(gid);
    return index < 0 ? null : cloneDownloadInfo(this.items[index]);
  }

  queueGalleryUpdate(sourceGid: number, gallery: GalleryDetail): DownloadInfo | null {
    const source = this.getItem(sourceGid);
    if (source === null || source.gid === gallery.gid || source.state !== DownloadState.Finish) return null;
    const pending = this.items.find((item: DownloadInfo): boolean => item.updateSourceGid === sourceGid);
    if (pending !== undefined && pending.gid !== gallery.gid) {
      if (pending.state !== DownloadState.Downloading) pending.state = DownloadState.Wait;
      this.notifyChanged();
      return cloneDownloadInfo(pending);
    }
    let index = this.findIndex(gallery.gid);
    if (index < 0) {
      const item = galleryToDownloadInfo(gallery, source.label);
      item.time = source.time;
      this.items.unshift(item);
      index = 0;
    }
    const item = this.items[index];
    if (item.updateSourceGid !== undefined && item.updateSourceGid !== sourceGid) return null;
    item.label = source.label;
    item.time = source.time;
    item.updateSourceGid = sourceGid;
    if (item.state !== DownloadState.Downloading) item.state = DownloadState.Wait;
    this.notifyChanged();
    return cloneDownloadInfo(item);
  }

  completeGalleryUpdate(gid: number): DownloadInfo | null {
    const index = this.findIndex(gid);
    if (index < 0 || this.items[index].state !== DownloadState.Finish) return null;
    const updated = this.items[index];
    const source = this.getItem(updated.updateSourceGid ?? 0);
    updated.updateSourceGid = undefined;
    if (source === null || source.state !== DownloadState.Finish) return null;
    const order = this.getManualOrder().filter((value: number) => value !== gid);
    this.manualOrder = order.map((value: number): number => value === source.gid ? gid : value);
    this.manualOrderTime = Math.max(Date.now(), this.manualOrderTime + 1);
    this.items = this.items.filter((item: DownloadInfo): boolean => item.gid !== source.gid);
    this.notifyChanged();
    return source;
  }

  restoreGalleryUpdate(source: DownloadInfo, targetGid: number): void {
    if (!this.contains(source.gid)) this.items.push(cloneDownloadInfo(source));
    const index = this.findIndex(targetGid);
    if (index >= 0) this.items[index].updateSourceGid = source.gid;
    this.manualOrder = this.getManualOrder().filter((gid: number): boolean => gid !== source.gid)
      .map((gid: number): number => gid === targetGid ? source.gid : gid);
    this.manualOrderTime = Math.max(Date.now(), this.manualOrderTime + 1);
    this.notifyChanged();
  }

  addGallery(gallery: GalleryInfo, label: string = '', time: number = 0): DownloadInfo | null {
    if (gallery.gid <= 0 || gallery.token.length === 0) {
      return null;
    }

    const index = this.findIndex(gallery.gid);
    if (index >= 0) {
      const previous = this.items[index];
      const updated = galleryToDownloadInfo(gallery, previous.label);
      preserveDownloadDetailMetadata(updated, previous);
      updated.state = previous.state;
      updated.updateSourceGid = previous.updateSourceGid;
      updated.legacy = previous.legacy;
      updated.time = time > 0 ? time : previous.time;
      updated.archiveUri = previous.archiveUri;
      updated.speed = previous.speed;
      updated.remaining = previous.remaining;
      updated.finished = previous.finished;
      updated.downloaded = previous.downloaded;
      updated.total = previous.total;
      updated.fileSize = previous.fileSize;
      this.items[index] = updated;
      this.notifyChanged();
      return cloneDownloadInfo(updated);
    }

    const item = galleryToDownloadInfo(gallery, label);
    if (time > 0) {
      item.time = time;
    }
    this.items.unshift(item);
    this.notifyChanged();
    return cloneDownloadInfo(item);
  }

  importDownload(item: DownloadInfo): boolean {
    const normalized = storedToDownloadInfo(item as StoredDownloadInfo);
    if (normalized.gid <= 0 || normalized.token.length === 0) {
      return false;
    }
    const index = this.findIndex(normalized.gid);
    if (index >= 0) {
      this.items[index] = normalized;
    } else {
      this.items.unshift(normalized);
    }
    this.notifyChanged();
    return true;
  }

  removeGallery(gid: number): void {
    const next: DownloadInfo[] = [];
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].gid !== gid) {
        next.push(cloneDownloadInfo(this.items[i]));
      }
    }
    this.items = next;
    syncTombstoneStore.recordDeletion(this.context, SYNC_SECTION_DOWNLOADS, gid.toString());
    this.notifyChanged();
  }

  // 下载列表同步：去掉速度、剩余时间、本地归档路径等只在本机有意义的数据。
  getSyncItems(): DownloadInfo[] {
    // An update is one logical download. Other devices keep the complete old
    // version until the replacement is committed and its source link is cleared.
    const all = this.getItems();
    const gids = new Set<number>(all.map((item: DownloadInfo): number => item.gid));
    const items = all.filter((item: DownloadInfo): boolean =>
      item.updateSourceGid === undefined || !gids.has(item.updateSourceGid));
    for (let i = 0; i < items.length; i++) {
      items[i].speed = 0;
      items[i].remaining = 0;
      items[i].archiveUri = '';
      items[i].legacy = 0;
      items[i].updateSourceGid = undefined;
    }
    return items;
  }

  // 合并另一台设备的下载列表：按 gid 匹配，较新的记录更新元数据，同时保留本机状态与进度。
  mergeSyncItems(items: DownloadInfo[]): number {
    if (!Array.isArray(items)) {
      return 0;
    }
    const originalLength = this.items.length;
    let changed = 0;
    for (let i = 0; i < items.length; i++) {
      const raw = items[i];
      if (raw === null || raw === undefined || typeof raw.gid !== 'number' || raw.gid <= 0 ||
        typeof raw.token !== 'string' || raw.token.length === 0) {
        continue;
      }
      const incoming = cloneDownloadInfo(raw);
      incoming.speed = 0;
      incoming.remaining = 0;
      incoming.archiveUri = '';
      incoming.legacy = 0;
      incoming.updateSourceGid = undefined;
      if (typeof incoming.time !== 'number' || incoming.time <= 0) {
        incoming.time = 0;
      }
      const index = this.findIndex(incoming.gid);
      if (index < 0) {
        incoming.speed = 0;
        incoming.remaining = 0;
        incoming.archiveUri = '';
        if (incoming.state !== DownloadState.Finish) {
          incoming.state = DownloadState.None;
        }
        // Append while merging to keep all existing positions valid.
        this.cachedItemIndexes.set(incoming.gid, this.items.length);
        this.items.push(incoming);
        this.indexedItemCount = this.items.length;
        changed++;
        continue;
      }
      const local = this.items[index];
      const incomingFinished = incoming.state === DownloadState.Finish;
      const localFinished = local.state === DownloadState.Finish;
      if (incoming.time > local.time || (incomingFinished && !localFinished && incoming.time >= local.time)) {
        incoming.state = local.state;
        incoming.updateSourceGid = local.updateSourceGid;
        incoming.speed = local.speed;
        incoming.remaining = local.remaining;
        incoming.finished = local.finished;
        incoming.downloaded = local.downloaded;
        incoming.total = local.total > 0 ? local.total : incoming.total;
        incoming.archiveUri = local.archiveUri;
        if (local.fileSize > 0) incoming.fileSize = local.fileSize;
        if (!incoming.detailSize) incoming.detailSize = local.detailSize;
        if (!incoming.detailLanguage) incoming.detailLanguage = local.detailLanguage;
        if (!incoming.detailTags || incoming.detailTags.length === 0) incoming.detailTags = local.detailTags;
        if (!incoming.thumb) incoming.thumb = local.thumb;
        this.items[index] = incoming;
        changed++;
      }
    }
    if (this.items.length > originalLength) {
      const additions = this.items.splice(originalLength);
      this.items = additions.reverse().concat(this.items);
    }
    if (changed > 0) {
      this.notifyChanged();
    }
    return changed;
  }

  importBackupDownloads(items: DownloadInfo[]): number {
    const incoming: DownloadInfo[] = [];
    for (const raw of items) {
      if (!raw || !Number.isSafeInteger(raw.gid) || raw.gid <= 0 ||
        typeof raw.token !== 'string' || !raw.token) continue;
      const item = storedToDownloadInfo(raw as StoredDownloadInfo);
      item.archiveUri = '';
      item.speed = 0;
      item.remaining = 0;
      item.updateSourceGid = undefined;
      incoming.push(item);
    }
    // Merge once and preserve local files, progress and running tasks on this device.
    return this.mergeSyncItems(incoming.reverse());
  }

  setState(gid: number, state: DownloadState): void {
    const index = this.findIndex(gid);
    if (index < 0) {
      return;
    }
    this.items[index].state = state;
    this.notifyChanged();
  }

  updateGallery(gallery: GalleryInfo): void {
    const index = this.findIndex(gallery.gid);
    if (index < 0) {
      return;
    }
    const previous = this.items[index];
    const updated = galleryToDownloadInfo(gallery, previous.label);
    preserveDownloadDetailMetadata(updated, previous);
    updated.state = previous.state;
    updated.updateSourceGid = previous.updateSourceGid;
    updated.legacy = previous.legacy;
    updated.time = previous.time;
    updated.archiveUri = previous.archiveUri;
    updated.speed = previous.speed;
    updated.remaining = previous.remaining;
    updated.finished = previous.finished;
    updated.downloaded = previous.downloaded;
    updated.total = previous.total > 0 ? previous.total : updated.total;
    updated.fileSize = previous.fileSize;
    this.items[index] = updated;
    this.notifyChanged();
  }

  setProgress(gid: number, finished: number, total: number, downloaded: number = 0): void {
    const index = this.findIndex(gid);
    if (index < 0) {
      return;
    }
    const item = this.items[index];
    if (item.finished === finished && item.downloaded === downloaded && item.total === total) {
      return;
    }
    item.finished = finished;
    item.downloaded = downloaded;
    item.total = total;
    this.scheduleNotifyChanged(item);
  }

  setTransfer(gid: number, speed: number, remaining: number): void {
    const index = this.findIndex(gid);
    if (index < 0) {
      return;
    }
    const normalizedSpeed = Math.max(0, speed);
    const normalizedRemaining = Math.max(0, remaining);
    const item = this.items[index];
    if (item.speed === normalizedSpeed && item.remaining === normalizedRemaining) {
      return;
    }
    item.speed = normalizedSpeed;
    item.remaining = normalizedRemaining;
    this.scheduleNotifyChanged(item);
  }

  setStorage(gid: number, archiveUri: string, fileSize: number): void {
    const index = this.findIndex(gid);
    if (index < 0) {
      return;
    }
    const item = this.items[index];
    if (item.archiveUri === archiveUri && item.fileSize === fileSize) {
      return;
    }
    item.archiveUri = archiveUri;
    item.fileSize = fileSize;
    this.scheduleNotifyChanged(item);
  }

  setLabel(gid: number, label: string): void {
    const index = this.findIndex(gid);
    if (index < 0) {
      return;
    }
    const normalized = normalizeLabel(label);
    if (normalized.length > 0 && !this.hasLabel(normalized)) {
      return;
    }
    if (this.items[index].label === normalized) {
      return;
    }
    this.items[index].label = normalized;
    this.notifyChanged();
  }

  setLabels(gids: number[], label: string): number {
    const normalized = normalizeLabel(label);
    if (normalized.length > 0 && !this.hasLabel(normalized)) {
      return 0;
    }
    let changed = 0;
    for (let i = 0; i < this.items.length; i++) {
      if (gids.indexOf(this.items[i].gid) >= 0 && this.items[i].label !== normalized) {
        this.items[i].label = normalized;
        changed++;
      }
    }
    if (changed > 0) {
      this.notifyChanged();
    }
    return changed;
  }

  addLabel(label: string, recordClear: boolean = true): boolean {
    const normalized = normalizeLabel(label);
    if (normalized.length === 0 || normalized.toLowerCase() === 'default' ||
      normalized.toLowerCase() === 'all' || normalized === '__all__' || normalized === '__ask__' ||
      this.hasLabel(normalized)) {
      return false;
    }
    if (recordClear) {
      syncTombstoneStore.recordClear(this.context, SYNC_SECTION_DOWNLOAD_LABELS, normalized);
    }
    this.labels.push({ label: normalized, time: Date.now() });
    this.notifyChanged();
    return true;
  }

  renameLabel(label: string, nextLabel: string): boolean {
    const normalized = normalizeLabel(label);
    const next = normalizeLabel(nextLabel);
    if (normalized.length === 0 || next.length === 0 || next.toLowerCase() === 'default' ||
      next.toLowerCase() === 'all' || next === '__all__' || next === '__ask__' ||
      normalized === next || this.hasLabel(next)) {
      return false;
    }
    let found = false;
    for (let i = 0; i < this.labels.length; i++) {
      if (this.labels[i].label === normalized) {
        this.labels[i].label = next;
        found = true;
        break;
      }
    }
    if (!found) {
      return false;
    }
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].label === normalized) {
        this.items[i].label = next;
      }
    }
    this.notifyChanged();
    return true;
  }

  moveLabel(fromIndex: number, toIndex: number): boolean {
    if (fromIndex < 0 || toIndex < 0 || fromIndex >= this.labels.length || toIndex >= this.labels.length ||
      fromIndex === toIndex) {
      return false;
    }
    const moved = this.labels.splice(fromIndex, 1);
    if (moved.length === 0) {
      return false;
    }
    this.labels.splice(toIndex, 0, moved[0]);
    this.notifyChanged();
    return true;
  }

  removeLabel(label: string): number {
    const normalized = normalizeLabel(label);
    const next: DownloadLabel[] = [];
    let removed = false;
    for (let i = 0; i < this.labels.length; i++) {
      if (this.labels[i].label !== normalized) {
        next.push(cloneDownloadLabel(this.labels[i]));
      } else {
        removed = true;
      }
    }
    if (!removed) {
      return 0;
    }
    this.labels = next;
    syncTombstoneStore.recordDeletion(this.context, SYNC_SECTION_DOWNLOAD_LABELS, normalized);
    let resetCount = 0;
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].label === normalized) {
        this.items[i].label = '';
        resetCount++;
      }
    }
    this.notifyChanged();
    return resetCount;
  }

  hasLabel(label: string): boolean {
    const normalized = normalizeLabel(label);
    for (let i = 0; i < this.labels.length; i++) {
      if (this.labels[i].label === normalized) {
        return true;
      }
    }
    return false;
  }

  labelItemCount(label: string): number {
    const normalized = normalizeLabel(label);
    let count = 0;
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].label === normalized) {
        count++;
      }
    }
    return count;
  }

  startAll(): void {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].state === DownloadState.None || this.items[i].state === DownloadState.Failed ||
        this.items[i].state === DownloadState.Finish) {
        this.items[i].state = DownloadState.Wait;
      }
    }
    this.notifyChanged();
  }

  startGallery(gid: number): void {
    const index = this.findIndex(gid);
    if (index < 0) {
      return;
    }
    if (this.items[index].state !== DownloadState.Wait && this.items[index].state !== DownloadState.Downloading) {
      this.items[index].state = DownloadState.Wait;
      this.notifyChanged();
    }
  }

  stopGallery(gid: number): void {
    const index = this.findIndex(gid);
    if (index < 0) {
      return;
    }
    if (this.items[index].state === DownloadState.Wait || this.items[index].state === DownloadState.Downloading) {
      this.items[index].state = DownloadState.None;
      this.notifyChanged();
    }
  }

  stopAll(): void {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].state === DownloadState.Wait || this.items[i].state === DownloadState.Downloading) {
        this.items[i].state = DownloadState.None;
      }
    }
    this.notifyChanged();
  }

  clearFinished(): void {
    const next: DownloadInfo[] = [];
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].state !== DownloadState.Finish) {
        next.push(cloneDownloadInfo(this.items[i]));
      } else {
        syncTombstoneStore.recordDeletion(this.context, SYNC_SECTION_DOWNLOADS, this.items[i].gid.toString());
      }
    }
    this.items = next;
    this.notifyChanged();
  }

  load(context: common.UIAbilityContext): Promise<void> {
    this.context = context;
    if (this.loadPromise !== null) {
      return this.loadPromise;
    }
    const pending = this.loadNow(context).then(() => {
      this.loaded = true;
    }).finally(() => {
      if (this.loadPromise === pending) {
        this.loadPromise = null;
      }
    });
    this.loadPromise = pending;
    return pending;
  }

  async ensureLoaded(context: common.UIAbilityContext): Promise<void> {
    this.context = context;
    if (this.loaded) {
      return;
    }
    await this.load(context);
  }

  private async loadNow(context: common.UIAbilityContext): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(context, { name: PREFERENCES_NAME });
      const raw = await prefs.get(VALUES_KEY, '');
      const rawLabels = await prefs.get(LABELS_KEY, '');
      const rawOrder = await prefs.get(MANUAL_ORDER_KEY, '[]');
      const rawOrderTime = await prefs.get(MANUAL_ORDER_TIME_KEY, 0);
      this.manualOrderTime = typeof rawOrderTime === 'number' && Number.isSafeInteger(rawOrderTime) ? rawOrderTime : 0;
      this.manualOrder = [];
      try {
        const order = JSON.parse(typeof rawOrder === 'string' ? rawOrder : '[]') as number[];
        if (Array.isArray(order)) {
          this.manualOrder = order.filter((gid: number): boolean => Number.isSafeInteger(gid) && gid > 0);
          if (this.manualOrder.length > 0 && this.manualOrderTime <= 0) this.manualOrderTime = Date.now();
        }
      } catch (_error) {
        // A malformed optional order must not prevent loading the downloads.
      }
      this.items = [];
      this.labels = [];
      if (typeof raw !== 'string' || raw.length === 0) {
        this.loadLabels(rawLabels);
        this.notifyChanged();
        return;
      }

      const parsed = JSON.parse(raw) as StoredDownloadInfo[];
      if (!Array.isArray(parsed)) {
        return;
      }

      for (let i = 0; i < parsed.length; i++) {
        const item = storedToDownloadInfo(parsed[i]);
        if (item.gid > 0 && item.token.length > 0) {
          this.items.push(item);
        }
      }
      this.loadLabels(rawLabels);
      this.notifyChanged();
    } catch (error) {
      throw new Error(String(error));
    }
  }

  save(context: common.UIAbilityContext): Promise<void> {
    this.saveRevision++;
    if (this.savePromise !== null) {
      return this.savePromise;
    }
    const pending = this.saveLatest(context).catch((error: Error) => {
      throw new Error(String(error));
    }).finally(() => {
      if (this.savePromise === pending) {
        this.savePromise = null;
      }
    });
    this.savePromise = pending;
    return pending;
  }

  private async saveLatest(context: common.UIAbilityContext): Promise<void> {
    let savedRevision = -1;
    while (savedRevision !== this.saveRevision) {
      await delay(DOWNLOAD_SAVE_DEBOUNCE_MS);
      const targetRevision = this.saveRevision;
      const values = JSON.stringify(this.items);
      const labels = JSON.stringify(this.labels);
      const manualOrder = JSON.stringify(this.manualOrder);
      const manualOrderTime = this.manualOrderTime;
      try {
        const prefs = await preferences.getPreferences(context, { name: PREFERENCES_NAME });
        await prefs.put(VALUES_KEY, values);
        await prefs.put(LABELS_KEY, labels);
        await prefs.put(MANUAL_ORDER_KEY, manualOrder);
        await prefs.put(MANUAL_ORDER_TIME_KEY, manualOrderTime);
        await prefs.flush();
      } catch (error) {
        throw new Error(String(error));
      }
      savedRevision = targetRevision;
    }
  }

  private loadLabels(rawLabels: preferences.ValueType): void {
    if (typeof rawLabels !== 'string' || rawLabels.length === 0) {
      return;
    }
    const parsed = JSON.parse(rawLabels) as StoredDownloadLabel[];
    if (!Array.isArray(parsed)) {
      return;
    }
    for (let i = 0; i < parsed.length; i++) {
      const label = storedToDownloadLabel(parsed[i]);
      if (label.label.length > 0 && !this.hasLabel(label.label)) {
        this.labels.push(label);
      }
    }
  }

  private findIndex(gid: number): number {
    if (this.indexedItemCount !== this.items.length || (this.items.length > 0 && this.cachedItemIndexes.size === 0)) {
      this.cachedItemIndexes.clear();
      // Preserve the first occurrence even for legacy imports with duplicate IDs.
      for (let i = this.items.length - 1; i >= 0; i--) {
        this.cachedItemIndexes.set(this.items[i].gid, i);
      }
      this.indexedItemCount = this.items.length;
    }
    return this.cachedItemIndexes.get(gid) ?? -1;
  }

  private notifyChanged(): void {
    this.indexedItemCount = -1;
    this.cachedItemIndexes.clear();
    if (this.notifyTimer >= 0) {
      clearTimeout(this.notifyTimer);
      this.notifyTimer = -1;
    }
    this.pendingProgress.clear();
    this.emitChanged();
  }

  private scheduleNotifyChanged(item: DownloadInfo): void {
    this.pendingProgress.set(item.gid, item);
    if (this.notifyTimer >= 0) {
      return;
    }
    this.notifyTimer = setTimeout(() => {
      this.notifyTimer = -1;
      this.emitProgress();
    }, DOWNLOAD_NOTIFY_DEBOUNCE_MS) as number;
  }

  private emitChanged(): void {
    galleryStatusStore.syncDownloads(this.items.map((item: DownloadInfo) => item.gid));
    const items = this.getItems();
    const labels = this.getLabels();
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].listener(items, labels);
    }
  }

  private emitProgress(): void {
    const updates: DownloadProgress[] = [];
    this.pendingProgress.forEach((item: DownloadInfo) => {
      updates.push({ gid: item.gid, finished: item.finished, downloaded: item.downloaded, total: item.total,
        speed: item.speed, remaining: item.remaining, fileSize: item.fileSize, archiveUri: item.archiveUri });
    });
    this.pendingProgress.clear();
    let legacyItems: DownloadInfo[] | undefined = undefined;
    let legacyLabels: DownloadLabel[] = [];
    for (const subscription of this.listeners) {
      if (subscription.onProgress !== undefined) {
        subscription.onProgress(updates);
      } else {
        // Preserve the existing API for consumers that require full snapshots.
        if (legacyItems === undefined) {
          legacyItems = this.getItems();
          legacyLabels = this.getLabels();
        }
        subscription.listener(legacyItems, legacyLabels);
      }
    }
  }
}

function delay(milliseconds: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(resolve, milliseconds);
  });
}

function galleryToDownloadInfo(gallery: GalleryInfo, label: string): DownloadInfo {
  const tags = galleryDetailTags(gallery);
  const language = galleryDetailLanguage(gallery);
  const size = galleryDetailSize(gallery);
  return {
    gid: gallery.gid,
    token: gallery.token,
    title: gallery.title,
    titleJpn: gallery.titleJpn,
    thumb: gallery.thumb,
    category: gallery.category,
    posted: gallery.posted,
    uploader: gallery.uploader,
    rating: gallery.rating,
    rated: gallery.rated,
    simpleLanguage: gallery.simpleLanguage,
    simpleTags: gallery.simpleTags,
    pages: gallery.pages,
    thumbWidth: gallery.thumbWidth,
    thumbHeight: gallery.thumbHeight,
    favoriteSlot: gallery.favoriteSlot,
    favoriteName: gallery.favoriteName,
    tagList: gallery.tagList,
    detailTags: cloneGalleryTagGroups(tags),
    detailLanguage: language,
    detailSize: size,
    state: DownloadState.None,
    legacy: 0,
    time: Date.now(),
    label: label,
    archiveUri: '',
    speed: 0,
    remaining: 0,
    finished: 0,
    downloaded: 0,
    total: gallery.pages,
    fileSize: -1
  };
}

function storedToDownloadInfo(item: StoredDownloadInfo): DownloadInfo {
  return {
    updateSourceGid: typeof item.updateSourceGid === 'number' && Number.isSafeInteger(item.updateSourceGid) &&
      item.updateSourceGid > 0 ? item.updateSourceGid : undefined,
    gid: typeof item.gid === 'number' ? item.gid : 0,
    token: typeof item.token === 'string' ? item.token : '',
    title: typeof item.title === 'string' ? item.title : '',
    titleJpn: item.titleJpn,
    thumb: item.thumb,
    category: typeof item.category === 'number' ? item.category : GalleryCategory.Unknown,
    posted: item.posted,
    uploader: item.uploader,
    rating: typeof item.rating === 'number' ? item.rating : -1,
    rated: typeof item.rated === 'boolean' ? item.rated : false,
    simpleLanguage: item.simpleLanguage,
    simpleTags: item.simpleTags,
    pages: typeof item.pages === 'number' ? item.pages : 0,
    thumbWidth: typeof item.thumbWidth === 'number' ? item.thumbWidth : 0,
    thumbHeight: typeof item.thumbHeight === 'number' ? item.thumbHeight : 0,
    favoriteSlot: typeof item.favoriteSlot === 'number' ? item.favoriteSlot : -2,
    favoriteName: item.favoriteName,
    tagList: item.tagList,
    detailTags: storedToGalleryTagGroups(item.detailTags),
    detailLanguage: item.detailLanguage,
    detailSize: typeof item.detailSize === 'string' && item.detailSize.length > 0 ? item.detailSize : undefined,
    state: normalizeDownloadState(item.state),
    legacy: typeof item.legacy === 'number' ? item.legacy : 0,
    time: typeof item.time === 'number' ? item.time : Date.now(),
    label: typeof item.label === 'string' ? item.label : '',
    archiveUri: typeof item.archiveUri === 'string' ? item.archiveUri : '',
    speed: typeof item.speed === 'number' ? item.speed : 0,
    remaining: typeof item.remaining === 'number' ? item.remaining : 0,
    finished: typeof item.finished === 'number' ? item.finished : 0,
    downloaded: typeof item.downloaded === 'number' ? item.downloaded : 0,
    total: typeof item.total === 'number' ? item.total : (typeof item.pages === 'number' ? item.pages : 0),
    fileSize: typeof item.fileSize === 'number' ? item.fileSize : -1
  };
}

function normalizeDownloadState(value: string | undefined): DownloadState {
  if (value === DownloadState.Wait || value === DownloadState.Downloading || value === DownloadState.Finish ||
    value === DownloadState.Failed || value === DownloadState.Update || value === DownloadState.Invalid) {
    return value as DownloadState;
  }
  return DownloadState.None;
}

function storedToDownloadLabel(item: StoredDownloadLabel): DownloadLabel {
  return {
    label: typeof item.label === 'string' ? normalizeLabel(item.label) : '',
    time: typeof item.time === 'number' ? item.time : Date.now()
  };
}

function normalizeLabel(label: string): string {
  const normalized = label.replace(/\s+/g, ' ').trim();
  if (normalized === 'Default') {
    return '';
  }
  return normalized.length > 40 ? normalized.substring(0, 40).trim() : normalized;
}

function cloneDownloadInfos(items: DownloadInfo[]): DownloadInfo[] {
  const cloned: DownloadInfo[] = [];
  for (let i = 0; i < items.length; i++) {
    cloned.push(cloneDownloadInfo(items[i]));
  }
  return cloned;
}

function cloneDownloadInfo(item: DownloadInfo): DownloadInfo {
  const tags = galleryDetailTags(item);
  const language = galleryDetailLanguage(item);
  const size = galleryDetailSize(item);
  return {
    updateSourceGid: item.updateSourceGid,
    gid: item.gid,
    token: item.token,
    title: item.title,
    titleJpn: item.titleJpn,
    thumb: item.thumb,
    category: item.category,
    posted: item.posted,
    uploader: item.uploader,
    rating: item.rating,
    rated: item.rated,
    simpleLanguage: item.simpleLanguage,
    simpleTags: item.simpleTags,
    pages: item.pages,
    thumbWidth: item.thumbWidth,
    thumbHeight: item.thumbHeight,
    favoriteSlot: item.favoriteSlot,
    favoriteName: item.favoriteName,
    tagList: item.tagList,
    detailTags: cloneGalleryTagGroups(tags),
    detailLanguage: language,
    detailSize: size,
    state: item.state,
    legacy: item.legacy,
    time: item.time,
    label: item.label,
    archiveUri: item.archiveUri,
    speed: item.speed,
    remaining: item.remaining,
    finished: item.finished,
    downloaded: item.downloaded,
    total: item.total,
    fileSize: item.fileSize
  };
}

function galleryDetailTags(item: GalleryInfo): GalleryTagGroup[] | undefined {
  const detail = item as GalleryDetail;
  if (detail.tags !== undefined && detail.tags.length > 0) {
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

function preserveDownloadDetailMetadata(target: DownloadInfo, previous: DownloadInfo): void {
  if ((target.titleJpn === undefined || target.titleJpn.length === 0) &&
    previous.titleJpn !== undefined && previous.titleJpn.length > 0) {
    target.titleJpn = previous.titleJpn;
  }
  if ((target.thumb === undefined || target.thumb.length === 0) &&
    previous.thumb !== undefined && previous.thumb.length > 0) {
    target.thumb = previous.thumb;
  }
  if ((target.detailTags === undefined || target.detailTags.length === 0) &&
    previous.detailTags !== undefined && previous.detailTags.length > 0) {
    target.detailTags = cloneGalleryTagGroups(previous.detailTags);
  }
  if ((target.detailLanguage === undefined || target.detailLanguage.length === 0) &&
    previous.detailLanguage !== undefined && previous.detailLanguage.length > 0) {
    target.detailLanguage = previous.detailLanguage;
  }
  if ((target.detailSize === undefined || target.detailSize.length === 0) &&
    previous.detailSize !== undefined && previous.detailSize.length > 0) {
    target.detailSize = previous.detailSize;
  }
}

function storedToGalleryTagGroups(groups: StoredGalleryTagGroup[] | undefined): GalleryTagGroup[] | undefined {
  if (groups === undefined || !Array.isArray(groups)) {
    return undefined;
  }
  const next: GalleryTagGroup[] = [];
  for (let i = 0; i < groups.length; i++) {
    const group = groups[i];
    const namespace: string = typeof group.namespace === 'string' ? group.namespace : '';
    const tags: string[] = Array.isArray(group.tags) ? group.tags as string[] : [];
    if (namespace.length > 0 && tags.length > 0) {
      next.push({ namespace: namespace, tags: cloneStringArray(tags) });
    }
  }
  return next.length > 0 ? next : undefined;
}

function cloneGalleryTagGroups(groups: GalleryTagGroup[] | undefined): GalleryTagGroup[] | undefined {
  if (groups === undefined) {
    return undefined;
  }
  const next: GalleryTagGroup[] = [];
  for (let i = 0; i < groups.length; i++) {
    next.push({
      namespace: groups[i].namespace,
      tags: cloneStringArray(groups[i].tags)
    });
  }
  return next;
}

function cloneStringArray(values: string[]): string[] {
  const next: string[] = [];
  for (let i = 0; i < values.length; i++) {
    next.push(values[i]);
  }
  return next;
}

function cloneDownloadLabels(labels: DownloadLabel[]): DownloadLabel[] {
  const cloned: DownloadLabel[] = [];
  for (let i = 0; i < labels.length; i++) {
    cloned.push(cloneDownloadLabel(labels[i]));
  }
  return cloned;
}

function cloneDownloadLabel(label: DownloadLabel): DownloadLabel {
  return {
    label: label.label,
    time: label.time
  };
}

export const ehDownloadStore: EhDownloadStore = new EhDownloadStore();
