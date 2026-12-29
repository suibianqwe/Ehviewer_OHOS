import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import {
  SavedTranslationApi,
  parseSavedTranslationApis,
  serializeSavedTranslationApis,
  uniqueTranslationApiName
} from './TranslationSupport';

const PREFERENCES_NAME: string = 'ehviewer_settings';
const VALUES_KEY: string = 'values';
export const HISTORY_INFO_SIZE_KEY: string = 'history_info_size';
export const DEFAULT_HISTORY_INFO_SIZE: string = '100';
export const TRANSLATION_BUTTONS_VISIBLE_KEY: string = 'ehviewer_translation_buttons_visible';
export const READER_TRANSLATION_BUTTON_VISIBLE_KEY: string = 'ehviewer_reader_translation_button_visible';
export const DEFAULT_FAVORITE_SLOT_SETTING_KEY: string = 'default_fav_slot';
export const DEFAULT_FAVORITE_SLOT_ASK: string = 'Ask';
export const DEFAULT_DOWNLOAD_LABEL_SETTING_KEY: string = 'default_download_label';
export const DEFAULT_DOWNLOAD_LABEL_ASK: string = '__ask__';
export const FLOATING_ACTION_SIDE_SETTING_KEY: string = 'floating_action_side';
export const FLOATING_ACTION_SIDE_REVISION_KEY: string = 'floatingActionSideRevision';
export const FLOATING_ACTION_HOLDING_HAND_SETTING_KEY: string = 'floating_action_holding_hand';
export const FLOATING_ACTION_HOLDING_HAND_REVISION_KEY: string = 'floatingActionHoldingHandRevision';
export const MULTI_DEVICE_CONTINUATION_SETTING_KEY: string = 'multi_device_continuation';
export const REMOTE_SYNC_WIFI_ONLY_KEY: string = 'remote_sync_wifi_only';
export const LOCAL_GALLERY_FILTER_SETTING_KEY: string = 'local_gallery_filter';
export const LOCAL_RATING_FILTER_SETTING_KEY: string = 'local_rating_filter';
export const LOCAL_PAGE_FILTER_SETTING_KEY: string = 'local_page_filter';
const HISTORY_INFO_SIZE_OPTIONS: string[] = ['100', '500', '1000', '5000', '10000', '20000'];
const DEVICE_LOCAL_SETTING_KEYS: string[] = ['download_location', 'download_public_root_path', 'sync_page_marks'];

export interface SettingEntry {
  key: string;
  value: string;
}

export interface SettingImportResult {
  imported: number;
  languageChanged: boolean;
  themeChanged: boolean;
  titleChanged: boolean;
}

interface StoredSettingEntry {
  key?: string;
  value?: string;
}

export function defaultSettingEntries(): SettingEntry[] {
  return [
    { key: 'gallery_site', value: 'E-Hentai' },
    { key: 'use_account_default_filter', value: 'On' },
    { key: LOCAL_GALLERY_FILTER_SETTING_KEY, value: 'On' },
    { key: LOCAL_RATING_FILTER_SETTING_KEY, value: 'On' },
    { key: LOCAL_PAGE_FILTER_SETTING_KEY, value: 'On' },
    { key: 'follow_system_dark_mode', value: 'Off' },
    { key: 'theme', value: 'Light' },
    { key: 'theme_color', value: 'Blue' },
    { key: 'ui_style', value: 'Harmony' },
    { key: 'ui_style_default_harmony_20260826', value: 'Applied' },
    { key: 'launch_page', value: 'Homepage' },
    { key: 'list_mode', value: 'Detail' },
    { key: 'detail_size', value: 'Medium' },
    { key: 'thumb_size', value: 'Medium' },
    { key: HISTORY_INFO_SIZE_KEY, value: DEFAULT_HISTORY_INFO_SIZE },
    { key: 'show_jpn_title', value: 'Off' },
    { key: DEFAULT_FAVORITE_SLOT_SETTING_KEY, value: DEFAULT_FAVORITE_SLOT_ASK },
    { key: DEFAULT_DOWNLOAD_LABEL_SETTING_KEY, value: DEFAULT_DOWNLOAD_LABEL_ASK },
    { key: 'show_gallery_pages', value: 'Off' },
    { key: 'show_gallery_rating', value: 'On' },
    { key: 'show_gallery_language', value: 'On' },
    { key: 'show_tag_translations', value: 'On' },
    { key: 'split_screen_mode', value: 'On' },
    { key: 'split_screen_ratio', value: '0.42' },
    { key: 'show_eh_events', value: 'On' },
    { key: 'show_eh_limits', value: 'On' },
    { key: 'translation_buttons_enabled', value: 'On' },
    { key: FLOATING_ACTION_SIDE_SETTING_KEY, value: 'Right' },
    { key: FLOATING_ACTION_HOLDING_HAND_SETTING_KEY, value: 'On' },
    { key: 'reader_translation_enabled', value: 'Off' },
    { key: 'reader_ocr_debug_log', value: 'Off' },
    { key: 'reader_translation_button_side', value: 'Right' },
    { key: 'reader_translation_button_y_ratio', value: '0.35' },
    { key: 'translation_provider', value: 'Google Web' },
    { key: 'translation_machine_provider', value: 'Google Web' },
    { key: 'translation_batch_enabled', value: 'On' },
    { key: 'translation_ai_enabled', value: 'Off' },
    { key: 'translation_ai_provider', value: 'DeepSeek' },
    { key: 'translation_ai_thinking_enabled', value: 'Off' },
    { key: 'translation_ai_conversation_log', value: 'Off' },
    { key: 'translation_target_language', value: 'Simplified Chinese' },
    { key: 'translation_timeout', value: '15s' },
    { key: 'translation_deepseek_api_key', value: '' },
    { key: 'translation_deepseek_model', value: 'deepseek-v4-flash' },
    { key: 'translation_openai_api_key', value: '' },
    { key: 'translation_openai_base_url', value: 'https://api.openai.com/v1' },
    { key: 'translation_openai_model', value: 'gpt-4o-mini' },
    { key: 'translation_official_openai_api_key', value: '' },
    { key: 'translation_official_openai_model', value: 'gpt-4.1-mini' },
    { key: 'translation_gemini_api_key', value: '' },
    { key: 'translation_gemini_model', value: 'gemini-3.5-flash' },
    { key: 'translation_custom_apis', value: '[]' },
    { key: 'translation_custom_api_selected', value: '' },
    { key: 'translation_prompt_selected', value: 'preset_faithful' },
    { key: 'translation_prompt_custom_profiles', value: '[]' },
    { key: 'translation_provider_split_20260714', value: 'Applied' },
    { key: 'cellular_network_warning', value: 'Off' },
    { key: 'screen_rotation', value: 'Default' },
    { key: 'reading_direction', value: 'Right to left' },
    { key: 'page_scaling', value: 'Fit screen' },
    { key: 'adaptive_dual_page', value: 'Off' },
    { key: 'reader_crop_white_borders', value: 'Off' },
    { key: 'reader_image_super_resolution', value: 'Off' },
    { key: 'reader_super_resolution_engine', value: 'Detail enhancer' },
    { key: 'reader_sdr_to_hdr', value: 'Off' },
    { key: 'reader_image_adjustment', value: 'Off' },
    { key: 'reader_image_contrast', value: '0' },
    { key: 'reader_image_clarity', value: '0' },
    { key: 'reader_image_sharpening', value: '0' },
    { key: 'reader_image_exposure', value: '0' },
    { key: 'reader_image_brightness', value: '0' },
    { key: 'reader_image_highlights', value: '0' },
    { key: 'reader_image_shadows', value: '0' },
    { key: 'reader_image_hue', value: '0' },
    { key: 'reader_image_saturation', value: '0' },
    { key: 'reader_image_vibrance', value: '0' },
    { key: 'reader_image_temperature', value: '0' },
    { key: 'reader_image_grayscale', value: '0' },
    { key: 'reader_settings_tab', value: '0' },
    { key: 'reader_custom_presets', value: '[]' },
    { key: 'start_position', value: 'Center' },
    { key: 'start_transfer_time', value: '5s' },
    { key: 'reader_standalone', value: 'On' },
    { key: MULTI_DEVICE_CONTINUATION_SETTING_KEY, value: 'Off' },
    { key: REMOTE_SYNC_WIFI_ONLY_KEY, value: 'Off' },
    { key: 'sync_page_marks', value: 'Off' },
    { key: 'keep_screen_on', value: 'Off' },
    { key: 'gallery_show_clock', value: 'On' },
    { key: 'gallery_show_progress', value: 'On' },
    { key: 'gallery_show_battery', value: 'On' },
    { key: 'volume_page', value: 'Off' },
    { key: 'reverse_volume_page', value: 'Off' },
    { key: 'reading_fullscreen', value: 'On' },
    { key: 'reader_background', value: 'Deep gray' },
    { key: 'screen_lightness', value: '50%' },
    { key: 'custom_screen_lightness', value: 'Off' },
    { key: 'ultra_dark_mode', value: 'Off' },
    { key: 'ultra_dark_lightness', value: '50%' },
    { key: 'download_location', value: 'App files' },
    { key: 'download_public_root_path', value: '' },
    { key: 'download_thread', value: '3' },
    { key: 'download_sort_mode', value: 'Default' },
    { key: 'preload_image', value: '5' },
    { key: 'download_list_pagination', value: 'On' },
    { key: 'download_list_page_size', value: '50' },
    { key: 'download_list_pagination_pinned', value: 'Off' },
    { key: 'image_size', value: 'Auto' },
    { key: 'download_origin_image', value: 'Off' },
    { key: 'download_timeout', value: '30s' },
    { key: 'download_order_asc', value: 'On' },
    { key: 'pattern_protection', value: 'Off' },
    { key: 'enable_secure', value: 'Off' },
    { key: 'save_parse_error_body', value: 'Off' },
    { key: 'save_crash_log', value: 'Off' },
    { key: 'read_cache_size', value: '160 MB' },
    { key: 'app_language', value: 'System' },
    { key: 'proxy', value: 'System' },
    { key: 'proxy_host', value: '' },
    { key: 'proxy_port', value: '' },
    { key: 'proxy_username', value: '' },
    { key: 'proxy_password', value: '' },
    { key: 'proxy_exclusion_list', value: '' },
    { key: 'proxy_socks_dns', value: 'Proxy' },
    { key: 'built_in_hosts', value: 'Off' },
    { key: 'built_ex_hosts', value: 'Off' },
    { key: 'dns_over_https', value: 'Off' },
    { key: 'dns_over_https_provider', value: 'Yandex' },
    { key: 'domain_fronting', value: 'Off' },
    { key: 'auto_direct_connection', value: 'Off' },
    { key: 'close_auto_updates', value: 'Off' },
    { key: 'network_defaults_20260612', value: 'Applied' },
    { key: 'network_runtime_20260613', value: 'Applied' },
    { key: 'network_proxy_20260613', value: 'Applied' },
    { key: 'network_proxy_20260707', value: 'Applied' },
    { key: 'network_passthrough_20260714', value: 'Applied' }
  ];
}

export class EhSettingsStore {
  private entries: SettingEntry[] = defaultSettingEntries();
  private valueByKey: Map<string, string> = new Map<string, string>();
  private indexByKey: Map<string, number> = new Map<string, number>();
  private loaded: boolean = false;
  private ensurePromise: Promise<void> | null = null;

  constructor() {
    this.rebuildLookup();
  }

  getEntries(): SettingEntry[] {
    return cloneEntries(this.entries);
  }

  getTransferEntries(): SettingEntry[] {
    const entries: SettingEntry[] = [];
    for (let i = 0; i < this.entries.length; i++) {
      if (!containsString(DEVICE_LOCAL_SETTING_KEYS, this.entries[i].key)) {
        entries.push({ key: this.entries[i].key, value: this.entries[i].value });
      }
    }
    return entries;
  }

  getValue(key: string, fallback: string = ''): string {
    const value = this.valueByKey.get(key);
    return value === undefined ? fallback : value;
  }

  importEntries(entries: SettingEntry[]): SettingImportResult {
    const result: SettingImportResult = {
      imported: 0,
      languageChanged: false,
      themeChanged: false,
      titleChanged: false
    };
    for (let i = 0; i < entries.length; i++) {
      const entry = entries[i];
      if (typeof entry.key !== 'string' || typeof entry.value !== 'string') {
        continue;
      }
      if (containsString(DEVICE_LOCAL_SETTING_KEYS, entry.key)) {
        continue;
      }
      const value = normalizeImportedSettingValue(entry.key, entry.value);
      const previous = this.getValue(entry.key, '');
      if ((entry.key === 'app_language' || entry.key === 'show_tag_translations') && previous !== value) {
        result.languageChanged = true;
      }
      if ((entry.key === 'theme' || entry.key === 'theme_color' || entry.key === 'follow_system_dark_mode' ||
        entry.key === 'ui_style') &&
        previous !== value) {
        result.themeChanged = true;
      }
      if (entry.key === 'show_jpn_title' && previous !== value) {
        result.titleChanged = true;
      }
      this.setValue(entry.key, value);
      result.imported++;
    }
    return result;
  }

  setValue(key: string, value: string): void {
    const storedValue = key === 'ui_style' && value === 'HarmonyOS 7' ? 'Harmony' : value;
    const index = this.indexByKey.get(key);
    if (index === undefined) {
      this.entries.push({ key: key, value: storedValue });
      this.indexByKey.set(key, this.entries.length - 1);
    } else {
      this.entries[index].value = storedValue;
    }
    this.valueByKey.set(key, storedValue);
    this.enforceAdaptiveDualPageConstraints();
    if (key === 'translation_buttons_enabled') {
      this.syncTranslationButtonVisibility();
    }
    if (key === 'reader_translation_enabled') {
      this.syncReaderTranslationButtonVisibility();
    }
  }

  private enforceAdaptiveDualPageConstraints(): void {
    if (this.getValue('adaptive_dual_page', 'Off') !== 'On') {
      return;
    }
    this.replaceEntryValue('page_scaling', 'Fit screen');
    if (this.getValue('reading_direction', 'Right to left') === 'Top to bottom') {
      this.replaceEntryValue('reading_direction', 'Right to left');
    }
    if (this.getValue('screen_rotation', 'Default') === 'Match image') {
      this.replaceEntryValue('screen_rotation', 'Default');
    }
  }

  private replaceEntryValue(key: string, value: string): void {
    const index = this.indexByKey.get(key);
    if (index === undefined) {
      this.entries.push({ key: key, value: value });
      this.indexByKey.set(key, this.entries.length - 1);
    } else {
      this.entries[index].value = value;
    }
    this.valueByKey.set(key, value);
  }

  private rebuildLookup(): void {
    this.valueByKey.clear();
    this.indexByKey.clear();
    for (let i = 0; i < this.entries.length; i++) {
      this.valueByKey.set(this.entries[i].key, this.entries[i].value);
      this.indexByKey.set(this.entries[i].key, i);
    }
  }

  syncTranslationButtonVisibility(): void {
    AppStorage.setOrCreate<boolean>(TRANSLATION_BUTTONS_VISIBLE_KEY,
      this.getValue('translation_buttons_enabled', 'On') === 'On');
  }

  syncReaderTranslationButtonVisibility(): void {
    AppStorage.setOrCreate<boolean>(READER_TRANSLATION_BUTTON_VISIBLE_KEY,
      this.getValue('reader_translation_enabled', 'Off') === 'On');
  }

  ensureLoaded(context: common.UIAbilityContext): Promise<void> {
    if (this.loaded) {
      return Promise.resolve();
    }
    if (this.ensurePromise !== null) {
      return this.ensurePromise;
    }
    const pending: Promise<void> = this.load(context).then(() => {
      this.loaded = true;
    }).finally(() => {
      if (this.ensurePromise === pending) this.ensurePromise = null;
    });
    this.ensurePromise = pending;
    return pending;
  }

  async load(context: common.UIAbilityContext): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(context, { name: PREFERENCES_NAME });
      const raw = await prefs.get(VALUES_KEY, '');
      this.entries = defaultSettingEntries();
      this.rebuildLookup();
      if (typeof raw !== 'string' || raw.length === 0) {
        return;
      }

      const parsed = JSON.parse(raw) as StoredSettingEntry[];
      if (!Array.isArray(parsed)) {
        return;
      }

      let hasNetworkMigration = false;
      let hasRuntimeMigration = false;
      let hasProxyMigration = false;
      let hasProxyApi24Migration = false;
      let hasPassthroughMigration = false;
      let hasTranslationProviderSplit = false;
      let hasLegacyHarmonyUiStyle = false;
      let hasHarmonyUiDefaultMigration = false;
      for (let i = 0; i < parsed.length; i++) {
        const item = parsed[i];
        if (typeof item.key === 'string' && typeof item.value === 'string') {
          if (item.key === 'network_defaults_20260612') {
            hasNetworkMigration = true;
          }
          if (item.key === 'network_runtime_20260613') {
            hasRuntimeMigration = true;
          }
          if (item.key === 'network_proxy_20260613') {
            hasProxyMigration = true;
          }
          if (item.key === 'network_proxy_20260707') {
            hasProxyApi24Migration = true;
          }
          if (item.key === 'network_passthrough_20260714') {
            hasPassthroughMigration = true;
          }
          if (item.key === 'translation_provider_split_20260714') {
            hasTranslationProviderSplit = true;
          }
          if (item.key === 'ui_style' && item.value === 'HarmonyOS 7') {
            hasLegacyHarmonyUiStyle = true;
          }
          if (item.key === 'ui_style_default_harmony_20260826') {
            hasHarmonyUiDefaultMigration = true;
          }
          this.setValue(item.key, item.value);
        }
      }

      if (!hasHarmonyUiDefaultMigration) {
        this.setValue('ui_style', 'Harmony');
        this.setValue('ui_style_default_harmony_20260826', 'Applied');
      }

      if (!hasNetworkMigration) {
        this.setValue('built_in_hosts', 'On');
        this.setValue('built_ex_hosts', 'On');
        this.setValue('network_defaults_20260612', 'Applied');
      }
      if (!hasRuntimeMigration) {
        this.setValue('network_runtime_20260613', 'Applied');
      }
      if (!hasProxyMigration) {
        if (this.getValue('proxy', 'System') === 'Off') {
          this.setValue('proxy', 'System');
        }
        this.setValue('network_proxy_20260613', 'Applied');
      }
      if (!hasProxyApi24Migration) {
        this.setValue('network_proxy_20260707', 'Applied');
      }
      if (!hasPassthroughMigration) {
        const legacyAutomaticNetworkConfig = hasNetworkMigration &&
          this.getValue('built_in_hosts', 'Off') === 'On' &&
          this.getValue('built_ex_hosts', 'Off') === 'On' &&
          this.getValue('dns_over_https', 'Off') === 'Off' &&
          this.getValue('domain_fronting', 'Off') === 'On' &&
          this.getValue('auto_direct_connection', 'Off') === 'On';
        if (legacyAutomaticNetworkConfig) {
          this.setValue('built_in_hosts', 'Off');
          this.setValue('built_ex_hosts', 'Off');
          this.setValue('domain_fronting', 'Off');
          this.setValue('auto_direct_connection', 'Off');
        }
        this.setValue('network_passthrough_20260714', 'Applied');
      }
      if (this.getValue('download_location', 'App files') !== 'Downloads') {
        this.setValue('download_location', 'App files');
      }
      if (this.getValue('download_timeout', '30s') === 'Default') {
        this.setValue('download_timeout', '30s');
      }
      if (this.getValue('detail_size', 'Medium') === 'Default') {
        this.setValue('detail_size', 'Medium');
      }
      if (this.getValue('detail_size', 'Medium') === 'Large') {
        this.setValue('detail_size', 'Loose');
      }
      this.migrateLegacyTranslationApi();
      if (!hasTranslationProviderSplit) {
        this.migrateTranslationProviderSplit();
      }
      if (!hasPassthroughMigration || !hasTranslationProviderSplit || hasLegacyHarmonyUiStyle ||
        !hasHarmonyUiDefaultMigration) {
        try {
          await prefs.put(VALUES_KEY, JSON.stringify(this.entries));
          await prefs.flush();
        } catch (error) {
        }
      }
    } catch (error) {
      throw new Error(String(error));
    } finally {
      this.syncTranslationButtonVisibility();
      this.syncReaderTranslationButtonVisibility();
    }
  }

  private migrateLegacyTranslationApi(): void {
    const legacyProvider = this.getValue('translation_provider', 'Google Web');
    const legacyBaseUrl = this.getValue('translation_openai_base_url', 'https://api.openai.com/v1').trim();
    const legacyApiKey = this.getValue('translation_openai_api_key', '');
    const legacyModel = this.getValue('translation_openai_model', 'gpt-4o-mini').trim();
    const items = parseSavedTranslationApis(this.getValue('translation_custom_apis', '[]'));
    if (items.length === 0 && (legacyProvider === 'OpenAI compatible' || legacyApiKey.length > 0 ||
      legacyBaseUrl !== 'https://api.openai.com/v1')) {
      const name = uniqueTranslationApiName(items, 'Imported API');
      const imported: SavedTranslationApi = {
        name: name,
        baseUrl: legacyBaseUrl.length > 0 ? legacyBaseUrl : 'https://api.openai.com/v1',
        apiKey: legacyApiKey,
        model: legacyModel
      };
      items.push(imported);
      this.setValue('translation_custom_apis', serializeSavedTranslationApis(items));
      this.setValue('translation_custom_api_selected', name);
    }
    if (legacyProvider === 'OpenAI compatible') {
      this.setValue('translation_provider', 'Custom API');
    }
  }

  private migrateTranslationProviderSplit(): void {
    const provider = this.getValue('translation_provider', 'Google Web');
    if (isAiTranslationProvider(provider)) {
      this.setValue('translation_ai_enabled', 'On');
      this.setValue('translation_ai_provider', provider);
    } else {
      this.setValue('translation_ai_enabled', 'Off');
      this.setValue('translation_machine_provider', isMachineTranslationProvider(provider) ? provider : 'Google Web');
    }
    this.setValue('translation_provider_split_20260714', 'Applied');
  }

  async save(context: common.UIAbilityContext): Promise<void> {
    try {
      const prefs = await preferences.getPreferences(context, { name: PREFERENCES_NAME });
      await prefs.put(VALUES_KEY, JSON.stringify(this.entries));
      await prefs.flush();
    } catch (error) {
      throw new Error(String(error));
    }
  }
}

function isAiTranslationProvider(provider: string): boolean {
  return provider === 'DeepSeek' || provider === 'OpenAI' || provider === 'Gemini' || provider === 'Custom API';
}

function isMachineTranslationProvider(provider: string): boolean {
  return provider === 'Google Web' || provider === 'Bing Web' || provider === 'Baidu Web' ||
    provider === 'Youdao Web' || provider === 'MyMemory' || provider === 'Lingva';
}

export function historyInfoSizeOptions(): string[] {
  return HISTORY_INFO_SIZE_OPTIONS.slice();
}

export function normalizeHistoryInfoSizeOption(value: string): string {
  const size = Number.parseInt(value);
  if (Number.isNaN(size)) {
    return DEFAULT_HISTORY_INFO_SIZE;
  }
  if (size <= 100) {
    return '100';
  }
  if (size <= 500) {
    return '500';
  }
  if (size <= 1000) {
    return '1000';
  }
  if (size <= 5000) {
    return '5000';
  }
  if (size <= 10000) {
    return '10000';
  }
  return '20000';
}

export function normalizeImportedSettingValue(key: string, value: string): string {
  if (key === 'ui_style') {
    return value === 'Harmony' || value === 'HarmonyOS 7' ? 'Harmony' : 'Classic';
  }
  if (key === 'read_cache_size') {
    if (value === '40 MB' || value === '80 MB') {
      return '160 MB';
    }
    if (value === '160 MB' || value === '320 MB' || value === '640 MB' || value === '1 GB' || value === '2 GB') {
      return value;
    }
    return '160 MB';
  }
  if (key === HISTORY_INFO_SIZE_KEY) {
    return normalizeHistoryInfoSizeOption(value);
  }
  if (key === 'pattern_protection') {
    if (value === 'On' || value === 'Fingerprint first') {
      return 'Fingerprint first';
    }
    if (value === 'Face first' || value === 'Password first') {
      return value;
    }
    return 'Off';
  }
  return value;
}

export function historyInfoSizeLimitFromValue(value: string): number {
  return Number.parseInt(normalizeHistoryInfoSizeOption(value));
}

export function parseDefaultFavoriteSlot(value: string): number | null {
  if (value === DEFAULT_FAVORITE_SLOT_ASK || value.length === 0) {
    return null;
  }
  const parsed = Number.parseInt(value);
  if (Number.isNaN(parsed) || parsed < -1 || parsed > 9) {
    return null;
  }
  return parsed;
}

export function defaultFavoriteSlotSettingValue(slot: number | null): string {
  if (slot === null || slot < -1 || slot > 9) {
    return DEFAULT_FAVORITE_SLOT_ASK;
  }
  return slot.toString();
}

function cloneEntries(entries: SettingEntry[]): SettingEntry[] {
  const cloned: SettingEntry[] = [];
  for (let i = 0; i < entries.length; i++) {
    cloned.push({ key: entries[i].key, value: entries[i].value });
  }
  return cloned;
}

function containsString(values: string[], value: string): boolean {
  for (let i = 0; i < values.length; i++) {
    if (values[i] === value) {
      return true;
    }
  }
  return false;
}

export const ehSettingsStore: EhSettingsStore = new EhSettingsStore();
