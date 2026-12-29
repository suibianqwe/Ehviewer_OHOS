import { DownloadInfo } from './EhDownloadStore';
import { ehSettingsStore } from './EhSettingsStore';

export const DOWNLOAD_LIST_PAGINATION_KEY: string = 'download_list_pagination';
export const DOWNLOAD_LIST_PAGE_SIZE_KEY: string = 'download_list_page_size';
export const DOWNLOAD_LIST_PAGINATION_PINNED_KEY: string = 'download_list_pagination_pinned';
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

export function isDownloadListPaginationPinned(): boolean {
  return ehSettingsStore.getValue(DOWNLOAD_LIST_PAGINATION_PINNED_KEY, 'Off') === 'On';
}

export function downloadPaginationTextZh(text: string): string {
  switch (text) {
    case 'This page': return '本页';
    case 'All results': return '全部结果';
    case 'Download list pagination': return '下载列表分页';
    case 'Galleries per page': return '每页画廊数量';
    case 'Number of downloaded galleries shown per page': return '分页模式下每页显示的已下载画廊数量';
    case 'Pin pagination bar': return '常驻底部分页栏';
    case 'Keep download pagination controls visible at the bottom': return '非处于列表底部时也在底部持续悬浮显示分页按钮';
    default: return '';
  }
}

export function downloadCardLazyKey(item: DownloadInfo): string {
  const thumb = item.thumb === undefined ? '' : item.thumb;
  const label = item.label === undefined ? '' : item.label;
  return item.gid.toString() + ':' + item.state.toString() + ':' + item.title + ':' + thumb + ':' + label;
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
