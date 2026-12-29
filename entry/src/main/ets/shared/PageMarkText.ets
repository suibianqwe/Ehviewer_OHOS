export function pageMarkText(text: string): string {
  switch (text) {
    case 'Bookmark page': return '添加书签';
    case 'Remove page bookmark': return '移除书签';
    case 'Favorite page': return '收藏本页';
    case 'Unfavorite page': return '取消本页收藏';
    case 'Marked pages': return '本书标记';
    case 'Sync page marks via WebDAV': return '通过 WebDAV 同步页面标记';
    case 'Include page bookmarks, favorites and notes in data sync': return '数据同步包含单页书签、页面收藏和备注';
    case 'Page bookmarks': return '单页书签';
    case 'Page favorites': return '页面收藏';
    case 'Page bookmarked': return '已添加单页书签';
    case 'Page bookmark removed': return '已移除单页书签';
    case 'Page favorited': return '已收藏本页';
    case 'Page unfavorited': return '已取消本页收藏';
    case 'No marked pages': return '暂无标记页面';
    case 'Remove page and note?': return '移除标记并删除备注？';
    case 'Page note': return '页面备注';
    case 'Page unavailable': return '该页面暂时无法打开';
    default: return '';
  }
}
