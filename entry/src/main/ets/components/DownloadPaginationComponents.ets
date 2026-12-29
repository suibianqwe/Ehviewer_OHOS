import { uiText } from '../shared/EhShared';
import {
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
  uiTransparentButtonBackgroundEffect,
} from '../shared/EhUiStyle';
import { PopupScrim } from './PopupScrim';

@Component
export struct DownloadPaginationFooter {
  @Prop currentPage: number = 1;
  @Prop totalPages: number = 1;
  onPrev: () => void = () => {};
  onNext: () => void = () => {};
  onJump: () => void = () => {};

  build() {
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

      Text(this.currentPage.toString() + ' / ' + Math.max(1, this.totalPages).toString())
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(themePrimaryText())
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .borderRadius(uiRadius(16))
        .backgroundColor(themeSurface())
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
    .width('100%')
    .padding({ top: 12, bottom: 20 })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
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
