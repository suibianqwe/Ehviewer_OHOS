import { UIContext, display } from '@kit.ArkUI';

// Only animations request high refresh. Static pages leave the panel to system LTPO.
export function readerMotionRate(): ExpectedFrameRateRange {
  let peak = 60;
  try {
    const screen = display.getDefaultDisplaySync();
    const rates = screen.supportedRefreshRates ?? [];
    peak = rates.length > 0 ? Math.max(...rates) : Math.max(60, screen.refreshRate);
  } catch (_error) {
    peak = 60;
  }
  if (!Number.isFinite(peak) || peak <= 0) {
    peak = 60;
  }
  return { min: Math.min(60, peak), max: peak, expected: peak };
}

export function configureReaderSwiper(context: UIContext, range: ExpectedFrameRateRange): void {
  try {
    const scenes = context.requireDynamicSyncScene('ehReaderSwiper');
    for (let i = 0; i < scenes.length; i++) {
      scenes[i].setFrameRateRange(range);
    }
  } catch (_error) {
    // A device without a Swiper sync scene keeps the system policy.
  }
}
