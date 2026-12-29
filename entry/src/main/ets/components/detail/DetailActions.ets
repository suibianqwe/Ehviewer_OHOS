import { GalleryDetail } from '../../model/GalleryModels';
import { galleryRatingColor } from '../../services/GalleryRatingSupport';
import {
  createEmptyDetail,
  uiText
} from '../../shared/EhShared';
import {
  themeFavoriteText,
  themeDetailActionColor,
  themeInactiveActionText,
  themeOnPrimaryText,
  themePrimaryColor,
  themePrimaryText,
  themeSecondaryText,
  themeShadowColor,
  themeSurface,
  themeSurfaceVariant,
  themeTransparentColor
} from '../../shared/EhTheme';
import {
  uiButtonMaterial,
  uiTransparentButtonBackgroundEffect,
  uiDialogBlurOptions,
  uiDialogBlurStyle,
  uiDialogMaterial,
  uiDialogSurfaceBackground,
  uiDialogSurfaceRadius,
  uiDialogSurfaceShadow,
  uiMaterialForegroundColor,
  uiRadius,
  uiMaterialBackground
} from '../../shared/EhUiStyle';
@Component
export struct DetailActions {
  @Prop detail: GalleryDetail = createEmptyDetail();
  @Prop isDetailLoaded: boolean = false;
  @Prop detailLoadFailed: boolean = false;
  @Prop isFavorited: boolean = false;
  onFavorite: () => void = () => {};
  onShare: () => void = () => {};
  onRate: () => void = () => {};
  onTorrent: () => void = () => {};
  onArchive: () => void = () => {};
  onHath: () => void = () => {};
  onSimilar: () => void = () => {};
  onSearchCover: () => void = () => {};

  build() {
    Column() {
      Scroll() {
        Row({ space: 8 }) {
          DetailActionItem({
            symbolIcon: this.isFavorited ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'),
            label: this.isFavorited ? uiText('Favorited') : uiText('Favorite'),
            isActive: this.detail.gid > 0,
            isFilled: this.isFavorited,
            onTap: this.onFavorite
          })
          DetailActionItem({
            symbolIcon: this.detail.rated ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'),
            label: uiText('Rate'),
            isActive: this.isDetailLoaded && this.detail.apiUid >= 0 && this.detail.apiKey.length > 0,
            isFilled: this.detail.rated,
            filledColor: galleryRatingColor(true),
            onTap: this.onRate
          })
          DetailActionItem({
            symbolIcon: $r('sys.symbol.share'),
            label: uiText('Share'),
            isActive: this.detail.gid > 0,
            onTap: this.onShare
          })
          DetailActionItem({
            symbolIcon: $r('sys.symbol.save'),
            label: this.isDetailLoaded && this.detail.torrentCount > 0 ?
              uiText('Torrent') + ' (' + this.detail.torrentCount.toString() + ')' : uiText('Torrent'),
            isActive: this.isDetailLoaded && this.detail.torrentCount > 0 && this.detail.torrentUrl.length > 0,
            onTap: this.onTorrent
          })
          DetailActionItem({
            symbolIcon: $r('sys.symbol.archivebox'),
            label: uiText('Save Archive'),
            isActive: this.isDetailLoaded && this.detail.archiveUrl.length > 0,
            onTap: this.onArchive
          })
          DetailActionItem({
            symbolIcon: $r('sys.symbol.arrow_down_circle'),
            label: uiText('H@H'),
            isActive: this.isDetailLoaded && this.detail.archiveUrl.length > 0,
            onTap: this.onHath
          })
          DetailActionItem({
            symbolIcon: $r('sys.symbol.play_arrow_triangle_2_circlepath'),
            label: uiText('Similar'),
            isActive: this.isDetailLoaded && this.detail.gid > 0,
            onTap: this.onSimilar
          })
          DetailActionItem({
            symbolIcon: $r('sys.symbol.magnifyingglass'),
            label: uiText('Search cover'),
            isActive: this.isDetailLoaded && this.detail.thumb !== undefined && this.detail.thumb.length > 0,
            onTap: this.onSearchCover
          })
        }
        .padding({ left: 16, right: 16, top: 10, bottom: 10 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .clip(false)

      RatingSummary({
        rating: this.detail.rating,
        rated: this.detail.rated,
        ratingCount: this.detail.ratingCount,
        isDetailLoaded: this.isDetailLoaded,
        detailLoadFailed: this.detailLoadFailed
      })
        .margin({ top: 8 })
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .backgroundColor(themeSurface())
  }
}

@Component
export struct RatingSummary {
  @Prop rating: number = -1;
  @Prop rated: boolean = false;
  @Prop ratingCount: number = 0;
  @Prop isDetailLoaded: boolean = false;
  @Prop detailLoadFailed: boolean = false;

  private ratingLabel(): string {
    if (this.rating < 0) {
      return '-';
    }
    return this.rating.toString() + ' / 5';
  }

  private summaryText(): string {
    if (this.isDetailLoaded) {
      return this.ratingLabel() + '  (' + this.ratingCount.toString() + ')';
    }
    if (this.detailLoadFailed) {
      return this.ratingLabel();
    }
    return uiText('Loading rating...');
  }

  build() {
    Column() {
      Text(this.summaryText())
        .fontSize(13)
        .fontColor(themeSecondaryText())
      Row({ space: 2 }) {
        ForEach([0, 1, 2, 3, 4], (index: number) => {
          SymbolGlyph($r('sys.symbol.star_fill'))
            .fontSize(16)
            .fontColor([this.rating >= index + 1 ? galleryRatingColor(this.rated) : '#D0D5DD'])
        }, (index: number) => index.toString())
      }
      .margin({ top: 4 })
    }
    .alignItems(HorizontalAlign.Center)
    .width('100%')
  }
}

@Component
export struct RatingPanel {
  @Prop rating: number = 5;
  onChange: (rating: number) => void = (_rating: number) => {};
  onCancel: () => void = () => {};
  onSubmit: () => void = () => {};

  build() {
    Column() {
      Text(uiText('Rate'))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(themePrimaryText())
        .width('100%')
      Text(this.rating.toString() + ' / 5')
        .fontSize(13)
        .fontColor(themeSecondaryText())
        .width('100%')
        .margin({ top: 4, bottom: 14 })
      Row({ space: 8 }) {
        ForEach([1, 2, 3, 4, 5], (value: number) => {
          SymbolGlyph($r('sys.symbol.star_fill'))
            .fontSize(32)
            .fontColor([this.rating >= value ? '#F7C948' : '#D0D5DD'])
            .onClick(() => {
              this.onChange(value);
            })
        }, (value: number) => value.toString())
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)

      Row({ space: 10 }) {
        Button(uiText('Cancel'))
          .type(ButtonType.Normal)
          .height(38)
          .fontSize(13)
          .fontColor(uiMaterialForegroundColor(themeSecondaryText()))
          .backgroundColor(uiMaterialBackground(themeSurfaceVariant()))
          .layoutWeight(1)
          .borderRadius(uiRadius(4))
          .backgroundEffect(uiTransparentButtonBackgroundEffect())
          .systemMaterial(uiButtonMaterial())
          .onClick(() => {
            this.onCancel();
          })
        Button(uiText('Submit'))
          .type(ButtonType.Normal)
          .height(38)
          .fontSize(13)
          .fontColor(uiMaterialForegroundColor(themeOnPrimaryText()))
          .backgroundColor(uiMaterialBackground(themePrimaryColor()))
          .layoutWeight(1)
          .borderRadius(uiRadius(4))
          .backgroundEffect(uiTransparentButtonBackgroundEffect())
          .systemMaterial(uiButtonMaterial())
          .onClick(() => {
            this.onSubmit();
          })
      }
      .width('100%')
      .margin({ top: 18 })
    }
    .width('100%')
    .padding(18)
    .backgroundColor(uiMaterialBackground(uiDialogSurfaceBackground()))
    .shadow(uiDialogSurfaceShadow())
    .borderRadius(uiDialogSurfaceRadius())
    .backgroundBlurStyle(uiDialogBlurStyle(), uiDialogBlurOptions())
    .systemMaterial(uiDialogMaterial())
  }
}

@Component
export struct DetailActionItem {
  @Prop symbolIcon: Resource = $r('sys.symbol.heart');
  @Prop label: string = '';
  @Prop isActive: boolean = true;
  @Prop isFilled: boolean = false;
  @Prop filledColor: string = '';
  onTap: () => void = () => {};
  @State pressed: boolean = false;

  build() {
    Column({ space: 6 }) {
      SymbolGlyph(this.symbolIcon)
        .fontSize(26)
        .fontColor([this.isActive ? (this.isFilled ?
          (this.filledColor.length > 0 ? this.filledColor : themeFavoriteText()) :
          uiMaterialForegroundColor(themeDetailActionColor())) : themeInactiveActionText()])
      Text(this.label)
        .fontSize(11)
        .fontColor(this.isActive ? uiMaterialForegroundColor(themeDetailActionColor()) : themeInactiveActionText())
        .textAlign(TextAlign.Center)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width(68)
    .height(68)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(uiMaterialBackground(this.pressed ? themeSurfaceVariant() : themeTransparentColor()))
    .animation({ duration: 120, curve: Curve.EaseOut })
    .scale({ x: this.pressed ? 0.92 : 1, y: this.pressed ? 0.92 : 1 })
    .shadow({
      radius: this.pressed ? 2 : 8,
      color: themeShadowColor(),
      offsetX: 0,
      offsetY: this.pressed ? 1 : 3
    })
    .borderRadius(34)
    .backgroundEffect(uiTransparentButtonBackgroundEffect())
    .systemMaterial(uiButtonMaterial())
    .onTouch((event: TouchEvent) => {
      if (!this.isActive) {
        return;
      }
      if (event.type === TouchType.Down) {
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      if (this.isActive) {
        this.onTap();
      }
    })
  }
}

