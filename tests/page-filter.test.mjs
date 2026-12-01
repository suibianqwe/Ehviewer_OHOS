import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const source = readFileSync(new URL('../entry/src/main/ets/services/EhFilterStore.ets', import.meta.url), 'utf8')
  .replaceAll('\r\n', '\n')
  .replace(/^import .*;\n/gm, '')
  .replace(/^(?:export )?interface \w+ \{[\s\S]*?^}\n/gm, '')
  .replace(/\b(?:export|private) /g, '')
  .replace(/\s+as StoredFilterRule\[\]/g, '')
  .replace(/: (?:Promise<void>|common\.UIAbilityContext|PageFilterCondition|PageFilterRange|StoredFilterRule|FilterRule|GalleryInfo|GalleryTagGroup|EhFilterStore|RegExp|number|string|boolean|void)(?:\[\])?(?: \| (?:null|undefined))?/g, '');

function model() {
  let saved = '';
  const preferences = { getPreferences: async () => ({
    get: async () => saved,
    put: async (_key, value) => { saved = value; },
    flush: async () => {}
  }) };
  return Function('preferences', 'syncTombstoneStore', 'filterTombstoneKey',
    source + '\nreturn { Store: EhFilterStore, mode: FILTER_MODE_PAGES, normalize: normalizePageFilterRule, encode: encodePageFilterRange, bounds: pageFilterRange };')(
      preferences, { recordClear() {}, recordDeletion() {} }, (mode, text) => mode + ':' + text);
}

test('existing page exclusions retain their saved behavior until a range is applied or cleared', () => {
  for (const [rule, expected] of [
    ['20', [20]], ['<20', [19]], ['≤20', [19, 20]], ['>20', [21, 50, 51]],
    ['≥50', [50, 51]], ['20–50', [20, 21, 50]]
  ]) {
    const { Store, mode } = model();
    const store = new Store();
    assert.equal(store.addRule(mode, rule), true);
    const pages = [undefined, 0, -1, NaN, 19, 20, 21, 50, 51];
    assert.deepEqual(pages.filter(value => store.isFiltered({ pages: value })), expected, rule);
  }
});

test('page filter normalization rejects invalid values and avoids duplicate rules', () => {
  const { Store, mode, normalize } = model();
  for (const raw of ['0', '20.5', '20 pages', '30-20', '<20-50', '20-0', '9007199254740992']) {
    assert.equal(normalize(raw), '', raw);
  }
  const store = new Store();
  assert.equal(store.addRule(mode, '＝020'), true);
  assert.equal(store.addRule(mode, '20-20'), false);
  assert.equal(store.getRules()[0].text, '20');
});

test('existing page rules and their switch state survive saving and loading', async () => {
  const { Store, mode } = model();
  const store = new Store();
  assert.equal(store.addRule(mode, '20-50', false), true);
  assert.equal(store.addRule(0, 'existing title'), true);
  await store.save({});
  const restored = new Store();
  await restored.load({});
  assert.deepEqual(restored.getRules(), store.getRules());
  assert.equal(restored.isFiltered({ title: 'sample', pages: 40 }), false);
  restored.toggleRule(restored.getRules()[0].id);
  assert.equal(restored.isFiltered({ title: 'sample', pages: 40 }), true);
});

test('page ranges keep matching counts and allow either endpoint to be omitted', () => {
  const { Store, encode } = model();
  const store = new Store();
  const counts = [undefined, 0, 19, 20, 21, 50, 51];
  for (const [minimum, maximum, visible] of [
    ['20', '50', [20, 21, 50]], ['20', '', [20, 21, 50, 51]],
    ['', '50', [19, 20, 21, 50]], ['20', '20', [20]], ['', '', counts]
  ]) {
    assert.equal(store.setPageFilterRange(encode(minimum, maximum)), true);
    assert.deepEqual(counts.filter(pages => !store.isFiltered({ pages })), visible);
  }
});

test('applying and clearing page bounds replace only page rules and keep the applied bounds after reload', async () => {
  const { Store, mode, encode, bounds } = model();
  const store = new Store();
  assert.equal(encode('50', '20'), null);
  assert.equal(encode('0', '20'), null);
  assert.equal(encode('12.5', ''), null);
  store.addRule(mode, '<40');
  store.addRule(0, 'existing title');
  store.setPageFilterRange(encode('020', '050'));
  assert.equal(store.setPageFilterRange('50..20'), false);
  assert.equal(store.setPageFilterRange('20..50'), false);
  await store.save({});
  const restored = new Store();
  await restored.load({});
  assert.deepEqual(bounds(restored.getRules()), { minimum: '20', maximum: '50' });
  const pageRule = restored.getRules().find(rule => rule.mode === mode);
  restored.toggleRule(pageRule.id);
  assert.equal(restored.isFiltered({ title: 'sample', pages: 20 }), false);
  assert.equal(restored.isFiltered({ title: 'sample', pages: 10 }), true);
  assert.equal(restored.setPageFilterRange(''), true);
  assert.equal(restored.isFiltered({ title: 'sample', pages: 10 }), false);
  assert.equal(restored.isFiltered({ title: 'existing title', pages: 50 }), true);
  assert.equal(restored.getRules().length, 1);
});

test('page and rating switches pause their rules independently and leave saved rules intact', () => {
  const { Store } = model();
  const store = new Store();
  store.addRule(4, '4');
  store.addRule(0, 'blocked');
  store.setPageFilterRange('20..50');
  const short = { title: 'sample', pages: 10, rating: 5 };
  const lowRating = { title: 'sample', pages: 30, rating: 3 };
  assert.equal(store.isFiltered(short), true);
  assert.equal(store.isFiltered(short, true, false), false);
  assert.equal(store.isFiltered(lowRating), true);
  assert.equal(store.isFiltered(lowRating, false, true), false);
  assert.equal(store.isFiltered({ ...short, title: 'blocked' }, false, false), true);
  assert.equal(store.isFiltered(short), true);
  assert.equal(store.getRules().length, 3);
});
