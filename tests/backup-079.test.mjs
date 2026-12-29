import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

const read = path => readFileSync(new URL('../entry/src/main/ets/' + path, import.meta.url), 'utf8').replaceAll('\r\n', '\n');
const markCode = stripTypeScriptTypes(read('services/PageMarkStore.ets').replace(/^import .*;$/gm,'').replace(/\bexport /g,''));
const ctx = { filesDir: '/app' };
const mark = { gid: 9, index: 3, pages: 12, token: 'abc', title: 'Title', pageUrl: '', site: 0,
  bookmark: true, favorite: true, updated: 100, note: 'note', previewSize: 20 };
function store(table = {}, enabled = false, deleted = []) {
  const prefs = { getAll: async () => table, put: async (key, value) => { table[key] = value; },
    flush: async () => {}, delete: async key => { delete table[key]; } };
  const env = { preferences: { getPreferences: async () => prefs }, GallerySite: { E: 0, Ex: 1 },
    fs: { unlink: async () => {} }, AppStorage: { get: () => 0, setOrCreate() {} },
    ehSettingsStore: { getValue: () => enabled ? 'On' : 'Off' },
    syncTombstoneStore: { ensureLoaded: async () => {}, recordClear() {},
      recordDeletion: (_, section, key) => deleted.push([section, key]) },
    syncTombstoneShouldDelete: (record, time) => !record.cleared && record.deletedAt >= time };
  return Function(...Object.keys(env), markCode + '\nreturn pageMarks')(...Object.values(env));
}

test('backup roundtrip preserves page flags and notes across restart, allowing partial Wi-Fi selection', async () => {
  const table = {}, a = store(table);
  assert.equal(await a.merge(ctx, [mark, null, {...mark,index:12}, {...mark,gid:-1}]), 1);
  const b = store(table);
  await b.ready(ctx);
  assert.deepEqual(b.exportItems(), [mark]);
  const c = store();
  await c.merge(ctx, JSON.parse(JSON.stringify(b.exportItems(true, false))));
  assert.equal(c.get(9,3).favorite, false);
  await c.merge(ctx, b.exportItems(false,true));
  assert.equal(c.get(9,3).favorite, true);
  assert.equal(c.get(9,3).bookmark, true);
  assert.equal(c.get(9,3).note, 'note');
  assert.equal(await c.merge(ctx, [mark]), 0);
});

test('remote page marks respect newer edits, partial removal, deletion and recreation', async () => {
  const a = store();
  await a.merge(ctx, [mark], true);
  await a.merge(ctx, [{...mark, updated:120, favorite:false, note:'new'}], true);
  await a.merge(ctx, [mark], true, [{key:'9_3',deletedAt:110}]);
  assert.equal(a.get(9,3).note, 'new');
  assert.equal(a.get(9,3).favorite, false);
  await a.merge(ctx, [], true, [{key:'9_3',deletedAt:130}]);
  assert.equal(a.get(9,3), undefined);
  await a.merge(ctx, [mark], true, [{key:'9_3',deletedAt:130}]);
  assert.equal(a.get(9,3), undefined);
  await a.merge(ctx, [{...mark,updated:140}], true, [{key:'9_3',deletedAt:130}]);
  assert.equal(a.get(9,3).updated, 140);
});

test('page mark deletions only generate remote records when sync was enabled on this device', async () => {
  for (const enabled of [false, true]) {
    const deleted = [], a = store({}, enabled, deleted);
    await a.update(ctx, mark, false);
    await a.update(ctx, mark, false);
    assert.deepEqual(deleted, enabled ? [['pageMarks','9_3']] : []);
  }
  assert.match(read('services/EhSettingsStore.ets'), /DEVICE_LOCAL_SETTING_KEYS.*'sync_page_marks'/);
});

test('legacy Wi-Fi receiver skips every cover chunk and sees contiguous image packet numbers', () => {
  const wifi = read('services/WifiMigrationService.ets');
  const methods = ['withoutCoverPackets','isLastFileChunk'].map(name => {
    const start = wifi.indexOf('function ' + name + '(');
    return wifi.slice(start,wifi.indexOf('\n}',start)+2);
  });
  const remove = Function('GALLERY_THUMBNAIL_FILENAME','PACKET_FILE',
    stripTypeScriptTypes(methods.join('\n')) + '\nreturn withoutCoverPackets')('.thumb','file');
  const packet = (type,fileName,payloadLength,fileOffset=0) => ({header:{type,fileName,payloadLength,fileOffset,fileSize:8}});
  const out = remove([packet('meta','',1), packet('file','.thumb',4), packet('file','.thumb',4,4),
    packet('file','001.jpg',8),packet('done','',0)]);
  assert.deepEqual(out.map(p=>p.header.sequence),[0,1,2]);
  assert.ok(out.every(p=>p.header.totalFiles===1 && p.header.totalBytes===9 && p.header.totalPackets===3));
});

test('JSON and direct transfer include download order and keep older payloads optional', () => {
  for (const path of ['components/SettingsScene.ets','services/WifiMigrationService.ets']) {
    const s = read(path);
    assert.match(s,/ehDownloadStore.getManualOrderBackup\(\)/);
    assert.match(s,/ehDownloadStore.mergeManualOrderBackup\(/);
    assert.match(s,/pageMarks.exportItems\(/);
    assert.match(s,/Array.isArray\(\w+.pageMarks\)/);
    assert.match(s,/pageMarks.merge\(/);
  }
});


const names = Function(stripTypeScriptTypes(read('services/DownloadFileNames.ets').replaceAll('export ','')) +
  '\nreturn {isPendingDownloadFile, needsMirrorUpload}')();

test('mirror detects same-length metadata changes, protects newer remote files and skips temporary writes', () => {
  for (const name of ['.thumb', '.ehviewer', '.ehviewer.json']) {
    assert.equal(names.isPendingDownloadFile(name), false);
    assert.equal(names.needsMirrorUpload(name, 10, 200, 10, 100), true);
    assert.equal(names.needsMirrorUpload(name, 10, 200, 10, 200), false);
    assert.equal(names.needsMirrorUpload(name, 10, 100, 20, 200), false);
  }
  assert.equal(names.isPendingDownloadFile('001.jpg.part'), true);
  assert.equal(names.isPendingDownloadFile('.ehviewer.json.tmp.555.1'), true);
  assert.equal(names.needsMirrorUpload('001.jpg', 10, 200, 10, 100), false);
});

test('ZIP staging keeps offline files and fails if an image copy is short', async () => {
  const s = read('services/EhDownloadFileStore.ets');
  const start = s.indexOf('async function copyDirectoryTreeAsync(');
  const method = stripTypeScriptTypes(s.slice(start, s.indexOf('\n}', start)+2));
  const files = ['.thumb', '.ehviewer', '.ehviewer.json', '001.jpg', '002.jpg.part'];
  const copied = [];
  let short = false;
  const fs = {
    listFile: async () => files,
    stat: async path => ({isDirectory: () => path === '/in', mtime: 1, size: short && path === '/out/001.jpg' ? 1 : 4}),
    copyFile: async (source, target) => copied.push(target)
  };
  const copy = Function('fs','exists','ensureDirectory','isPendingDownloadFile','pathBaseName', method+
    '\nreturn copyDirectoryTreeAsync')(fs,()=>false,()=>{},names.isPendingDownloadFile,path=>path.split('/').pop());
  assert.equal((await copy('/in','/out',null)).files,4);
  assert.deepEqual(copied, files.slice(0,4).map(n=>'/out/'+n));
  short = true;
  await assert.rejects(copy('/in','/out',null), /Incomplete download archive/);
});
