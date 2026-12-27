import { GalleryComment } from '../../model/GalleryModels';
import { ehTranslationService } from '../../services/EhTranslationService';
import { ehCommentBlacklistStore } from '../../services/EhCommentBlacklistStore';
import {
  LANGUAGE_REVISION_KEY,
  getAbilityContext,
  plainTextFromHtml,
  shouldUseChineseUi,
  uiText
} from '../../shared/EhShared';
import {
  themeAccentTextColor,
  themeDangerText,
  themeInactiveActionText,
  themePrimaryText,
  themeSecondaryText,
  themeSelectedButtonColor,
  themeSelectedButtonTextColor,
  themeSuccessText,
  themeSurface,
  themeSurfaceVariant
} from '../../shared/EhTheme';
import { uiButtonMaterial, uiTransparentButtonBackgroundEffect, uiMaterialForegroundColor, uiRadius,
  uiMaterialBackground, uiTintedButtonMaterial
} from '../../shared/EhUiStyle';

interface CommentTextSegment {
  text: string;
  url: string;
}

const COMMENT_URL_PATTERN: RegExp = /(https?:\/\/[^\s<>"']+|magnet:\?[^\s<>"']+)/gi;
const COMMENT_DATE_PATTERN: RegExp = /^(\d{1,2})\s+([A-Za-z]+)\s+(\d{4}),\s+(\d{1,2}):(\d{2})$/;
const COMMENT_MONTHS: string[] = [
  'january', 'february', 'march', 'april', 'may', 'june',
  'july', 'august', 'september', 'october', 'november', 'december'
];

function chineseCommentPostedText(posted: string): string {
  if (!shouldUseChineseUi()) {
    return posted;
  }
  const match = COMMENT_DATE_PATTERN.exec(posted.trim());
  if (match === null) {
    return posted;
  }
  const month = COMMENT_MONTHS.indexOf(match[2].toLowerCase());
  const day = Number.parseInt(match[1]);
  const year = Number.parseInt(match[3]);
  const hour = Number.parseInt(match[4]);
  const minute = Number.parseInt(match[5]);
  if (month < 0 || Number.isNaN(day) || Number.isNaN(year) || Number.isNaN(hour) || Number.isNaN(minute)) {
    return posted;
  }
  const hourText = hour < 10 ? '0' + hour.toString() : hour.toString();
  const minuteText = minute < 10 ? '0' + minute.toString() : minute.toString();
  return year.toString() + '年' + (month + 1).toString() + '月' + day.toString() + '日 ' +
    hourText + ':' + minuteText;
}

function scoreText(score: number): string {
  return score > 0 ? '+' + score.toString() : score.toString();
}

function scoreColor(score: number): string {
  if (score > 0) {
    return themeSuccessText();
  }
  if (score < 0) {
    return themeDangerText();
  }
  return themeSecondaryText();
}

function commentPlainTextFromHtml(html: string): string {
  const withAnchorUrls = html.replace(/<a[^>]+href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi,
    (_all: string, href: string, label: string): string => {
      const text = plainTextFromHtml(label);
      if (text.length === 0 || text === href) {
        return href;
      }
      return text + ' ' + href;
    });
  return plainTextFromHtml(withAnchorUrls);
}

function trimTrailingUrlPunctuation(url: string): string {
  let value = url;
  while (value.length > 0 && (value.endsWith('.') || value.endsWith(',') || value.endsWith(';') ||
    value.endsWith(')') || value.endsWith(']'))) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

function commentTextSegments(text: string): CommentTextSegment[] {
  const result: CommentTextSegment[] = [];
  COMMENT_URL_PATTERN.lastIndex = 0;
  let cursor = 0;
  let match: RegExpExecArray | null = COMMENT_URL_PATTERN.exec(text);
  while (match !== null) {
    if (match.index > cursor) {
      result.push({ text: text.substring(cursor, match.index), url: '' });
    }
    const rawUrl = match[0];
    const url = trimTrailingUrlPunctuation(rawUrl);
    result.push({ text: url, url: url });
    const trailing = rawUrl.substring(url.length);
    if (trailing.length > 0) {
      result.push({ text: trailing, url: '' });
    }
    cursor = match.index + rawUrl.length;
    match = COMMENT_URL_PATTERN.exec(text);
  }
  if (cursor < text.length) {
    result.push({ text: text.substring(cursor), url: '' });
  }
  if (result.length === 0) {
    result.push({ text: text, url: '' });
  }
  return result;
}

function openCommentUrl(url: string): void {
  const context = getAbilityContext();
  if (context === undefined || url.length === 0) {
    return;
  }
  context.startAbility({
    action: 'ohos.want.action.viewData',
    entities: ['entity.system.browsable'],
    uri: url,
    parameters: {
      'ohos.ability.params.showDefaultPicker': true
    }
  }).catch(() => {});
}

function isGalleryDetailUrl(url: string): boolean {
  return /(?:^https?:\/\/(?:e-hentai\.org|exhentai\.org)|^)\/g\/\d+\/[^\/?#]+\/?/i.test(url);
}

@Component
export struct CommentLinkedText {
  @Prop @Watch('onContentChanged') html: string = '';
  @Prop @Watch('onTranslationChanged') translateComment: boolean = false;
  @Prop @Watch('onTranslationPriorityChanged') translationPriority: number = 2;
  @Prop maxLines: number = 1000;
  @Prop openGalleryLinksInApp: boolean = false;
  @Prop selectable: boolean = true;
  onOpenGalleryLink: (url: string) => void = (_url: string) => {};
  onTapText: () => void = () => {};
  @State translatedText: string = '';
  private translationRequestVersion: number = 0;
  private cachedHtml: string | undefined = undefined;
  private sourceText: string = '';
  private sourceSegments: CommentTextSegment[] = [];
  private cachedTranslation: string = '';
  private translatedSegments: CommentTextSegment[] = [];

  aboutToAppear(): void {
    this.resetTranslation();
  }

  aboutToDisappear(): void {
    // Lazy rows can leave the component tree while translation is pending.
    this.translationRequestVersion++;
  }

  aboutToRecycle(): void {
    this.translationRequestVersion++;
  }

  aboutToReuse(): void {
    this.resetTranslation();
  }

  onContentChanged(): void {
    this.resetTranslation();
  }

  onTranslationChanged(): void {
    this.resetTranslation();
  }

  onTranslationPriorityChanged(): void {
    this.requestTranslationIfNeeded();
  }

  private resetTranslation(): void {
    this.refreshSourceText();
    this.translationRequestVersion++;
    this.translatedText = '';
    this.requestTranslationIfNeeded();
  }

  private requestTranslationIfNeeded(): void {
    if (!this.translateComment || this.translationPriority <= 0) {
      return;
    }
    if (this.translatedText.length > 0) {
      return;
    }
    this.refreshSourceText();
    const source = this.sourceText;
    if (source.length === 0) {
      return;
    }
    this.translationRequestVersion++;
    const version = this.translationRequestVersion;
    ehTranslationService.translateComment(source, this.translationPriority).then((translated: string) => {
      if (version === this.translationRequestVersion && this.translateComment) {
        this.translatedText = translated;
      }
    }).catch(() => {
      if (version === this.translationRequestVersion && this.translatedText.length === 0) {
        this.translatedText = '';
      }
    });
  }

  private refreshSourceText(): void {
    if (this.cachedHtml === this.html) {
      return;
    }
    this.cachedHtml = this.html;
    this.sourceText = commentPlainTextFromHtml(this.html);
    this.sourceSegments = commentTextSegments(this.sourceText);
  }

  private displaySegments(): CommentTextSegment[] {
    this.refreshSourceText();
    if (this.translateComment && this.translatedText.length > 0) {
      if (this.cachedTranslation !== this.translatedText) {
        this.cachedTranslation = this.translatedText;
        this.translatedSegments = commentTextSegments(this.translatedText);
      }
      return this.translatedSegments;
    }
    return this.sourceSegments;
  }

  build() {
    Text() {
      ForEach(this.displaySegments(), (segment: CommentTextSegment) => {
        Span(segment.text)
          .fontColor(segment.url.length > 0 ? themeAccentTextColor() : themePrimaryText())
          .decoration({
            type: segment.url.length > 0 ? TextDecorationType.Underline : TextDecorationType.None,
            color: themeAccentTextColor()
          })
          .onClick(() => {
            if (segment.url.length > 0) {
              if (this.openGalleryLinksInApp && isGalleryDetailUrl(segment.url)) {
                this.onOpenGalleryLink(segment.url);
              } else {
                openCommentUrl(segment.url);
              }
            } else if (!this.selectable) {
              this.onTapText();
            }
          })
      }, (segment: CommentTextSegment, index: number) => index.toString() + '-' + segment.text)
    }
    .fontSize(16)
    .fontColor(themePrimaryText())
    .lineHeight(24)
    .copyOption(CopyOptions.LocalDevice)
    .textSelectable(this.selectable ? TextSelectableMode.SELECTABLE_FOCUSABLE : TextSelectableMode.UNSELECTABLE)
    .draggable(false)
    .maxLines(this.maxLines)
    .textOverflow({ overflow: TextOverflow.Ellipsis })
    .width('100%')
  }
}

@Component
export struct CommentVoteButton {
  @Prop symbolIcon: Resource = $r('sys.symbol.arrow_up_circle');
  @Prop enabledValue: boolean = false;
  @Prop selected: boolean = false;
  onClickAction: () => void = () => {};

  private voteForeground(): ResourceColor {
    if (!this.enabledValue) {
      return themeInactiveActionText();
    }
    if (this.selected) {
      return themeSelectedButtonTextColor();
    }
    return uiMaterialForegroundColor(themePrimaryText());
  }

  private voteBackground(): ResourceColor {
    if (this.selected) {
      // Keep the selected fill visible on API 26 as well: uiMaterialBackground
      // clears the authored color there, and the button opts out of system
      // material, so a solid selected color cannot hide any material filter.
      return themeSelectedButtonColor();
    }
    return uiMaterialBackground(themeSurfaceVariant());
  }

  build() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      SymbolGlyph(this.symbolIcon)
        .fontSize(22)
        .fontColor([this.voteForeground()])
    }
      .height(36)
      .width(46)
      .backgroundColor(this.voteBackground())
      .opacity(this.enabledValue ? 1 : 0.56)
      .enabled(this.enabledValue)
      .padding(0)
      .borderRadius(uiRadius(5))
    .backgroundEffect(uiTransparentButtonBackgroundEffect())
    .systemMaterial(this.selected ? uiTintedButtonMaterial(themeSelectedButtonColor()) : uiButtonMaterial())
      .onClick(() => {
        this.onClickAction();
      })
  }
}

const EMPTY_GALLERY_COMMENT: GalleryComment = {
  id: '',
  user: '',
  posted: '',
  content: '',
  score: 0
};

@Reusable
@Component
export struct GalleryCommentRow {
  @Prop comment: GalleryComment = EMPTY_GALLERY_COMMENT;
  maxLines: number = 1000;
  compact: boolean = false;
  openGalleryLinksInApp: boolean = false;
  selectableText: boolean = true;
  rowClickable: boolean = false;
  @Prop translateComment: boolean = false;
  @Prop translationPriority: number = 2;
  @StorageProp(LANGUAGE_REVISION_KEY) languageRevision: number = 0;
  onVoteComment: (comment: GalleryComment, vote: number) => void = (_comment: GalleryComment, _vote: number) => {};
  onOpenGalleryLink: (url: string) => void = (_url: string) => {};
  onTapRow: () => void = () => {};
  onBlockUser: () => void = () => {};

  aboutToReuse(params: Record<string, Object>): void {
    if (params === undefined) {
      return;
    }
    if (typeof params.maxLines === 'number') {
      this.maxLines = params.maxLines;
    }
    if (typeof params.compact === 'boolean') {
      this.compact = params.compact;
    }
    if (typeof params.openGalleryLinksInApp === 'boolean') {
      this.openGalleryLinksInApp = params.openGalleryLinksInApp;
    }
    if (typeof params.selectableText === 'boolean') {
      this.selectableText = params.selectableText;
    }
    if (typeof params.rowClickable === 'boolean') {
      this.rowClickable = params.rowClickable;
    }
  }

  private activeComment(): GalleryComment {
    const current: GalleryComment | undefined = this.comment;
    return current !== undefined ? current : EMPTY_GALLERY_COMMENT;
  }

  private commentVoteState(): string {
    return this.activeComment().voteState ?? '';
  }

  private canVoteUp(): boolean {
    const current = this.activeComment();
    return current.id !== '0' && current.voteUpAble === true;
  }

  private canVoteDown(): boolean {
    const current = this.activeComment();
    return current.id !== '0' && current.voteDownAble === true;
  }

  private blockCommentUser(): void {
    const current = this.activeComment();
    if (!ehCommentBlacklistStore.addFromComment(current)) {
      this.showToast('This user is already blocked');
      return;
    }
    this.onBlockUser();
    this.showToast('User added to comment blacklist');
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: uiText(message) });
    } catch (error) {
    }
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Column() {
          Text(this.activeComment().user.length > 0 ? this.activeComment().user : uiText('Anonymous'))
            .fontSize(this.compact ? 13 : 14)
            .fontWeight(FontWeight.Medium)
            .fontColor(themePrimaryText())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(chineseCommentPostedText(this.activeComment().posted))
            .fontSize(11)
            .fontColor(themeSecondaryText())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(scoreText(this.activeComment().score))
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(scoreColor(this.activeComment().score))
          .margin({ right: 2 })
        if (!this.compact && this.activeComment().user.trim().length > 0) {
          Button({ type: ButtonType.Normal, stateEffect: true }) {
            SymbolGlyph($r('sys.symbol.xmark_circle'))
              .fontSize(21)
              .fontColor([uiMaterialForegroundColor(themeSecondaryText())])
          }
          .height(36)
          .width(40)
          .padding(0)
          .borderRadius(uiRadius(5))
          .backgroundColor(uiMaterialBackground(themeSurfaceVariant()))
    .backgroundEffect(uiTransparentButtonBackgroundEffect())
    .systemMaterial(uiButtonMaterial())
          .accessibilityDescription(uiText('Block user'))
          .onClick(() => {
            this.blockCommentUser();
          })
        }
        CommentVoteButton({
          symbolIcon: $r('sys.symbol.arrow_up_circle'),
          enabledValue: this.canVoteUp(),
          selected: this.activeComment().voteUpEd === true,
          onClickAction: () => {
            this.onVoteComment(this.activeComment(), 1);
          }
        })
        CommentVoteButton({
          symbolIcon: $r('sys.symbol.arrow_down_circle'),
          enabledValue: this.canVoteDown(),
          selected: this.activeComment().voteDownEd === true,
          onClickAction: () => {
            this.onVoteComment(this.activeComment(), -1);
          }
        })
      }
      .width('100%')
      .margin({ bottom: 8 })

      CommentLinkedText({
        html: this.activeComment().content,
        maxLines: this.maxLines,
        openGalleryLinksInApp: this.openGalleryLinksInApp,
        selectable: this.selectableText,
        translateComment: this.translateComment,
        translationPriority: this.translationPriority,
        onOpenGalleryLink: this.onOpenGalleryLink,
        onTapText: this.onTapRow
      })

      if (this.commentVoteState().length > 0) {
        Text(this.commentVoteState())
          .fontSize(11)
          .fontColor(themeSecondaryText())
          .margin({ top: 8 })
          .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(this.compact ? 10 : { left: 16, right: 16, top: 14, bottom: 14 })
    .backgroundColor(this.compact ? themeSurfaceVariant() : themeSurface())
    .borderRadius(this.compact ? uiRadius(6) : 0)
    .onClick(() => {
      if (this.rowClickable) {
        this.onTapRow();
      }
    })
  }
}
