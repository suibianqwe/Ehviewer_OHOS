import {
  FilterRule,
  FILTER_MODE_PAGES,
  FILTER_MODE_RATING,
  FILTER_MODE_TAG,
  FILTER_MODE_TITLE,
  FILTER_MODE_UPLOADER,
  encodePageFilterRange,
  isPageRangeRule,
  pageFilterRange
} from '../services/EhFilterStore';
import { ehTagTranslationStore } from '../services/EhTagTranslationStore';
import { MAIN_CONTENT_WIDTH_VP_KEY } from '../services/EhWindowImmersive';
import { shouldShowTagTranslations, STATUS_BAR_HEIGHT_KEY, uiText } from '../shared/EhShared';
import { sortedStringKey, toggleStringValue } from '../shared/EhShared';
import {
  themeAccentTextColor,
  themeDangerText,
  themeDividerColor,
  themeFieldBackground,
  themeMutedText,
  themeOnPrimaryText,
  themePageBackground,
  themePrimaryColor,
  themePrimaryText,
  themeSecondaryText,
  themeSurface,
  themeSurfaceVariant,
  themeTertiaryText
} from '../shared/EhTheme';
import {
  uiAdaptiveToolbarHeight,
  uiButtonMaterial,
  uiTransparentButtonBackgroundEffect,
  uiListItemBackground,
  uiMaterialBackground,
  uiMaterialForegroundColor,
  uiRadius,
  uiSwitchWidth,
  uiSwitchHeight,
  uiTabHeight
} from '../shared/EhUiStyle';
import {
  buildSearchSuggestions,
  RatingStarBar,
  SearchSuggestionItem,
  SearchSuggestionList,
  SearchSummaryStrip
} from './GallerySearchScenes';
import { SettingsSubToolbar } from './SettingsScene';

@Component
export struct FilterPanel {
  @Prop embedded: boolean = false;
  @Prop accountFilterEnabled: boolean = true;
  @Prop localFilterEnabled: boolean = true;
  @Prop ratingFilterEnabled: boolean = true;
  @Prop pageFilterEnabled: boolean = true;
  onAccountFilterChange: (enabled: boolean) => void = () => {};
  onLocalFilterChange: (enabled: boolean) => void = () => {};
  onRatingFilterChange: (enabled: boolean) => void = () => {};
  onPageFilterChange: (enabled: boolean) => void = () => {};
  @Prop @Watch('onRulesChanged') rules: FilterRule[] = [];
  @Prop @Watch('onNewTextChanged') newText: string = '';
  @Prop @Watch('onNewModeChanged') newMode: number = FILTER_MODE_TITLE;
  @State displayRules: FilterRule[] = [];
  @State ruleRows: FilterRule[] = [];
  @State draftText: string = '';
  @State draftMode: number = FILTER_MODE_TITLE;
  @State minimumPages: string = '';
  @State maximumPages: string = '';
  private savedMinimumPages: string = '';
  private savedMaximumPages: string = '';
  @State tagSuggestions: SearchSuggestionItem[] = [];
  @State selectedTagNamespaces: string[] = [];
  @State suggestionRevision: number = 0;
  @StorageProp(MAIN_CONTENT_WIDTH_VP_KEY) contentWidth: number = 360;
  @StorageProp(STATUS_BAR_HEIGHT_KEY) statusBarHeightPx: number = 0;
  onBack: () => void = () => {};
  onNewModeChange: (mode: number) => void = () => {};
  onAddText: (mode: number, text: string) => boolean = (_mode: number, _text: string) => false;
  onApplyPageRange: (text: string) => void = () => {};
  onRatingSelect: (level: number) => void = (_level: number) => {};
  onRemove: (id: number) => void = () => {};
  onToggle: (id: number) => void = () => {};

  aboutToAppear(): void {
    this.syncAllProps();
  }

  onRulesChanged(): void {
    this.displayRules = cloneFilterRules(this.rules);
    this.ruleRows = this.embedded ? this.displayRules.filter((rule: FilterRule) =>
      rule.mode !== FILTER_MODE_RATING && rule.mode !== FILTER_MODE_PAGES) : this.displayRules;
    const applied = pageFilterRange(this.displayRules);
    if (applied.minimum !== this.savedMinimumPages || applied.maximum !== this.savedMaximumPages) {
      this.savedMinimumPages = applied.minimum;
      this.savedMaximumPages = applied.maximum;
      this.minimumPages = applied.minimum;
      this.maximumPages = applied.maximum;
    }
  }

  onNewTextChanged(): void {
    if (this.draftText.length === 0 || this.newText.length === 0) {
      this.draftText = this.newText;
      this.refreshTagSuggestions();
    }
  }

  onNewModeChanged(): void {
    this.draftMode = supportedPanelMode(this.newMode);
    this.refreshTagSuggestions();
  }

  private syncAllProps(): void {
    this.onRulesChanged();
    this.draftText = this.newText;
    this.draftMode = supportedPanelMode(this.newMode);
    this.refreshTagSuggestions();
  }

  private totalToolbarHeight(): number {
    return this.getUIContext().px2vp(this.statusBarHeightPx) + uiAdaptiveToolbarHeight(this.contentWidth);
  }

  private filterModeName(mode: number): string {
    if (mode === FILTER_MODE_UPLOADER) {
      return uiText('Uploader');
    }
    if (mode === FILTER_MODE_TAG) {
      return uiText('Tag');
    }
    if (mode === FILTER_MODE_RATING) {
      return uiText('Rating');
    }
    if (mode === FILTER_MODE_PAGES) {
      return uiText('Pages');
    }
    return uiText('Title');
  }

  private inputPlaceholder(): string {
    if (this.draftMode === FILTER_MODE_UPLOADER) {
      return uiText('Uploader');
    }
    if (this.draftMode === FILTER_MODE_TAG) {
      return uiText('Tag');
    }
    return uiText('Title');
  }

  private modeTabIndex(): number {
    if (this.draftMode === FILTER_MODE_UPLOADER) {
      return 1;
    }
    if (this.draftMode === FILTER_MODE_TAG) {
      return 2;
    }
    if (this.draftMode === FILTER_MODE_RATING) {
      return 3;
    }
    if (this.draftMode === FILTER_MODE_PAGES) {
      return 4;
    }
    return 0;
  }

  private modeForTabIndex(index: number): number {
    if (index === 1) {
      return FILTER_MODE_UPLOADER;
    }
    if (index === 2) {
      return FILTER_MODE_TAG;
    }
    if (index === 3) {
      return FILTER_MODE_RATING;
    }
    if (index === 4) {
      return FILTER_MODE_PAGES;
    }
    return FILTER_MODE_TITLE;
  }

  private modeTabStyle(mode: number): SubTabBarStyle {
    return SubTabBarStyle.of(this.filterModeName(mode))
      .selectedMode(SelectedMode.INDICATOR)
      .indicator({
        color: themeAccentTextColor(),
        height: 2,
        width: 28,
        borderRadius: 1,
        marginTop: 4
      })
      .labelStyle({
        font: { size: 14, weight: FontWeight.Medium },
        selectedColor: themeAccentTextColor(),
        unselectedColor: themePrimaryText(),
        maxLines: 1,
        overflow: TextOverflow.Ellipsis
      })
      .padding({ left: 2, right: 2, top: 6, bottom: 6 });
  }

  private tagModeActive(): boolean {
    return this.draftMode === FILTER_MODE_TAG;
  }

  private selectedTagNamespaceKey(): string {
    return sortedStringKey(this.selectedTagNamespaces);
  }

  private suggestionListHeight(): number {
    if (this.tagSuggestions.length <= 0) {
      return 0;
    }
    if (this.tagSuggestions.length <= 2) {
      return 62;
    }
    if (this.tagSuggestions.length <= 6) {
      return 174;
    }
    return 280;
  }

  private currentRatingLevel(): number {
    for (let i = 0; i < this.displayRules.length; i++) {
      const rule = this.displayRules[i];
      if (rule.mode === FILTER_MODE_RATING && rule.enabled) {
        const value = Number.parseInt(rule.text);
        if (!Number.isNaN(value) && value > 1) {
          return Math.max(1, Math.min(5, value));
        }
      }
    }
    return 1;
  }

  private ruleDisplayText(rule: FilterRule): string {
    if (rule.mode === FILTER_MODE_RATING) {
      const value = Number.parseInt(rule.text);
      if (!Number.isNaN(value) && value > 1) {
        return uiText('Below ' + value.toString() + ' stars');
      }
      return rule.text;
    }
    if (rule.mode === FILTER_MODE_TAG) {
      return formatTagRuleText(rule.text);
    }
    if (isPageRangeRule(rule)) {
      const bounds = rule.text.split('..');
      const minimum = bounds[0];
      const maximum = bounds[1];
      let range = minimum;
      if (minimum.length === 0) {
        range = '≤ ' + maximum;
      } else if (maximum.length === 0) {
        range = '≥ ' + minimum;
      } else if (minimum !== maximum) {
        range = minimum + ' – ' + maximum;
      }
      return uiText('Keep {range} pages').replace('{range}', range);
    }
    return rule.text;
  }

  private updateDraftText(value: string): void {
    this.draftText = value;
    this.refreshTagSuggestions();
  }

  private updateDraftMode(mode: number): void {
    const normalizedMode = supportedPanelMode(mode);
    this.draftMode = normalizedMode;
    this.onNewModeChange(normalizedMode);
    this.refreshTagSuggestions();
  }

  private toggleTagNamespace(namespace: string): void {
    this.selectedTagNamespaces = toggleStringValue(this.selectedTagNamespaces, namespace);
    this.refreshTagSuggestions();
  }

  private refreshTagSuggestions(): void {
    if (!this.tagModeActive()) {
      this.tagSuggestions = [];
      this.suggestionRevision++;
      return;
    }
    const text = this.draftText.trim();
    if (activeFilterTagText(text).length === 0) {
      this.tagSuggestions = [];
      this.suggestionRevision++;
      return;
    }
    this.tagSuggestions = cloneSuggestions(buildSearchSuggestions(text, 0, this.selectedTagNamespaces)
      .filter((item: SearchSuggestionItem) => item.kind === 'tag'));
    this.suggestionRevision++;
  }

  private applyTagSuggestion(suggestion: SearchSuggestionItem): void {
    if (suggestion.kind !== 'tag') {
      return;
    }
    this.updateDraftText(suggestion.query);
  }

  private submitTextRule(): void {
    if (this.onAddText(this.draftMode, this.draftText)) {
      this.draftText = '';
      this.refreshTagSuggestions();
    }
  }

  private applyPageRange(): void {
    const range = encodePageFilterRange(this.minimumPages, this.maximumPages);
    if (range === null) {
      this.getUIContext().getPromptAction().showToast({ message: uiText('Enter a valid page range') });
      return;
    }
    this.onApplyPageRange(range);
    const bounds = range.split('..');
    this.minimumPages = bounds[0];
    this.maximumPages = bounds[1] ?? '';
  }

  private clearPageRange(): void {
    this.minimumPages = '';
    this.maximumPages = '';
    this.onApplyPageRange('');
  }

  @Builder
  private modeTabs() {
    Tabs({ barPosition: BarPosition.Start, index: this.modeTabIndex() }) {
      TabContent() {
        Column()
          .height(0)
      }
      .tabBar(this.modeTabStyle(FILTER_MODE_TITLE))

      TabContent() {
        Column()
          .height(0)
      }
      .tabBar(this.modeTabStyle(FILTER_MODE_UPLOADER))

      TabContent() {
        Column()
          .height(0)
      }
      .tabBar(this.modeTabStyle(FILTER_MODE_TAG))

      TabContent() {
        Column()
          .height(0)
      }
      .tabBar(this.modeTabStyle(FILTER_MODE_RATING))

      TabContent() {
        Column()
          .height(0)
      }
      .tabBar(this.modeTabStyle(FILTER_MODE_PAGES))
    }
    .barMode(BarMode.Fixed)
    .barHeight(uiTabHeight() + 4)
    .barBackgroundColor(Color.Transparent)
    .barBackgroundBlurStyle(BlurStyle.NONE)
    .animationDuration(180)
    .divider({ strokeWidth: 0, color: Color.Transparent })
    .onChange((index: number) => {
      this.updateDraftMode(this.modeForTabIndex(index));
    })
    .width('100%')
    .height(uiTabHeight() + 4)
  }

  @Builder
  private filterTextRow() {
    Row({ space: 10 }) {
      TextInput({ text: this.draftText, placeholder: this.inputPlaceholder() })
        .layoutWeight(1)
        .height(44)
        .fontSize(15)
        .fontColor(themePrimaryText())
        .placeholderColor(themeTertiaryText())
        .backgroundColor(themeFieldBackground())
        .padding({ left: 12, right: 12 })
        .borderRadius(uiRadius(22))
        .onChange((value: string) => {
          this.updateDraftText(value);
        })
        .onSubmit(() => {
          this.submitTextRule();
        })
        .onFocus(() => {
          this.refreshTagSuggestions();
        })
      Button({ type: ButtonType.Normal, stateEffect: true }) {
        SymbolGlyph($r('sys.symbol.plus'))
          .fontSize(22)
          .fontColor([uiMaterialForegroundColor(Color.White)])
      }
      .width(44)
      .height(44)
      .padding(0)
      .borderRadius(uiRadius(22))
      .backgroundColor(uiMaterialBackground(themePrimaryColor()))
      .backgroundEffect(uiTransparentButtonBackgroundEffect())
      .systemMaterial(uiButtonMaterial())
      .accessibilityText(uiText('Add'))
      .onClick(() => {
        this.submitTextRule();
      })
    }
    .width('100%')
  }

  @Builder
  private textFilterEditor() {
    Column({ space: 10 }) {
      this.filterTextRow()

      if (this.tagModeActive() && this.draftText.trim().length > 0) {
        SearchSummaryStrip({
          selectedTagNamespaces: this.selectedTagNamespaces,
          selectedTagNamespaceKey: this.selectedTagNamespaceKey(),
          revision: this.suggestionRevision,
          onToggleTagNamespace: (namespace: string) => {
            this.toggleTagNamespace(namespace);
          }
        })
      }

      if (this.tagModeActive() && this.tagSuggestions.length > 0) {
        SearchSuggestionList({
          suggestions: this.tagSuggestions,
          revision: this.suggestionRevision,
          onSelect: (suggestion: SearchSuggestionItem) => {
            this.applyTagSuggestion(suggestion);
          }
        })
        .width('100%')
        .height(this.suggestionListHeight())
      }
    }
    .width('100%')
  }

  @Builder
  private pageBoundInput(lower: boolean) {
    TextInput({
      text: lower ? this.minimumPages : this.maximumPages,
      placeholder: uiText(this.embedded ? (lower ? 'Min' : 'Max') : (lower ? 'Minimum pages' : 'Maximum pages'))
    })
      .layoutWeight(1)
      .height(36)
      .fontSize(this.embedded ? 13 : 14)
      .type(InputType.Number)
      .textAlign(TextAlign.Center)
      .fontColor(themePrimaryText())
      .placeholderColor(themeTertiaryText())
      .backgroundColor(themeFieldBackground())
      .padding({ left: this.embedded ? 4 : 8, right: this.embedded ? 4 : 8 })
      .borderRadius(uiRadius(18))
      .accessibilityText(uiText(lower ? 'Minimum pages' : 'Maximum pages'))
      .onChange((text: string) => {
        if (lower) {
          this.minimumPages = text;
        } else {
          this.maximumPages = text;
        }
      })
      .onSubmit(() => { this.applyPageRange(); })
  }

  @Builder
  private compactPageAction(apply: boolean) {
    Button({ type: ButtonType.Capsule, stateEffect: true }) {
      SymbolGlyph(apply ? $r('sys.symbol.checkmark') : $r('sys.symbol.xmark'))
        .fontSize(16)
        .fontColor([apply ? themeOnPrimaryText() : themePrimaryText()])
    }
    .width(32)
    .height(36)
    .padding(0)
    .backgroundColor(apply ? themePrimaryColor() : themeFieldBackground())
    .accessibilityText(uiText(apply ? 'Apply' : 'Clear'))
    .onClick(() => {
      if (apply) {
        this.applyPageRange();
      } else {
        this.clearPageRange();
      }
    })
  }

  @Builder
  private pageRangeEditor() {
    Row({ space: this.embedded ? 4 : 6 }) {
      if (this.embedded) {
        Text(uiText('Pages'))
          .fontSize(14)
          .fontColor(themePrimaryText())
          .layoutWeight(this.pageFilterEnabled ? 0 : 1)
      }
      if (!this.embedded || this.pageFilterEnabled) {
        this.pageBoundInput(true)
        Text('–')
          .fontColor(themeSecondaryText())
          .fontSize(14)
        this.pageBoundInput(false)
        if (this.embedded) {
          this.compactPageAction(true)
          this.compactPageAction(false)
        } else {
          Button(uiText('Apply'))
            .height(36)
            .fontSize(13)
            .padding({ left: 10, right: 10 })
            .onClick(() => { this.applyPageRange(); })
          Button(uiText('Clear'))
            .height(36)
            .fontSize(13)
            .fontColor(themePrimaryText())
            .backgroundColor(themeFieldBackground())
            .padding({ left: 10, right: 10 })
            .onClick(() => { this.clearPageRange(); })
        }
      }
      if (this.embedded) {
        this.filterSwitch('Pages', () => this.pageFilterEnabled, this.onPageFilterChange)
      }
    }
    .width('100%')
    .height(36)
  }

  @Builder
  private ratingFilterEditor() {
    Row({ space: 6 }) {
      Column({ space: 10 }) {
        if (!this.embedded) {
          Text(uiText('Rating'))
            .fontSize(13)
            .fontColor(themeSecondaryText())
            .width('100%')
        }
        RatingStarBar({
          level: this.currentRatingLevel(),
          compact: this.embedded,
          onSelect: this.onRatingSelect
        })
      }
      .layoutWeight(1)
      .enabled(!this.embedded || this.ratingFilterEnabled)
      .opacity(this.embedded && !this.ratingFilterEnabled ? 0.5 : 1)

      if (this.embedded) {
        this.filterSwitch('Enable rating filter', () => this.ratingFilterEnabled, this.onRatingFilterChange)
      }
    }
    .width('100%')
  }

  @Builder
  private filterSwitch(label: string, enabled: () => boolean, onChange: (value: boolean) => void) {
    Toggle({ type: ToggleType.Switch, isOn: enabled() })
      .width(uiSwitchWidth())
      .height(uiSwitchHeight())
      .selectedColor(themePrimaryColor())
      .switchPointColor(Color.White)
      .accessibilityText(uiText(label))
      .onChange(onChange)
  }

  @Builder
  private filterSwitchRow(label: string, enabled: () => boolean, onChange: (value: boolean) => void) {
    Row() {
      Text(uiText(label))
        .fontSize(15)
        .fontColor(themePrimaryText())
        .layoutWeight(1)
      this.filterSwitch(label, enabled, onChange)
    }
    .width('100%')
  }

  @Builder
  private editorCard() {
    Column({ space: 14 }) {
      this.modeTabs()
      if (this.draftMode === FILTER_MODE_RATING) {
        this.ratingFilterEditor()
      } else if (this.draftMode === FILTER_MODE_PAGES) {
        this.pageRangeEditor()
      } else {
        this.textFilterEditor()
      }
    }
    .width('100%')
  }

  private listedRules(): FilterRule[] {
    return this.ruleRows;
  }

  @Builder
  private ruleList() {
    List({ space: 0 }) {
      if (this.listedRules().length === 0 && !this.embedded) {
        ListItem() {
          EmptyFilterCard()
        }
      } else {
        ForEach(this.listedRules(), (rule: FilterRule, index: number) => {
          ListItem() {
            FilterRuleCard({
              compact: this.embedded,
              ruleEnabled: isPageRangeRule(rule) ? this.pageFilterEnabled : rule.enabled,
              modeLabel: this.filterModeName(rule.mode),
              displayText: this.ruleDisplayText(rule),
              firstInGroup: index === 0,
              lastInGroup: index === this.listedRules().length - 1,
              onToggle: () => {
                if (isPageRangeRule(rule)) {
                  this.onPageFilterChange(!this.pageFilterEnabled);
                } else {
                  this.onToggle(rule.id);
                }
              },
              onRemove: () => {
                this.onRemove(rule.id);
              }
            })
          }
          .reuseId('filter-rule-row')
        }, (rule: FilterRule) => rule.id.toString() + ':' + rule.enabled.toString() + ':' + rule.text)
      }
      if (!this.embedded) {
        ListItem() {
          Row()
            .height(24)
        }
      }
    }
    .layoutWeight(1)
    .width('100%')
    .edgeEffect(EdgeEffect.None)
    .cachedCount(8)
    .padding({ left: 14, right: 14, bottom: this.embedded ? 8 : 0 })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        if (this.embedded) {
          Row() {
            Text(uiText('Filter rules'))
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(themePrimaryText())
              .layoutWeight(1)
            Button(uiText('Close'))
              .height(34)
              .onClick(this.onBack)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          Column({ space: 6 }) {
            this.filterSwitchRow('Enable account filters', () => this.accountFilterEnabled, this.onAccountFilterChange)
            this.filterSwitchRow('Enable local secondary filters', () => this.localFilterEnabled, this.onLocalFilterChange)
          }
          .width('100%')
          .padding({ left: 14, right: 14, bottom: 6 })
        } else {
          Row()
            .width('100%')
            .height(this.totalToolbarHeight())
        }

        if (!this.embedded || this.localFilterEnabled) {
          Column({ space: 6 }) {
            if (this.embedded) {
              this.ratingFilterEditor()
              this.pageRangeEditor()
            } else {
              this.editorCard()
            }
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: this.embedded ? 2 : 6, bottom: this.embedded ? 8 : 10 })

          this.ruleList()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.embedded ? Color.Transparent : themePageBackground())

      if (!this.embedded) {
        SettingsSubToolbar({
          title: uiText('Secondary filters'),
          onBack: this.onBack
        })
        .zIndex(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.embedded ? Color.Transparent : themePageBackground())
  }
}

@Component
struct FilterRuleCard {
  @Prop compact: boolean = false;
  @Prop ruleEnabled: boolean = true;
  @Prop modeLabel: string = '';
  @Prop displayText: string = '';
  @Prop firstInGroup: boolean = false;
  @Prop lastInGroup: boolean = false;
  onToggle: () => void = () => {};
  onRemove: () => void = () => {};

  build() {
    Column() {
      Row({ space: 8 }) {
        Text(this.modeLabel)
          .fontSize(11)
          .fontColor(themeSecondaryText())
          .maxLines(1)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(themeFieldBackground())
          .borderRadius(uiRadius(10))
        Text(this.displayText)
          .fontSize(15)
          .fontWeight(this.ruleEnabled ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.ruleEnabled ? themePrimaryText() : themeMutedText())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.ruleEnabled })
          .width(uiSwitchWidth())
          .height(uiSwitchHeight())
          .selectedColor(themePrimaryColor())
          .switchPointColor(Color.White)
          .accessibilityText(this.modeLabel + ' ' + this.displayText)
          .onChange((enabled: boolean) => {
            if (enabled !== this.ruleEnabled) {
              this.onToggle();
            }
          })

        Button({ type: ButtonType.Normal, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(20)
            .fontColor([uiMaterialForegroundColor(themeDangerText())])
        }
        .width(38)
        .height(38)
        .padding(0)
        .borderRadius(uiRadius(19))
        .backgroundColor(uiMaterialBackground(themeSurfaceVariant()))
        .backgroundEffect(uiTransparentButtonBackgroundEffect())
        .systemMaterial(uiButtonMaterial())
        .onClick(() => {
          this.onRemove();
        })
      }
      .width('100%')
      .height(this.compact ? 48 : 54)
      .padding({ left: 12, right: 12 })

      if (!this.lastInGroup) {
        Divider()
          .color(themeDividerColor())
          .strokeWidth(0.5)
          .margin({ left: 14, right: 14 })
      }
    }
    .width('100%')
    .backgroundColor(uiListItemBackground(themeSurface()))
    .borderRadius({
      topLeft: this.firstInGroup ? uiRadius(16) : 0,
      topRight: this.firstInGroup ? uiRadius(16) : 0,
      bottomLeft: this.lastInGroup ? uiRadius(16) : 0,
      bottomRight: this.lastInGroup ? uiRadius(16) : 0
    })
    .clip(true)
  }
}

@Component
struct EmptyFilterCard {
  build() {
    Column({ space: 8 }) {
      Text(uiText('No filters'))
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(themePrimaryText())
      Text(uiText('Add a filter rule above to hide matching galleries from lists.'))
        .fontSize(13)
        .fontColor(themeSecondaryText())
        .textAlign(TextAlign.Center)
        .lineHeight(19)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 28, bottom: 28 })
    .backgroundColor(uiListItemBackground(themeSurface()))
    .borderRadius(uiRadius(16))
  }
}

function cloneFilterRules(rules: FilterRule[]): FilterRule[] {
  const next: FilterRule[] = [];
  for (let i = 0; i < rules.length; i++) {
    next.push({
      id: rules[i].id,
      mode: rules[i].mode,
      text: rules[i].text,
      enabled: rules[i].enabled
    });
  }
  return next;
}

function cloneSuggestions(suggestions: SearchSuggestionItem[]): SearchSuggestionItem[] {
  const result: SearchSuggestionItem[] = [];
  for (let i = 0; i < suggestions.length; i++) {
    result.push({
      kind: suggestions[i].kind,
      title: suggestions[i].title,
      subtitle: suggestions[i].subtitle,
      query: suggestions[i].query,
      translated: suggestions[i].translated,
      namespace: suggestions[i].namespace
    });
  }
  return result;
}

function activeFilterTagText(text: string): string {
  const trimmed = text.trim();
  const colon = trimmed.indexOf(':');
  return colon < 0 ? trimmed : trimmed.substring(colon + 1).trim();
}

function supportedPanelMode(mode: number): number {
  if (mode === FILTER_MODE_TITLE || mode === FILTER_MODE_UPLOADER || mode === FILTER_MODE_TAG ||
    mode === FILTER_MODE_RATING || mode === FILTER_MODE_PAGES) {
    return mode;
  }
  return FILTER_MODE_TITLE;
}

function formatTagRuleText(text: string): string {
  const original = text.trim();
  if (original.length === 0 || !shouldShowTagTranslations()) {
    return original;
  }
  const parts = splitFilterTagText(original);
  const translated = ehTagTranslationStore.translate(parts.namespace, parts.tag);
  const fallback = translated.length > 0 ? translated : ehTagTranslationStore.translate('', parts.tag);
  if (fallback.length === 0) {
    return original;
  }
  return fallback + ' (' + original + ')';
}

interface FilterTagParts {
  namespace: string;
  tag: string;
}

function splitFilterTagText(text: string): FilterTagParts {
  const colon = text.indexOf(':');
  if (colon > 0 && colon < text.length - 1) {
    return {
      namespace: text.substring(0, colon).trim(),
      tag: text.substring(colon + 1).trim()
    };
  }
  return {
    namespace: '',
    tag: text.trim()
  };
}
