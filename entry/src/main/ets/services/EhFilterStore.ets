import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { GalleryInfo, GalleryTagGroup } from '../model/GalleryModels';
import { syncTombstoneStore } from './SyncTombstoneStore';
import { filterTombstoneKey } from './RemoteStorageSupport';

const PREFERENCES_NAME: string = 'ehviewer_filters';
const SYNC_SECTION_FILTERS: string = 'filters';
const VALUES_KEY: string = 'filters';

export const FILTER_MODE_TITLE: number = 0;
export const FILTER_MODE_UPLOADER: number = 1;
export const FILTER_MODE_TAG: number = 2;
export const FILTER_MODE_RATING: number = 4;
export const FILTER_MODE_PAGES: number = 5;
export const FILTER_RULE_REVISION_KEY: string = 'eh_filter_rule_revision';

const PAGE_RULE_PATTERN: RegExp = /^(?:(<=|>=|<|>|=)\s*)?(\d+)(?:\s*-\s*(\d+))?$/;
const PAGE_RANGE_PATTERN: RegExp = /^(\d*)\.\.(\d*)$/;

export interface PageFilterRange {
  minimum: string;
  maximum: string;
}

export function encodePageFilterRange(minimum: string, maximum: string): string | null {
  const lower = minimum.trim();
  const upper = maximum.trim();
  if (!/^\d*$/.test(lower) || !/^\d*$/.test(upper)) return null;
  const min = lower.length > 0 ? Number(lower) : 0;
  const max = upper.length > 0 ? Number(upper) : 0;
  if ((lower.length > 0 && (!Number.isSafeInteger(min) || min < 1)) ||
    (upper.length > 0 && (!Number.isSafeInteger(max) || max < 1)) ||
    (min > 0 && max > 0 && min > max)) return null;
  if (min === 0 && max === 0) return '';
  return (min > 0 ? min.toString() : '') + '..' + (max > 0 ? max.toString() : '');
}

export function isPageRangeRule(rule: FilterRule): boolean {
  return rule.mode === FILTER_MODE_PAGES && PAGE_RANGE_PATTERN.test(rule.text);
}

export function pageFilterRange(rules: FilterRule[]): PageFilterRange {
  let minimum = 0;
  let maximum = 0;
  for (const rule of rules) {
    if (rule.mode !== FILTER_MODE_PAGES || !rule.enabled) continue;
    const match = PAGE_RANGE_PATTERN.exec(rule.text);
    if (match === null) continue;
    minimum = Math.max(minimum, Number(match[1]));
    const upper = Number(match[2]);
    if (upper > 0) {
      maximum = maximum === 0 ? upper : Math.min(maximum, upper);
    }
  }
  return { minimum: minimum === 0 ? '' : minimum.toString(), maximum: maximum === 0 ? '' : maximum.toString() };
}

interface PageFilterCondition {
  operator: string;
  first: number;
  last: number;
}

function parsePageFilterRule(text: string): PageFilterCondition | null {
  const match = PAGE_RULE_PATTERN.exec(text.trim().replace(/≤/g, '<=').replace(/≥/g, '>=')
    .replace(/[–—]/g, '-').replace(/＜/g, '<').replace(/＞/g, '>').replace(/＝/g, '='));
  if (match === null) return null;
  const operator = match[1] ?? '';
  const first = Number(match[2]);
  const last = match[3] === undefined ? 0 : Number(match[3]);
  if (!Number.isSafeInteger(first) || first < 1) return null;
  if (match[3] !== undefined && (operator.length > 0 || !Number.isSafeInteger(last) || last < first)) return null;
  return { operator: operator, first: first, last: last };
}

export function normalizePageFilterRule(text: string): string {
  const range = PAGE_RANGE_PATTERN.exec(text.trim());
  if (range !== null) return encodePageFilterRange(range[1], range[2]) ?? '';
  const condition = parsePageFilterRule(text);
  if (condition === null) return '';
  const first = condition.first.toString();
  if (condition.last > 0 && condition.last !== condition.first) return first + '-' + condition.last.toString();
  return (condition.operator === '=' ? '' : condition.operator) + first;
}

function matchesPageFilterRule(pages: number, text: string): boolean {
  const range = PAGE_RANGE_PATTERN.exec(text);
  if (range !== null) {
    return !Number.isSafeInteger(pages) || pages < 1 ||
      (range[1].length > 0 && pages < Number(range[1])) ||
      (range[2].length > 0 && pages > Number(range[2]));
  }
  if (!Number.isSafeInteger(pages) || pages < 1) return false;
  const condition = parsePageFilterRule(text);
  if (condition === null) return false;
  if (condition.last > 0) return pages >= condition.first && pages <= condition.last;
  switch (condition.operator) {
    case '<': return pages < condition.first;
    case '<=': return pages <= condition.first;
    case '>': return pages > condition.first;
    case '>=': return pages >= condition.first;
    default: return pages === condition.first;
  }
}

export interface FilterRule {
  id: number;
  mode: number;
  text: string;
  enabled: boolean;
}

interface StoredFilterRule {
  id?: number;
  mode?: number;
  text?: string;
  enabled?: boolean;
}

export class EhFilterStore {
  private context: common.UIAbilityContext | undefined = undefined;
  private rules: FilterRule[] = [];
  private nextId: number = 1;
  private loaded: boolean = false;
  private ensurePromise: Promise<void> | null = null;

  getRules(): FilterRule[] {
    return cloneRules(this.rules);
  }

  setPageFilterRange(text: string): boolean {
    const range = text.length > 0 ? PAGE_RANGE_PATTERN.exec(text) : null;
    const normalized = range !== null ? encodePageFilterRange(range[1], range[2]) : null;
    if (text.length > 0 && (normalized === null || normalized.length === 0)) return false;

    const oldRules = this.rules.filter((rule: FilterRule) => rule.mode === FILTER_MODE_PAGES);
    if (oldRules.length === 0 && text.length === 0) return false;
    if (oldRules.length === 1 && oldRules[0].enabled && oldRules[0].text === normalized) return false;
    for (const rule of oldRules) {
      this.removeRule(rule.id);
    }
    if (normalized !== null) {
      this.addRule(FILTER_MODE_PAGES, normalized);
    }
    return true;
  }

  addRule(mode: number, text: string, enabled: boolean = true, recordClear: boolean = true): boolean {
    if (!isSupportedRuleMode(mode)) {
      return false;
    }
    const normalized = normalizeRuleText(mode, text);
    if (normalized.length === 0) {
      return false;
    }
    for (let i = 0; i < this.rules.length; i++) {
      if (this.rules[i].mode === mode && this.rules[i].text.toLowerCase() === normalized.toLowerCase()) {
        return false;
      }
    }
    this.rules.push({
      id: this.nextId++,
      mode: mode,
      text: normalized,
      enabled: PAGE_RANGE_PATTERN.test(normalized) && mode === FILTER_MODE_PAGES ? true : enabled
    });
    if (recordClear) {
      syncTombstoneStore.recordClear(this.context, SYNC_SECTION_FILTERS, filterTombstoneKey(mode, normalized));
    }
    return true;
  }

  removeRule(id: number): void {
    const next: FilterRule[] = [];
    let removedKey = '';
    for (let i = 0; i < this.rules.length; i++) {
      if (this.rules[i].id !== id) {
        next.push(cloneRule(this.rules[i]));
      } else {
        removedKey = filterTombstoneKey(this.rules[i].mode, this.rules[i].text);
      }
    }
    this.rules = next;
    if (removedKey.length > 0) {
      syncTombstoneStore.recordDeletion(this.context, SYNC_SECTION_FILTERS, removedKey);
    }
  }

  toggleRule(id: number): void {
    for (let i = 0; i < this.rules.length; i++) {
      if (this.rules[i].id === id) {
        if (isPageRangeRule(this.rules[i])) return;
        this.rules[i].enabled = !this.rules[i].enabled;
        return;
      }
    }
  }

  isFiltered(gallery: GalleryInfo, ratingEnabled: boolean = true, pagesEnabled: boolean = true): boolean {
    for (let i = 0; i < this.rules.length; i++) {
      const rule = this.rules[i];
      if (!rule.enabled || rule.text.length === 0) {
        continue;
      }
      if ((!ratingEnabled && rule.mode === FILTER_MODE_RATING) ||
        (!pagesEnabled && rule.mode === FILTER_MODE_PAGES)) {
        continue;
      }
      if (matchesRule(rule, gallery)) {
        return true;
      }
    }
    return false;
  }

  async ensureLoaded(context: common.UIAbilityContext): Promise<void> {
    this.context = context;
    if (this.loaded) {
      return;
    }
    if (this.ensurePromise !== null) {
      await this.ensurePromise;
      return;
    }
    this.ensurePromise = this.load(context);
    try {
      await this.ensurePromise;
      this.loaded = true;
    } finally {
      this.ensurePromise = null;
    }
  }

  async load(context: common.UIAbilityContext): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(context, { name: PREFERENCES_NAME });
      const raw = await prefs.get(VALUES_KEY, '');
      this.rules = [];
      this.nextId = 1;
      if (typeof raw !== 'string' || raw.length === 0) {
        return;
      }
      const parsed = JSON.parse(raw) as StoredFilterRule[];
      if (!Array.isArray(parsed)) {
        return;
      }
      for (let i = 0; i < parsed.length; i++) {
        const item = parsed[i];
        if (typeof item.text === 'string' && item.text.length > 0) {
          const mode = typeof item.mode === 'number' ? item.mode : FILTER_MODE_TITLE;
          if (!isSupportedRuleMode(mode)) {
            continue;
          }
          const normalizedText = normalizeRuleText(mode, item.text);
          if (normalizedText.length === 0) {
            continue;
          }
          const rule: FilterRule = {
            id: typeof item.id === 'number' ? item.id : this.nextId,
            mode: mode,
            text: normalizedText,
            enabled: mode !== FILTER_MODE_PAGES || !PAGE_RANGE_PATTERN.test(normalizedText) ? item.enabled !== false :
              true
          };
          this.rules.push(rule);
          if (rule.id >= this.nextId) {
            this.nextId = rule.id + 1;
          }
        }
      }
    } catch (error) {
      throw new Error(String(error));
    }
  }

  async save(context: common.UIAbilityContext): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(context, { name: PREFERENCES_NAME });
      await prefs.put(VALUES_KEY, JSON.stringify(this.rules));
      await prefs.flush();
    } catch (error) {
      throw new Error(String(error));
    }
  }
}

function matchesRule(rule: FilterRule, gallery: GalleryInfo): boolean {
  const text = rule.text.toLowerCase();
  if (rule.mode === FILTER_MODE_TITLE) {
    const title = gallery.title.toLowerCase();
    const titleJpn = gallery.titleJpn !== undefined ? gallery.titleJpn.toLowerCase() : '';
    return title.indexOf(text) >= 0 || (titleJpn.length > 0 && titleJpn.indexOf(text) >= 0);
  }
  if (rule.mode === FILTER_MODE_UPLOADER) {
    const uploader = gallery.uploader !== undefined ? gallery.uploader.toLowerCase() : '';
    return uploader === text;
  }
  if (rule.mode === FILTER_MODE_TAG) {
    return galleryHasTag(gallery, text);
  }
  if (rule.mode === FILTER_MODE_RATING) {
    return galleryMatchesRating(gallery, text);
  }
  if (rule.mode === FILTER_MODE_PAGES) {
    return matchesPageFilterRule(gallery.pages, text);
  }
  return false;
}

function isSupportedRuleMode(mode: number): boolean {
  return mode === FILTER_MODE_TITLE || mode === FILTER_MODE_UPLOADER || mode === FILTER_MODE_TAG ||
    mode === FILTER_MODE_RATING || mode === FILTER_MODE_PAGES;
}

function normalizeRuleText(mode: number, text: string): string {
  const trimmed = text.replace(/\s+/g, ' ').trim();
  if (mode === FILTER_MODE_RATING) {
    const rating = parseRatingThreshold(trimmed);
    if (rating <= 1 || rating > 5) {
      return '';
    }
    return rating.toString();
  }
  if (mode === FILTER_MODE_TAG) {
    return normalizeTagText(trimmed);
  }
  if (mode === FILTER_MODE_PAGES) {
    return normalizePageFilterRule(trimmed);
  }
  return trimmed;
}

function galleryHasTag(gallery: GalleryInfo, text: string): boolean {
  const separator = text.indexOf(':');
  if (separator > 0) {
    return galleryHasTagWithNamespace(gallery, text);
  }
  if (gallery.simpleTags !== undefined) {
    for (let i = 0; i < gallery.simpleTags.length; i++) {
      const tag = normalizeTagText(gallery.simpleTags[i]);
      const colon = tag.indexOf(':');
      const tagOnly = colon >= 0 ? tag.substring(colon + 1).trim() : tag;
      if (tagOnly === text || tag === text) {
        return true;
      }
    }
  }
  if (gallery.tagList !== undefined) {
    for (let i = 0; i < gallery.tagList.length; i++) {
      const tag = normalizeTagText(gallery.tagList[i]);
      const colon = tag.indexOf(':');
      const tagOnly = colon >= 0 ? tag.substring(colon + 1).trim() : tag;
      if (tagOnly === text || tag === text) {
        return true;
      }
    }
  }
  return groupsContainTag(gallery.detailTags, '', text);
}

function galleryHasTagWithNamespace(gallery: GalleryInfo, text: string): boolean {
  const separator = text.indexOf(':');
  const namespace = separator > 0 ? text.substring(0, separator).trim() : '';
  const tagText = separator > 0 ? text.substring(separator + 1).trim() : text;
  if (gallery.simpleTags !== undefined) {
    for (let i = 0; i < gallery.simpleTags.length; i++) {
      if (normalizeTagText(gallery.simpleTags[i]) === text) {
        return true;
      }
    }
  }
  if (gallery.tagList !== undefined) {
    for (let i = 0; i < gallery.tagList.length; i++) {
      if (normalizeTagText(gallery.tagList[i]) === text) {
        return true;
      }
    }
  }
  if (namespace.length === 0) {
    return galleryHasTag(gallery, tagText);
  }
  return groupsContainTag(gallery.detailTags, namespace, tagText);
}

function groupsContainTag(groups: GalleryTagGroup[] | undefined, namespace: string, tag: string): boolean {
  if (groups === undefined) {
    return false;
  }
  const normalizedNamespace = normalizeTagText(namespace);
  const normalizedTag = normalizeTagText(tag);
  for (let i = 0; i < groups.length; i++) {
    const groupNamespace = normalizeTagText(groups[i].namespace);
    if (normalizedNamespace.length > 0 && groupNamespace !== normalizedNamespace) {
      continue;
    }
    for (let j = 0; j < groups[i].tags.length; j++) {
      if (normalizeTagText(groups[i].tags[j]) === normalizedTag) {
        return true;
      }
    }
  }
  return false;
}

function galleryMatchesRating(gallery: GalleryInfo, text: string): boolean {
  const threshold = parseRatingThreshold(text);
  if (threshold <= 1 || threshold > 5) {
    return false;
  }
  return gallery.rating < threshold;
}

function parseRatingThreshold(text: string): number {
  let valueText = text.trim();
  if (valueText.startsWith('<=')) {
    valueText = valueText.substring(2).trim();
  } else if (valueText.startsWith('>=')) {
    valueText = valueText.substring(2).trim();
  } else if (valueText.startsWith('<')) {
    valueText = valueText.substring(1).trim();
  } else if (valueText.startsWith('>')) {
    valueText = valueText.substring(1).trim();
  } else if (valueText.startsWith('=')) {
    valueText = valueText.substring(1).trim();
  }
  const value = Number.parseFloat(valueText);
  if (!Number.isFinite(value)) {
    return -1;
  }
  return Math.max(1, Math.min(5, Math.round(value)));
}

function normalizeTagText(text: string): string {
  return text.replace(/[：]/g, ':').replace(/\s*:\s*/g, ':').replace(/\s+/g, ' ').trim().toLowerCase();
}

function cloneRule(rule: FilterRule): FilterRule {
  return {
    id: rule.id,
    mode: rule.mode,
    text: rule.text,
    enabled: rule.enabled
  };
}

function cloneRules(rules: FilterRule[]): FilterRule[] {
  const cloned: FilterRule[] = [];
  for (let i = 0; i < rules.length; i++) {
    cloned.push(cloneRule(rules[i]));
  }
  return cloned;
}

export const ehFilterStore: EhFilterStore = new EhFilterStore();
