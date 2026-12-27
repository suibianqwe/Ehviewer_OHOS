import { ReaderContinuousZoom } from '../core/ReaderContinuousZoom';
import { image } from '@kit.ImageKit';
import { ReaderAnimationPlayback } from '../../../services/ReaderAnimationPlayback';
import { GalleryPage } from '../../../model/GalleryModels';
import { ReaderPageTranslation } from '../../../model/ReaderTranslationModels';
import {
  IMAGE_DOWNLOAD_PRIORITY_READER,
  ImageDownloadProgress,
  readerImageCache
} from '../../../services/ReaderImageCache';
import { readerHdrService } from '../../../services/ReaderHdrService';
import { readerImageAdjustmentService } from '../../../services/ReaderImageAdjustmentService';
import {
  readerImageColorFilter,
  ReaderImageAdjustmentSettings
} from '../../../services/ReaderImageAdjustmentSupport';
import { readerSuperResolutionService } from '../../../services/ReaderSuperResolutionService';
import {
  readerSuperResolutionEngineCacheKey,
  READER_SUPER_RESOLUTION_ENGINE_DETAIL
} from '../../../services/ReaderSuperResolutionSupport';
import {
  ReaderCropRect,
  readerWhiteBorderCropService
} from '../../../services/ReaderWhiteBorderCropService';
import {
  createEmptyPage,
  getAbilityContext,
  normalizePageScalingOption,
  readerDisplayImageUrl,
  readerPageImageCacheKey
} from '../../../shared/EhShared';
import {
  ReaderImageCompleteEvent,
  cachedReaderSourceImageSize,
  cacheReaderImageComplete,
  cacheReaderSourceImageSize,
  forgetReaderImageRuntimeState,
  isReaderImageComplete,
  readReaderSourceImageSize,
  readerLocalSourceImagePath
} from '../core/ReaderCore';
import { ReaderStatusView } from '../status/ReaderStatusView';
import { ReaderTranslationOverlay } from '../overlays/ReaderTranslationOverlay';

@Component
export struct ReaderContinuousImageItem {
  initialWidth: number = 0;
  @Prop @Watch('onImageSourceChange') page: GalleryPage = createEmptyPage();
  @Prop statusText: string = '';
  @Prop @Watch('onImageSourceChange') preferOriginal: boolean = false;
  @Prop @Watch('onFitModeChange') fitMode: string = 'Fixed scale';
  @ObjectLink zoom: ReaderContinuousZoom;
  @Prop @Watch('onActiveChange') isActive: boolean = false;
  @Prop @Watch('onHdrEnabledChange') hdrEnabled: boolean = false;
  @Prop @Watch('onImageAdjustmentChange') imageAdjustmentSettings: ReaderImageAdjustmentSettings =
    new ReaderImageAdjustmentSettings();
  @Prop @Watch('onSuperResolutionEnabledChange') superResolutionEnabled: boolean = false;
  @Prop @Watch('onSuperResolutionEnabledChange') superResolutionEngine: string =
    READER_SUPER_RESOLUTION_ENGINE_DETAIL;
  @Prop @Watch('onSuperResolutionTargetChange') superResolutionTargetWidth: number = 0;
  @Prop @Watch('onSuperResolutionTargetChange') superResolutionTargetHeight: number = 0;
  @Prop @Watch('onHdrPriorityChange') hdrPriority: number = 0;
  @Prop @Watch('onCropWhiteBordersChange') cropWhiteBorders: boolean = false;
  @Prop translation: ReaderPageTranslation | null = null;
  @Prop readerBackgroundColorValue: string = '#050608';
  onTap: (x: number, y: number, w: number, h: number) => void =
    (_x: number, _y: number, _w: number, _h: number) => {};
  onRetry: () => void = () => {};
  onImageLongPress: () => void = () => {};
  onImageSizeChange: (width: number, height: number) => void = (_width: number, _height: number) => {};
  @State completedImageUrl: string = '';
  @State failedImageUrl: string = '';
  @State sourceImageWidth: number = 0;
  @State sourceImageHeight: number = 0;
  @State componentWidth: number = 1;
  @State displayImageWidth: number = 1;
  @State displayImageHeight: number = 120;
  @State downloadProgress: number = -1;
  @State imageRetryVersion: number = 0;
  @State hdrPixelMap: image.PixelMap | undefined = undefined;
  @State hdrFromSuperResolution: boolean = false;
  @State superResolutionPixelMap: image.PixelMap | undefined = undefined;
  @State processedImageVersion: number = 0;
  @State adjustedPixelMap: image.PixelMap | undefined = undefined;
  @State cropRect: ReaderCropRect = new ReaderCropRect();
  @State animationPlayback: ReaderAnimationPlayback = new ReaderAnimationPlayback();
  @State imageInViewport: boolean = false;
  @State resolvedImageUrl: string = '';
  private sourceSizeRequestId: number = 0;
  private downloadProgressRequestId: number = 0;
  private retainedImageUrl: string = '';
  private retainedSourceIdentity: string = '';
  private retainedHdrKey: string = '';
  private hdrRequestId: number = 0;
  private retainedSuperResolutionKey: string = '';
  private superResolutionRequestId: number = 0;
  private superResolutionCompleted: boolean = false;
  private retainedAdjustmentKey: string = '';
  private adjustmentRequestId: number = 0;
  private adjustmentCompleted: boolean = false;
  private retainedAdjustmentSettingsKey: string = '';
  private cropRequestId: number = 0;
  private retainedCropKey: string = '';

  aboutToAppear(): void {
    // A newly materialized row needs a realistic height before List resolves scrollToIndex.
    if (this.initialWidth > 1) {
      this.componentWidth = this.initialWidth;
    }
    this.onImageSourceChange();
    this.onFitModeChange();
  }

  aboutToDisappear(): void {
    this.releaseRuntimeState();
  }

  onActiveChange(): void {
    if (this.isActive) {
      this.reportHorizontalBounds();
      this.startDownloadProgressMonitor();
    }
  }

  private imageUrl(): string {
    return this.resolvedImageUrl;
  }

  private imageNodeId(): string {
    const sourceKey = this.sourceImageCacheKey().length > 0 ? this.sourceImageCacheKey() : this.imageUrl();
    const processingMode = this.hdrPixelMap !== undefined ? 'hdr-' :
      (this.superResolutionPixelMap !== undefined ? 'sr-' :
        (this.adjustedPixelMap !== undefined ? 'adjusted-' : 'sdr-'));
    return 'reader-continuous-image-' + this.imageRetryVersion.toString() + '-' +
      this.processedImageVersion.toString() + '-' + processingMode + sourceKey;
  }

  private displayPixelMap(): image.PixelMap | undefined {
    return this.hdrPixelMap !== undefined ? this.hdrPixelMap :
      (this.superResolutionPixelMap !== undefined ? this.superResolutionPixelMap : this.adjustedPixelMap);
  }

  private displayImageSource(): string | image.PixelMap {
    const pixelMap = this.displayPixelMap();
    return pixelMap === undefined ? this.imageUrl() : pixelMap;
  }

  private retryImage(): void {
    this.failedImageUrl = '';
    this.completedImageUrl = '';
    this.downloadProgress = -1;
    this.imageRetryVersion++;
    this.onRetry();
  }

  private onImageComplete(event?: ReaderImageCompleteEvent): void {
    if (event === undefined || (event.loadingStatus !== 0 && event.loadingStatus !== 1)) {
      return;
    }
    const url = this.imageUrl();
    const source = this.displayImageSource();
    const requestId = this.sourceSizeRequestId;
    const retryVersion = this.imageRetryVersion;
    // Cached Image callbacks may run during build. Defer state writes and ignore
    // callbacks overtaken by another source, processing result, retry or exit.
    setTimeout(() => {
      if (url.length === 0 || requestId !== this.sourceSizeRequestId ||
        retryVersion !== this.imageRetryVersion || source !== this.displayImageSource()) {
        return;
      }
      // Processed PixelMaps can have different dimensions from the original.
      if (this.displayPixelMap() === undefined && event.width > 0 && event.height > 0 &&
        this.sourceImageWidth <= 0) {
        this.sourceImageWidth = event.width;
        this.sourceImageHeight = event.height;
        cacheReaderSourceImageSize(url, event.width, event.height);
        this.updateDisplayImageSize();
        this.reportImageSize();
      }
      if (event.loadingStatus === 1 && (this.completedImageUrl !== url || this.failedImageUrl === url)) {
        cacheReaderImageComplete(url);
        this.completedImageUrl = url;
        this.failedImageUrl = '';
      }
      // Processing starts when the source becomes available, not when the
      // rendered Image completes again after a size/crop/PixelMap change.
    }, 0);
  }

  private onImageError(): void {
    const url = this.imageUrl();
    const source = this.displayImageSource();
    const requestId = this.sourceSizeRequestId;
    const retryVersion = this.imageRetryVersion;
    setTimeout(() => {
      if (url.length > 0 && requestId === this.sourceSizeRequestId &&
        retryVersion === this.imageRetryVersion && source === this.displayImageSource()) {
        this.failedImageUrl = url;
      }
    }, 0);
  }

  private onImageSourceChange(): void {
    // Validate the file when its source changes, not repeatedly during scrolling/build.
    const url = readerDisplayImageUrl(this.page, this.preferOriginal);
    this.resolvedImageUrl = url;
    const sourceIdentity = this.imageSourceIdentity();
    if (sourceIdentity === this.retainedSourceIdentity) {
      return;
    }
    this.retainedSourceIdentity = sourceIdentity;
    this.animationPlayback.reset();
    this.retainedAdjustmentSettingsKey = this.imageAdjustmentSettings.cacheKey();
    this.releaseHdrPixelMap();
    this.releaseSuperResolutionPixelMap();
    this.releaseAdjustedPixelMap();
    this.cropRequestId++;
    this.retainedCropKey = '';
    this.cropRect = new ReaderCropRect();
    if (this.retainedImageUrl.length > 0 && this.retainedImageUrl !== url) {
      forgetReaderImageRuntimeState(this.retainedImageUrl);
    }
    this.retainedImageUrl = url;
    const requestId = this.sourceSizeRequestId + 1;
    this.sourceSizeRequestId = requestId;
    if (this.completedImageUrl !== url) {
      this.completedImageUrl = isReaderImageComplete(url) ? url : '';
    }
    if (this.failedImageUrl !== url) {
      this.failedImageUrl = '';
    }
    const cachedSize = cachedReaderSourceImageSize(url);
    this.sourceImageWidth = cachedSize.width;
    this.sourceImageHeight = cachedSize.height;
    this.updateDisplayImageSize();
    this.loadCachedSourceImageSize(requestId, url).catch(() => {});
    this.loadAdjustedPixelMap();
    this.loadSuperResolutionPixelMap();
    this.loadHdrPixelMap();
    this.loadCropRect();
    this.startDownloadProgressMonitor();
  }

  private releaseRuntimeState(): void {
    this.animationPlayback.reset();
    this.sourceSizeRequestId++;
    this.downloadProgressRequestId++;
    forgetReaderImageRuntimeState(this.retainedImageUrl);
    this.retainedImageUrl = '';
    this.retainedSourceIdentity = '';
    this.releaseHdrPixelMap();
    this.releaseSuperResolutionPixelMap();
    this.releaseAdjustedPixelMap();
    this.cropRequestId++;
    this.retainedCropKey = '';
  }

  onCropWhiteBordersChange(): void {
    this.cropRect = new ReaderCropRect();
    this.updateDisplayImageSize();
    this.reportImageSize();
    this.loadCropRect();
    this.startDownloadProgressMonitor();
  }

  onHdrEnabledChange(): void {
    this.startDownloadProgressMonitor();
    this.loadHdrPixelMap();
  }

  onImageAdjustmentChange(): void {
    const key = this.imageAdjustmentSettings.cacheKey();
    if (key === this.retainedAdjustmentSettingsKey) {
      return;
    }
    this.retainedAdjustmentSettingsKey = key;
    this.releaseHdrPixelMap();
    this.releaseSuperResolutionPixelMap();
    this.releaseAdjustedPixelMap();
    this.loadAdjustedPixelMap();
    this.loadSuperResolutionPixelMap();
    this.loadHdrPixelMap();
  }

  onSuperResolutionEnabledChange(): void {
    this.releaseHdrPixelMap();
    this.releaseSuperResolutionPixelMap();
    this.startDownloadProgressMonitor();
    this.loadSuperResolutionPixelMap();
    this.loadHdrPixelMap();
  }

  onSuperResolutionTargetChange(): void {
    if (!this.superResolutionEnabled) {
      return;
    }
    this.releaseHdrPixelMap();
    this.releaseSuperResolutionPixelMap();
    this.loadSuperResolutionPixelMap();
    this.loadHdrPixelMap();
  }

  private superResolutionKey(sourcePath: string): string {
    const inputKey = this.imageAdjustmentSettings.requiresOfflineProcessing() &&
      this.adjustedPixelMap !== undefined && this.retainedAdjustmentKey.length > 0 ?
      this.retainedAdjustmentKey : this.sourceImageCacheKey() + '|' + sourcePath;
    return inputKey + '|sr|' +
      readerSuperResolutionEngineCacheKey(this.superResolutionEngine) + '|' +
      Math.max(0, Math.round(this.superResolutionTargetWidth)).toString() + 'x' +
      Math.max(0, Math.round(this.superResolutionTargetHeight)).toString();
  }

  onHdrPriorityChange(): void {
    if (this.retainedHdrKey.length > 0) {
      readerHdrService.updatePriority(this.retainedHdrKey, this.hdrPriority);
    }
    if (this.retainedSuperResolutionKey.length > 0) {
      readerSuperResolutionService.updatePriority(this.retainedSuperResolutionKey, this.hdrPriority);
    }
    if (this.retainedAdjustmentKey.length > 0) {
      readerImageAdjustmentService.updatePriority(this.retainedAdjustmentKey, this.hdrPriority);
    }
  }

  private loadHdrPixelMap(): void {
    const sourcePath = this.localSourceImagePath();
    if (!this.hdrEnabled || sourcePath.length === 0 || this.imageUrl().length === 0) {
      this.releaseHdrPixelMap();
      return;
    }
    if (this.superResolutionEnabled && !this.superResolutionCompleted) {
      this.releaseHdrPixelMap();
      this.loadSuperResolutionPixelMap();
      return;
    }
    if (this.superResolutionEnabled && this.superResolutionPixelMap !== undefined &&
      this.retainedSuperResolutionKey.length > 0) {
      const key = this.retainedSuperResolutionKey + '|hdr';
      if (this.retainedHdrKey === key) {
        return;
      }
      this.releaseHdrPixelMap();
      const requestId = ++this.hdrRequestId;
      this.retainedHdrKey = key;
      readerHdrService.acquirePixelMap(key, this.superResolutionPixelMap, this.hdrPriority)
        .then((pixelMap: image.PixelMap | undefined) => {
          if (requestId === this.hdrRequestId && key === this.retainedHdrKey && this.hdrEnabled) {
            this.hdrFromSuperResolution = pixelMap !== undefined;
            this.hdrPixelMap = pixelMap;
          }
        }).catch(() => {});
      return;
    }
    if (this.imageAdjustmentSettings.requiresOfflineProcessing() && !this.adjustmentCompleted) {
      this.releaseHdrPixelMap();
      this.loadAdjustedPixelMap();
      return;
    }
    if (this.imageAdjustmentSettings.requiresOfflineProcessing() && this.adjustedPixelMap !== undefined &&
      this.retainedAdjustmentKey.length > 0) {
      const key = this.retainedAdjustmentKey + '|hdr';
      if (this.retainedHdrKey === key) {
        return;
      }
      this.releaseHdrPixelMap();
      const requestId = ++this.hdrRequestId;
      this.retainedHdrKey = key;
      readerHdrService.acquirePixelMap(key, this.adjustedPixelMap, this.hdrPriority)
        .then((pixelMap: image.PixelMap | undefined) => {
          if (requestId === this.hdrRequestId && key === this.retainedHdrKey && this.hdrEnabled) {
            this.hdrFromSuperResolution = false;
            this.hdrPixelMap = pixelMap;
          }
        }).catch(() => {});
      return;
    }
    const key = this.sourceImageCacheKey() + '|' + sourcePath + '|hdr';
    if (this.retainedHdrKey === key) {
      return;
    }
    this.releaseHdrPixelMap();
    const requestId = this.hdrRequestId + 1;
    this.hdrRequestId = requestId;
    this.retainedHdrKey = key;
    readerHdrService.acquire(key, sourcePath, this.hdrPriority).then((pixelMap: image.PixelMap | undefined) => {
      if (requestId !== this.hdrRequestId || key !== this.retainedHdrKey || !this.hdrEnabled) {
        return;
      }
      this.hdrFromSuperResolution = false;
      this.hdrPixelMap = pixelMap;
    }).catch(() => {});
  }

  private releaseHdrPixelMap(): void {
    this.hdrRequestId++;
    this.hdrPixelMap = undefined;
    this.hdrFromSuperResolution = false;
    if (this.retainedHdrKey.length > 0) {
      readerHdrService.release(this.retainedHdrKey);
      this.retainedHdrKey = '';
    }
  }

  private loadSuperResolutionPixelMap(): void {
    const sourcePath = this.localSourceImagePath();
    if (!this.superResolutionEnabled || sourcePath.length === 0 || this.imageUrl().length === 0) {
      this.releaseSuperResolutionPixelMap();
      return;
    }
    if (this.imageAdjustmentSettings.requiresOfflineProcessing() && !this.adjustmentCompleted) {
      this.releaseSuperResolutionPixelMap();
      this.loadAdjustedPixelMap();
      return;
    }
    const key = this.superResolutionKey(sourcePath);
    if (this.retainedSuperResolutionKey === key) {
      return;
    }
    this.releaseSuperResolutionPixelMap();
    this.superResolutionCompleted = false;
    const requestId = this.superResolutionRequestId + 1;
    this.superResolutionRequestId = requestId;
    this.retainedSuperResolutionKey = key;
    const pending = this.adjustedPixelMap !== undefined ?
      readerSuperResolutionService.acquirePixelMap(key, this.adjustedPixelMap, this.hdrPriority,
        this.superResolutionTargetWidth, this.superResolutionTargetHeight, this.superResolutionEngine) :
      readerSuperResolutionService.acquire(key, sourcePath, this.hdrPriority,
        this.superResolutionTargetWidth, this.superResolutionTargetHeight, this.superResolutionEngine);
    pending
      .then((pixelMap: image.PixelMap | undefined) => {
        if (requestId !== this.superResolutionRequestId || key !== this.retainedSuperResolutionKey ||
          !this.superResolutionEnabled) {
          return;
        }
        this.superResolutionCompleted = true;
        this.superResolutionPixelMap = pixelMap;
        this.processedImageVersion++;
        this.loadHdrPixelMap();
      }).catch(() => {
        if (requestId === this.superResolutionRequestId && key === this.retainedSuperResolutionKey &&
          this.superResolutionEnabled) {
          this.superResolutionCompleted = true;
          this.loadHdrPixelMap();
        }
      });
  }

  private releaseSuperResolutionPixelMap(): void {
    this.superResolutionRequestId++;
    this.superResolutionCompleted = false;
    const hadPixelMap = this.superResolutionPixelMap !== undefined;
    this.superResolutionPixelMap = undefined;
    if (hadPixelMap) {
      this.processedImageVersion++;
    }
    if (this.retainedSuperResolutionKey.length > 0) {
      readerSuperResolutionService.release(this.retainedSuperResolutionKey);
      this.retainedSuperResolutionKey = '';
    }
  }

  private loadAdjustedPixelMap(): void {
    const sourcePath = this.localSourceImagePath();
    if (!this.imageAdjustmentSettings.requiresOfflineProcessing() || sourcePath.length === 0 ||
      this.imageUrl().length === 0) {
      this.releaseAdjustedPixelMap();
      return;
    }
    const key = this.sourceImageCacheKey() + '|' + sourcePath + '|adjust|' +
      this.imageAdjustmentSettings.detailCacheKey();
    if (this.retainedAdjustmentKey === key) {
      return;
    }
    this.releaseAdjustedPixelMap();
    this.adjustmentCompleted = false;
    const requestId = ++this.adjustmentRequestId;
    this.retainedAdjustmentKey = key;
    const pending = readerImageAdjustmentService.acquire(key, sourcePath,
      this.imageAdjustmentSettings, this.hdrPriority);
    pending.then((pixelMap: image.PixelMap | undefined) => {
      if (requestId !== this.adjustmentRequestId || key !== this.retainedAdjustmentKey ||
        !this.imageAdjustmentSettings.requiresOfflineProcessing()) {
        return;
      }
      this.adjustmentCompleted = true;
      this.adjustedPixelMap = pixelMap;
      this.loadSuperResolutionPixelMap();
      this.loadHdrPixelMap();
    }).catch(() => {
      if (requestId === this.adjustmentRequestId && key === this.retainedAdjustmentKey) {
        this.adjustmentCompleted = true;
        this.loadSuperResolutionPixelMap();
        this.loadHdrPixelMap();
      }
    });
  }

  private releaseAdjustedPixelMap(): void {
    this.adjustmentRequestId++;
    this.adjustmentCompleted = false;
    this.adjustedPixelMap = undefined;
    if (this.retainedAdjustmentKey.length > 0) {
      readerImageAdjustmentService.release(this.retainedAdjustmentKey);
      this.retainedAdjustmentKey = '';
    }
  }

  private async loadCachedSourceImageSize(requestId: number, imageUrl: string): Promise<void> {
    const path = this.localSourceImagePath();
    if (path.length === 0) {
      return;
    }
    const size = await readReaderSourceImageSize(path);
    if (requestId !== this.sourceSizeRequestId || imageUrl !== this.imageUrl()) {
      return;
    }
    this.animationPlayback.classify(size.frameCount ?? 0);
    if (size.width > 0 && size.height > 0 &&
      (size.width !== this.sourceImageWidth || size.height !== this.sourceImageHeight)) {
      this.sourceImageWidth = size.width;
      this.sourceImageHeight = size.height;
      cacheReaderSourceImageSize(imageUrl, size.width, size.height);
      this.updateDisplayImageSize();
      this.reportImageSize();
    }
  }

  private localSourceImagePath(): string {
    return readerLocalSourceImagePath(this.page, this.preferOriginal);
  }

  private sourceImageUrl(): string {
    return this.preferOriginal && this.page.originImageUrl.length > 0 ? this.page.originImageUrl : this.page.imageUrl;
  }

  private sourceImageCacheKey(): string {
    return readerPageImageCacheKey(this.page, this.preferOriginal && this.page.originImageUrl.length > 0);
  }

  private imageSourceIdentity(): string {
    return this.imageUrl() + '|' + this.sourceImageCacheKey() + '|' + (this.preferOriginal ? '1' : '0');
  }

  private startDownloadProgressMonitor(): void {
    const requestId = this.downloadProgressRequestId + 1;
    this.downloadProgressRequestId = requestId;
    this.downloadProgress = -1;
    if (this.localSourceImagePath().length > 0) {
      return;
    }
    if (!this.isActive && !this.hdrEnabled && !this.superResolutionEnabled && !this.cropWhiteBorders) {
      return;
    }
    const context = getAbilityContext();
    const sourceUrl = this.sourceImageUrl();
    if (context === undefined || sourceUrl.length === 0) {
      return;
    }
    readerImageCache.ensureCached(context, sourceUrl, this.page.pageUrl, IMAGE_DOWNLOAD_PRIORITY_READER,
      (progress: ImageDownloadProgress) => {
        if (requestId !== this.downloadProgressRequestId) {
          return;
        }
        this.downloadProgress = readerDownloadProgressPercent(progress);
      }, this.sourceImageCacheKey(), { retryLimit: 1, readerPageUrl: this.page.pageUrl }).then(() => {
      if (requestId === this.downloadProgressRequestId) {
        this.downloadProgress = 100;
        this.loadAdjustedPixelMap();
        this.loadSuperResolutionPixelMap();
        this.loadHdrPixelMap();
        this.loadCropRect();
      }
    }).catch(() => {});
  }

  private onFitModeChange(): void {
    this.updateDisplayImageSize();
  }

  private displayWidth(): number {
    return Math.max(1, this.displayImageWidth * this.zoom.scale);
  }

  private displayHeight(): number {
    return Math.max(1, this.displayImageHeight * this.zoom.scale);
  }

  private loadCropRect(): void {
    const sourcePath = this.localSourceImagePath();
    const cacheKey = this.sourceImageCacheKey();
    const key = this.cropWhiteBorders && sourcePath.length > 0 ? cacheKey + '|' + sourcePath : '';
    if (key === this.retainedCropKey) {
      return;
    }
    this.retainedCropKey = key;
    const requestId = ++this.cropRequestId;
    if (key.length === 0) {
      return;
    }
    readerWhiteBorderCropService.analyze(cacheKey, sourcePath).then((rect: ReaderCropRect) => {
      if (requestId !== this.cropRequestId || !this.cropWhiteBorders || sourcePath !== this.localSourceImagePath()) {
        return;
      }
      if (this.cropRect.x !== rect.x || this.cropRect.y !== rect.y ||
        this.cropRect.width !== rect.width || this.cropRect.height !== rect.height) {
        this.cropRect = rect;
        this.updateDisplayImageSize();
        this.reportImageSize();
      }
    }).catch(() => {});
  }

  private visibleSourceWidth(): number {
    return Math.max(1, this.sourceImageWidth * this.cropRect.width);
  }

  private visibleSourceHeight(): number {
    return Math.max(1, this.sourceImageHeight * this.cropRect.height);
  }

  private uncroppedDisplayWidth(): number {
    return Math.max(1, this.displayWidth() / Math.max(0.01, this.cropRect.width));
  }

  private uncroppedDisplayHeight(): number {
    return Math.max(1, this.displayHeight() / Math.max(0.01, this.cropRect.height));
  }

  private cropOffsetX(): number {
    return -this.cropRect.x * this.uncroppedDisplayWidth();
  }

  private cropOffsetY(): number {
    return -this.cropRect.y * this.uncroppedDisplayHeight();
  }

  private imageObjectFit(): ImageFit {
    if (this.sourceImageWidth <= 0 || this.sourceImageHeight <= 0 || this.componentWidth <= 1) {
      return ImageFit.Contain;
    }
    return ImageFit.Fill;
  }

  private itemHeight(): number {
    return this.displayHeight();
  }

  // 连续阅读时让 SR/HDR 角标贴在图片左下角：图片横向居中并可能带共享平移，超出屏幕时贴住左边缘。
  private badgeAnchorX(): number {
    return Math.max(8, (this.componentWidth - this.displayWidth()) / 2 + this.zoom.offsetX + 8);
  }

  private badgeAnchorY(): number {
    return this.displayHeight() - 24;
  }

  private updateDisplayImageSize(): void {
    if (this.componentWidth <= 0) {
      return;
    }
    const sourceWidth = this.sourceImageWidth > 0 ? this.visibleSourceWidth() : this.componentWidth;
    const sourceHeight = this.sourceImageHeight > 0 ? this.visibleSourceHeight() : this.componentWidth * 1.35;
    const normalized = normalizePageScalingOption(this.fitMode);
    let width = this.componentWidth;
    if (normalized === 'Actual size') {
      width = this.sourceImageWidth > 0 ? this.getUIContext().px2vp(sourceWidth) : sourceWidth;
    } else if (normalized === 'Fixed scale') {
      width = this.componentWidth;
    }
    this.displayImageWidth = Math.max(1, width);
    this.displayImageHeight = this.componentWidth > 1 ?
      Math.max(1, this.displayImageWidth * sourceHeight / sourceWidth) : 120;
    this.reportHorizontalBounds();
  }

  private onItemWidthChange(width: number): void {
    if (width <= 0 || Number.isNaN(width) || Math.abs(width - this.componentWidth) <= 0.01) {
      return;
    }
    this.componentWidth = width;
    this.updateDisplayImageSize();
  }

  private isFailed(): boolean {
    const url = this.imageUrl();
    return this.statusText.indexOf('failed') >= 0 || this.statusText.indexOf('Failed') >= 0 ||
      (url.length > 0 && this.failedImageUrl === url);
  }

  private isImageLoading(): boolean {
    const url = this.imageUrl();
    return url.length > 0 && this.completedImageUrl !== url && this.failedImageUrl !== url;
  }

  private shouldSyncLoadImage(): boolean {
    if (this.animationPlayback.frameCount !== 1) {
      return false;
    }
    const url = this.imageUrl();
    return url.indexOf('file://') === 0 || isReaderImageComplete(url);
  }

  private reportImageSize(): void {
    if (!this.isActive || this.sourceImageWidth <= 0 || this.sourceImageHeight <= 0) {
      return;
    }
    this.onImageSizeChange(this.visibleSourceWidth(), this.visibleSourceHeight());
  }

  private shouldHandleImagePan(event: BaseGestureEvent): boolean {
    const panEvent = event as PanGestureEvent;
    return this.zoom.shouldHandleContinuousImagePan(
      panEvent.offsetX,
      panEvent.offsetY,
      this.horizontalMaxOffsetX()
    );
  }

  private horizontalMaxOffsetX(): number {
    return Math.max(0, (this.displayWidth() - this.componentWidth) / 2);
  }

  private reportHorizontalBounds(): void {
    if (this.isActive) {
      this.zoom.setNaturalWidth(this.displayImageWidth, this.componentWidth);
    }
  }

  private tapCenterX(event: GestureEvent): number {
    if (event.fingerList.length > 0) {
      return event.fingerList[0].localX;
    }
    return this.componentWidth / 2;
  }

  private tapCenterY(event: GestureEvent): number {
    if (event.fingerList.length > 0) {
      return event.fingerList[0].localY;
    }
    return this.itemHeight() / 2;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.imageUrl().length > 0) {
        Stack({ alignContent: Alignment.TopStart }) {
          if (this.displayPixelMap() !== undefined ||
            this.animationPlayback.shouldMountImage(this.imageInViewport)) {
            Image(this.displayImageSource())
              .id(this.imageNodeId())
              .width(this.uncroppedDisplayWidth())
              .height(this.uncroppedDisplayHeight())
              .objectFit(this.imageObjectFit())
              .colorFilter(readerImageColorFilter(this.imageAdjustmentSettings))
              .interpolation(this.isActive ? ImageInterpolation.High : ImageInterpolation.Low)
              .dynamicRangeMode(this.hdrPixelMap === undefined ? DynamicRangeMode.STANDARD : DynamicRangeMode.HIGH)
              .hdrBrightness(this.hdrPixelMap === undefined ? 0 : 1)
              .syncLoad(this.shouldSyncLoadImage())
              .draggable(false)
              .backgroundColor(this.readerBackgroundColorValue)
              .opacity(this.failedImageUrl === this.imageUrl() ? 0 : 1)
              .position({ x: this.cropOffsetX(), y: this.cropOffsetY() })
              .onComplete((event?: ReaderImageCompleteEvent) => this.onImageComplete(event))
              .onError(() => this.onImageError())
          }
          if (this.translation !== null && this.displayImageWidth > 1 && this.displayImageHeight > 1) {
            ReaderTranslationOverlay({
              translation: this.translation,
              displayWidth: this.uncroppedDisplayWidth(),
              displayHeight: this.uncroppedDisplayHeight()
            })
              .position({ x: this.cropOffsetX(), y: this.cropOffsetY() })
          }
        }
        .width(this.displayWidth())
        .height(this.displayHeight())
        .clip(true)
        .translate({ x: this.zoom.offsetX, y: 0 })
        if (this.hdrPixelMap !== undefined) {
          Text(this.hdrFromSuperResolution ? 'SR+HDR' : 'HDR')
            .fontSize('9vp')
            .fontColor('#FFD700')
            .fontWeight(FontWeight.Bold)
            .backgroundColor('#80000000')
            .borderRadius(4)
            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
            .position({ x: this.badgeAnchorX(), y: this.badgeAnchorY() })
            .hitTestBehavior(HitTestMode.None)
        } else if (this.superResolutionPixelMap !== undefined) {
          Text('SR')
            .fontSize('9vp')
            .fontColor(Color.White)
            .fontWeight(FontWeight.Bold)
            .backgroundColor('#80000000')
            .borderRadius(4)
            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
            .position({ x: this.badgeAnchorX(), y: this.badgeAnchorY() })
            .hitTestBehavior(HitTestMode.None)
        }
      }
      if (this.isFailed()) {
        ReaderStatusView({
          failed: true,
          compact: true,
          statusText: this.statusText,
          onRetry: () => {
            this.retryImage();
          }
        })
      } else if (this.imageUrl().length === 0 || this.isImageLoading()) {
        ReaderStatusView({ failed: false, compact: true, progress: this.downloadProgress })
      }
    }
    .width('100%')
    .height(this.itemHeight())
    .backgroundColor(this.readerBackgroundColorValue)
    .clip(true)
    .onVisibleAreaChange([0.0], (visible: boolean, ratio: number) => {
      // Continuous reading can show several pages; isActive is only its anchor.
      this.imageInViewport = visible && ratio > 0;
    })
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      const width = Number.parseFloat(newValue.width.toString());
      this.onItemWidthChange(width);
    })
    .gesture(
      GestureGroup(GestureMode.Exclusive,
        TapGesture({ count: 1 })
          .onAction((event: GestureEvent) => {
            if (this.isFailed()) {
              this.retryImage();
              return;
            }
            this.onTap(this.tapCenterX(event), this.tapCenterY(event), this.componentWidth, this.itemHeight());
          }),
        GestureGroup(GestureMode.Parallel,
          LongPressGesture({ repeat: false })
            .onAction(() => {
              if (!this.isFailed()) {
                this.onImageLongPress();
              }
            }),
          PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 3 })
            .onActionStart(() => {
              this.zoom.startDrag(this.horizontalMaxOffsetX());
            })
            .onActionUpdate((event: GestureEvent) => {
              this.zoom.drag(event.offsetX, this.horizontalMaxOffsetX());
            })
            .onActionEnd((event: GestureEvent) => {
              const velocity = event.velocityX;
              this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
                this.zoom.settle(velocity, this.horizontalMaxOffsetX());
              });
            })
            .onActionCancel(() => {
              this.zoom.settle(0, this.horizontalMaxOffsetX());
            })
        )
      )
    )
    .onGestureJudgeBegin((gestureInfo: GestureInfo, event: BaseGestureEvent) => {
      if (gestureInfo.type === GestureControl.GestureType.PAN_GESTURE && !this.shouldHandleImagePan(event)) {
        return GestureJudgeResult.REJECT;
      }
      return GestureJudgeResult.CONTINUE;
    })
  }
}

function readerDownloadProgressPercent(progress: ImageDownloadProgress): number {
  if (progress.totalBytes <= 0) {
    return -1;
  }
  return Math.max(0, Math.min(100, Math.floor(progress.receivedBytes * 100 / progress.totalBytes)));
}
