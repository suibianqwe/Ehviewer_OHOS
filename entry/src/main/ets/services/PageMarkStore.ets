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

  list(favorites: boolean, gid: number = 0): PageMark[] {
    return Array.from(this.marks.values()).filter((item: PageMark) =>
      (gid === 0 || item.gid === gid) && (favorites ? item.favorite : item.bookmark))
      .sort((a: PageMark, b: PageMark) => gid === 0 ? b.updated - a.updated : a.index - b.index);
  }

  update(context: common.Context, item: PageMark, favorite: boolean, path: string = '',
    note?: string): Promise<void> {
    const task = this.writes.then(async () => {
      const prefs = await this.load(context);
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
        if (!old || path.length > 0 && !(await fs.access(target).catch(() => false))) {
          await thumbnail(path, target).catch(() => {});
        }
      } else {
        await prefs.delete(key);
        await prefs.flush();
        this.marks.delete(key);
        await fs.unlink(target).catch(() => {});
      }
      AppStorage.setOrCreate<number>(PAGE_MARK_VERSION, (AppStorage.get<number>(PAGE_MARK_VERSION) ?? 0) + 1);
    });
    this.writes = task.catch(() => {});
    return task;
  }
}

export const pageMarks: PageMarkStore = new PageMarkStore();
