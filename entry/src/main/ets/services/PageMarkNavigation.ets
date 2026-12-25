import { ehHistoryStore } from './EhHistoryStore';
import { PageMark } from './PageMarkStore';
import { createDownloadReaderSessionState, findDetailDownloadItem } from './GalleryDetailSupport';
import { createReaderSessionState, readerSessionStore } from './ReaderSessionStore';
import { EhUrl } from './EhUrl';
import { ehSettingsStore } from './EhSettingsStore';
import { createDetailFromGallery, createEmptyDetail, createEmptyPage, getAbilityContext } from '../shared/EhShared';

export function openMarkedPage(mark: PageMark, onEmbedded: () => void, failed: () => void): void {
  const context = getAbilityContext();
  if (context === undefined) return;
  const downloaded = findDetailDownloadItem(mark.gid);
  const url = EhUrl.getGalleryDetailUrl(mark.gid, mark.token, 0, false, mark.site);
  if (downloaded !== null) {
    const session = createDownloadReaderSessionState(downloaded, mark.index, mark.site, url);
    if (session.pageIndex !== mark.index) {
      failed();
      return;
    }
    readerSessionStore.setSession(session);
  } else {
    if (!mark.token || mark.pageUrl.startsWith('ehviewer://')) {
      failed();
      return;
    }
    const history = ehHistoryStore.galleryForReader(mark.gid);
    const detail = history ? createDetailFromGallery(history) : createEmptyDetail();
    detail.gid = mark.gid;
    detail.token = mark.token;
    detail.title = mark.title;
    detail.pages = mark.pages;
    if (mark.pageUrl.length > 0) {
      detail.previewSet = [{ index: mark.index, pageUrl: mark.pageUrl, imageUrl: '',
        width: 0, height: 0, xOffset: 0, yOffset: 0 }];
    }
    const session = createReaderSessionState(detail, createEmptyPage(), 'Reader is ready', url, '', mark.site, mark.index);
    session.previewSize = Math.max(1, mark.previewSize);
    readerSessionStore.setSession(session);
  }
  if (ehSettingsStore.getValue('reader_standalone', 'On') !== 'On') {
    onEmbedded();
    return;
  }
  const bundleName = context.applicationInfo !== undefined && context.applicationInfo.name.length > 0 ?
    context.applicationInfo.name : 'yt.ehviewer.huawei';
  context.startAbility({ bundleName: bundleName, moduleName: 'entry', abilityName: 'ReaderAbility' })
    .catch(() => { failed(); });
}
