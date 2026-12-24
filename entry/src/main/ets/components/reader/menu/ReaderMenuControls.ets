import {
  normalizeAutoTransferTimeOption,
  normalizeBrightnessLevelOption,
  normalizeUltraDarkLightnessOption,
  uiText,
  uiValue
} from '../../../shared/EhShared';
import { readerSelectColors, selectArrowModifier } from '../../../shared/EhSelectStyle';
import {
  isDarkTheme,
  themeDividerColor,
  themePrimaryColor,
  themePrimaryText,
  themeSecondaryText
} from '../../../shared/EhTheme';
import { PopupScrim } from '../../PopupScrim';
import {
  isHarmonyMaterialEnabled,
  uiButtonHighlightBorderColor,
  uiDialogBlurOptions,
  uiDialogBlurStyle,
  uiDialogSurfaceBackground,
  uiDialogSurfaceRadius,
  uiDialogSurfaceShadow,
  uiPopupBlurOptions,
  uiPopupBlurStyle,
  uiReaderOptionRowHeight,
  uiReaderSelectControlBackground,
  uiReaderSelectPopupBackground,
  uiReaderOptionSegmentMaterial,
  uiSelectorHeight,
  uiSwitchHeight,
  uiSwitchWidth,
  uiMaterialBackground
} from '../../../shared/EhUiStyle';

@Component
// Reader menu leaves keep component form because hosts reuse them with different modifiers.
// eslint-disable-next-line @performance/avoid-overusing-custom-component-check
export struct ReaderPopupBackdrop {
  @Prop cutoutWidth: number = 0;
  @Prop cutoutHeight: number = 0;
  @Prop cutoutRadius: number = 0;
  onDismiss: () => void = () => {};

  build() {
    PopupScrim({
      showCutout: this.cutoutWidth > 0 && this.cutoutHeight > 0,
      cutoutWidth: this.cutoutWidth,
      cutoutHeight: this.cutoutHeight,
      cutoutRadius: this.cutoutRadius,
      onDismiss: () => {
        this.onDismiss();
      }
    })
    .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseInOut }))
  }
}

@Component
// eslint-disable-next-line @performance/avoid-overusing-custom-component-check
export struct ReaderImageActionDialog {
  @Prop bookmarked: boolean = false;
  @Prop favorited: boolean = false;
  onMark: (favorite: boolean) => void = () => {};
  onMarks: () => void = () => {};
  onRefresh: () => void = () => {};
  onShare: () => void = () => {};
  onSaveToAlbum: (result: SaveButtonOnClickResult) => void = (_result: SaveButtonOnClickResult) => {};
  onSave: () => void = () => {};
  @Builder
  private markButton(symbol: Resource, label: string, action: number) {
    Column({ space: 4 }) {
      SymbolGlyph(symbol).fontSize(20).fontColor([themePrimaryText()])
      Text(uiText(label)).fontSize(12).fontColor(themePrimaryText()).textAlign(TextAlign.Center)
        .maxLines(2).minFontSize(10).maxFontSize(12)
    }
    .height(64).layoutWeight(1).justifyContent(FlexAlign.Center)
    .onClick(() => {
      if (action === 2) {
        this.onMarks();
      } else {
        this.onMark(action === 1);
      }
    })
  }

  onPanelMeasured: (width: number, height: number) => void = () => {};

  build() {
    Column({ space: 0 }) {
      Row() {
        this.markButton($r('sys.symbol.bookmark'), this.bookmarked ? 'Remove page bookmark' : 'Bookmark page', 0)
        this.markButton($r('sys.symbol.heart'), this.favorited ? 'Unfavorite page' : 'Favorite page', 1)
        this.markButton($r('sys.symbol.list_bullet'), 'Marked pages', 2)
      }.width('100%')
      ReaderMenuDivider()
      ReaderImageActionButton({
        label: uiText('Refresh'),
        symbolIcon: $r('sys.symbol.arrow_clockwise'),
        onTap: this.onRefresh
      })
      ReaderMenuDivider()
      ReaderImageActionButton({
        label: uiText('Share'),
        symbolIcon: $r('sys.symbol.share'),
        onTap: this.onShare
      })
      ReaderMenuDivider()
      SaveButton({
        icon: SaveIconStyle.LINES,
        text: SaveDescription.SAVE_TO_GALLERY,
        buttonType: ButtonType.Normal
      })
        .width('100%')
        .height(48)
        .padding({ left: 16, right: 16 })
        // ArkUI forces security-button colors below alpha 0x1A to opaque.
        .backgroundColor(isDarkTheme() ? '#1A171923' : '#1AFFFFFF')
        .borderRadius(0)
        .fontSize(15)
        .fontColor(themePrimaryText())
        .iconColor(themePrimaryText())
        .iconSize(20)
        .layoutDirection(SecurityComponentLayoutDirection.HORIZONTAL)
        .onClick((_event: ClickEvent, result: SaveButtonOnClickResult) => {
          this.onSaveToAlbum(result);
        })
      ReaderMenuDivider()
      ReaderImageActionButton({
        label: uiText('Save to...'),
        symbolIcon: $r('sys.symbol.save'),
        onTap: this.onSave
      })
    }
    .width('78%')
    .constraintSize({ maxWidth: 360 })
    .backgroundColor(uiDialogSurfaceBackground())
    .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseInOut }))
    .shadow(uiDialogSurfaceShadow())
    .borderRadius(uiDialogSurfaceRadius())
    .backgroundBlurStyle(uiDialogBlurStyle(), uiDialogBlurOptions())
    .clip(true)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      this.onPanelMeasured(Number.parseFloat(newArea.width.toString()), Number.parseFloat(newArea.height.toString()));
    })
  }
}

@Component
// eslint-disable-next-line @performance/avoid-overusing-custom-component-check
struct ReaderImageActionButton {
  label: string = '';
  symbolIcon: Resource = $r('sys.symbol.circle');
  onTap: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row() {
        SymbolGlyph(this.symbolIcon)
          .fontSize(20)
          .fontColor([themePrimaryText()])
        Text(this.label)
          .fontSize(15)
          .fontColor(themePrimaryText())
          .margin({ left: 12 })
          .layoutWeight(1)
          .textAlign(TextAlign.End)
      }
      .width('100%')
      .padding({ left: 16, right: 16 })
    }
    .width('100%')
    .height(48)
    .backgroundColor(Color.Transparent)
    .borderRadius(0)
    .onClick(() => {
      this.onTap();
    })
  }
}

@Component
// eslint-disable-next-line @performance/avoid-overusing-custom-component-check
export struct ReaderMenuDivider {
  build() {
    Divider()
      .height(1)
      .color(themeDividerColor())
      .margin({ left: 16, right: 16 })
  }
}

@Component
// eslint-disable-next-line @performance/avoid-overusing-custom-component-check
export struct ReaderMenuSelect {
  @Prop label: string = '';
  @Prop options: string[] = [];
  @Prop value: string = '';
  onChange: (v: string) => void = () => {};

  build() {
    Row() {
      Text(this.label)
        .fontSize(15)
        .fontColor(themePrimaryText())
        .layoutWeight(1)
      Select(this.options.map((option: string) => ({ value: uiValue(option) } as SelectOption)))
        .id('reader-menu-select-' + this.label + '-' + this.value)
        .selected(readerMenuOptionIndex(this.options, this.value))
        .value(uiValue(this.value))
        .font({ size: 15 })
        .fontColor(readerSelectColors().buttonText)
        .backgroundColor(uiMaterialBackground(uiReaderSelectControlBackground(readerSelectColors().buttonBackground)))
        .backgroundBlurStyle(isHarmonyMaterialEnabled() ? BlurStyle.NONE : uiPopupBlurStyle())
        .arrowModifier(selectArrowModifier(readerSelectColors().arrow))
        .menuOutline({ width: 1, color: readerSelectColors().outline })
        .selectedOptionFontColor(readerSelectColors().selectedOptionText)
        .selectedOptionBgColor(readerSelectColors().selectedOptionBackground)
        .optionFont({ size: 14 })
        .optionFontColor(readerSelectColors().optionText)
        .optionBgColor(readerSelectColors().optionBackground)
        .menuBackgroundBlurStyle(uiPopupBlurStyle())
        .menuBackgroundBlurStyleOptions(uiPopupBlurOptions())
        .menuBackgroundColor(uiReaderSelectPopupBackground(readerSelectColors().menuBackground))
        .border({ width: 1, color: uiButtonHighlightBorderColor() })
        .systemMaterial(uiReaderOptionSegmentMaterial())
        .onSelect((index: number) => {
          if (index >= 0 && index < this.options.length) {
            this.onChange(this.options[index]);
          }
        })
        .height(uiSelectorHeight())
        .constraintSize({ minWidth: 148, maxWidth: 220 })
        .shadow(isHarmonyMaterialEnabled() ? {
          radius: 0,
          color: Color.Transparent,
          offsetX: 0,
          offsetY: 0
        } : {
          radius: 10,
          color: '#66000000',
          offsetX: 0,
          offsetY: 3
        })
    }
    .width('100%')
    .height(uiReaderOptionRowHeight())
    .padding({
      left: 16,
      right: 16,
      top: (uiReaderOptionRowHeight() - uiSelectorHeight()) / 2,
      bottom: (uiReaderOptionRowHeight() - uiSelectorHeight()) / 2
    })
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct ReaderMenuSlider {
  label: string = '';
  @Prop @Watch('onValueChange') value: number = 0;
  min: number = 0;
  max: number = 100;
  step: number = 1;
  resetValue: number | undefined = undefined;
  valueText: (v: number) => string = (v: number): string => v.toString();
  onChange: (v: number) => void = () => {};
  @State liveValue: number = 0;

  aboutToAppear(): void {
    this.liveValue = this.value;
  }

  onValueChange(): void {
    this.liveValue = this.value;
  }

  build() {
    Column({ space: 4 }) {
      Row() {
        Text(this.label)
          .fontSize(15)
          .fontColor(themePrimaryText())
          .layoutWeight(1)
        Text(this.valueText(this.liveValue))
          .fontSize(14)
          .fontColor(themeSecondaryText())
          .textAlign(TextAlign.End)
          .maxLines(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .gesture(TapGesture({ count: 2 })
        .onAction(() => {
          if (this.resetValue !== undefined) {
            this.liveValue = this.resetValue;
            this.onChange(this.resetValue);
          }
        }))

      Slider({
        value: this.liveValue,
        min: this.min,
        max: this.max,
        step: this.step
      })
        .width('100%')
        .onChange((value: number, _mode: SliderChangeMode) => {
          this.liveValue = Math.max(this.min, Math.min(this.max, Math.round(value)));
          this.onChange(this.liveValue);
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 0 })
  }
}

function readerMenuOptionIndex(options: string[], value: string): number {
  for (let i = 0; i < options.length; i++) {
    if (options[i] === value) {
      return i;
    }
  }
  return 0;
}

export function readerAutoTransferSliderValue(value: string): number {
  return Number.parseInt(normalizeAutoTransferTimeOption(value));
}

export function readerAutoTransferValue(value: number): string {
  return Math.max(1, Math.min(20, Math.round(value))).toString() + 's';
}

export function readerBrightnessSliderValue(value: string): number {
  const numberValue = Number.parseInt(value);
  if (Number.isNaN(numberValue)) {
    return 50;
  }
  return Math.max(0, Math.min(100, numberValue));
}

export function readerBrightnessValue(value: number): string {
  return normalizeBrightnessLevelOption(Math.max(0, Math.min(100, Math.round(value))).toString() + '%');
}

export function readerUltraDarkSliderValue(value: string): number {
  const numberValue = Number.parseInt(value);
  if (Number.isNaN(numberValue)) {
    return 50;
  }
  return Math.max(1, Math.min(100, numberValue));
}

export function readerUltraDarkValue(value: number): string {
  return normalizeUltraDarkLightnessOption(Math.max(1, Math.min(100, Math.round(value))).toString() + '%');
}


@Component
// eslint-disable-next-line @performance/avoid-overusing-custom-component-check
export struct ReaderMenuToggle {
  label: string = '';
  @Prop value: boolean = false;
  onChange: (v: boolean) => void = () => {};

  build() {
    Row() {
      Text(this.label)
        .fontSize(15)
        .fontColor(themePrimaryText())
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.value })
        .width(uiSwitchWidth())
        .height(uiSwitchHeight())
        .onChange((v: boolean) => { this.onChange(v); })
        .selectedColor(themePrimaryColor())
    }
    .width('100%')
    .height(uiReaderOptionRowHeight())
    .padding({
      left: 16,
      right: 16,
      top: (uiReaderOptionRowHeight() - uiSwitchHeight()) / 2,
      bottom: (uiReaderOptionRowHeight() - uiSwitchHeight()) / 2
    })
    .alignItems(VerticalAlign.Center)
  }
}
