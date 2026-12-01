import { FilterRule, FILTER_MODE_PAGES, FILTER_MODE_RATING, FILTER_RULE_REVISION_KEY,
  ehFilterStore } from '../services/EhFilterStore';
import { ehSettingsStore, LOCAL_GALLERY_FILTER_SETTING_KEY, LOCAL_PAGE_FILTER_SETTING_KEY,
  LOCAL_RATING_FILTER_SETTING_KEY } from '../services/EhSettingsStore';
import { getAbilityContext } from '../shared/EhShared';
import { uiDialogBlurOptions, uiDialogBlurStyle, uiDialogSurfaceBackground,
  uiDialogSurfaceRadius, uiDialogSurfaceShadow, uiMaterialBackground } from '../shared/EhUiStyle';
import { FilterPanel } from './FilterPanel';
import { PopupScrim } from './PopupScrim';

@Component
export struct FilterSettingsDialog {
  @Prop accountFilterEnabled: boolean = true;
  @State rules: FilterRule[] = [];
  @State localFilterEnabled: boolean = true;
  @State ratingFilterEnabled: boolean = true;
  @State pageFilterEnabled: boolean = true;
  @State panelWidth: number = 0;
  @State panelHeight: number = 0;
  onClose: () => void = () => {};
  onRulesChanged: () => void = () => {};
  onAccountFilterChange: (enabled: boolean) => void = () => {};
  onError: (message: string) => void = () => {};

  aboutToAppear(): void {
    this.rules = ehFilterStore.getRules();
    this.localFilterEnabled = ehSettingsStore.getValue(LOCAL_GALLERY_FILTER_SETTING_KEY, 'On') !== 'Off';
    this.ratingFilterEnabled = ehSettingsStore.getValue(LOCAL_RATING_FILTER_SETTING_KEY, 'On') !== 'Off';
    this.pageFilterEnabled = ehSettingsStore.getValue(LOCAL_PAGE_FILTER_SETTING_KEY, 'On') !== 'Off';
  }

  private notifyFilterChange(): void {
    this.onRulesChanged();
    AppStorage.setOrCreate<number>(FILTER_RULE_REVISION_KEY,
      (AppStorage.get<number>(FILTER_RULE_REVISION_KEY) ?? 0) + 1);
  }

  private saveRules(): void {
    this.rules = ehFilterStore.getRules();
    this.notifyFilterChange();
    const context = getAbilityContext();
    if (context !== undefined) {
      ehFilterStore.save(context).catch((error: Error) => {
        this.onError('Filter save failed: ' + error.message);
      });
    }
  }

  private saveFilterOption(key: string, enabled: boolean): void {
    const value = enabled ? 'On' : 'Off';
    if (ehSettingsStore.getValue(key, 'On') === value) return;
    ehSettingsStore.setValue(key, value);
    this.notifyFilterChange();
    const context = getAbilityContext();
    if (context !== undefined) {
      ehSettingsStore.save(context).catch((error: Error) => {
        this.onError('Filter save failed: ' + error.message);
      });
    }
  }

  private setRating(level: number): void {
    for (let i = 0; i < this.rules.length; i++) {
      if (this.rules[i].mode === FILTER_MODE_RATING) {
        ehFilterStore.removeRule(this.rules[i].id);
      }
    }
    if (level > 1) {
      ehFilterStore.addRule(FILTER_MODE_RATING, level.toString());
    }
    this.saveRules();
  }

  private applyPageRange(text: string): void {
    if (ehFilterStore.setPageFilterRange(text)) {
      this.saveRules();
    }
  }

  private maximumHeight(): number {
    if (!this.localFilterEnabled) return 146;
    const rowCount = this.rules.filter((rule: FilterRule) =>
      rule.mode !== FILTER_MODE_RATING && rule.mode !== FILTER_MODE_PAGES).length;
    return 260 + Math.min(6, rowCount) * 56;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      PopupScrim({
        showCutout: this.panelWidth > 0 && this.panelHeight > 0,
        cutoutWidth: this.panelWidth,
        cutoutHeight: this.panelHeight,
        cutoutRadius: uiDialogSurfaceRadius(),
        onDismiss: this.onClose
      })
      Column() {
        FilterPanel({
          embedded: true,
          rules: this.rules,
          accountFilterEnabled: this.accountFilterEnabled,
          onAccountFilterChange: this.onAccountFilterChange,
          localFilterEnabled: this.localFilterEnabled,
          ratingFilterEnabled: this.ratingFilterEnabled,
          pageFilterEnabled: this.pageFilterEnabled,
          onLocalFilterChange: (enabled: boolean) => {
            this.localFilterEnabled = enabled;
            this.saveFilterOption(LOCAL_GALLERY_FILTER_SETTING_KEY, enabled);
          },
          onRatingFilterChange: (enabled: boolean) => {
            this.ratingFilterEnabled = enabled;
            this.saveFilterOption(LOCAL_RATING_FILTER_SETTING_KEY, enabled);
          },
          onPageFilterChange: (enabled: boolean) => {
            this.pageFilterEnabled = enabled;
            this.saveFilterOption(LOCAL_PAGE_FILTER_SETTING_KEY, enabled);
          },
          onBack: this.onClose,
          onRatingSelect: (level: number) => { this.setRating(level); },
          onApplyPageRange: (text: string) => { this.applyPageRange(text); },
          onRemove: (id: number) => {
            ehFilterStore.removeRule(id);
            this.saveRules();
          },
          onToggle: (id: number) => {
            ehFilterStore.toggleRule(id);
            this.saveRules();
          }
        })
      }
      .width('90%')
      .height('85%')
      .constraintSize({ maxWidth: 520, maxHeight: this.maximumHeight() })
      .backgroundColor(uiMaterialBackground(uiDialogSurfaceBackground()))
      .shadow(uiDialogSurfaceShadow())
      .borderRadius(uiDialogSurfaceRadius())
      .backgroundBlurStyle(uiDialogBlurStyle(), uiDialogBlurOptions())
      .clip(true)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        this.panelWidth = Number.parseFloat(newArea.width.toString());
        this.panelHeight = Number.parseFloat(newArea.height.toString());
      })
      .onClick(() => {})
    }
    .width('100%')
    .height('100%')
  }
}
