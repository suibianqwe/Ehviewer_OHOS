import { image } from '@kit.ImageKit';
import { GalleryCategory, GalleryInfo, GallerySite } from '../model/GalleryModels';
import { DecodedGalleryThumbnail, GalleryThumbnailLease } from '../services/GalleryThumbnailDecodeCache';
import { ehHistoryStore } from '../services/EhHistoryStore';
import { GALLERY_STATUS_REVISION_KEY, galleryStatusStore } from '../services/GalleryStatusStore';
import { galleryRatingColor } from '../services/GalleryRatingSupport';
import { remoteStorageDownloadDeletionService } from '../services/RemoteStorageDownloadDeletionService';
import { REMOTE_STORAGE_REVISION_KEY, remoteStorageProfileStore } from '../services/RemoteStorageProfiles';
import { cloudGalleryPageService } from '../services/CloudGalleryPageService';
import { ehTagTranslationStore } from '../services/EhTagTranslationStore';
import {
  acquireThumbnailImage,
  categoryColor,
  categoryDisplayName,
  createEmptyGallery,
  galleryDetailCardBaseHeight,
  galleryDetailCardHeight,
  galleryDetailCardThumbWidth,
  gallerySimpleLanguage,
  galleryDisplayTitle,
  galleryListMode,
  currentGallerySite,
  GALLERY_TITLE_REVISION_KEY,
  HISTORY_READ_REVISION_KEY,
  LANGUAGE_REVISION_KEY,
  readerLocalImageSource,
  showGalleryLanguage,
  showGalleryPages,
  showGalleryRating,
  shouldShowTagTranslations,
  uiText,
  getAbilityContext
} from '../shared/EhShared';
import {
  themeDividerColor,
  themeDownloadStateActiveColor,
  themeFavoriteText,
  themeOnPrimaryText,
  themePlaceholderColor,
  themePrimaryText,
  themeSecondaryText,
  themeSelectedBackground,
  themeSelectedIndicatorColor,
  themeSurface,
  themeSurfaceVariant,
  themeTertiaryText
} from '../shared/EhTheme';
import {
  uiCardRadius,
  uiControlRadius,
  uiListItemBackground,
  uiListItemBorderColor,
  uiListItemSelectedBackground
} from '../shared/EhUiStyle';
import { TranslationText } from './TranslationComponents';

const GALLERY_THUMB_ASPECT_RATIO_CACHE: Map<string, number> = new Map<string, number>();

interface GalleryImageCompleteEvent {
  width: number;
  height: number;
  componentWidth: number;
  componentHeight: number;
  loadingStatus: number;
}

export function normalizedThumbnailAspectRatio(width: number, height: number): number {
  if (width <= 0 || height <= 0) {
    return 0.75;
  }
  const ratio = width / height;
  if (Number.isNaN(ratio) || ratio <= 0) {
    return 0.75;
  }
  return Math.max(0.3, Math.min(2.5, ratio));
}

function thumbnailHost(url: string): string {
  const scheme = url.indexOf('://');
  const start = scheme >= 0 ? scheme + 3 : 0;
  let end = url.indexOf('/', start);
  if (end < 0) {
    end = url.length;
  }
  const authority = url.substring(start, end).toLowerCase();
  const port = authority.indexOf(':');
  return port >= 0 ? authority.substring(0, port) : authority;
}

function thumbnailRequiresExHentai(url: string): boolean {
  const host = thumbnailHost(url);
  return host === 'exhentai.org' || host.endsWith('.exhentai.org');
}

let galleryListScrolling: boolean = false;
let galleryScrollSettleTimer: number = -1;

// 列表滚动期间冻结卡片比例修正，避免图片加载完成后在滚动中改高度引起网格抖动。
export function markGalleryListScrolling(): void {
  galleryListScrolling = true;
  if (galleryScrollSettleTimer >= 0) {
    clearTimeout(galleryScrollSettleTimer);
  }
  galleryScrollSettleTimer = setTimeout(() => {
    galleryScrollSettleTimer = -1;
    galleryListScrolling = false;
  }, 180) as number;
}

export function rememberGalleryThumbAspectRatio(url: string, aspectRatio: number): void {
  if (url.length > 0 && aspectRatio > 0) {
    GALLERY_THUMB_ASPECT_RATIO_CACHE.set(url, aspectRatio);
  }
}

export function galleryThumbnailAspectRatio(gallery: GalleryInfo): number {
  if (gallery.thumbWidth > 0 && gallery.thumbHeight > 0) {
    return normalizedThumbnailAspectRatio(gallery.thumbWidth, gallery.thumbHeight);
  }
  const thumbnailUrl = gallery.thumb === undefined ? '' : gallery.thumb;
  const cachedRatio = GALLERY_THUMB_ASPECT_RATIO_CACHE.get(thumbnailUrl);
  if (cachedRatio !== undefined) {
    return cachedRatio;
  }
  return 0.75;
}

@Component
@Reusable
export struct GalleryListRow {
  @Prop gallery: GalleryInfo = createEmptyGallery();
  @Prop selected: boolean = false;
  @Prop translateTitle: boolean = false;
  @Prop translationPriority: number = 2;
  @Prop dragSortEnabled: boolean = false;
  onLongPress: (gallery: GalleryInfo) => void = (_gallery: GalleryInfo) => {
  };
  @StorageProp(HISTORY_READ_REVISION_KEY) historyReadRevision: number = 0;
  @StorageProp(GALLERY_TITLE_REVISION_KEY) galleryTitleRevision: number = 0;
  @StorageProp(LANGUAGE_REVISION_KEY) languageRevision: number = 0;

  private cardHeight(): number {
    return galleryDetailCardHeight();
  }

  private detailAreaHeight(): number {
    return galleryDetailCardBaseHeight();
  }

  private cardGap(): number {
    return this.isLooseLayout() ? 8 : 6;
  }

  private metaGap(): number {
    return this.isLooseLayout() ? 4 : 2;
  }

  private titleMaxLines(): number {
    return this.isSmallThumb() ? 2 : 3;
  }

  private titleLineHeight(): number {
    if (this.isSmallThumb()) {
      return 18;
    }
    return this.isLooseLayout() ? 21 : 19;
  }

  private titleHeight(): number {
    return this.titleLineHeight() * this.titleMaxLines();
  }

  private isSmallThumb(): boolean {
    return galleryDetailCardThumbWidth() <= 70 || this.detailAreaHeight() <= 100;
  }

  private isLooseLayout(): boolean {
    return galleryDetailCardThumbWidth() >= 104;
  }

  private cardThumbWidth(): number {
    return galleryDetailCardThumbWidth();
  }

  private titleFontSize(): number {
    if (this.isSmallThumb()) {
      return 14;
    }
    return this.isLooseLayout() ? 17 : 15;
  }

  private uploaderFontSize(): number {
    if (this.isSmallThumb()) {
      return 11;
    }
    return this.isLooseLayout() ? 14 : 12;
  }

  private metaFontSize(): number {
    if (this.isSmallThumb()) {
      return 11;
    }
    return this.isLooseLayout() ? 14 : 13;
  }

  private metaLineHeight(): number {
    if (this.isSmallThumb()) {
      return 14;
    }
    return this.isLooseLayout() ? 20 : 16;
  }

  private ratingHeight(): number {
    if (this.isSmallThumb()) {
      return 14;
    }
    return this.isLooseLayout() ? 18 : 16;
  }

  private ratingWidth(): number {
    if (this.isSmallThumb()) {
      return 76;
    }
    return this.isLooseLayout() ? 96 : 86;
  }

  private categoryFontSize(): number {
    if (this.isSmallThumb()) {
      return 12;
    }
    return this.isLooseLayout() ? 14 : 13;
  }

  private categoryHeight(): number {
    if (this.isSmallThumb()) {
      return 21;
    }
    return this.isLooseLayout() ? 25 : 23;
  }

  private tagFontSize(): number {
    return this.isLooseLayout() ? 14 : 12;
  }

  private tagRowHeight(): number {
    return this.isLooseLayout() ? 25 : 21;
  }

  private isExtendedMode(): boolean {
    return galleryListMode() === 'Extended';
  }

  private previewTags(): string[] {
    const tags: string[] = [];
    if (this.gallery.simpleTags !== undefined) {
      for (let i = 0; i < this.gallery.simpleTags.length && tags.length < 8; i++) {
        this.appendPreviewTag(tags, this.gallery.simpleTags[i]);
      }
    }
    if (this.gallery.tagList !== undefined) {
      for (let i = 0; i < this.gallery.tagList.length && tags.length < 8; i++) {
        this.appendPreviewTag(tags, this.gallery.tagList[i]);
      }
    }
    if (this.gallery.detailTags !== undefined) {
      for (let i = 0; i < this.gallery.detailTags.length && tags.length < 8; i++) {
        const group = this.gallery.detailTags[i];
        for (let j = 0; j < group.tags.length && tags.length < 8; j++) {
          const value = group.namespace.length > 0 ? group.namespace + ':' + group.tags[j] : group.tags[j];
          this.appendPreviewTag(tags, value);
        }
      }
    }
    return tags;
  }

  private appendPreviewTag(tags: string[], value: string): void {
    const normalized = value.trim().toLowerCase();
    if (normalized.length === 0 || normalized.indexOf('language:') === 0) {
      return;
    }
    for (let i = 0; i < tags.length; i++) {
      if (tags[i].trim().toLowerCase() === normalized) {
        return;
      }
    }
    tags.push(value.trim());
  }

  private readPageText(): string {
    if (this.historyReadRevision < 0) {
      return '';
    }
    if (this.gallery.pages <= 0) {
      return '';
    }
    const readIndex = ehHistoryStore.getReadPage(this.gallery.gid);
    const readPages = readIndex >= 0 ? Math.min(this.gallery.pages, readIndex + 1) : 0;
    return readPages.toString() + '/' + this.gallery.pages.toString() + ' P';
  }

  private showReadPageText(): boolean {
    return showGalleryPages() && this.gallery.pages > 0;
  }

  private languageText(): string {
    const language = gallerySimpleLanguage(this.gallery);
    return language.length > 0 ? language : '-';
  }

  private tagColor(index: number): string {
    const colors: string[] = ['#D8EEF7', '#E6E0F4', '#DDEFD9', '#F7E3C7', '#F6DDE7', '#DDE7F5'];
    return colors[index % colors.length];
  }

  private tagTextColor(index: number): string {
    const colors: string[] = ['#205E78', '#594596', '#2F6841', '#8A5A1F', '#8A3858', '#3A567D'];
    return colors[index % colors.length];
  }

  private tagDisplayText(tag: string): string {
    const colon = tag.indexOf(':');
    const namespace = colon > 0 ? tag.substring(0, colon).trim() : '';
    const value = colon >= 0 && colon < tag.length - 1 ? tag.substring(colon + 1).trim() : tag.trim();
    if (shouldShowTagTranslations()) {
      const translated = ehTagTranslationStore.translate(namespace, value);
      if (translated.length > 0) {
        return translated;
      }
    }
    return value;
  }

  @Builder
  private detailMetadata() {
    Row() {
      Column({ space: this.metaGap() }) {
        Text(this.gallery.uploader === undefined || this.gallery.uploader.length === 0 ?
          uiText('unknown uploader') : this.gallery.uploader)
          .fontSize(this.uploaderFontSize())
          .fontColor(themeSecondaryText())
          .lineHeight(this.metaLineHeight())
          .height(this.metaLineHeight())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row() {
          Text(this.languageText())
            .fontSize(this.metaFontSize())
            .fontColor(themeSecondaryText())
            .fontWeight(FontWeight.Medium)
            .lineHeight(this.metaLineHeight())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.showReadPageText()) {
            Text(this.readPageText())
              .fontSize(this.metaFontSize())
              .fontColor(themeSecondaryText())
              .fontWeight(FontWeight.Medium)
              .lineHeight(this.metaLineHeight())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ left: 8 })
          }
        }
        .width('100%')
        .height(this.metaLineHeight())

        Text(this.gallery.posted === undefined ? '' : this.gallery.posted)
          .fontSize(this.metaFontSize())
          .fontColor(themeTertiaryText())
          .lineHeight(this.metaLineHeight())
          .height(this.metaLineHeight())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Column({ space: this.isLooseLayout() ? 6 : 4 }) {
        // Leaf badge components are stateful or exported; keep them as components.
        // eslint-disable-next-line @performance/hp-arkui-replace-nested-reusable-component-by-builder
        GalleryRatingStars({
          rating: this.gallery.rating,
          galleryGid: this.gallery.gid,
          rated: this.gallery.rated,
          widthValue: this.ratingWidth(),
          heightValue: this.ratingHeight()
        })
        // eslint-disable-next-line @performance/hp-arkui-replace-nested-reusable-component-by-builder
        CategoryBadge({
          category: this.gallery.category,
          fontSizeValue: this.categoryFontSize(),
          heightValue: this.categoryHeight(),
          horizontalPadding: this.isLooseLayout() ? 10 : 8
        })
      }
      .alignItems(HorizontalAlign.End)
      .margin({ left: this.isLooseLayout() ? 10 : 8 })
    }
    .width('100%')
    .alignItems(VerticalAlign.Bottom)
  }

  @Builder
  private detailArea() {
    Row() {
      Stack({ alignContent: Alignment.BottomStart }) {
        // GalleryThumb owns the async URL fallback state and cannot be a @Builder.
        // eslint-disable-next-line @performance/hp-arkui-replace-nested-reusable-component-by-builder
        GalleryThumb({
          url: this.gallery.thumb === undefined ? '' : this.gallery.thumb,
          galleryGid: this.gallery.gid,
          widthValue: this.cardThumbWidth(),
          heightValue: this.detailAreaHeight(),
          imageDraggable: !this.dragSortEnabled,
          radiusValue: 6
        })
          .height('100%')
        // eslint-disable-next-line @performance/hp-arkui-replace-nested-reusable-component-by-builder
        GalleryStatusBadges({ gallery: this.gallery })
          .margin({ left: 4, bottom: 4 })
      }
      .width(this.cardThumbWidth())
      .height('100%')

      Column() {
        Column() {
          // TranslationText is a shared component with its own async translation state.
          // eslint-disable-next-line @performance/hp-arkui-replace-nested-reusable-component-by-builder
          TranslationText({
            sourceText: galleryDisplayTitle(this.gallery),
            translationEnabled: this.translateTitle,
            translationPriority: this.translationPriority,
            fontSizeValue: this.titleFontSize(),
            fontWeightValue: FontWeight.Medium,
            fontColorValue: themePrimaryText(),
            lineHeightValue: this.titleLineHeight(),
            maxLinesValue: this.titleMaxLines()
          })
        }
        .width('100%')
        .height(this.titleHeight())
        .clip(true)
        .justifyContent(FlexAlign.Start)
        .alignItems(HorizontalAlign.Start)

        Blank()
        this.detailMetadata()
      }
      .height('100%')
      .layoutWeight(1)
      .padding({
        left: this.isLooseLayout() ? 12 : (this.isSmallThumb() ? 8 : 10),
        right: this.isLooseLayout() ? 10 : (this.isSmallThumb() ? 6 : 8),
        top: this.isLooseLayout() ? 8 : (this.isSmallThumb() ? 5 : this.cardGap()),
        bottom: this.isLooseLayout() ? 8 : (this.isSmallThumb() ? 5 : this.cardGap())
      })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height(this.detailAreaHeight())
  }

  @Builder
  private extendedTagArea() {
    Scroll() {
      Row({ space: this.isLooseLayout() ? 6 : 4 }) {
        ForEach(this.previewTags(), (tag: string, index: number) => {
          // GalleryTagChip is exported and reused outside the card list as well.
          // eslint-disable-next-line @performance/hp-arkui-replace-nested-reusable-component-by-builder
          GalleryTagChip({
            text: this.tagDisplayText(tag),
            backgroundColorValue: this.tagColor(index),
            color: this.tagTextColor(index),
            fontSizeValue: this.tagFontSize(),
            heightValue: this.tagRowHeight(),
            horizontalPadding: this.isLooseLayout() ? 9 : 7
          })
            .flexShrink(0)
        }, (tag: string, index: number) => tag + ':' + index.toString())
      }
      .padding({
        left: this.isLooseLayout() ? 10 : 6,
        right: this.isLooseLayout() ? 10 : 6
      })
    }
    .width('100%')
    .layoutWeight(1)
    .clip(true)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .padding({
      top: this.isLooseLayout() ? 6 : 4,
      bottom: this.isLooseLayout() ? 6 : 4
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        this.detailArea()
        if (this.isExtendedMode()) {
          this.extendedTagArea()
        }
      }
      .width('100%')
      .height('100%')

      if (this.selected) {
        SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
          .fontSize(24)
          .fontColor([themeSelectedIndicatorColor()])
          .margin({ top: 6, left: 6 })
      }
    }
    .width('100%')
    .height(this.cardHeight())
    .backgroundColor(this.selected ? uiListItemSelectedBackground(themeSelectedBackground()) :
      uiListItemBackground(themeSurface()))
    .border({ width: 1, color: uiListItemBorderColor(themeDividerColor()) })
    .borderRadius(uiCardRadius(16))
    .clip(true)
    .gesture(
      LongPressGesture({ repeat: false })
        .tag('gallery-selection')
        .onAction(() => {
          this.onLongPress(this.gallery);
        })
    )
    .onGestureJudgeBegin((info: GestureInfo) => {
      if (this.dragSortEnabled && info.tag === 'gallery-selection') {
        return GestureJudgeResult.REJECT;
      }
      return GestureJudgeResult.CONTINUE;
    })
  }
}

@Component
export struct GalleryTagChip {
  @Prop text: string = '';
  @Prop backgroundColorValue: string = '#D8EEF7';
  @Prop color: string = '#205E78';
  @Prop fontSizeValue: number = 12;
  @Prop heightValue: number = 21;
  @Prop horizontalPadding: number = 7;

  build() {
    Text(this.text)
      .fontSize(this.fontSizeValue)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.color)
      .height(this.heightValue)
      .padding({ left: this.horizontalPadding, right: this.horizontalPadding })
      .backgroundColor(this.backgroundColorValue)
      .borderRadius(uiControlRadius(3))
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }
}

@Component
export struct GalleryThumb {
  @Prop @Watch('onUrlChange') url: string = '';
  @Prop @Watch('onUrlChange') galleryGid: number = 0;
  @Prop imageDraggable: boolean = true;
  widthValue: number = 86;
  heightValue: number = 118;
  radiusValue: number = 4;
  onImageAspectRatio: (aspectRatio: number) => void = (_aspectRatio: number) => {};

  @State thumbnailSource: string | image.PixelMap = '';
  @State loadFailed: boolean = false;
  private cachedUrl: string = '';
  private cachedGid: number = 0;
  private imageRetryCount: number = 0;
  private thumbnailLease: GalleryThumbnailLease | null = null;
  private thumbnailRequest: number = 0;
  private retryTimer: number = -1;
  private mounted: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
    this.cacheThumb();
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.releaseThumbnail();
  }

  onUrlChange(): void {
    if (this.mounted) {
      this.cacheThumb();
    }
  }

  private releaseThumbnail(): void {
    this.thumbnailRequest++;
    if (this.retryTimer !== -1) {
      clearTimeout(this.retryTimer);
      this.retryTimer = -1;
    }
    this.thumbnailSource = '';
    if (this.thumbnailLease !== null) {
      this.thumbnailLease.release();
      this.thumbnailLease = null;
    }
  }

  private cacheThumb(): void {
    const gid = this.galleryGid > 0 ? this.galleryGid : 0;
    if (this.cachedUrl === this.url && this.cachedGid === gid && this.thumbnailLease !== null) {
      return;
    }
    const urlChanged = this.cachedUrl !== this.url || this.cachedGid !== gid;
    this.releaseThumbnail();
    this.cachedUrl = this.url;
    this.cachedGid = gid;
    if (urlChanged) {
      this.imageRetryCount = 0;
    }
    const url = this.url;
    this.loadFailed = url.length === 0 && gid <= 0;
    if (this.loadFailed) {
      return;
    }
    const request = this.thumbnailRequest;
    const lease = acquireThumbnailImage(url, gid);
    this.thumbnailLease = lease;
    if (lease.ready !== null) {
      // A warmed cover can appear immediately, without a file decode or the old
      // global 48 ms per-thumbnail delivery queue.
      this.applyThumbnail(lease.ready, url, request);
      return;
    }
    lease.pending.then((result: DecodedGalleryThumbnail | null) => {
      this.applyThumbnail(result, url, request);
    });
  }

  private applyThumbnail(result: DecodedGalleryThumbnail | null, url: string, request: number): void {
    if (!this.mounted || request !== this.thumbnailRequest || url !== this.url) {
      return;
    }
    this.loadFailed = result === null;
    if (result !== null) {
      this.thumbnailSource = result.pixelMap === undefined ? readerLocalImageSource(result.path) : result.pixelMap;
      // Metadata updates are deferred even on memory-cache hits, never from build.
      this.reportThumbnailAspectRatio(result.width, result.height, url, request);
    }
  }

  private reportThumbnailAspectRatio(width: number, height: number, url: string, request: number): void {
    if (width <= 0 || height <= 0) {
      return;
    }
    const aspectRatio = normalizedThumbnailAspectRatio(width, height);
    rememberGalleryThumbAspectRatio(url, aspectRatio);
    setTimeout(() => {
      if (this.mounted && request === this.thumbnailRequest && url === this.url) {
        this.onImageAspectRatio(aspectRatio);
      }
    }, 0);
  }

  private onThumbnailError(): void {
    const request = this.thumbnailRequest;
    if (this.retryTimer !== -1) {
      return;
    }
    this.retryTimer = setTimeout(() => {
      this.retryTimer = -1;
      if (!this.mounted || request !== this.thumbnailRequest) {
        return;
      }
      if (this.thumbnailLease !== null) {
        this.thumbnailLease.invalidate();
      }
      if (this.imageRetryCount < 2 && (this.url.length > 0 || this.galleryGid > 0)) {
        this.imageRetryCount++;
        this.releaseThumbnail();
        this.cacheThumb();
      } else {
        this.loadFailed = true;
      }
    }, 120) as number;
  }

  private hasSiteMismatch(): boolean {
    return thumbnailRequiresExHentai(this.url) && currentGallerySite() !== GallerySite.Ex;
  }

  private showSiteMismatchHint(): void {
    try {
      this.getUIContext().getPromptAction().showToast({
        message: uiText('This cover belongs to ExHentai. Switch the gallery site to ExHentai and retry.')
      });
    } catch (error) {
    }
  }

  private handleLoadErrorTap(): void {
    if (this.hasSiteMismatch()) {
      this.showSiteMismatchHint();
      return;
    }
    if (this.url.length > 0 || this.galleryGid > 0) {
      this.imageRetryCount = 0;
      if (this.thumbnailLease !== null) {
        this.thumbnailLease.invalidate();
      }
      this.releaseThumbnail();
      this.cacheThumb();
    }
  }

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(themeSurfaceVariant())
        .borderRadius(uiControlRadius(this.radiusValue))

      if (this.loadFailed) {
        Column({ space: 3 }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(22)
            .fontColor([themePlaceholderColor()])
          Text(uiText(this.hasSiteMismatch() ? 'Switch site' : 'Retry'))
            .fontSize(9)
            .fontColor(themePlaceholderColor())
            .textAlign(TextAlign.Center)
            .maxLines(2)
            .width('100%')
        }
        .width('100%')
        .padding({ left: 3, right: 3 })
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.handleLoadErrorTap();
        })
      } else if (this.thumbnailSource !== '') {
        Image(this.thumbnailSource)
          .draggable(this.imageDraggable)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          // Static covers already hold decoded pixels; format/animation fallbacks
          // must also avoid synchronous decoding in the scrolling layout pass.
          .syncLoad(false)
          .borderRadius(uiControlRadius(this.radiusValue))
          .onComplete((event?: GalleryImageCompleteEvent) => {
            if (event !== undefined && event.loadingStatus === 0) {
              this.reportThumbnailAspectRatio(event.width, event.height, this.url, this.thumbnailRequest);
            }
          })
          .onError(() => this.onThumbnailError())
      } else {
        LoadingProgress()
          .width(32)
          .height(32)
          .color(themePlaceholderColor())
      }
    }
    .width(this.widthValue > 0 ? this.widthValue : '100%')
    .height(this.heightValue > 0 ? this.heightValue : '100%')
  }
}

@Component
@Reusable
export struct GalleryThumbCard {
  @Prop @Watch('onGalleryChange') gallery: GalleryInfo = createEmptyGallery();
  @Prop selected: boolean = false;
  @Prop translateTitle: boolean = false;
  @Prop translationPriority: number = 2;
  @Prop dragSortEnabled: boolean = false;
  onLongPress: (gallery: GalleryInfo) => void = (_gallery: GalleryInfo) => {
  };
  @StorageProp(HISTORY_READ_REVISION_KEY) historyReadRevision: number = 0;
  @StorageProp(GALLERY_TITLE_REVISION_KEY) galleryTitleRevision: number = 0;
  @State resolvedThumbnailAspectRatio: number = 0.75;

  aboutToAppear(): void {
    this.syncThumbnailAspectRatio();
  }

  onGalleryChange(): void {
    this.syncThumbnailAspectRatio();
  }

  private syncThumbnailAspectRatio(): void {
    this.resolvedThumbnailAspectRatio = galleryThumbnailAspectRatio(this.gallery);
  }

  private updateThumbnailAspectRatio(aspectRatio: number): void {
    rememberGalleryThumbAspectRatio(this.gallery.thumb === undefined ? '' : this.gallery.thumb, aspectRatio);
    if (galleryListScrolling) {
      return;
    }
    if (this.gallery.thumbWidth > 0 && this.gallery.thumbHeight > 0) {
      return;
    }
    if (Math.abs(this.resolvedThumbnailAspectRatio - aspectRatio) < 0.001) {
      return;
    }
    this.resolvedThumbnailAspectRatio = aspectRatio;
  }

  private readPageText(): string {
    if (this.historyReadRevision < 0) {
      return '';
    }
    if (this.gallery.pages <= 0) {
      return '';
    }
    const readIndex = ehHistoryStore.getReadPage(this.gallery.gid);
    const readPages = readIndex >= 0 ? Math.min(this.gallery.pages, readIndex + 1) : 0;
    return readPages.toString() + '/' + this.gallery.pages.toString() + ' P';
  }

  private showReadPageText(): boolean {
    return showGalleryPages() && this.gallery.pages > 0;
  }

  private languageText(): string {
    const language = gallerySimpleLanguage(this.gallery);
    return language.length > 0 ? language : '-';
  }

  @Builder
  private thumbnailRightMetadata() {
    Column({ space: 6 }) {
      if (showGalleryLanguage() && showGalleryRating() && this.showReadPageText()) {
        Text(this.languageText())
          .fontSize(14)
          .lineHeight(18)
          .fontColor(themeTertiaryText())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.showReadPageText()) {
        Row({ space: 6 }) {
          if (showGalleryLanguage() && !showGalleryRating()) {
            Text(this.languageText())
              .fontSize(14)
              .lineHeight(18)
              .fontColor(themeTertiaryText())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          Text(this.readPageText())
            .fontSize(14)
            .lineHeight(18)
            .fontWeight(FontWeight.Medium)
            .fontColor(themeTertiaryText())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      } else if (showGalleryLanguage()) {
        Text(this.languageText())
          .fontSize(14)
          .lineHeight(18)
          .fontColor(themeTertiaryText())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .alignItems(HorizontalAlign.End)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        Stack({ alignContent: Alignment.BottomStart }) {
          // eslint-disable-next-line @performance/hp-arkui-replace-nested-reusable-component-by-builder
          GalleryThumb({
            url: this.gallery.thumb === undefined ? '' : this.gallery.thumb,
            galleryGid: this.gallery.gid,
            widthValue: 0,
            heightValue: 0,
            imageDraggable: !this.dragSortEnabled,
            onImageAspectRatio: (aspectRatio: number) => {
              this.updateThumbnailAspectRatio(aspectRatio);
            }
          })
            .width('100%')
            .height('100%')
          // eslint-disable-next-line @performance/hp-arkui-replace-nested-reusable-component-by-builder
          GalleryStatusBadges({ gallery: this.gallery })
            .margin({ left: 4, bottom: 4 })
        }
        .width('100%')
        .aspectRatio(this.resolvedThumbnailAspectRatio)

        Column() {
          Column() {
            // eslint-disable-next-line @performance/hp-arkui-replace-nested-reusable-component-by-builder
            TranslationText({
              sourceText: galleryDisplayTitle(this.gallery),
              translationEnabled: this.translateTitle,
              translationPriority: this.translationPriority,
              fontSizeValue: 15,
              lineHeightValue: 19,
              fontWeightValue: FontWeight.Medium,
              fontColorValue: themePrimaryText(),
              maxLinesValue: 5
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.Start)
          .alignItems(HorizontalAlign.Start)

          Row() {
            Column({ space: 6 }) {
              if (showGalleryRating()) {
                // eslint-disable-next-line @performance/hp-arkui-replace-nested-reusable-component-by-builder
                GalleryRatingStars({ rating: this.gallery.rating, galleryGid: this.gallery.gid,
                  rated: this.gallery.rated, widthValue: 86, heightValue: 16 })
              }
              // eslint-disable-next-line @performance/hp-arkui-replace-nested-reusable-component-by-builder
              CategoryBadge({ category: this.gallery.category })
            }
            .alignItems(HorizontalAlign.Start)
            Blank()
            this.thumbnailRightMetadata()
          }
          .width('100%')
          .alignItems(VerticalAlign.Bottom)
          .margin({ top: 6 })
        }
        .padding({ left: 8, right: 8, top: 7, bottom: 8 })
        .alignItems(HorizontalAlign.Start)
      }

      if (this.selected) {
        SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
          .fontSize(24)
          .fontColor([themeSelectedIndicatorColor()])
          .margin({ top: 6, left: 6 })
      }
    }
    .backgroundColor(this.selected ? uiListItemSelectedBackground(themeSelectedBackground()) :
      uiListItemBackground(themeSurface()))
    .border({ width: 1, color: uiListItemBorderColor(themeDividerColor()) })
    .borderRadius(uiCardRadius(16))
    .clip(true)
    .gesture(
      LongPressGesture({ repeat: false })
        .tag('gallery-selection')
        .onAction(() => {
          this.onLongPress(this.gallery);
        })
    )
    .onGestureJudgeBegin((info: GestureInfo) => {
      if (this.dragSortEnabled && info.tag === 'gallery-selection') {
        return GestureJudgeResult.REJECT;
      }
      return GestureJudgeResult.CONTINUE;
    })
  }
}

@Component
struct GalleryStatusBadges {
  @Prop gallery: GalleryInfo = createEmptyGallery();
  @StorageProp(GALLERY_STATUS_REVISION_KEY) statusRevision: number = 0;
  @StorageProp(REMOTE_STORAGE_REVISION_KEY) remoteStorageRevision: number = 0;
  @StorageProp(LANGUAGE_REVISION_KEY) languageRevision: number = 0;
  @State private profilesLoaded: boolean = remoteStorageProfileStore.isLoaded();

  aboutToAppear(): void {
    if (!this.profilesLoaded) {
      const context = getAbilityContext();
      if (context !== undefined) {
        remoteStorageProfileStore.ensureLoaded(context).then(() => {
          this.profilesLoaded = true;
        }).catch(() => {});
      }
    }
  }

  private hasDownload(): boolean {
    return this.statusRevision >= 0 && galleryStatusStore.hasDownload(this.gallery.gid);
  }

  private isCloudOnly(): boolean {
    if (this.statusRevision < 0 || this.remoteStorageRevision < 0 || !this.profilesLoaded || !this.hasDownload() ||
      !cloudGalleryPageService.hasDownloadsProfile()) {
      return false;
    }
    const context = getAbilityContext();
    if (context === undefined) {
      return false;
    }
    return !remoteStorageDownloadDeletionService.hasLocalCopy(context, this.gallery.gid);
  }

  private isFavorite(): boolean {
    return this.statusRevision >= 0 && galleryStatusStore.isFavorite(this.gallery);
  }

  build() {
    Row({ space: 3 }) {
      if (this.hasDownload()) {
        Stack({ alignContent: Alignment.Center }) {
            if (this.isCloudOnly()) {
              SymbolGlyph($r('sys.symbol.cloud'))
                .fontSize(15)
                .fontColor([themeOnPrimaryText()])
            } else {
              SymbolGlyph($r('sys.symbol.arrow_down'))
                .fontSize(15)
                .fontColor([themeOnPrimaryText()])
            }
        }
        .width(22)
        .height(22)
        .backgroundColor(themeDownloadStateActiveColor())
        .borderRadius(11)
        .accessibilityText(uiText('In download list'))
      }
      if (this.isFavorite()) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.heart_fill'))
            .fontSize(14)
            .fontColor([themeOnPrimaryText()])
        }
        .width(22)
        .height(22)
        .backgroundColor(themeFavoriteText())
        .borderRadius(11)
        .accessibilityText(uiText('Favorited'))
      }
    }
    .hitTestBehavior(HitTestMode.None)
  }
}

@Component
struct GalleryRatingStars {
  @Prop rating: number = 0;
  @Prop galleryGid: number = 0;
  @Prop rated: boolean = false;
  @StorageProp(GALLERY_STATUS_REVISION_KEY) statusRevision: number = 0;
  @Prop widthValue: number = 86;
  @Prop heightValue: number = 16;

  private filledWidth(): number {
    const normalized = Number.isNaN(this.rating) ? 0 : Math.max(0, Math.min(5, this.rating));
    return this.widthValue * normalized / 5;
  }

  @Builder
  private starRow(filled: boolean) {
    Row({ space: 0 }) {
      ForEach([0, 1, 2, 3, 4], (_index: number) => {
        SymbolGlyph($r('sys.symbol.star_fill'))
          .fontSize(this.heightValue)
          .fontColor([filled ? galleryRatingColor(this.statusRevision >= 0 &&
            galleryStatusStore.isRated(this.galleryGid, this.rated)) : '#B8BEC6'])
          .width(this.widthValue / 5)
          .height(this.heightValue)
      }, (index: number) => index.toString())
    }
    .width(this.widthValue)
    .height(this.heightValue)
    .flexShrink(0)
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      this.starRow(false)
      Row() {
        this.starRow(true)
      }
      .width(this.filledWidth())
      .height(this.heightValue)
      .clip(true)
      .alignItems(VerticalAlign.Center)
    }
    .width(this.widthValue)
    .height(this.heightValue)
  }
}

@Component
export struct CategoryBadge {
  @Prop category: number = GalleryCategory.Unknown;
  @Prop fontSizeValue: number = 14;
  @Prop heightValue: number = 24;
  @Prop horizontalPadding: number = 8;

  build() {
    Text(categoryDisplayName(this.category))
      .fontSize(this.fontSizeValue)
      .fontWeight(FontWeight.Bold)
      .fontColor(Color.White)
      .height(this.heightValue)
      .padding({ left: this.horizontalPadding, right: this.horizontalPadding, top: 2, bottom: 2 })
      .backgroundColor(categoryColor(this.category))
      .borderRadius(uiControlRadius(3))
  }
}

// WaterFlow cell keeps the first-row top inset as reactive props so a resolution
// change re-applies the toolbar placeholder margin to every column that moved
// into the first row (reused FlowItems keep stale margins otherwise).
@Component
export struct GalleryWaterFlowCell {
  @Prop gallery: GalleryInfo = createEmptyGallery();
  @Prop index: number = 0;
  @Prop columnCount: number = 1;
  @Prop topSpacing: number = 0;
  @Prop translateTitle: boolean = false;
  @Prop translationPriority: number = 2;
  onLongPress: (gallery: GalleryInfo) => void = (_gallery: GalleryInfo) => {
  };
  onSelect: (gallery: GalleryInfo, event?: ClickEvent) => void =
    (_gallery: GalleryInfo, _event?: ClickEvent) => {
    };
  onAreaObserved: (gallery: GalleryInfo, area: Area) => void =
    (_gallery: GalleryInfo, _area: Area) => {
    };

  build() {
    FlowItem() {
      GalleryThumbCard({
        gallery: this.gallery,
        translateTitle: this.translateTitle,
        translationPriority: this.translationPriority,
        onLongPress: (pressed: GalleryInfo) => {
          this.onLongPress(pressed);
        }
      })
        .width('100%')
        .animation({ duration: 220, curve: Curve.EaseOut })
        .onClick((event?: ClickEvent) => {
          this.onSelect(this.gallery, event);
        })
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          this.onAreaObserved(this.gallery, newArea);
        })
    }
    .width('100%')
    .margin({ top: this.index < this.columnCount ? this.topSpacing : 0 })
    .reuseId('gallery-thumb-flow-item')
    .animation({ duration: 220, curve: Curve.EaseOut })
    .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseInOut }))
  }
}
