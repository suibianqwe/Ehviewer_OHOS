import { GalleryInfo } from '../model/GalleryModels';
import { GalleryListLoadResult } from './EhHttpClient';

export const GALLERY_APPEND_RETRY_DELAYS_MS: number[] = [600, 1600];

export function isWithinGalleryAppendRange(contentHeight: number, offset: number, viewportHeight: number): boolean {
  return viewportHeight > 0 &&
    contentHeight - offset - viewportHeight <= Math.max(viewportHeight * 2.5, 1500);
}

export function isSuccessfulGalleryPage(result: GalleryListLoadResult, local: boolean): boolean {
  return result.statusCode >= 200 && result.statusCode < 300 &&
    (result.ok || result.endReached === true || (local && result.pages === 0));
}

export function isLastGalleryPage(result: GalleryListLoadResult, pageIndex: number, local: boolean): boolean {
  if (!isSuccessfulGalleryPage(result, local) || result.nextUrl.length > 0 || result.nextPage > pageIndex) {
    return false;
  }
  return result.endReached === true || (local && result.pages === 0) ||
    (result.pages > 0 && pageIndex >= result.pages - 1);
}

export function galleryPageSignature(galleries: GalleryInfo[]): string {
  return galleries.map((gallery: GalleryInfo) => gallery.gid.toString()).sort().join(',');
}

export function repeatsGalleryPage(previousSignature: string, signature: string, nextCursor: string,
  seenCursors: Set<string>): boolean {
  if (nextCursor.length > 0) {
    return seenCursors.has(nextCursor);
  }
  return signature.length > 0 && previousSignature === signature;
}
