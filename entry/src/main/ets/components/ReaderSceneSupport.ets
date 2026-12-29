import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { GalleryPage } from '../model/GalleryModels';
import { readerHdrService } from '../services/ReaderHdrService';
import { readerImageAdjustmentService } from '../services/ReaderImageAdjustmentService';
import { readerSuperResolutionService } from '../services/ReaderSuperResolutionService';
import { ReaderPreviewModel } from './reader/core/ReaderCore';

export const SLIDER_AUTO_HIDE_DELAY: number = 3000;
export const READER_SCREEN_TAP_DELAY: number = 300;
export const READER_PAIRED_TAP_DELAY: number = 420;
export const READER_PAIRED_TAP_MOVE_TOLERANCE: number = 14;
export const READER_PAIRED_DOUBLE_TAP_DISTANCE: number = 48;
export const READER_DUAL_PAGE_OVERFLOW_RATIO: number = 1.15;
export const READER_PAGE_GROUP_REFRESH_DELAY: number = 220;
export const READER_TRANSLATION_BUTTON_SIZE: number = 52;
export const READER_TRANSLATION_BUTTON_EDGE: number = 8;
export const READER_AXIS_PAGE_INTERVAL: number = 140;
export const READER_VOLUME_REPEAT_DELAY: number = 400;
export const READER_VOLUME_REPEAT_INTERVAL: number = 50;

export function readerSliderBubbleX(trackWidth: number, liveIndex: number, totalPages: number,
  reversed: boolean): number {
  const total = totalPages <= 0 ? 1 : totalPages;
  // ArkUI Slider default blockSize=16vp, so thumb travels [8, trackWidth-8].
  const blockRadius = 8;
  const usableWidth = Math.max(1, trackWidth - 2 * blockRadius);
  if (total <= 1) {
    return reversed ? Math.max(blockRadius, trackWidth - blockRadius) : blockRadius;
  }
  const ratio = Math.max(0, Math.min(1, liveIndex / (total - 1)));
  const progress = reversed ? 1 - ratio : ratio;
  return blockRadius + Math.max(0, Math.min(usableWidth, usableWidth * progress));
}

export function volumeKeyActionSubscription(supportsRelease: boolean): number {
  return supportsRelease ? 2 : 1;
}

export class ReaderVolumeKeyRepeater {
  private heldKey: number = -1;
  private heldPressedTime: number = -1;
  private lastStepAt: number = 0;
  private delayTimer: number = -1;
  private repeatTimer: number = -1;
  private releasedKeys: number[] = [];
  private releasedTimes: number[] = [];
  private releasedAt: number[] = [];
  private releasedDown: boolean[] = [];

  handleEvent(code: number, action: number, supportsRelease: boolean,
    onStep: (keyCode: number, smooth: boolean) => void, now: number = Date.now(),
    pressedTime: number = 0): void {
    this.pruneReleases(now);
    if (action !== 1) {
      const wasHeld = code === this.heldKey;
      if (supportsRelease && action === 2) {
        const hadDown = wasHeld && (pressedTime <= 0 || this.heldPressedTime === pressedTime);
        this.recordRelease(code, pressedTime, now, hadDown);
        if (wasHeld) this.stop();
        return;
      }
      if (action === 0 || wasHeld) {
        if (action === 0) this.clearReleased();
        this.stop();
      }
      return;
    }
    const releaseIdx = supportsRelease ? this.findPendingRelease(code, pressedTime, now) : -1;
    if (releaseIdx >= 0) {
      if (this.releasedDown[releaseIdx]) return;
      this.releasedDown[releaseIdx] = true;
      this.stop();
      this.lastStepAt = now;
      onStep(code, true);
      return;
    }
    const isRepeat = supportsRelease ?
      this.heldKey === code :
      this.heldKey === code && now - this.lastStepAt < READER_VOLUME_REPEAT_DELAY * 2;
    if (!isRepeat) {
      this.stop();
      this.heldKey = code;
      this.heldPressedTime = pressedTime;
      this.lastStepAt = now;
      onStep(code, true);
      if (supportsRelease && this.heldKey === code) this.scheduleFallbackRepeat(code, onStep);
      return;
    }
    this.clearTimers();
    if (now - this.lastStepAt < READER_VOLUME_REPEAT_INTERVAL) return;
    this.lastStepAt = now;
    onStep(code, false);
  }

  stop(): void {
    this.clearTimers();
    this.heldKey = -1;
    this.heldPressedTime = -1;
  }

  private recordRelease(code: number, pressedTime: number, now: number, hadDown: boolean): void {
    if (this.releasedKeys.length >= 8) this.shiftRelease();
    this.releasedKeys.push(code);
    this.releasedTimes.push(pressedTime);
    this.releasedAt.push(now);
    this.releasedDown.push(hadDown);
  }

  private findPendingRelease(code: number, pressedTime: number, now: number): number {
    let consumedFallback = -1;
    for (let i = 0; i < this.releasedKeys.length; i++) {
      if (this.releasedKeys[i] !== code) continue;
      const matched = pressedTime > 0 ?
        this.releasedTimes[i] === pressedTime :
        (this.releasedTimes[i] <= 0 && now - this.releasedAt[i] < 50);
      if (!matched) continue;
      if (!this.releasedDown[i]) return i;
      consumedFallback = i;
    }
    return consumedFallback;
  }

  private shiftRelease(): void {
    this.releasedKeys.shift();
    this.releasedTimes.shift();
    this.releasedAt.shift();
    this.releasedDown.shift();
  }

  private pruneReleases(now: number): void {
    while (this.releasedAt.length > 0 && now - this.releasedAt[0] > 500) this.shiftRelease();
  }

  private clearReleased(): void {
    this.releasedKeys = [];
    this.releasedTimes = [];
    this.releasedAt = [];
    this.releasedDown = [];
  }

  private clearTimers(): void {
    if (this.delayTimer !== -1) { clearTimeout(this.delayTimer); this.delayTimer = -1; }
    if (this.repeatTimer !== -1) { clearInterval(this.repeatTimer); this.repeatTimer = -1; }
  }

  private scheduleFallbackRepeat(code: number, onStep: (keyCode: number, smooth: boolean) => void): void {
    this.clearTimers();
    this.delayTimer = setTimeout(() => {
      this.delayTimer = -1;
      if (this.heldKey !== code) return;
      this.lastStepAt = Date.now();
      onStep(code, false);
      if (this.heldKey !== code) return;
      this.repeatTimer = setInterval(() => {
        if (this.heldKey !== code) { this.stop(); return; }
        this.lastStepAt = Date.now();
        onStep(code, false);
      }, READER_VOLUME_REPEAT_INTERVAL) as number;
    }, READER_VOLUME_REPEAT_DELAY) as number;
  }
}

export function mediaAssetTitle(fileName: string): string {
  const dotIndex = fileName.lastIndexOf('.');
  const baseName = dotIndex > 0 ? fileName.substring(0, dotIndex) : fileName;
  const cleaned = baseName.replace(/[.\\/:*?"'`<>|{}\[\]]/g, '_').replace(/\s+/g, ' ').trim();
  if (cleaned.length === 0) {
    return 'ehviewer_page';
  }
  return cleaned.length > 120 ? cleaned.substring(0, 120).trim() : cleaned;
}

export interface ReaderPageState {
  index: number;
  page: GalleryPage;
}

export interface ReaderPageImageSize {
  index: number;
  width: number;
  height: number;
}

export interface ReaderSuperResolutionDisplayTarget {
  width: number;
  height: number;
}

export interface ReaderPageGroupItem {
  index: number;
  key: string;
  paired: boolean;
}

export class ReaderProcessedImageLease {
  pixelMap: image.PixelMap | undefined = undefined;
  superResolutionKey: string = '';
  hdrKey: string = '';
  adjustmentKey: string = '';

  release(): void {
    if (this.hdrKey.length > 0) { readerHdrService.release(this.hdrKey); this.hdrKey = ''; }
    if (this.superResolutionKey.length > 0) {
      readerSuperResolutionService.release(this.superResolutionKey);
      this.superResolutionKey = '';
    }
    if (this.adjustmentKey.length > 0) {
      readerImageAdjustmentService.release(this.adjustmentKey);
      this.adjustmentKey = '';
    }
    this.pixelMap = undefined;
  }
}

@Component
export struct ReaderPairedTransformViewport {
  @ObjectLink model: ReaderPreviewModel;
  @BuilderParam content: () => void = this.EmptyContent;

  @Builder
  private EmptyContent() {}

  build() {
    Stack({ alignContent: Alignment.Center }) { this.content() }
      .scale({ x: this.model.currentScale, y: this.model.currentScale, centerX: '50%', centerY: '50%' })
      .translate({ x: this.model.currentOffsetX, y: this.model.currentOffsetY })
  }
}
export function usableReaderLocalPath(path: string): string {
  if (path.length === 0 || path.endsWith('.part')) return '';
  try {
    return fs.statSync(path).size > 0 ? path : '';
  } catch (_error) {
    return '';
  }
}

