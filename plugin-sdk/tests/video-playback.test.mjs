import assert from 'node:assert/strict';
import { afterEach, test } from 'node:test';
import { video } from '../examples/video-playback/index.js';

afterEach(() => {
  delete globalThis.host;
});

test('video-playback maps single-part Bilibili BV IDs without HTTP call', async () => {
  let called = 0;
  globalThis.host = {
    http: {
      async get() {
        called += 1;
        return { status: 200, async json() { return {}; } };
      },
    },
  };

  const target = await video({
    sourcePluginId: 'dev.mygo.bilibili',
    externalId: 'BV1GJ411x7h7',
  });
  assert.deepEqual(target, {
    url: 'https://player.bilibili.com/player.html?bvid=BV1GJ411x7h7&p=1',
    title: 'Bilibili',
  });
  assert.equal(called, 0);
});

test('video-playback resolves multi-part Bilibili cid to page number and falls back on error', async () => {
  globalThis.host = {
    http: {
      async get(url) {
        assert.equal(url, 'https://api.bilibili.com/x/web-interface/view?bvid=BV1GJ411x7h7');
        return {
          status: 200,
          async json() {
            return {
              data: {
                pages: [
                  { cid: 111, page: 1 },
                  { cid: 222, page: 3 },
                ],
              },
            };
          },
        };
      },
    },
  };

  const multi = await video({
    sourcePluginId: 'dev.mygo.bilibili',
    externalId: 'BV1GJ411x7h7|222',
  });
  assert.equal(multi.url, 'https://player.bilibili.com/player.html?bvid=BV1GJ411x7h7&p=3');

  // Network failure must gracefully fall back to p=1.
  globalThis.host = {
    http: {
      async get() {
        throw new Error('offline');
      },
    },
  };
  const fallback = await video({
    sourcePluginId: 'dev.mygo.bilibili',
    externalId: 'BV1GJ411x7h7|222',
  });
  assert.equal(fallback.url, 'https://player.bilibili.com/player.html?bvid=BV1GJ411x7h7&p=1');
});

test('video-playback maps YouTube IDs and rejects invalid or unsupported inputs', async () => {
  const yt = await video({
    sourcePluginId: 'com.example.youtube-music',
    externalId: 'dQw4w9WgXcQ|audio',
  });
  assert.deepEqual(yt, {
    url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    title: 'YouTube',
  });

  await assert.rejects(
    video({ sourcePluginId: 'dev.mygo.bilibili', externalId: 'not-a-bvid' }),
    /Unsupported Bilibili/,
  );
  await assert.rejects(
    video({ sourcePluginId: 'com.example.youtube', externalId: '' }),
    /Unsupported YouTube/,
  );
  await assert.rejects(
    video({ sourcePluginId: 'dev.other.source', externalId: '123' }),
    /Unsupported source/,
  );
});
