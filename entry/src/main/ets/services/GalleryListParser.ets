import { GalleryCategory, GalleryInfo } from '../model/GalleryModels';
import { decodeHtmlEntities } from '../shared/HtmlEntitySupport';
import { hasPersonalRatingClass } from './GalleryRatingSupport';
import { inferSimpleLanguage, languageTagFromText } from './GalleryApiParser';

export enum GalleryListDisplayMode {
  Unknown = 'unknown',
  Minimal = 'minimal',
  MinimalPlus = 'minimal+',
  Compact = 'compact',
  Extended = 'extended',
  Thumbnail = 'thumbnail'
}

export interface GalleryListParseResult {
  displayMode: GalleryListDisplayMode;
  pages: number;
  nextPage: number;
  nextUrl: string;
  endReached: boolean;
  resultCount: string;
  galleries: GalleryInfo[];
  favoriteCategories: FavoriteCategoryInfo[];
  warning: string;
}

export interface FavoriteCategoryInfo {
  favCat: number;
  name: string;
  count: number;
}

const DETAIL_LINK_PATTERN: RegExp = /(?:https?:\/\/(?:e-hentai\.org|exhentai\.org))?\/g\/(\d+)\/([A-Za-z0-9]+)\//;
const PAGE_COUNT_PATTERN: RegExp = /(\d+)\s+pages?/i;
const RATING_TEXT_PATTERN: RegExp = /(?:title|alt)=["'](?:Average:|Rating:)?\s*([0-5](?:\.\d+)?)["']/i;
const RATING_STYLE_PATTERN: RegExp = /-?(\d+)px/g;
const FAVORITE_SLOT_PATTERN: RegExp = /background-color:\s*rgba\((\d+),\s*(\d+),\s*(\d+),/i;
const RESULT_COUNT_PATTERN: RegExp = /(?:Found|Showing)\s+([^<]+?)\s+results/i;
const NEXT_PAGE_PATTERN: RegExp = /[?&](?:page|next)=(\d+)/;
const FAVORITE_SLOT_RGB: string[][] = [
  ['0', '0', '0'],
  ['240', '0', '0'],
  ['240', '160', '0'],
  ['208', '208', '0'],
  ['0', '128', '0'],
  ['144', '240', '64'],
  ['64', '176', '240'],
  ['0', '0', '240'],
  ['80', '0', '128'],
  ['224', '128', '224']
];

export function parseGalleryList(body: string): GalleryListParseResult {
  const galleries: GalleryInfo[] = [];
  const displayMode = detectDisplayMode(body);
  const rows: string[] = splitGalleryRows(body, displayMode);
  for (let i = 0; i < rows.length; i++) {
    const gallery = parseGalleryInfo(rows[i], displayMode);
    if (gallery !== null) {
      galleries.push(gallery);
    }
  }

  const nextUrl = parseNextUrl(body);
  const warning = galleries.length === 0 ? parseWarning(body) : '';
  return {
    displayMode: displayMode,
    pages: parsePages(body),
    nextPage: parseNextPage(nextUrl),
    nextUrl: nextUrl,
    endReached: nextUrl.length === 0 &&
      (warning === 'No hits found' || warning === 'No watched tags' ||
        (galleries.length > 0 && hasDisabledNextControl(body))),
    resultCount: parseResultCount(body),
    galleries: galleries,
    favoriteCategories: parseFavoriteCategories(body),
    warning: warning
  };
}

function detectDisplayMode(body: string): GalleryListDisplayMode {
  const selected = /<option\b[^>]+value=["']([^"']+)["'][^>]*selected=["']selected["'][^>]*>/i.exec(body);
  if (selected !== null) {
    const selectedValue = selected[1].toLowerCase();
    if (selectedValue === 'm') {
      return GalleryListDisplayMode.Minimal;
    }
    if (selectedValue === 'p') {
      return GalleryListDisplayMode.MinimalPlus;
    }
    if (selectedValue === 'l') {
      return GalleryListDisplayMode.Compact;
    }
    if (selectedValue === 'e') {
      return GalleryListDisplayMode.Extended;
    }
    if (selectedValue === 't') {
      return GalleryListDisplayMode.Thumbnail;
    }
  }

  const itgClass = parseItgClass(body);
  if (hasClass(itgClass, 'gltm')) {
    return GalleryListDisplayMode.Minimal;
  }
  if (hasClass(itgClass, 'gltc')) {
    return GalleryListDisplayMode.Compact;
  }
  if (hasClass(itgClass, 'glte')) {
    return GalleryListDisplayMode.Extended;
  }
  if (hasClass(itgClass, 'gld')) {
    return GalleryListDisplayMode.Thumbnail;
  }

  if (/<div[^>]+class=["'][^"']*\bgl1t\b[^"']*["'][^>]*>/i.test(body)) {
    return GalleryListDisplayMode.Thumbnail;
  }
  if (/<td[^>]+class=["'][^"']*\bgl1c\b[^"']*["'][^>]*>/i.test(body)) {
    return GalleryListDisplayMode.Compact;
  }
  if (/<td[^>]+class=["'][^"']*\bgl1e\b[^"']*["'][^>]*>/i.test(body)) {
    return GalleryListDisplayMode.Extended;
  }
  if (/<td[^>]+class=["'][^"']*\bgl1m\b[^"']*["'][^>]*>/i.test(body)) {
    return GalleryListDisplayMode.Minimal;
  }
  return GalleryListDisplayMode.Unknown;
}

function splitGalleryRows(body: string, displayMode: GalleryListDisplayMode): string[] {
  if (displayMode === GalleryListDisplayMode.Thumbnail) {
    return splitThumbnailRows(body);
  }

  const tableRows = splitTableRows(body, displayMode);
  if (tableRows.length > 0 || displayMode !== GalleryListDisplayMode.Unknown) {
    return tableRows;
  }
  return splitThumbnailRows(body);
}

function splitTableRows(body: string, displayMode: GalleryListDisplayMode): string[] {
  const rows: string[] = [];
  const tableStart = findItgTableStart(body, displayMode);
  const tableBlock = tableStart < 0 ? '' : findFirstTagBlock(body.substring(tableStart), 'table');
  const source = tableBlock.length > 0 ? tableBlock : body;
  let index = 0;
  while (index < source.length) {
    const start = source.substring(index).search(/<tr\b/i);
    if (start < 0) {
      break;
    }
    const absoluteStart = index + start;
    const row = findFirstTagBlock(source.substring(absoluteStart), 'tr');
    if (row.length === 0) {
      break;
    }
    if (row.indexOf('/g/') >= 0 && row.indexOf('<th') < 0) {
      rows.push(row);
    }
    index = absoluteStart + row.length;
  }
  return rows;
}

function splitThumbnailRows(body: string): string[] {
  const starts: number[] = [];
  const rows: string[] = [];
  const pattern = /<div[^>]+class=["'][^"']*\b(?:gl1t|gl1c|gl1e)\b[^"']*["'][^>]*>/gi;
  let match: RegExpExecArray | null = pattern.exec(body);
  while (match !== null) {
    starts.push(match.index);
    match = pattern.exec(body);
  }

  for (let i = 0; i < starts.length; i++) {
    const start = starts[i];
    const end = i + 1 < starts.length ? starts[i + 1] : findThumbnailEnd(body, start);
    const row = body.substring(start, end);
    if (row.indexOf('/g/') >= 0) {
      rows.push(row);
    }
  }
  return rows;
}

function findItgTableStart(body: string, displayMode: GalleryListDisplayMode): number {
  const modeClass = tableClassForMode(displayMode);
  if (modeClass.length > 0) {
    const modePattern = new RegExp("<table[^>]+class=[\"'][^\"']*\\bitg\\b[^\"']*\\b" + modeClass + "\\b[^\"']*[\"'][^>]*>", 'i');
    const modeMatch = modePattern.exec(body);
    if (modeMatch !== null) {
      return modeMatch.index;
    }
  }

  const match = /<table[^>]+class=["'][^"']*\bitg\b[^"']*["'][^>]*>/i.exec(body);
  return match === null ? -1 : match.index;
}

function parseItgClass(body: string): string {
  const table = /<(?:table|div)[^>]+class=["']([^"']*\bitg\b[^"']*)["'][^>]*>/i.exec(body);
  return table === null ? '' : table[1];
}

function tableClassForMode(displayMode: GalleryListDisplayMode): string {
  if (displayMode === GalleryListDisplayMode.Minimal || displayMode === GalleryListDisplayMode.MinimalPlus) {
    return 'gltm';
  }
  if (displayMode === GalleryListDisplayMode.Compact) {
    return 'gltc';
  }
  if (displayMode === GalleryListDisplayMode.Extended) {
    return 'glte';
  }
  return '';
}

function findThumbnailEnd(body: string, start: number): number {
  const footer = body.indexOf('<table class="ptb"', start);
  return footer > start ? footer : body.length;
}

function parseGalleryInfo(row: string, displayMode: GalleryListDisplayMode): GalleryInfo | null {
  const link = DETAIL_LINK_PATTERN.exec(row);
  if (link === null) {
    return null;
  }

  const gid = parseIntSafe(link[1], 0);
  if (gid === 0) {
    return null;
  }

  const posted = parsePosted(row, gid);
  const title = parseTitle(row);
  const simpleTags = parseSimpleTags(row);
  return {
    gid: gid,
    token: link[2],
    title: title,
    thumb: parseThumb(row),
    category: parseCategory(row),
    posted: posted.text,
    uploader: parseUploader(row, displayMode),
    rating: parseRating(row),
    rated: parseRated(row),
    simpleLanguage: inferSimpleLanguage(simpleTags, title),
    simpleTags: simpleTags,
    pages: parseItemPages(row),
    thumbWidth: parseThumbWidth(row),
    thumbHeight: parseThumbHeight(row),
    favoriteSlot: posted.favoriteSlot,
    tagList: parseTagList(row)
  };
}

function parseTitle(row: string): string {
  const linkTitle = /<([a-z0-9]+)[^>]+class=["'][^"']*\bglink\b[^"']*["'][^>]*>([\s\S]*?)<\/\1>/i.exec(row);
  if (linkTitle !== null) {
    return cleanText(linkTitle[2]);
  }

  const thumbnailTitle = /<div[^>]+class=["'][^"']*\bgl4t\b[^"']*\bglname\b[^"']*["'][^>]*>([\s\S]*?)<\/div>/i.exec(row);
  if (thumbnailTitle !== null) {
    return cleanText(thumbnailTitle[1]);
  }

  const nameTitle = /<div[^>]+class=["'][^"']*\bglname\b[^"']*["'][^>]*>([\s\S]*?)<\/div>/i.exec(row);
  if (nameTitle !== null) {
    return cleanText(nameTitle[1]);
  }

  const titleAttr = /title=["']([^"']+)["']/i.exec(row);
  if (titleAttr !== null) {
    return decodeHtml(titleAttr[1]).trim();
  }
  return 'Untitled';
}

function parseThumb(row: string): string {
  const dataSrc = /data-src=["']([^"']+)["']/i.exec(row);
  if (dataSrc !== null) {
    return decodeHtml(dataSrc[1]);
  }

  const src = /<img[^>]+src=["']([^"']+)["']/i.exec(row);
  return src === null ? '' : decodeHtml(src[1]);
}

function parseCategory(row: string): number {
  const category = /class=["'][^"']*(?:\bcn\b|\bcs\b)[^"']*["'][^>]*>([^<]+)</i.exec(row);
  if (category !== null) {
    return categoryNameToValue(cleanText(category[1]));
  }

  const minimalCategory = findClassBlock(row, 'gl1m');
  if (minimalCategory.length > 0) {
    const text = cleanText(minimalCategory);
    if (text.length > 0) {
      return categoryNameToValue(text);
    }
  }
  return GalleryCategory.Unknown;
}

function parseUploader(row: string, displayMode: GalleryListDisplayMode): string {
  const uploader = /\/uploader\/[^"']+["'][^>]*>([\s\S]*?)<\/a>/i.exec(row);
  if (uploader !== null) {
    return cleanText(uploader[1]);
  }

  const glhide = findClassBlock(row, 'glhide');
  const fromGlhide = parseFirstLinkText(glhide);
  if (fromGlhide.length > 0) {
    return fromGlhide;
  }

  const gl3e = findClassBlock(row, 'gl3e');
  const gl3eChildren = childDivs(gl3e);
  if (gl3eChildren.length > 3) {
    return parseFirstLinkText(gl3eChildren[3]);
  }

  const gl5m = findClassBlock(row, 'gl5m');
  const gl5mChildren = childDivs(gl5m);
  for (let i = 0; i < gl5mChildren.length; i++) {
    const fromGl5m = parseFirstLinkText(gl5mChildren[i]);
    if (fromGl5m.length > 0) {
      return fromGl5m;
    }
  }

  if (displayMode === GalleryListDisplayMode.Compact) {
    const gl4c = findClassBlock(row, 'gl4c');
    const fromGl4c = parseFirstLinkText(gl4c);
    if (fromGl4c.length > 0) {
      return fromGl4c;
    }
  }
  return '';
}

function parseRating(row: string): number {
  const ir = findClassBlock(row, 'ir');
  const source = ir.length > 0 ? ir : row;
  const rating = RATING_TEXT_PATTERN.exec(source);
  if (rating !== null) {
    return parseFloatSafe(rating[1], -1);
  }

  const style = parseAttribute(source, 'style');
  if (style.length === 0) {
    return -1;
  }
  const numbers: number[] = [];
  let match: RegExpExecArray | null = RATING_STYLE_PATTERN.exec(style);
  while (match !== null) {
    numbers.push(parseIntSafe(match[1], -1));
    match = RATING_STYLE_PATTERN.exec(style);
  }
  if (numbers.length < 2 || numbers[0] < 0 || numbers[1] < 0) {
    return -1;
  }

  let value = 5 - Math.floor(numbers[0] / 16);
  if (numbers[1] === 21) {
    value -= 0.5;
  }
  if (value < 0 || value > 5) {
    return -1;
  }
  return value;
}

function parseRated(row: string): boolean {
  const ir = findClassBlock(row, 'ir');
  return hasPersonalRatingClass(ir);
}

function parseSimpleTags(row: string): string[] {
  const tags: string[] = [];
  const seen: Set<string> = new Set();
  const pattern = /(?:title|data-title)=["']([^"']+:[^"']+)["']/gi;
  let match: RegExpExecArray | null = pattern.exec(row);
  while (match !== null) {
    pushSimpleTag(tags, seen, decodeHtml(match[1]));
    match = pattern.exec(row);
  }

  const visiblePattern = /<div[^>]+class=["'][^"']*\b(?:gt|gtl|gtw)\b[^"']*["'][^>]*>([\s\S]*?)<\/div>/gi;
  match = visiblePattern.exec(row);
  while (match !== null) {
    const text = cleanText(match[1]).toLowerCase();
    const namespaced = text.indexOf(':') >= 0 ? text : languageTagFromText(text);
    if (namespaced.length > 0) {
      pushSimpleTag(tags, seen, namespaced);
    }
    match = visiblePattern.exec(row);
  }
  return tags;
}

function pushSimpleTag(tags: string[], seen: Set<string>, tag: string): void {
  const normalized = tag.trim();
  const key = normalized.toLowerCase();
  if (normalized.length === 0 || seen.has(key)) {
    return;
  }
  seen.add(key);
  tags.push(normalized);
}

function parseTagList(row: string): string[] {
  const tags: string[] = [];
  const pattern = /class=["'](?:gt|gtl)["'][^>]*title=["']([^"']+)["']/gi;
  let match: RegExpExecArray | null = pattern.exec(row);
  while (match !== null) {
    tags.push(decodeHtml(match[1]));
    match = pattern.exec(row);
  }
  return tags;
}

function parseItemPages(row: string): number {
  const glhide = findClassBlock(row, 'glhide');
  const glhidePages = PAGE_COUNT_PATTERN.exec(glhide);
  if (glhidePages !== null) {
    return parseIntSafe(glhidePages[1], 0);
  }

  const gl3e = findClassBlock(row, 'gl3e');
  const gl3eChildren = childDivs(gl3e);
  if (gl3eChildren.length > 4) {
    const pages = PAGE_COUNT_PATTERN.exec(gl3eChildren[4]);
    if (pages !== null) {
      return parseIntSafe(pages[1], 0);
    }
  }

  const gl5t = findClassBlock(row, 'gl5t');
  const gl5tPages = PAGE_COUNT_PATTERN.exec(gl5t);
  if (gl5tPages !== null) {
    return parseIntSafe(gl5tPages[1], 0);
  }

  const gl5m = findClassBlock(row, 'gl5m');
  const gl5mPages = PAGE_COUNT_PATTERN.exec(gl5m);
  if (gl5mPages !== null) {
    return parseIntSafe(gl5mPages[1], 0);
  }

  const gl4c = findClassBlock(row, 'gl4c');
  const gl4cPages = PAGE_COUNT_PATTERN.exec(gl4c);
  if (gl4cPages !== null) {
    return parseIntSafe(gl4cPages[1], 0);
  }

  const glthumb = findClassBlock(row, 'glthumb');
  const glthumbPages = PAGE_COUNT_PATTERN.exec(glthumb);
  if (glthumbPages !== null) {
    return parseIntSafe(glthumbPages[1], 0);
  }

  const pages = PAGE_COUNT_PATTERN.exec(row);
  return pages === null ? 0 : parseIntSafe(pages[1], 0);
}

function parseThumbWidth(row: string): number {
  const size = parseThumbSize(row);
  return size === null ? 0 : parseIntSafe(size[2], 0);
}

function parseThumbHeight(row: string): number {
  const size = parseThumbSize(row);
  return size === null ? 0 : parseIntSafe(size[1], 0);
}

function parseThumbSize(row: string): RegExpExecArray | null {
  const img = /<img[^>]+style=["']([^"']+)["']/i.exec(row);
  if (img !== null) {
    const imgSize = /height:\s*(\d+)px;\s*width:\s*(\d+)px/i.exec(img[1]);
    if (imgSize !== null) {
      return imgSize;
    }
  }
  return /height:\s*(\d+)px;\s*width:\s*(\d+)px/i.exec(row);
}

interface PostedInfo {
  text: string;
  favoriteSlot: number;
}

function parsePosted(row: string, gid: number): PostedInfo {
  const id = 'posted_' + gid.toString();
  const blockPattern = new RegExp("<[^>]+id=[\"']" + escapeRegExp(id) + "[\"'][^>]*>[\\s\\S]*?<\\/[^>]+>", 'i');
  const block = blockPattern.exec(row);
  if (block === null) {
    return { text: '', favoriteSlot: -2 };
  }

  return {
    text: cleanText(block[0]),
    favoriteSlot: parseFavoriteSlot(parseAttribute(block[0], 'style'))
  };
}

function hasClass(classValue: string, className: string): boolean {
  return new RegExp("(^|\\s)" + escapeRegExp(className) + "(\\s|$)", 'i').test(classValue);
}

function parseFavoriteSlot(style: string): number {
  const match = FAVORITE_SLOT_PATTERN.exec(style);
  if (match === null) {
    return -2;
  }

  for (let i = 0; i < FAVORITE_SLOT_RGB.length; i++) {
    const rgb = FAVORITE_SLOT_RGB[i];
    if (match[1] === rgb[0] && match[2] === rgb[1] && match[3] === rgb[2]) {
      return i;
    }
  }
  return -2;
}

function findClassBlock(source: string, className: string): string {
  const startPattern = new RegExp("<[^>]+class=[\"'][^\"']*\\b" + escapeRegExp(className) + "\\b[^\"']*[\"'][^>]*>", 'i');
  const start = startPattern.exec(source);
  if (start === null) {
    return '';
  }

  const openTag = start[0];
  const tagMatch = /^<([a-z0-9]+)/i.exec(openTag);
  if (tagMatch === null) {
    return openTag;
  }

  const tag = tagMatch[1].toLowerCase();
  if (isVoidTag(tag)) {
    return openTag;
  }

  const startIndex = start.index;
  const afterStart = start.index + openTag.length;
  const tagPattern = new RegExp("<\\/?" + tag + "\\b[^>]*>", 'gi');
  tagPattern.lastIndex = afterStart;
  let depth = 1;
  let match: RegExpExecArray | null = tagPattern.exec(source);
  while (match !== null) {
    if (match[0].indexOf('</') === 0) {
      depth--;
      if (depth === 0) {
        return source.substring(startIndex, match.index + match[0].length);
      }
    } else if (!/\/>$/.test(match[0])) {
      depth++;
    }
    match = tagPattern.exec(source);
  }
  return source.substring(startIndex);
}

function childDivs(source: string): string[] {
  const result: string[] = [];
  if (source.length === 0) {
    return result;
  }

  const outerStart = source.indexOf('>');
  const outerEnd = source.lastIndexOf('</');
  const inner = outerStart >= 0 && outerEnd > outerStart ? source.substring(outerStart + 1, outerEnd) : source;
  let index = 0;
  while (index < inner.length) {
    const start = inner.substring(index).search(/<div\b/i);
    if (start < 0) {
      break;
    }
    const absoluteStart = index + start;
    const block = findFirstTagBlock(inner.substring(absoluteStart), 'div');
    if (block.length === 0) {
      break;
    }
    result.push(block);
    index = absoluteStart + block.length;
  }
  return result;
}

export function parseFavoriteCategories(body: string): FavoriteCategoryInfo[] {
  const result: FavoriteCategoryInfo[] = [];
  const pattern = /<div\b[^>]*class=["'][^"']*\bfp\b[^"']*["'][^>]*>/gi;
  let match: RegExpExecArray | null = pattern.exec(body);
  while (match !== null && result.length < 10) {
    const block = findFirstTagBlock(body.substring(match.index), 'div');
    const children = childDivs(block);
    const slotMatch = /[?&]favcat=(\d+)(?=[&\s'"<>]|$)/i.exec(decodeHtml(match[0]));
    const slot = slotMatch === null ? -1 : parseIntSafe(slotMatch[1], -1);
    if (children.length >= 3 && slot >= 0 && slot <= 9 &&
      !result.some((item: FavoriteCategoryInfo) => item.favCat === slot)) {
      const name = cleanText(children[2]);
      const count = parseIntSafe(cleanText(children[0]), 0);
      if (name.length > 0) {
        result.push({
          favCat: slot,
          name: name,
          count: count
        });
      }
    }
    pattern.lastIndex = match.index + Math.max(block.length, match[0].length);
    match = pattern.exec(body);
  }
  return result;
}

function findFirstTagBlock(source: string, tag: string): string {
  const start = new RegExp("<" + tag + "\\b[^>]*>", 'i').exec(source);
  if (start === null) {
    return '';
  }

  const tagPattern = new RegExp("<\\/" + tag + "\\b[^>]*>|<" + tag + "\\b[^>]*>", 'gi');
  tagPattern.lastIndex = start.index + start[0].length;
  let depth = 1;
  let match: RegExpExecArray | null = tagPattern.exec(source);
  while (match !== null) {
    if (match[0].indexOf('</') === 0) {
      depth--;
      if (depth === 0) {
        return source.substring(start.index, match.index + match[0].length);
      }
    } else if (!/\/>$/.test(match[0])) {
      depth++;
    }
    match = tagPattern.exec(source);
  }
  return source.substring(start.index);
}

function parseFirstLinkText(source: string): string {
  const link = /<a\b[^>]*>([\s\S]*?)<\/a>/i.exec(source);
  return link === null ? '' : cleanText(link[1]);
}

function parseAttribute(source: string, name: string): string {
  const pattern = new RegExp("\\b" + escapeRegExp(name) + "=[\"']([^\"']*)[\"']", 'i');
  const match = pattern.exec(source);
  return match === null ? '' : decodeHtml(match[1]);
}

function isVoidTag(tag: string): boolean {
  return tag === 'img' || tag === 'br' || tag === 'hr' || tag === 'input' || tag === 'meta' || tag === 'link';
}

function parsePages(body: string): number {
  const pager = /class=["']ptt["'][\s\S]*?<\/table>/i.exec(body);
  if (pager === null) {
    if (body.indexOf('No hits found') >= 0) {
      return 0;
    }
    return -1;
  }

  const numbers: number[] = [];
  const pattern = />(\d+)</g;
  let match: RegExpExecArray | null = pattern.exec(pager[0]);
  while (match !== null) {
    numbers.push(parseIntSafe(match[1], 0));
    match = pattern.exec(pager[0]);
  }
  return numbers.length === 0 ? -1 : numbers[numbers.length - 1];
}

function parseNextPage(nextUrl: string): number {
  const match = NEXT_PAGE_PATTERN.exec(nextUrl);
  return match === null ? -1 : parseIntSafe(match[1], -1);
}

function parseNextUrl(body: string): string {
  const anchorPattern = /<a\b([^>]*)>([\s\S]*?)<\/a>/gi;
  let fallback = '';
  let hasNamedNext = false;
  let match: RegExpExecArray | null = anchorPattern.exec(body);
  while (match !== null) {
    const anchor = match[1];
    const id = parseAttribute(anchor, 'id').toLowerCase();
    const href = parseAttribute(anchor, 'href');
    const text = cleanText(match[2]).toLowerCase();
    const namedNext = id === 'unext' || id === 'dnext';
    hasNamedNext = hasNamedNext || namedNext;
    if (galleryNextHrefIsUsable(href) && !nextControlIsDisabled(anchor)) {
      if (namedNext) return href;
      if (fallback.length === 0 && (text === '>' || text === 'next')) fallback = href;
    }
    match = anchorPattern.exec(body);
  }
  return hasNamedNext ? '' : fallback;
}

function galleryNextHrefIsUsable(href: string): boolean {
  return href.length > 0 && !href.startsWith('#') && !href.toLowerCase().startsWith('javascript:');
}

function nextControlIsDisabled(attributes: string): boolean {
  return parseAttribute(attributes, 'aria-disabled').toLowerCase() === 'true' ||
    hasClass(parseAttribute(attributes, 'class'), 'ptdd') || /(?:^|\s)disabled(?:\s|=|$)/i.test(attributes);
}

function hasDisabledNextControl(body: string): boolean {
  const nextControls = /<(?:a|span|td|button)\b([^>]*\bid\s*=\s*["'](?:unext|dnext)["'][^>]*)>/gi;
  let match = nextControls.exec(body);
  while (match !== null) {
    const attributes = match[1];
    if (nextControlIsDisabled(attributes) ||
      (!galleryNextHrefIsUsable(parseAttribute(attributes, 'href')) && parseAttribute(attributes, 'onclick').length === 0)) {
      return true;
    }
    match = nextControls.exec(body);
  }
  return false;
}

function parseResultCount(body: string): string {
  const match = RESULT_COUNT_PATTERN.exec(cleanText(body));
  return match === null ? '' : match[1].trim();
}

export function galleryAccessWarning(body: string): string {
  const lower = body.toLowerCase();
  if (/\bip address (?:has been|is) temporarily banned\b/.test(lower)) {
    const duration = /\bban expires in\s+((?:\d+\s+(?:days?|hours?|minutes?|seconds?)(?:\s*(?:,|and)\s*)?)+)/i
      .exec(cleanText(body));
    return duration === null ? 'IP temporarily banned' : 'IP temporarily banned: ' +
      (duration[1].match(/\d+\s+(?:days?|hours?|minutes?|seconds?)/gi) ?? []).join(', ');
  }
  if (/\bip address (?:has been|is) banned\b/.test(lower)) {
    return 'IP banned';
  }
  if (lower.includes('this gallery is pining for the fjords') || lower.includes('this gallery has been removed')) {
    return 'Gallery removed';
  }
  if (lower.includes('this gallery is unavailable')) {
    return 'Gallery unavailable';
  }
  if (lower.includes('exceeded your image viewing limits') || lower.includes('509 bandwidth limit exceeded')) {
    return 'Image limit reached: wait for quota reset or use original site settings';
  }
  if (lower.includes('please wait') && lower.includes('seconds')) {
    return 'Server asked to wait before retrying';
  }
  if (/challenges\.cloudflare\.com|\/cdn-cgi\/challenge-platform\/|cf[_-]chl[_-]|checking your browser|<title>\s*just a moment/i
    .test(body)) {
    return 'Site verification required; use web sign in';
  }
  if (lower.includes('content warning') || lower.includes('(and if you choose to ignore this warning')) {
    return 'Content warning page returned; retry after Cookie refresh';
  }
  if (lower.includes('sadpanda.jpg') ||
    (lower.includes('ipb_member_id') && /\blog[ -]?in\b|\bsign[ -]?in\b/.test(lower))) {
    return 'Login or Cookie required';
  }
  return '';
}

function parseWarning(body: string): string {
  const accessWarning = galleryAccessWarning(body);
  if (accessWarning.length > 0) {
    return accessWarning;
  }
  if (body.indexOf('No hits found') >= 0) {
    return 'No hits found';
  }
  if (body.indexOf('You do not have any watched tags') >= 0) {
    return 'No watched tags';
  }
  if (body.trim().length === 0) {
    return 'The server returned an empty response';
  }
  if (body.indexOf('<') < 0) {
    return 'Response is not HTML; check content encoding or network interception';
  }
  return 'No gallery rows parsed';
}

function categoryNameToValue(name: string): number {
  const normalized = name.toLowerCase().replace(/\s+/g, '');
  if (normalized === 'misc') {
    return GalleryCategory.Misc;
  }
  if (normalized === 'doujinshi') {
    return GalleryCategory.Doujinshi;
  }
  if (normalized === 'manga') {
    return GalleryCategory.Manga;
  }
  if (normalized === 'artistcg' || normalized === 'artistcgsets') {
    return GalleryCategory.ArtistCg;
  }
  if (normalized === 'gamecg' || normalized === 'gamecgsets') {
    return GalleryCategory.GameCg;
  }
  if (normalized === 'imageset' || normalized === 'imagesets') {
    return GalleryCategory.ImageSet;
  }
  if (normalized === 'cosplay') {
    return GalleryCategory.Cosplay;
  }
  if (normalized === 'asianporn') {
    return GalleryCategory.AsianPorn;
  }
  if (normalized === 'non-h') {
    return GalleryCategory.NonH;
  }
  if (normalized === 'western') {
    return GalleryCategory.Western;
  }
  return GalleryCategory.Unknown;
}

function cleanText(value: string): string {
  return decodeHtml(value.replace(/<[^>]+>/g, ' ')).replace(/\s+/g, ' ').trim();
}

function decodeHtml(value: string): string {
  return decodeHtmlEntities(value);
}

function parseIntSafe(value: string, fallback: number): number {
  const parsed = Number.parseInt(value);
  return Number.isNaN(parsed) ? fallback : parsed;
}

function parseFloatSafe(value: string, fallback: number): number {
  const parsed = Number.parseFloat(value);
  return Number.isNaN(parsed) ? fallback : parsed;
}

function escapeRegExp(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}
