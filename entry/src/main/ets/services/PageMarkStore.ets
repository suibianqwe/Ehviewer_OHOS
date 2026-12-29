import { ehSettingsStore } from './EhSettingsStore';
import { syncTombstoneStore } from './SyncTombstoneStore';
import { SyncTombstoneLike, syncTombstoneShouldDelete } from './RemoteStorageSupport';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { image } from '@kit.ImageKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { GallerySite } from '../model/GalleryModels';

export interface PageMark {
  gid: number;
  token: string;
  title: string;
  site: GallerySite;
  pages: number;
  index: number;
  pageUrl: string;
  previewSize: number;
  bookmark: boolean;
  favorite: boolean;
  note: string;
  updated: number;
}

export function copyPageMark(mark: PageMark, bookmarks: boolean = true, favorites: boolean = true): PageMark {
  return {
    gid: mark.gid, index: mark.index, pages: mark.pages, token: mark.token, site: mark.site,
    title: mark.title, pageUrl: mark.pageUrl, previewSize: mark.previewSize, updated: mark.updated,
    bookmark: bookmarks && mark.bookmark, favorite: favorites && mark.favorite, note: mark.note
  };
}

export const PAGE_MARK_SECTION: string = 'pageMarks';
export function syncPageMarksEnabled(): boolean {
  return ehSettingsStore.getValue('sync_page_marks', 'Off') === 'On';
}

export const PAGE_MARK_VERSION: string = 'ehPageMarkVersion';

export function pageMarkKey(gid: number, index: number): string {
  return gid.toString() + '_' + index.toString();
}

export function markThumbnail(context: common.Context, mark: PageMark): string {
  return context.filesDir + '/page_mark_' + pageMarkKey(mark.gid, mark.index) + '.jpg';
}

async function thumbnail(path: string, target: string): Promise<void> {
  if (!path) {
    return;
  }
  let source: image.ImageSource | undefined;
  let map: image.PixelMap | undefined;
  let packer: image.ImagePacker | undefined;
  try {
    source = image.createImageSource(path);
    const size = (await source.getImageInfo()).size;
    const scale = Math.min(1, 320 / Math.max(size.width, size.height));
    map = await source.createPixelMap({ desiredSize: {
      width: Math.max(1, Math.round(size.width * scale)), height: Math.max(1, Math.round(size.height * scale))
    } });
    packer = image.createImagePacker();
    const bytes = await packer.packToData(map, { format: 'image/jpeg', quality: 80 });
    const file = await fs.open(target, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      await fs.write(file.fd, bytes);
    } catch (_error) {
      await fs.unlink(target).catch(() => {});
    } finally {
      await fs.close(file);
    }
  } catch (_error) {
    // The page reference remains useful if the source file has been evicted.
  } finally {
    if (packer) await packer.release().catch(() => {});
    if (map) await map.release().catch(() => {});
    if (source) await source.release().catch(() => {});
  }
}

class PageMarkStore {
  private marks: Map<string, PageMark> = new Map();
  private loading: Promise<preferences.Preferences> | undefined = undefined;
  private writes: Promise<void> = Promise.resolve();

  async load(context: common.Context): Promise<preferences.Preferences> {
    if (this.loading === undefined) {
      this.loading = this.read(context).catch((error: Error) => {
        this.loading = undefined;
        throw error;
      });
    }
    return this.loading;
  }

  private async read(context: common.Context): Promise<preferences.Preferences> {
    let prefs: preferences.Preferences;
    let values: Record<string, string>;
    try {
      prefs = await preferences.getPreferences(context, { name: 'ehviewer_page_marks' });
      values = await prefs.getAll() as Record<string, string>;
    } catch (_error) {
      throw new Error('Page marks unavailable');
    }
    Object.keys(values).forEach((key: string) => {
      try {
        const mark = JSON.parse(values[key]) as PageMark;
        if (Number.isSafeInteger(mark.gid) && mark.gid > 0 && Number.isSafeInteger(mark.index) &&
          mark.index >= 0 && mark.index < mark.pages && key === pageMarkKey(mark.gid, mark.index)) {
          this.marks.set(key, mark);
        }
      } catch (_error) {
        // Ignore only the damaged record.
      }
    });
    return prefs;
  }

  get(gid: number, index: number): PageMark | undefined {
    return this.marks.get(pageMarkKey(gid, index));
  }

  count(favorites: boolean): number {
    let count = 0;
    this.marks.forEach((mark: PageMark) => {
      if (favorites ? mark.favorite : mark.bookmark) count++;
    });
    return count;
  }

  list(favorites: boolean, gid: number = 0): PageMark[] {
    return Array.from(this.marks.values()).filter((item: PageMark) =>
      (gid === 0 || item.gid === gid) && (favorites ? item.favorite : item.bookmark))
      .sort((a: PageMark, b: PageMark) => gid === 0 ? b.updated - a.updated : a.index - b.index);
  }

  async ready(context: common.Context): Promise<void> {
    await this.load(context);
    await this.writes;
  }

  exportItems(bookmarks: boolean = true, favorites: boolean = true): PageMark[] {
    const items: PageMark[] = [];
    this.marks.forEach((mark: PageMark) => {
      if ((bookmarks && mark.bookmark) || (favorites && mark.favorite)) {
        items.push(copyPageMark(mark, bookmarks, favorites));
      }
    });
    return items.sort((a: PageMark, b: PageMark) => a.gid - b.gid || a.index - b.index);
  }

  merge(context: common.UIAbilityContext, items: PageMark[], replaceFlags: boolean = false,
    deletions: SyncTombstoneLike[] = []): Promise<number> {
    const task = this.writes.then(async (): Promise<number> => {
      const prefs = await this.load(context);
      const changes = new Map<string, PageMark>();
      for (const item of items) {
        if (!item || !Number.isSafeInteger(item.gid) || item.gid <= 0 ||
          !Number.isSafeInteger(item.pages) || !Number.isSafeInteger(item.index) ||
          item.index < 0 || item.index >= item.pages || !Number.isSafeInteger(item.updated) || item.updated <= 0 ||
          typeof item.token !== 'string' || typeof item.title !== 'string' ||
          typeof item.bookmark !== 'boolean' || typeof item.favorite !== 'boolean' ||
          (!item.bookmark && !item.favorite) || (item.site !== GallerySite.E && item.site !== GallerySite.Ex)) continue;
        const key = pageMarkKey(item.gid, item.index);
        const old = changes.get(key) ?? this.marks.get(key);
        if (old && replaceFlags && old.updated >= item.updated) continue;
        const url = typeof item.pageUrl === 'string' ? item.pageUrl : '';
        const next: PageMark = {
          gid: item.gid, index: item.index, pages: item.pages, site: item.site,
          token: item.token, title: item.title,
          pageUrl: /^https:\/\/(e-hentai\.org|exhentai\.org)\/s\/[a-z0-9]+\/\d+-\d+$/i.test(url) ? url : '',
          previewSize: Number.isSafeInteger(item.previewSize) && item.previewSize > 0 ? item.previewSize : 1,
          bookmark: item.bookmark, favorite: item.favorite,
          note: typeof item.note === 'string' ? item.note.slice(0, 120) : '', updated: item.updated
        };
        if (old && !replaceFlags) {
          const merged: PageMark = old.updated >= next.updated ? copyPageMark(old) : next;
          merged.bookmark = old.bookmark || next.bookmark;
          merged.favorite = old.favorite || next.favorite;
          if (merged.updated === old.updated && merged.bookmark === old.bookmark && merged.favorite === old.favorite) continue;
          if (merged.bookmark !== item.bookmark || merged.favorite !== item.favorite || old.updated >= item.updated) {
            merged.updated = Math.max(Date.now(), old.updated + 1, item.updated + 1);
          }
          changes.set(key, merged);
        } else {
          changes.set(key, next);
        }
      }
      const removed: string[] = [];
      for (const record of deletions) {
        const existing = changes.get(record.key) ?? this.marks.get(record.key);
        if (existing && syncTombstoneShouldDelete(record, existing.updated)) {
          changes.delete(record.key);
          if (this.marks.has(record.key)) removed.push(record.key);
        }
      }
      if (changes.size + removed.length === 0) return 0;
      for (const key of changes.keys()) await prefs.put(key, JSON.stringify(changes.get(key)));
      for (const key of removed) await prefs.delete(key);
      await prefs.flush();
      changes.forEach((mark: PageMark, key: string) => { this.marks.set(key, mark); });
      for (const key of removed) {
        const mark = this.marks.get(key);
        this.marks.delete(key);
        if (mark) await fs.unlink(markThumbnail(context, mark)).catch(() => {});
      }
      AppStorage.setOrCreate<number>(PAGE_MARK_VERSION, (AppStorage.get<number>(PAGE_MARK_VERSION) ?? 0) + 1);
      return changes.size + removed.length;
    });
    this.writes = task.then(() => {}).catch(() => {});
    return task;
  }

  update(context: common.Context, item: PageMark, favorite: boolean, path: string = '',
    note?: string): Promise<void> {
    const task = this.writes.then(async () => {
      const prefs = await this.load(context);
      const sync = syncPageMarksEnabled();
      const ability = context as common.UIAbilityContext;
      if (sync) await syncTombstoneStore.ensureLoaded(ability);
      const key = pageMarkKey(item.gid, item.index);
      const old = this.marks.get(key);
      const next: PageMark = {
        gid: item.gid, token: item.token, title: item.title, pages: item.pages, site: item.site,
        index: item.index, pageUrl: item.pageUrl, previewSize: item.previewSize,
        favorite: old?.favorite ?? false, bookmark: old?.bookmark ?? false,
        updated: Date.now(), note: old?.note ?? ''
      };
      if (note !== undefined) {
        if (!old) return;
        next.note = note.trim().slice(0, 120);
      } else if (favorite) {
        next.favorite = !next.favorite;
      } else {
        next.bookmark = !next.bookmark;
      }
      const target = markThumbnail(context, next);
      if (next.bookmark || next.favorite) {
        await prefs.put(key, JSON.stringify(next));
        await prefs.flush();
        this.marks.set(key, next);
        if (sync && !old) syncTombstoneStore.recordClear(ability, PAGE_MARK_SECTION, key);
        if (!old || path.length > 0 && !(await fs.access(target).catch(() => false))) {
          await thumbnail(path, target).catch(() => {});
        }
      } else {
        await prefs.delete(key);
        await prefs.flush();
        this.marks.delete(key);
        if (sync) syncTombstoneStore.recordDeletion(ability, PAGE_MARK_SECTION, key);
        await fs.unlink(target).catch(() => {});
      }
      AppStorage.setOrCreate<number>(PAGE_MARK_VERSION, (AppStorage.get<number>(PAGE_MARK_VERSION) ?? 0) + 1);
    });
    this.writes = task.catch(() => {});
    return task;
  }
}

export const pageMarks: PageMarkStore = new PageMarkStore();
