import { LengthMetrics } from '@kit.ArkUI';
import { READER_BASE_SCALE, READER_DOUBLE_TAP_SCALE, READER_MAX_SCALE, READER_MIN_SCALE } from './ReaderCore';

// All mounted rows and rows created later by LazyForEach use this one transform.
@Observed
export class ReaderContinuousZoom {
  scale: number = READER_BASE_SCALE;
  offsetX: number = 0;
  private startScale: number = READER_BASE_SCALE;
  private contentX: number = 0;
  private contentY: number = 0;
  private row: number = -1;
  private dragX: number = 0;
  private pinching: boolean = false;
  private naturalWidth: number = 0;

  reset(scale: number = READER_BASE_SCALE): void {
    this.end();
    this.scale = scale;
    this.offsetX = 0;
    this.naturalWidth = 0;
  }

  setNaturalWidth(width: number, viewport: number): void {
    this.naturalWidth = width;
    this.offsetX = this.clampX(this.offsetX, Math.max(0, (width * this.scale - viewport) / 2));
  }

  begin(list: Scroller, width: number, x: number, y: number): void {
    this.pinching = true;
    this.startScale = this.scale;
    this.contentX = (x - width / 2 - this.offsetX) / this.scale;
    this.row = -1;
    try {
      const index = list.getItemIndex(x, y);
      if (index >= 0) {
        const rect = list.getItemRect(index);
        if (rect.height > 0) {
          this.contentY = (y - rect.y) / this.scale;
          this.row = index;
        }
      }
    } catch (_error) {
      // The list may be changing layout during a fold or rotation.
    }
  }

  update(list: Scroller, width: number, factor: number, x: number, y: number): void {
    if (!this.pinching || !Number.isFinite(factor) || factor <= 0) {
      return;
    }
    this.scale = Math.max(READER_MIN_SCALE, Math.min(READER_MAX_SCALE, this.startScale * factor));
    const maxX = Math.max(0, ((this.naturalWidth || width) * this.scale - width) / 2);
    this.offsetX = this.clampX(x - width / 2 - this.contentX * this.scale, maxX);
    if (this.row >= 0) {
      // Anchor to the touched row, avoiding accumulated errors from offscreen page heights.
      try {
        list.scrollToIndex(this.row, false, ScrollAlign.START, {
          extraOffset: LengthMetrics.vp(this.contentY * this.scale - y)
        });
      } catch (_error) {
        this.row = -1;
      }
    }
  }

  end(): void {
    this.pinching = false;
    this.row = -1;
  }

  command(list: Scroller, width: number, x: number, y: number, command: string): void {
    let target = READER_BASE_SCALE;
    if (command === 'double_zoom') {
      target = this.scale > READER_BASE_SCALE + 0.01 ? READER_BASE_SCALE : READER_DOUBLE_TAP_SCALE;
    } else if (command === 'zoom_in' || command === 'zoom_out') {
      target = this.scale * (command === 'zoom_in' ? 1.25 : 0.8);
    } else if (command !== 'reset') {
      return;
    }
    this.begin(list, width, x, y);
    this.update(list, width, target / this.scale, x, y);
    this.end();
  }

  shouldHandleContinuousImagePan(offsetX: number, offsetY: number, maxX: number): boolean {
    return !this.pinching && maxX > 1 && Math.abs(offsetX) > Math.abs(offsetY) * 1.15;
  }

  private clampX(value: number, limit: number): number {
    return Math.max(-limit, Math.min(limit, value));
  }

  startDrag(maxX: number): void {
    this.dragX = this.clampX(this.offsetX, maxX);
  }

  drag(dx: number, maxX: number): void {
    if (!this.pinching) this.offsetX = this.clampX(this.dragX + dx, maxX);
  }

  settle(vx: number, maxX: number): void {
    if (this.pinching) return;
    const inertia = Math.abs(vx) > 20 ? Math.max(-180, Math.min(180, vx * 0.12)) : 0;
    this.offsetX = this.clampX(this.offsetX + inertia, maxX);
  }
}
