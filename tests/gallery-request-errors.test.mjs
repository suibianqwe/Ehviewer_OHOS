import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const root = new URL('../entry/src/main/ets/', import.meta.url);

function functions(file, names) {
  const source = readFileSync(new URL(file, root), 'utf8').replaceAll('\r\n', '\n');
  return names.map(name => {
    const start = source.indexOf('function ' + name + '(');
    assert.ok(start >= 0, name);
    return source.slice(start, source.indexOf('\n}', start) + 2)
      .replace(/: (?:Record<string, Object>|EhHttpResponse|GalleryListLoadResult|GallerySite|string|number|boolean)(?=[,)=\s{])/g, '');
  }).join('\n');
}

const parser = functions('services/GalleryListParser.ets', ['galleryAccessWarning', 'parseWarning']);
const http = functions('services/EhHttpClient.ets', [
  'galleryResponseError', 'galleryListWarningMessage', 'responseHeaderValue', 'httpStatusMessage', 'isTransientStatus'
]);
const shared = functions('shared/EhShared.ets', ['gallerySiteName', 'galleryListFailureMessage']);
const locale = functions('shared/GalleryRequestStatusText.ets', ['galleryRequestStatusZh']);
const { parseWarning, galleryResponseError, galleryListFailureMessage, galleryListWarningMessage,
  galleryRequestStatusZh } = Function('cleanText', 'GallerySite',
  [parser, http, shared, locale, 'return { parseWarning, galleryResponseError, galleryListFailureMessage,',
    'galleryListWarningMessage, galleryRequestStatusZh };'].join('\n'))(
  text => text.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim(), { E: 'e', Ex: 'ex' });

test('the real HTTP 200 block page keeps its reason and remaining time in the gallery error', () => {
  const body = 'This IP address has been temporarily banned due to an excessive request rate. ' +
    'The ban expires in 8 hours and 24 minutes';
  const message = galleryListWarningMessage(parseWarning(body));
  assert.equal(message, 'IP temporarily banned: 8 hours, 24 minutes');
  assert.equal(galleryListFailureMessage({ statusCode: 200, message }, 'e'),
    'Load failed: IP temporarily banned: 8 hours, 24 minutes\nE-Hentai');
  assert.match(galleryRequestStatusZh(message), /临时封禁.*8 小时 24 分钟/);
});

test('site access, empty results and parser failures yield distinct messages', () => {
  assert.equal(parseWarning('Your IP address has been banned'), 'IP banned');
  assert.equal(galleryListWarningMessage(parseWarning('<p>No hits found</p>')), 'No results');
  assert.equal(parseWarning('<p>You do not have any watched tags</p>'), 'No watched tags');
  assert.equal(parseWarning('<title>Just a moment...</title>'), 'Site verification required; use web sign in');
  assert.equal(parseWarning('unexpected text'), 'Response is not HTML; check content encoding or network interception');
  assert.equal(parseWarning('<html><p>Unknown layout</p></html>'), 'No gallery rows parsed');
});

test('HTTP status and the original client’s Sad Panda response stay distinct', () => {
  const response = (statusCode, body = '', headers = {}) => ({ statusCode, body, headers });
  assert.equal(galleryResponseError(response(200)), 'The server returned an empty response');
  assert.equal(galleryResponseError(response(200, 'image', { 'Content-Disposition': ['inline; filename="sadpanda.jpg"'] })),
    'Login or Cookie required');
  assert.equal(galleryResponseError(response(302, '', { Location: 'https://forums.e-hentai.org/remoteapi.php?ex=x' })),
    'Login or Cookie required');
  assert.equal(galleryResponseError(response(403, 'denied')), 'Access denied: check login cookies or site permission');
  assert.equal(galleryResponseError(response(429)), 'Too many requests: slow down and retry later');
});

test('error bodies replace generic detail, reader and comment parse failures only when recognized', () => {
  const response = body => ({ statusCode: 200, body });
  assert.equal(galleryResponseError(response('<p>This gallery is pining for the fjords.</p>'),
    'No gallery identity parsed'), 'Gallery removed');
  assert.equal(galleryResponseError(response('You have exceeded your image viewing limits.'),
    'No image URL parsed'), 'Image limit reached: wait for quota reset or use original site settings');
  assert.equal(galleryResponseError(response('<title>Just a moment...</title>'),
    'Comment submission could not be confirmed.'), 'Site verification required; use web sign in');
  assert.equal(galleryResponseError(response('<p>Unknown response</p>'),
    'No gallery identity parsed'), 'No gallery identity parsed');
});
