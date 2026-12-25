import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const manifestPath = path.resolve(__dirname, '../examples/open-rule-source/plugin.json');
const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));

function hostAllowed(hostname, patterns) {
  const host = hostname.toLowerCase();
  return patterns.some((raw) => {
    const p = raw.toLowerCase();
    if (p.startsWith('*.')) {
      const suffix = p.slice(2);
      return host === suffix || host.endsWith(`.${suffix}`);
    }
    return host === p;
  });
}

test('open-rule-source manifest declares API 1.3 declarative rule runtime', () => {
  assert.equal(manifest.id, 'dev.lekis.example.open-archive-rule');
  assert.equal(manifest.apiVersion, '1.3');
  assert.equal(manifest.runtime, 'rule');
  assert.deepEqual(manifest.kinds, ['source']);
  assert.equal(manifest.entry, undefined);
  assert.ok(manifest.rule && typeof manifest.rule === 'object');
});

test('open-rule-source URLs are HTTPS and within declared permissions.network', () => {
  const network = manifest.permissions?.network ?? [];
  assert.ok(network.length > 0);

  const baseUrl = new URL(manifest.rule.baseUrl);
  assert.equal(baseUrl.protocol, 'https:');
  assert.ok(hostAllowed(baseUrl.hostname, network));

  const artworkTemplate = manifest.rule.search.fields.artworkUrl.template;
  const artworkHost = new URL(artworkTemplate.replace('{{value}}', 'sample')).hostname;
  assert.ok(hostAllowed(artworkHost, network));
});

test('open-rule-source defines complete search, stream, and browse sections', () => {
  const { search, stream, browse } = manifest.rule;

  assert.equal(search.request.method, 'GET');
  assert.equal(search.list, '$.response.docs[*]');
  assert.ok(search.fields.id && search.fields.title && search.fields.artists);
  assert.equal(search.pageParam.mode, 'page');
  assert.equal(search.pageParam.start, 1);

  assert.ok(Array.isArray(stream.steps) && stream.steps.length === 1);
  assert.ok(stream.steps[0].extract.audioFile.regex);
  assert.equal(stream.url, '{{baseUrl}}/download/{{id}}/{{vars.audioFile}}');

  assert.ok(Array.isArray(browse.root) && browse.root.length >= 1);
  assert.ok(Array.isArray(browse.routes) && browse.routes.length >= 1);
  assert.equal(browse.routes[0].prefix, 'collection:');
  assert.equal(browse.routes[0].itemKind, 'track');
});
