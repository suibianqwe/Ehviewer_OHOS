import { deviceInfo } from '@kit.BasicServicesKit';
import { AbilityConstant } from '@kit.AbilityKit';
import { galleryThumbnailDecodeCache } from './GalleryThumbnailDecodeCache';
import { clearImageSourceCache } from './ReaderPixelMapCache';

export const MEMORY_PRESSURE_KEY: string = 'ehMemoryPressure';
let recoveryTimer: number = -1;

export function respondToMemory(level: AbilityConstant.MemoryLevel): void {
  let severe = level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_CRITICAL;
  let moderate = level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_MODERATE;
  if (deviceInfo.apiAvailable(24)) {
    severe = severe || level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_BACKGROUND_CRITICAL;
    moderate = moderate || level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_BACKGROUND_MODERATE ||
      level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_UI_HIDDEN;
  }
  const pressure = Math.max(AppStorage.get<number>(MEMORY_PRESSURE_KEY) ?? 0, severe ? 3 : moderate ? 1 : 2);
  const delay = pressure === 3 ? 60000 : pressure === 2 ? 30000 : 10000;
  galleryThumbnailDecodeCache.trimIdle(delay);
  clearImageSourceCache();
  AppStorage.setOrCreate<number>(MEMORY_PRESSURE_KEY, pressure);
  if (recoveryTimer !== -1) {
    clearTimeout(recoveryTimer);
  }
  recoveryTimer = setTimeout(() => {
    recoveryTimer = -1;
    AppStorage.set<number>(MEMORY_PRESSURE_KEY, 0);
  }, delay);
}
