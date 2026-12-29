import { ehSettingsStore } from './EhSettingsStore';

export const DOWNLOAD_LIST_PAGINATION_KEY: string = 'download_list_pagination';
export const DOWNLOAD_LIST_PAGE_SIZE_KEY: string = 'download_list_page_size';
export const DOWNLOAD_LIST_PAGE_SIZE_OPTIONS: string[] = ['25', '50', '100', '200'];
export const DEFAULT_DOWNLOAD_LIST_PAGE_SIZE: number = 50;

export function normalizeDownloadListPageSize(raw: string): number {
  const parsed = Number.parseInt(raw, 10);
  if (Number.isNaN(parsed) || parsed < 10) {
    return DEFAULT_DOWNLOAD_LIST_PAGE_SIZE;
  }
  return Math.min(500, parsed);
}

export function isDownloadListPaginationEnabled(): boolean {
  return ehSettingsStore.getValue(DOWNLOAD_LIST_PAGINATION_KEY, 'On') !== 'Off';
}

export function downloadListPageSize(): number {
  return normalizeDownloadListPageSize(ehSettingsStore.getValue(DOWNLOAD_LIST_PAGE_SIZE_KEY,
    DEFAULT_DOWNLOAD_LIST_PAGE_SIZE.toString()));
}

export function downloadTotalPages(totalItems: number, pageSize: number): number {
  const safeSize = Math.max(1, pageSize);
  return totalItems <= 0 ? 0 : Math.ceil(totalItems / safeSize);
}

export function clampDownloadPageIndex(pageIndex: number, totalItems: number, pageSize: number): number {
  const total = downloadTotalPages(totalItems, pageSize);
  if (total <= 0) {
    return 0;
  }
  return Math.max(0, Math.min(pageIndex, total - 1));
}

export function downloadPageStartOffset(pageIndex: number, pageSize: number, enabled: boolean): number {
  if (!enabled) {
    return 0;
  }
  return Math.max(0, pageIndex) * Math.max(1, pageSize);
}

export function sliceDownloadPage<T>(items: T[], pageIndex: number, pageSize: number, enabled: boolean): T[] {
  if (!enabled) {
    return items;
  }
  const safeSize = Math.max(1, pageSize);
  const clamped = clampDownloadPageIndex(pageIndex, items.length, safeSize);
  const start = clamped * safeSize;
  return items.slice(start, start + safeSize);
}
