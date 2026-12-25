import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { afterEach, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { lyrics } from '../examples/lrclib-lyrics/index.ts';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const exampleDir = path.resolve(__dirname, '../examples/lrclib-lyrics');

afterEach(() => {
  delete globalThis.host;
});

function installHost({ status = 200, body = {}, preferSynced = true } = {}) {
  const requests = [];
  const warnings = [];
  globalThis.host = {
    http: {
      async get(url, options) {
        requests.push({ url, options });
        return {
          status,
          headers: {},
          async json() {
            return body;
          },
          async text() {
            return JSON.stringify(body);
          },
        };
      },
    },
    setting(key) {
      if (key === 'preferSynced') return preferSynced;
      return undefined;
    },
    log: {
      debug() {},
      info() {},
      warn(...args) {
        warnings.push(args.join(' '));
      },
      error() {},
    },
  };
  return { requests, warnings };
}

test('lrclib-lyrics prefers synced LRC when preferSynced is true', async () => {
  const { requests } = installHost({
    preferSynced: true,
    body: {
      syncedLyrics: '[00:01.00]Hello moon',
      plainLyrics: 'Hello moon',
      duration: 215,
    },
  });

  const result = await lyrics({
    track: {
      title: 'Moonlight',
      artists: ['Luna', 'Sol'],
      album: 'Night',
      durationMs: 215400,
    },
  });

  assert.equal(requests.length, 1);
  assert.equal(requests[0].url, 'https://lrclib.net/api/get');
  assert.deepEqual(requests[0].options.query, {
    track_name: 'Moonlight',
    artist_name: 'Luna',
    album_name: 'Night',
    duration: 215,
  });
  assert.deepEqual(result, {
    format: 'lrc',
    content: '[00:01.00]Hello moon',
    confidence: 0.9,
  });
});

test('lrclib-lyrics returns plain lyrics when preferSynced is false or syncedLyrics missing', async () => {
  installHost({
    preferSynced: false,
    body: {
      syncedLyrics: '[00:01.00]Hello moon',
      plainLyrics: 'Hello moon plain',
      duration: 180,
    },
  });

  const plain = await lyrics({
    track: { title: 'Moonlight', artists: ['Luna'] },
  });
  assert.deepEqual(plain, {
    format: 'plain',
    content: 'Hello moon plain',
    confidence: 0.8,
  });
});

test('lrclib-lyrics returns null on 404 and logs warning on non-200 errors', async () => {
  const notFound = installHost({ status: 404 });
  assert.equal(await lyrics({ track: { title: 'Missing', artists: [] } }), null);
  assert.equal(notFound.warnings.length, 0);

  const serverErr = installHost({ status: 503 });
  assert.equal(await lyrics({ track: { title: 'Err', artists: [] } }), null);
  assert.equal(serverErr.warnings.length, 1);
  assert.match(serverErr.warnings[0], /503/);
});

test('lrclib-lyrics locale files cover the declared setting label key', () => {
  const manifest = JSON.parse(fs.readFileSync(path.join(exampleDir, 'plugin.json'), 'utf8'));
  const labelKey = manifest.settings[0].label;
  for (const locale of ['en.json', 'zh-CN.json']) {
    const dict = JSON.parse(fs.readFileSync(path.join(exampleDir, 'locales', locale), 'utf8'));
    assert.equal(typeof dict[labelKey], 'string');
    assert.ok(dict[labelKey].length > 0);
  }
});
