import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const parserSource = readFileSync(
  new URL('../entry/src/main/ets/services/GalleryPageParser.ets', import.meta.url),
  'utf8'
).replaceAll('\r\n', '\n');

const jsSource = parserSource
  .replace(/^import[\s\S]*?;\n/m, '')
  .replace(/export interface [\s\S]*?\n\}\n/g, '')
  .replace(/export function /g, 'function ')
  .replace(/:\s*(?:RegExp|GalleryPageParseResult|GalleryPageUrlInfo\s*\|\s*null|string|boolean|number)(?=[,)=\s;])/g, '');

const { parseGalleryPage } = Function(jsSource + '\nreturn { parseGalleryPage };')();

test('parseGalleryPage ignores forumtoken static link when fullimg is absent', () => {
  const html = `
    <script>var showkey="abc123def";</script>
    <div id="i3"><a onclick="return load_image(3,'tok')"><img id="img" src="https://abcd.hath.network/h/real/002.jpg" style="width:837px" /></a></div>
    <div id="i6">
      <a href="#" onclick="return nl('12345-67890')">Reload</a>
      <a href="#" onclick="prompt('Copy the URL below.', 'https://e-hentai.org/r/deadbeef/forumtoken/1000-2/002.jpg')">Generate a static forum image link</a>
    </div>
  `;
  const result = parseGalleryPage(html, 'https://e-hentai.org/s/tok/1000-2');
  assert.ok(result.page);
  assert.equal(result.page.imageUrl, 'https://abcd.hath.network/h/real/002.jpg');
  assert.equal(result.page.originImageUrl, '');
  assert.equal(result.page.skipHathKey, '12345-67890');
});

test('parseGalleryPage preserves real fullimg original URL when present', () => {
  const html = `
    <script>var showkey="abc123def";</script>
    <div id="i3"><img id="img" src="https://abcd.hath.network/h/sample/002.jpg" style="width:1280px" /></div>
    <div id="i7">
      <a href="https://e-hentai.org/fullimg/1000/2/tok/002.jpg?key=1&amp;x=2">Download original 2400 x 3400 source</a>
    </div>
    <div id="i6">
      <a href="#" onclick="prompt('Copy the URL below.', 'https://e-hentai.org/r/deadbeef/forumtoken/1000-2/002.jpg')">Generate a static forum image link</a>
    </div>
  `;
  const result = parseGalleryPage(html, 'https://e-hentai.org/s/tok/1000-2');
  assert.ok(result.page);
  assert.equal(result.page.imageUrl, 'https://abcd.hath.network/h/sample/002.jpg');
  assert.equal(result.page.originImageUrl, 'https://e-hentai.org/fullimg/1000/2/tok/002.jpg?key=1&x=2');
});
