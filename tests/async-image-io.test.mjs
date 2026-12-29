import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

const read = name => readFileSync(new URL('../entry/src/main/ets/' + name, import.meta.url), 'utf8');
const reader = read('components/reader/io/ReaderImageFileOps.ets');
const copy = Function('fs', stripTypeScriptTypes(reader.slice(reader.indexOf('export async function copyFileContent'),
  reader.indexOf('export async function packPixelMapContent')).replace('export ', '')) + '\nreturn copyFileContent;');
const store = read('services/EhDownloadFileStore.ets');
const start = store.indexOf('  async savePageImage(');
const save = Function('fs', 'pageFileName', 'imageExtension',
  stripTypeScriptTypes('class Store {\n' + store.slice(start, store.indexOf('\n  }', start) + 4) +
    '\n}') + '\nreturn new Store();');

test('reader export checks both descriptors before copying and closes them on every outcome', async () => {
  for (const scenario of ['alias', 'success', 'failed', 'openFailed']) {
    const closed = [];
    let copies = 0;
    const run = copy({
      OpenMode: { READ_ONLY: 0, READ_WRITE: 2, TRUNC: 512 },
      async open(path, flags) {
        if (path === 'original') return { fd: 1 };
        if (scenario === 'openFailed') throw new Error('permission denied');
        assert.equal(flags, 2);
        return { fd: 2 };
      },
      async stat(fd) { return { ino: scenario === 'alias' ? 1n : BigInt(fd), size: 9000 }; },
      async copyFile(from, to) {
        copies++;
        assert.deepEqual([from, to], [1, 2]);
        if (scenario === 'failed') throw new Error('full');
      },
      async close(file) { closed.push(file.fd); }
    });
    assert.equal(await run('original', 'file://picker/alias'), ['alias', 'success'].includes(scenario));
    assert.equal(copies, ['alias', 'openFailed'].includes(scenario) ? 0 : 1);
    assert.deepEqual(closed, scenario === 'openFailed' ? [1] : [1, 2]);
  }
});

test('a download is committed only after copy completes and only while still active', async () => {
  for (const scenario of ['success', 'stop', 'copyFailed', 'renameFailed']) {
    const events = [];
    let stopped = false;
    const target = 'dir/001.jpg';
    const instance = save({
      async copyFile(source, path) {
        events.push(['copy', source, path]);
        await Promise.resolve();
        if (scenario === 'copyFailed') throw new Error('full');
        stopped = scenario === 'stop';
        events.push(['copied']);
      },
      async rename(from, to) {
        events.push(['rename', from, to]);
        if (scenario === 'renameFailed') throw new Error('rename failed');
      },
      async unlink(path) { events.push(['unlink', path]); }
    }, () => '001.jpg', () => '.jpg');
    const pending = instance.savePageImage({}, 0, 'cache', 'dir', () => stopped);
    if (scenario.endsWith('Failed')) await assert.rejects(pending);
    else assert.equal(await pending, stopped ? '' : target);
    const expected = [['copy', 'cache', target + '.part']];
    if (scenario !== 'copyFailed') expected.push(['copied']);
    if (scenario === 'success' || scenario === 'renameFailed') expected.push(['rename', target + '.part', target]);
    if (scenario !== 'success') expected.push(['unlink', target + '.part']);
    assert.deepEqual(events, expected);
  }
});
