import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

const read = path => readFileSync(new URL('../entry/src/main/' + path, import.meta.url), 'utf8');
function service(name, env, result) {
  const source = read('ets/services/' + name + '.ets').replace(/^import .*;\r?$/gm, '').replace(/\bexport /g, '');
  return Function(...Object.keys(env), stripTypeScriptTypes(source) + '\nreturn ' + result)(...Object.values(env));
}

test('page marks serialize toggles, persist a shared note and keep each page independent', async () => {
  const table = { bad: '{' }, removed = [];
  const prefs = { getAll: async () => table, put: async (k,v) => table[k] = v,
    delete: async k => delete table[k], flush: async () => {} };
  const env = { ehSettingsStore: { getValue: () => 'Off' }, syncTombstoneStore: { ensureLoaded: async () => {}, recordClear() {}, recordDeletion() {} }, preferences: { getPreferences: async () => prefs }, fs: { unlink: async path => removed.push(path) },
    AppStorage: { get: () => 0, setOrCreate: () => {} } };
  const create = () => service('PageMarkStore', env, 'pageMarks');
  const a = create(), ctx = { filesDir: '/app' }, first = { gid: 14, index: 0, pages: 40, title: 'Test', token: 'local' };
  const second = { ...first, index: 8 };
  await Promise.all([a.update(ctx, first, true), a.update(ctx, first, false), a.update(ctx, second, false)]);
  await a.update(ctx, first, false, '', '  hello   ');
  const b = create();
  await b.load(ctx);
  assert.deepEqual(b.list(false, 14).map(m => m.index), [0, 8]);
  assert.equal(b.list(false, 15).length, 0);
  assert.equal(b.list(true)[0].note, 'hello');
  await b.update(ctx, first, false);
  assert.equal(b.get(14, 0).favorite, true);
  assert.equal(removed.length, 0);
  await b.update(ctx, first, true);
  assert.equal(b.get(14, 0), undefined);
  assert.deepEqual(removed, ['/app/page_mark_14_0.jpg']);
  assert.equal(b.get(14, 8).bookmark, true);
});

test('memory pressure holds the highest severity, recovers on timeout, supports API 20', () => {
  const levels = { MEMORY_LEVEL_MODERATE: 0, MEMORY_LEVEL_LOW: 1, MEMORY_LEVEL_CRITICAL: 2 };
  let state = 0, recover, trims = 0;
  const notify = service('MemoryPressure', { AbilityConstant: { MemoryLevel: levels },
    deviceInfo: { apiAvailable: () => false }, AppStorage: { get: () => state, set: (_, v) => state=v,
      setOrCreate: (_,v) => state=v }, setTimeout: fn => { recover=fn; return 1; }, clearTimeout: () => {},
    galleryThumbnailDecodeCache: { trimIdle: () => trims++ }, clearImageSourceCache: () => {}
  }, 'respondToMemory');
  notify(2); notify(0);
  assert.equal(state, 3);
  assert.equal(trims, 2);
  recover();
  assert.equal(state, 0);
  notify(1);
  assert.equal(state, 2);
});

test('reader frame requests follow the display and tolerate missing supported rates', () => {
  const screen = { supportedRefreshRates: [120,60,90], refreshRate: 30 };
  const rate = service('ReaderMotionRate', {display:{ getDefaultDisplaySync: () => screen }}, 'readerMotionRate');
  assert.deepEqual(rate(), {min:60,max:120,expected:120});
  screen.supportedRefreshRates = [];
  assert.equal(rate().expected, 60);
  screen.refreshRate = 0;
  assert.equal(rate().expected, 60);
});

test('external drop accepts a single typed image or ZIP and rejects mixed and non-file payloads', () => {
  const drop = service('DropSupport', { uniformTypeDescriptor:{ UniformDataType:{ FILE_URI:'uri', IMAGE:'image' },
    getTypeDescriptor: type => ({belongsTo: t => type===t}) } }, 'droppedFile');
  const event = (uri, type, count=1) => ({getData: () => ({getRecords: () => Array(count).fill({
    getTypes: () => ['uri'], getEntry: () => ({oriUri:uri,fileType:type}) })})});
  const uri = 'file://media/a.jpg';
  assert.equal(drop(event(uri, 'image'),true),uri);
  assert.equal(drop(event(uri, 'image',2),true),'');
  assert.equal(drop(event(uri, 'text'),true),'');
  assert.equal(drop(event('https://site/file.jpg','image'),true),'');
  assert.equal(drop(event('file://docs/a.ZIP','zip'),false),'file://docs/a.ZIP');
  assert.equal(drop(event('file:///data/a.zip','zip'),false),'');
});

test('shortcut resources map to the four permitted launch actions in every locale', () => {
  const {shortcuts} = JSON.parse(read('resources/base/profile/shortcuts_config.json'));
  assert.deepEqual(shortcuts.map(s=>s.wants[0].parameters.ehQuickAction), ['search','downloads','favorites','history']);
  for (const locale of ['base','zh_CN','zh_TW']) {
    const strings = JSON.parse(read('resources/'+locale+'/element/string.json')).string;
    for (const s of shortcuts) assert.ok(strings.some(item => '$string:'+item.name===s.label));
  }
});

test('jumping to a remote bookmark keeps history metadata and the real preview batch size', () => {
  let current, embedded = false, failed = false;
  const open = service('PageMarkNavigation', {
    getAbilityContext: () => ({}), findDetailDownloadItem: () => null,
    EhUrl: {getGalleryDetailUrl: () => 'gallery'}, ehHistoryStore: {galleryForReader: () => ({thumb:'cover'})},
    createDetailFromGallery: value => ({...value}), createEmptyPage: () => ({}),
    createReaderSessionState: (detail,page,status,url,ref,site,pageIndex) => ({detail,pageIndex}),
    readerSessionStore: {setSession: session => current=session}, ehSettingsStore: {getValue: () => 'Off'}
  }, 'openMarkedPage');
  open({ gid:91, token:'test', index:128, pages:401, previewSize:40, pageUrl:'page' },
    () => embedded=true, () => failed=true);
  assert.equal(embedded, true);
  assert.equal(failed, false);
  assert.equal(current.pageIndex, 128);
  assert.equal(current.detail.thumb, 'cover');
  assert.equal(current.previewSize, 40);
  assert.equal(current.detail.previewSet[0].index, 128);

  const launched = [];
  const openStandalone = service('PageMarkNavigation', {
    getAbilityContext: () => ({
      applicationInfo: { name: 'yt.ehviewer.custom' },
      startAbility: want => { launched.push(want); return Promise.resolve(); }
    }),
    findDetailDownloadItem: () => null,
    EhUrl: {getGalleryDetailUrl: () => 'gallery'}, ehHistoryStore: {galleryForReader: () => ({thumb:'cover'})},
    createDetailFromGallery: value => ({...value}), createEmptyPage: () => ({}),
    createReaderSessionState: (detail,page,status,url,ref,site,pageIndex) => ({detail,pageIndex}),
    readerSessionStore: {setSession: session => current=session}, ehSettingsStore: {getValue: () => 'On'}
  }, 'openMarkedPage');
  openStandalone({ gid:91, token:'test', index:1, pages:10, previewSize:20, pageUrl:'page' }, () => {}, () => {});
  assert.equal(launched.length, 1);
  assert.equal(launched[0].bundleName, 'yt.ehviewer.custom');
  assert.equal(launched[0].abilityName, 'ReaderAbility');
});
