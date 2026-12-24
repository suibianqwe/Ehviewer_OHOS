import { fileUri } from '@kit.CoreFileKit';
import { PageMark, pageMarks, PAGE_MARK_VERSION, pageMarkKey, markThumbnail } from '../services/PageMarkStore';
import { uiText } from '../shared/EhShared';
import { themeAccentTextColor, themePrimaryText, themeSecondaryText, themeSurface, themeFieldBackground } from '../shared/EhTheme';
import { uiDialogBlurOptions, uiDialogBlurStyle, uiDialogSurfaceBackground, uiDialogSurfaceRadius } from '../shared/EhUiStyle';

@Component
export struct PageMarkPanel {
  gid: number = 0;
  startFavorites: boolean = false;
  onOpen: (mark: PageMark) => void = () => {};
  onClose: () => void = () => {};
  @State items: PageMark[] = [];
  @State favorites: boolean = false;
  @State editing: string = '';
  @State pendingRemoval: string = '';
  @State note: string = '';
  @StorageProp(PAGE_MARK_VERSION) @Watch('refresh') version: number = 0;

  aboutToAppear(): void {
    this.favorites = this.startFavorites;
    const context = this.getUIContext().getHostContext();
    if (context) {
      pageMarks.load(context).then(() => { this.refresh(); }).catch(() => { this.failed(); });
    }
  }

  private refresh(): void {
    this.items = pageMarks.list(this.favorites, this.gid);
  }

  private failed(): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: uiText('Save failed') });
    } catch (_error) {
      // Window closed during the write.
    }
  }

  private thumbnail(item: PageMark): string {
    const context = this.getUIContext().getHostContext();
    return context ? fileUri.getUriFromPath(markThumbnail(context, item)) : '';
  }

  private update(item: PageMark, note?: string): void {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    this.editing = '';
    this.pendingRemoval = '';
    pageMarks.update(context, item, this.favorites, '', note).catch(() => { this.failed(); });
  }

  @Builder
  private tab(favorites: boolean) {
    Text(uiText(favorites ? 'Page favorites' : 'Page bookmarks'))
      .fontSize(16).fontWeight(FontWeight.Medium)
      .fontColor(this.favorites === favorites ? themeAccentTextColor() : themeSecondaryText())
      .height(44).padding({ left: 8, right: 8 })
      .onClick(() => {
        this.favorites = favorites;
        this.pendingRemoval = '';
        this.editing = '';
        this.refresh();
      })
  }

  @Builder
  private itemRow(item: PageMark) {
    Row({ space: 10 }) {
      Image(this.thumbnail(item)).width(54).height(72).borderRadius(6).objectFit(ImageFit.Cover)
        .backgroundColor(themeSurface()).onClick(() => { this.onOpen(item); })
      Column({ space: 4 }) {
        Text((item.index + 1).toString() + ' / ' + item.pages.toString())
          .fontSize(13).fontColor(themeAccentTextColor())
        Text(item.title).fontSize(14).fontColor(themePrimaryText()).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (item.note.length > 0) {
          Text(item.note).fontSize(12).fontColor(themeSecondaryText()).maxLines(2)
        }
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)
      .onClick(() => { this.onOpen(item); })
      SymbolGlyph($r('sys.symbol.square_and_pencil')).fontSize(18).fontColor([themeSecondaryText()])
        .padding(8).accessibilityText(uiText('Page note'))
        .onClick(() => {
          this.editing = pageMarkKey(item.gid, item.index);
          this.note = item.note;
        })
      SymbolGlyph(this.favorites ? $r('sys.symbol.heart') : $r('sys.symbol.bookmark'))
        .fontSize(18).fontColor([themeAccentTextColor()]).padding(8)
        .accessibilityText(uiText(this.favorites ? 'Unfavorite page' : 'Remove page bookmark'))
        .onClick(() => {
          if (!item.note || (item.favorite && item.bookmark)) {
            this.update(item);
          } else {
            this.pendingRemoval = pageMarkKey(item.gid, item.index);
            this.editing = '';
          }
        })
    }.width('100%').padding({ top: 6, bottom: 6 })
  }

  build() {
    Stack() {
      Row().width('100%').height('100%').backgroundColor('#55000000').onClick(this.onClose)
      Column() {
        Row() {
          this.tab(false)
          this.tab(true)
          Blank()
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(18).padding(10)
            .fontColor([themePrimaryText()]).onClick(this.onClose)
        }.width('100%')
        if (this.items.length === 0) {
          Text(uiText('No marked pages')).fontSize(15).fontColor(themeSecondaryText()).layoutWeight(1)
        } else {
          List() {
            ForEach(this.items, (item: PageMark) => {
              ListItem() {
                Column() {
                  this.itemRow(item)
                  if (this.pendingRemoval === pageMarkKey(item.gid, item.index)) {
                    Row({ space: 8 }) {
                      Text(uiText('Remove page and note?')).fontColor(themePrimaryText()).layoutWeight(1)
                      Button(uiText('Cancel')).onClick(() => { this.pendingRemoval = ''; })
                      Button(uiText('Delete')).onClick(() => { this.update(item); })
                    }
                  } else if (this.editing === pageMarkKey(item.gid, item.index)) {
                    Row({ space: 8 }) {
                      TextInput({ text: this.note, placeholder: uiText('Page note') })
                        .maxLength(120).backgroundColor(themeFieldBackground()).layoutWeight(1)
                        .onChange((value: string) => { this.note = value; })
                        .onSubmit(() => { this.update(item, this.note); })
                      Button(uiText('Save')).onClick(() => { this.update(item, this.note); })
                    }
                  }
                }
              }
            }, (item: PageMark) => pageMarkKey(item.gid, item.index) + ':' + item.updated.toString())
          }.layoutWeight(1).width('100%').scrollBar(BarState.Auto)
        }
      }
      .width('92%').height('76%').constraintSize({ maxWidth: 560, maxHeight: 720 })
      .padding(12).borderRadius(uiDialogSurfaceRadius()).backgroundColor(uiDialogSurfaceBackground())
      .backgroundBlurStyle(uiDialogBlurStyle(), uiDialogBlurOptions()).clip(true)
    }.width('100%').height('100%')
  }
}
