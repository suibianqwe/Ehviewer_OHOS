import { BOTTOM_AVOID_HEIGHT_KEY, galleryListMode, uiText } from '../shared/EhShared';
import {
  themeAccentTextColor,
  themeFieldBackground,
  themeOnPrimaryText,
  themePrimaryColor,
  themePrimaryText,
  themeSecondaryText,
  themeShadowColor,
  themeSurface,
  themeTertiaryText,
} from '../shared/EhTheme';
import {
  uiButtonMaterial,
  uiMaterialBackground,
  uiMaterialForegroundColor,
  uiRadius,
  uiSearchFieldHeight,
  uiTitleBarBackgroundEffect,
  uiTitleBarFadeHeight,
  uiTransparentButtonBackgroundEffect,
} from '../shared/EhUiStyle';
import { PopupScrim } from './PopupScrim';

export const DOWNLOAD_PINNED_PAGINATION_BAR_CONTENT_HEIGHT: number = 60;

@Component
struct DownloadPaginationBottomBackdrop {
  @Prop barBackdropHeight: number = 0;

  private blurFadeStart(): number {
    if (this.barBackdropHeight <= 0) {
      return 0;
    }
    return Math.max(0, Math.min(1,
      (this.barBackdropHeight - uiTitleBarFadeHeight()) / this.barBackdropHeight));
  }

  private blurFadeStop(fraction: number): number {
    const start = this.blurFadeStart();
    return start + (1 - start) * fraction;
  }

  build() {
    Stack({ alignContent: Alignment.BottomStart }) {
      Stack({ alignContent: Alignment.BottomStart }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundEffect(uiTitleBarBackgroundEffect())

        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: 0,
            colors: [[Color.White, 0.0], [Color.White, this.blurFadeStart()],
              ['rgba(255,255,255,0.72)', this.blurFadeStop(0.24)],
              ['rgba(255,255,255,0.20)', this.blurFadeStop(0.64)],
              [Color.Transparent, 1.0]]
          })
          .blendMode(BlendMode.DST_IN, BlendApplyType.OFFSCREEN)
      }
      .width('100%')
      .height('100%')
      .blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
    }
    .width('100%')
    .height(this.barBackdropHeight)
    .hitTestBehavior(HitTestMode.None)
  }
}

@Component
export struct DownloadPaginationFooter {
  @Prop currentPage: number = 1;
  @Prop totalPages: number = 1;
  @Prop pinned: boolean = false;
  @StorageProp(BOTTOM_AVOID_HEIGHT_KEY) bottomAvoidHeight: number = 0;
  onPrev: () => void = () => {};
  onNext: () => void = () => {};
  onJump: () => void = () => {};

  private safeBottomPadding(): number {
    return Math.max(12, this.bottomAvoidHeight);
  }

  private pinnedBackdropHeight(): number {
    return DOWNLOAD_PINNED_PAGINATION_BAR_CONTENT_HEIGHT + this.safeBottomPadding() + uiTitleBarFadeHeight();
  }

  @Builder
  private paginationControls() {
    Row({ space: 12 }) {
      Button(uiText('Previous'), { type: ButtonType.Normal, stateEffect: true })
        .height(36)
        .fontSize(13)
        .fontColor(uiMaterialForegroundColor(this.currentPage > 1 ? themePrimaryText() : themeTertiaryText()))
        .backgroundColor(uiMaterialBackground(themeSurface()))
        .borderRadius(uiRadius(18))
        .padding({ left: 16, right: 16 })
        .enabled(this.currentPage > 1)
        .backgroundEffect(uiTransparentButtonBackgroundEffect())
        .systemMaterial(uiButtonMaterial())
        .onClick(() => { this.onPrev(); })

      Button(this.currentPage.toString() + ' / ' + Math.max(1, this.totalPages).toString(),
        { type: ButtonType.Normal, stateEffect: true })
        .height(36)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(uiMaterialForegroundColor(themePrimaryText()))
        .backgroundColor(uiMaterialBackground(themeSurface()))
        .borderRadius(uiRadius(18))
        .padding({ left: 14, right: 14 })
        .backgroundEffect(uiTransparentButtonBackgroundEffect())
        .systemMaterial(uiButtonMaterial())
        .onClick(() => { this.onJump(); })

      Button(uiText('Next'), { type: ButtonType.Normal, stateEffect: true })
        .height(36)
        .fontSize(13)
        .fontColor(uiMaterialForegroundColor(this.currentPage < this.totalPages ? themePrimaryText() : themeTertiaryText()))
        .backgroundColor(uiMaterialBackground(themeSurface()))
        .borderRadius(uiRadius(18))
        .padding({ left: 16, right: 16 })
        .enabled(this.currentPage < this.totalPages)
        .backgroundEffect(uiTransparentButtonBackgroundEffect())
        .systemMaterial(uiButtonMaterial())
        .onClick(() => { this.onNext(); })
    }
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    if (this.pinned) {
      Stack({ alignContent: Alignment.Bottom }) {
        DownloadPaginationBottomBackdrop({ barBackdropHeight: this.pinnedBackdropHeight() })
        Row() {
          this.paginationControls()
        }
        .width('100%')
        .padding({ top: 12, bottom: this.safeBottomPadding() })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height(this.pinnedBackdropHeight())
      .hitTestBehavior(HitTestMode.Transparent)
    } else {
      Row() {
        this.paginationControls()
      }
      .width('100%')
      .padding({ top: 12, bottom: 20 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
  }
}

@Component
export struct DownloadJumpOverlay {
  @Prop currentPage: number = 1;
  @Prop totalPages: number = 1;
  @Prop draft: string = '1';
  @Prop contentWidth: number = 0;
  @Prop viewportHeight: number = 0;
  onDraftChange: (value: string) => void = (_value: string) => {};
  onSubmit: () => void = () => {};
  onDismiss: () => void = () => {};
  @State popupHeight: number = 0;

  private popupX(): number {
    return this.contentWidth > 0 ? Math.max(12, this.contentWidth - 244) : 100;
  }

  private popupY(): number {
    return this.viewportHeight > 0 ? Math.max(96, this.viewportHeight - 210) : 360;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      PopupScrim({
        showCutout: this.popupHeight > 0,
        positionedCutout: true,
        cutoutX: this.popupX(),
        cutoutY: this.popupY(),
        cutoutWidth: 220,
        cutoutHeight: this.popupHeight,
        cutoutRadius: uiRadius(8),
        onDismiss: () => { this.onDismiss(); }
      })
        .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseInOut }))

      Column({ space: 10 }) {
        Text(uiText('Jump'))
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(themePrimaryText())
          .width('100%')
        Row({ space: 8 }) {
          TextInput({ text: this.draft, placeholder: this.currentPage.toString() })
            .height(uiSearchFieldHeight())
            .layoutWeight(1)
            .type(InputType.Number)
            .fontColor(themePrimaryText())
            .backgroundColor(themeFieldBackground())
            .padding({ left: 10, right: 10 })
            .borderRadius(uiRadius(uiSearchFieldHeight() / 2))
            .onChange((value: string) => { this.onDraftChange(value); })
            .onSubmit(() => {
              this.onSubmit();
              this.onDismiss();
            })
          Text('/ ' + this.totalPages.toString())
            .fontSize(13)
            .fontColor(themeSecondaryText())
        }
        Button(uiText('Jump'))
          .height(36)
          .width('100%')
          .fontSize(13)
          .fontColor(uiMaterialForegroundColor(themeOnPrimaryText()))
          .backgroundColor(uiMaterialBackground(themePrimaryColor()))
          .borderRadius(uiRadius(4))
          .backgroundEffect(uiTransparentButtonBackgroundEffect())
          .systemMaterial(uiButtonMaterial())
          .onClick(() => {
            this.onSubmit();
            this.onDismiss();
          })
      }
      .width(220)
      .padding(12)
      .backgroundColor(themeSurface())
      .borderRadius(uiRadius(8))
      .shadow({ radius: 12, color: themeShadowColor(), offsetX: 0, offsetY: 4 })
      .position({ x: this.popupX(), y: this.popupY() })
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        this.popupHeight = Number.parseFloat(newArea.height.toString());
      })
    }
    .width('100%')
    .height('100%')
  }
}

export class DownloadScrollController {
  private downloadListScroller: ListScroller = new ListScroller();
  private downloadFlowScroller: Scroller = new Scroller();

  current(): Scroller {
    return galleryListMode() === 'Thumb' ? this.downloadFlowScroller : this.downloadListScroller;
  }

  toItem(index: number): void {
    if (galleryListMode() === 'Thumb') {
      this.downloadFlowScroller.scrollToIndex(index);
    } else {
      this.downloadListScroller.scrollToItemInGroup(0, index, false, ScrollAlign.START);
    }
  }
}

export function chooseDownloadSelection(context: UIContext, select: (pageOnly: boolean) => void): void {
  context.getPromptAction().showDialog({
    title: uiText('Select all'),
    buttons: [
      { text: uiText('Cancel'), color: themeSecondaryText() },
      { text: uiText('This page'), color: themeAccentTextColor() },
      { text: uiText('All results'), color: themeAccentTextColor() }
    ]
  }).then((data) => {
    if (data.index === 1 || data.index === 2) select(data.index === 1);
  }).catch(() => {});
}
