import { image } from '@kit.ImageKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { GalleryPage } from '../../../model/GalleryModels';
import { ehSettingsStore } from '../../../services/EhSettingsStore';
import { readerImageCache } from '../../../services/ReaderImageCache';
import { getAbilityContext, readerDisplayImageUrl, readerPageImageCacheKey } from '../../../shared/EhShared';

export const READER_MIN_SCALE: number = 0.25;
export const READER_BASE_SCALE: number = 1;
export const READER_MAX_SCALE: number = 4;
export const READER_DOUBLE_TAP_SCALE: number = 2.25;
export const READER_PAN_SETTLE_DURATION: number = 180;
export const READER_OFFSCREEN_RENDER_SCREEN_COUNT: number = 2;
const READER_PAN_OVERFLOW_TOLERANCE: number = 2;
const READER_PAGE_FLICK_SPEED: number = 600; // vp/s

export interface ReaderImageCompleteEvent {
  width: number;
  height: number;
  componentWidth: number;
  componentHeight: number;
  loadingStatus: number;
}

export interface ReaderSourceImageSize {
  width: number;
  height: number;
  frameCount?: number;
}

const readerSourceImageSizeCache: Map<string, ReaderSourceImageSize> = new Map<string, ReaderSourceImageSize>();
const readerCompletedImageCache: Map<string, boolean> = new Map<string, boolean>();

export function readerBackgroundColor(value: string = ehSettingsStore.getValue('reader_background', 'Deep gray')): string {
  if (value === 'Black') {
    return '#000000';
  }
  if (value === 'White') {
    return '#FFFFFF';
  }
  return '#050608';
}

export function cachedReaderSourceImageSize(imageUrl: string): ReaderSourceImageSize {
  const cached = readerSourceImageSizeCache.get(imageUrl);
  if (cached !== undefined) {
    return cached;
  }
  return { width: 0, height: 0 };
}

export function cacheReaderSourceImageSize(imageUrl: string, width: number, height: number): void {
  if (imageUrl.length === 0 || width <= 0 || height <= 0) {
    return;
  }
  readerSourceImageSizeCache.set(imageUrl, {
    width: width,
    height: height
  });
}

export function cacheReaderImageComplete(imageUrl: string): void {
  if (imageUrl.length === 0) {
    return;
  }
  readerCompletedImageCache.set(imageUrl, true);
}

export function isReaderImageComplete(imageUrl: string): boolean {
  return imageUrl.length > 0 && readerCompletedImageCache.get(imageUrl) === true;
}

export function forgetReaderImageRuntimeState(imageUrl: string): void {
  if (imageUrl.length === 0) {
    return;
  }
  readerSourceImageSizeCache.delete(imageUrl);
  readerCompletedImageCache.delete(imageUrl);
}

export function stripFileScheme(path: string): string {
  return path.indexOf('file://') === 0 ? path.substring('file://'.length) : path;
}

export function readerLocalSourceImagePath(page: GalleryPage, preferOriginal: boolean): string {
  if (preferOriginal && page.cachedOriginImagePath !== undefined && page.cachedOriginImagePath.length > 0) {
    return usableReaderLocalPath(stripFileScheme(page.cachedOriginImagePath));
  }
  if (!preferOriginal && page.cachedImagePath !== undefined && page.cachedImagePath.length > 0) {
    return usableReaderLocalPath(stripFileScheme(page.cachedImagePath));
  }
  if (page.cachedImagePath !== undefined && page.cachedImagePath.length > 0) {
    return usableReaderLocalPath(stripFileScheme(page.cachedImagePath));
  }
  if (page.cachedOriginImagePath !== undefined && page.cachedOriginImagePath.length > 0) {
    return usableReaderLocalPath(stripFileScheme(page.cachedOriginImagePath));
  }
  const displayUrl = readerDisplayImageUrl(page, preferOriginal);
  if (displayUrl.indexOf('file://') === 0) {
    return stripFileScheme(displayUrl);
  }
  const context = getAbilityContext();
  if (context === undefined) {
    return '';
  }
  const sourceUrl = preferOriginal && page.originImageUrl.length > 0 ? page.originImageUrl : page.imageUrl;
  return readerImageCache.getCachedPath(context, sourceUrl,
    readerPageImageCacheKey(page, preferOriginal && page.originImageUrl.length > 0));
}

function usableReaderLocalPath(path: string): string {
  if (path.length === 0 || path.endsWith('.part')) {
    return '';
  }
  try {
    return fs.statSync(path).size > 0 ? path : '';
  } catch (error) {
    return '';
  }
}

export async function readReaderSourceImageSize(path: string): Promise<ReaderSourceImageSize> {
  let imageSource: image.ImageSource | undefined = undefined;
  try {
    imageSource = image.createImageSource(path);
    const imageInfo: image.ImageInfo = await imageSource.getImageInfo();
    const frameCount = await imageSource.getFrameCount();
    return {
      width: imageInfo.size.width,
      height: imageInfo.size.height,
      frameCount: frameCount
    };
  } catch (error) {
    return { width: 0, height: 0 };
  } finally {
    if (imageSource !== undefined) {
      try {
        await imageSource.release();
      } catch (error) {
      }
    }
  }
}

@Observed
export class ReaderPreviewModel {
  currentScale: number = READER_BASE_SCALE;
  lastScale: number = READER_BASE_SCALE;
  currentOffsetX: number = 0;
  currentOffsetY: number = 0;
  lastOffsetX: number = 0;
  lastOffsetY: number = 0;
  componentWidth: number = 1;
  componentHeight: number = 1;
  imageWidth: number = 1;
  imageHeight: number = 1;
  centerX: number = 0.5;
  centerY: number = 0.5;
  private alignmentX: number = 0.5;
  private incomingDirection: number = 0;
  gestureRevision: number = 0;
  private isPanning: boolean = false;
  private isPinching: boolean = false;

  reset(keepEntryEdge: boolean = false): void {
    if (!keepEntryEdge) this.incomingDirection = 0;
    this.gestureRevision++;
    this.currentScale = READER_BASE_SCALE;
    this.lastScale = READER_BASE_SCALE;
    this.currentOffsetX = 0;
    this.currentOffsetY = 0;
    this.lastOffsetX = 0;
    this.lastOffsetY = 0;
    this.centerX = 0.5;
    this.centerY = 0.5;
    this.isPanning = false;
    this.isPinching = false;
  }

  setComponentSize(width: number, height: number): void {
    if (width > 0) {
      this.componentWidth = width;
    }
    if (height > 0) {
      this.componentHeight = height;
    }
    if (!this.isPanning) {
      this.restrictBoundary();
      this.commit();
    }
  }

  setImageSize(width: number, height: number, alignmentX: number = 0.5): void {
    this.alignmentX = alignmentX;
    if (width > 0) {
      this.imageWidth = width;
    }
    if (height > 0) {
      this.imageHeight = height;
    }
    if (!this.isPanning) {
      this.restrictBoundary();
      this.commit();
    }
  }

  pinchStart(centerX: number, centerY: number): void {
    this.incomingDirection = 0;
    this.gestureRevision++;
    this.isPanning = false;
    this.isPinching = true;
    this.commit();
    const center = this.evaluateCenter(centerX, centerY);
    this.centerX = center[0];
    this.centerY = center[1];
  }

  pinchUpdate(scale: number, focusX: number = -1, focusY: number = -1): void {
    if (scale <= 0 || Number.isNaN(scale)) {
      return;
    }
    const nextScale = this.clampScale(this.lastScale * scale);
    const startImageLeft = (this.componentWidth - this.imageWidth * this.lastScale) / 2 + this.lastOffsetX;
    const startImageTop = (this.componentHeight - this.imageHeight * this.lastScale) / 2 + this.lastOffsetY;
    const currentFocusX = focusX >= 0 ? focusX : startImageLeft + this.centerX * this.imageWidth * this.lastScale;
    const currentFocusY = focusY >= 0 ? focusY : startImageTop + this.centerY * this.imageHeight * this.lastScale;
    this.currentScale = nextScale;
    this.currentOffsetX = currentFocusX - this.componentWidth / 2 +
      (0.5 - this.centerX) * this.imageWidth * nextScale;
    this.currentOffsetY = currentFocusY - this.componentHeight / 2 +
      (0.5 - this.centerY) * this.imageHeight * nextScale;
    this.restrictBoundary();
  }

  pinchEnd(): void {
    this.isPinching = false;
    this.restrictBoundary();
    this.commit();
  }

  panStart(): void {
    if (this.isPinching) {
      return;
    }
    this.incomingDirection = 0;
    this.gestureRevision++;
    this.isPanning = true;
    this.commit();
  }

  panUpdate(offsetX: number, offsetY: number): void {
    if (!this.isPanning) {
      return;
    }
    this.currentOffsetX = this.lastOffsetX + offsetX;
    this.currentOffsetY = this.maxOffsetY() > 0 ? this.lastOffsetY + offsetY : 0;
  }

  // A 300 ms ease-out covers roughly 120 ms of travel at the release velocity.
  private coast(velocity: number, extent: number): number {
    if (!Number.isFinite(velocity) || Math.abs(velocity) < 40) return 0;
    return Math.sign(velocity) * Math.min(extent * 0.85, Math.abs(velocity) * 0.12);
  }

  private anchorX(): number {
    return (this.componentWidth - this.imageWidth) * (this.alignmentX - 0.5);
  }

  private edgeX(direction: number): number {
    const limit = this.maxOffsetX();
    return limit > 0 ? direction * limit - this.anchorX() : 0;
  }

  boundedX(): number {
    return Math.max(this.edgeX(-1), Math.min(this.edgeX(1), this.currentOffsetX));
  }

  dragBeyondEdge(): number {
    return this.isPanning ? this.currentOffsetX - this.boundedX() : 0;
  }

  horizontalCoast(velocity: number): number {
    return this.coast(velocity, this.componentWidth);
  }

  alignIncoming(direction: number): void {
    // A left swipe reveals the left edge, which requires a positive image translation.
    this.incomingDirection = direction;
    this.currentOffsetX = this.edgeX(-direction);
    this.commit();
  }

  pageTurnDirection(visibleFraction: number, velocityX: number): number {
    const direction = Math.sign(this.dragBeyondEdge());
    if (direction === 0 || visibleFraction <= 0) return 0;
    const fast = direction * velocityX >= READER_PAGE_FLICK_SPEED;
    return fast || visibleFraction >= 0.25 ? direction : 0;
  }

  panDestination(cancelled: boolean, velocityX: number, velocityY: number, turn: number): [number, number] {
    const x = cancelled ? this.lastOffsetX : (turn === 0 ?
      this.currentOffsetX + this.coast(velocityX, this.componentWidth) : this.edgeX(turn));
    const y = cancelled ? this.lastOffsetY : this.currentOffsetY + this.coast(velocityY, this.componentHeight);
    const limitY = this.maxOffsetY();
    return [Math.max(this.edgeX(-1), Math.min(this.edgeX(1), x)), Math.max(-limitY, Math.min(limitY, y))];
  }

  setPanFrame(x: number, y: number): void {
    this.isPanning = false;
    this.currentOffsetX = x;
    this.currentOffsetY = y;
    this.commit();
  }

  panning(): boolean {
    return this.isPanning;
  }

  panEnd(cancelled: boolean, velocityX: number = 0, velocityY: number = 0, turn: number = 0): void {
    if (!this.isPanning) return;
    const target = this.panDestination(cancelled, velocityX, velocityY, turn);
    this.setPanFrame(target[0], target[1]);
  }

  toggleDoubleTap(centerX: number, centerY: number): void {
    this.incomingDirection = 0;
    this.gestureRevision++;
    const fitScale = this.fitScreenScale();
    const zoomScale = this.clampScale(Math.max(READER_DOUBLE_TAP_SCALE, fitScale * 2));
    if (this.currentScale < fitScale - 0.01) {
      this.setCenteredScale(fitScale);
      return;
    }
    if (this.currentScale >= fitScale * 1.5 - 0.01 || zoomScale <= fitScale + 0.01) {
      this.setCenteredScale(fitScale);
      return;
    }
    this.setScaleAroundPoint(zoomScale, centerX, centerY);
  }

  private fitScreenScale(): number {
    if (this.imageWidth <= 0 || this.imageHeight <= 0 ||
      this.componentWidth <= 0 || this.componentHeight <= 0) {
      return READER_BASE_SCALE;
    }
    return this.clampScale(Math.min(
      this.componentWidth / this.imageWidth,
      this.componentHeight / this.imageHeight
    ));
  }

  private setCenteredScale(target: number): void {
    this.currentScale = this.clampScale(target);
    this.currentOffsetX = 0;
    this.currentOffsetY = 0;
    this.centerX = 0.5;
    this.centerY = 0.5;
    this.restrictBoundary();
    this.commit();
  }

  private setScaleAroundPoint(target: number, centerX: number, centerY: number): void {
    const center = this.evaluateCenter(centerX, centerY);
    this.centerX = center[0];
    this.centerY = center[1];
    const oldScale = Math.max(READER_MIN_SCALE, this.currentScale);
    const nextScale = this.clampScale(target);
    this.currentScale = nextScale;
    this.currentOffsetX += (0.5 - this.centerX) * this.imageWidth * (nextScale - oldScale);
    this.currentOffsetY += (0.5 - this.centerY) * this.imageHeight * (nextScale - oldScale);
    this.restrictBoundary();
    this.commit();
  }

  zoomBy(factor: number): void {
    this.incomingDirection = 0;
    this.gestureRevision++;
    const target = this.clampScale(this.currentScale * factor);
    if (Math.abs(target - READER_BASE_SCALE) < 0.01) {
      this.reset();
      return;
    }
    this.currentScale = target;
    this.restrictBoundary();
    this.commit();
  }

  setScale(target: number): void {
    this.gestureRevision++;
    this.currentScale = this.clampScale(target);
    this.restrictBoundary();
    this.commit();
  }

  zoomPercent(): number {
    return Math.round(this.currentScale * 100);
  }

  private commit(): void {
    this.lastScale = this.currentScale;
    this.lastOffsetX = this.currentOffsetX;
    this.lastOffsetY = this.currentOffsetY;
  }

  private clampScale(value: number): number {
    return Math.max(READER_MIN_SCALE, Math.min(READER_MAX_SCALE, value));
  }

  private evaluateCenter(centerX: number, centerY: number): [number, number] {
    const imgDisplayWidth = this.imageWidth * this.lastScale;
    const imgDisplayHeight = this.imageHeight * this.lastScale;
    const imgX = (this.componentWidth - imgDisplayWidth) / 2 + this.lastOffsetX;
    const imgY = (this.componentHeight - imgDisplayHeight) / 2 + this.lastOffsetY;
    const cX = Math.max(0, Math.min(1, (centerX - imgX) / imgDisplayWidth));
    const cY = Math.max(0, Math.min(1, (centerY - imgY) / imgDisplayHeight));
    return [cX, cY];
  }

  private maxOffsetX(): number {
    const scaledWidth = this.imageWidth * this.currentScale;
    const overflow = scaledWidth - this.componentWidth;
    return overflow > READER_PAN_OVERFLOW_TOLERANCE ? overflow / 2 : 0;
  }

  private maxOffsetY(): number {
    const scaledHeight = this.imageHeight * this.currentScale;
    const overflow = scaledHeight - this.componentHeight;
    return overflow > READER_PAN_OVERFLOW_TOLERANCE ? overflow / 2 : 0;
  }

  private restrictBoundary(): void {
    const maxY = this.maxOffsetY();
    // Image dimensions and fixed scale may arrive after the page is brought on screen.
    this.currentOffsetX = this.incomingDirection === 0 ? this.boundedX() : this.edgeX(-this.incomingDirection);
    this.currentOffsetY = Math.max(-maxY, Math.min(maxY, this.currentOffsetY));
  }
}
