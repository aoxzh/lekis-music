import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const sdkRoot = path.resolve(__dirname, '..');

const pluginSchema = JSON.parse(
  fs.readFileSync(path.join(sdkRoot, 'schema/plugin.schema.json'), 'utf8'),
);
const catalogSchema = JSON.parse(
  fs.readFileSync(path.join(sdkRoot, 'schema/rule-catalog.schema.json'), 'utf8'),
);

/**
 * Lightweight validator enforcing the exact constraints declared in plugin.schema.json
 * without external npm dependencies.
 */
function validateManifestAgainstSchema(manifest, schema) {
  assert.equal(typeof manifest, 'object');
  assert.ok(manifest !== null && !Array.isArray(manifest));

  for (const req of schema.required) {
    assert.ok(req in manifest, `missing required field: ${req}`);
  }

  const props = schema.properties;
  assert.match(manifest.id, new RegExp(props.id.pattern));
  assert.equal(typeof manifest.name, 'string');
  assert.ok(manifest.name.length >= props.name.minLength && manifest.name.length <= props.name.maxLength);
  assert.match(manifest.version, new RegExp(props.version.pattern));
  assert.match(manifest.apiVersion, new RegExp(props.apiVersion.pattern));
  assert.equal(typeof manifest.minAppVersion, 'string');
  assert.ok(props.runtime.enum.includes(manifest.runtime), `invalid runtime: ${manifest.runtime}`);

  assert.ok(Array.isArray(manifest.kinds) && manifest.kinds.length >= props.kinds.minItems);
  const kindSet = new Set(manifest.kinds);
  assert.equal(kindSet.size, manifest.kinds.length, 'kinds must be unique');
  for (const kind of manifest.kinds) {
    assert.ok(props.kinds.items.enum.includes(kind), `invalid kind: ${kind}`);
  }

  if (manifest.runtime === 'js' || manifest.runtime === 'wasm') {
    assert.equal(typeof manifest.entry, 'string');
    assert.ok(manifest.entry.length > 0);
  }
  if (manifest.runtime === 'rule') {
    assert.ok(
      typeof manifest.rule === 'object' || (typeof manifest.entry === 'string' && manifest.entry.length > 0),
      'rule runtime requires inline rule or entry',
    );
  }

  if (manifest.permissions !== undefined) {
    const allowedPermKeys = new Set(Object.keys(props.permissions.properties));
    for (const key of Object.keys(manifest.permissions)) {
      assert.ok(allowedPermKeys.has(key), `unexpected permissions key: ${key}`);
    }
    if (manifest.permissions.network !== undefined) {
      assert.ok(Array.isArray(manifest.permissions.network));
      for (const host of manifest.permissions.network) {
        assert.equal(typeof host, 'string');
      }
    }
    if (manifest.permissions.storageKb !== undefined) {
      assert.ok(Number.isInteger(manifest.permissions.storageKb));
      assert.ok(
        manifest.permissions.storageKb >= props.permissions.properties.storageKb.minimum &&
          manifest.permissions.storageKb <= props.permissions.properties.storageKb.maximum,
      );
    }
  }

  if (manifest.settings !== undefined) {
    assert.ok(Array.isArray(manifest.settings));
    const keyRe = new RegExp(props.settings.items.properties.key.pattern);
    const allowedTypes = props.settings.items.properties.type.enum;
    for (const s of manifest.settings) {
      for (const req of props.settings.items.required) {
        assert.ok(req in s, `setting missing ${req}`);
      }
      assert.match(s.key, keyRe);
      assert.ok(allowedTypes.includes(s.type), `invalid setting type: ${s.type}`);
    }
  }
}

function validateCatalogAgainstSchema(catalog, schema) {
  const entryDef = schema.$defs.catalogEntry;
  const checkEntry = (entry) => {
    assert.equal(typeof entry, 'object');
    for (const req of entryDef.required) {
      assert.equal(typeof entry[req], 'string');
      assert.ok(entry[req].length >= 1, `empty catalog entry field: ${req}`);
    }
    if (entry.runtime !== undefined) {
      assert.ok(entryDef.properties.runtime.enum.includes(entry.runtime));
    }
    if (entry.sha256 !== undefined) {
      assert.match(entry.sha256, new RegExp(entryDef.properties.sha256.pattern));
    }
  };

  if (Array.isArray(catalog)) {
    for (const item of catalog) checkEntry(item);
  } else {
    assert.equal(catalog.version, 1);
    assert.ok(Array.isArray(catalog.plugins));
    for (const item of catalog.plugins) checkEntry(item);
  }
}

test('plugin.schema.json declares API 1.3 structure and runtimes', () => {
  assert.equal(pluginSchema.$schema, 'https://json-schema.org/draft/2020-12/schema');
  assert.deepEqual(pluginSchema.properties.runtime.enum, ['js', 'wasm', 'rule', 'none']);
  assert.ok(pluginSchema.properties.rule);
  assert.ok(pluginSchema.properties.signature);
  assert.ok(pluginSchema.properties.publicKey);
});

test('rule-catalog.schema.json supports both wrapped object and flat array catalogs', () => {
  assert.equal(catalogSchema.$schema, 'https://json-schema.org/draft/2020-12/schema');
  assert.equal(catalogSchema.oneOf.length, 2);

  validateCatalogAgainstSchema(
    {
      version: 1,
      name: 'Community Catalog',
      plugins: [
        {
          id: 'dev.lekis.example.open-archive-rule',
          name: 'Open Archive',
          version: '1.0.0',
          runtime: 'rule',
          ruleUrl: 'https://example.com/rules/open-archive.json',
          network: ['archive.org'],
        },
        {
          id: 'dev.lekis.example.lrclib',
          name: 'LRCLIB',
          version: '1.0.0',
          runtime: 'js',
          package: 'https://example.com/plugins/lrclib.zip',
          sha256: 'a'.repeat(64),
        },
      ],
    },
    catalogSchema,
  );

  validateCatalogAgainstSchema(
    [
      {
        id: 'rule.demo',
        name: 'Demo Rule',
        version: '1.0.0',
        runtime: 'rule',
        rule: 'rules/demo.json',
      },
    ],
    catalogSchema,
  );
});

test('all example plugin.json manifests satisfy plugin.schema.json', () => {
  const examplesDir = path.join(sdkRoot, 'examples');
  const entries = fs.readdirSync(examplesDir, { withFileTypes: true }).filter((d) => d.isDirectory());
  assert.ok(entries.length >= 5, 'expected at least 5 example plugins');

  for (const dir of entries) {
    const manifestPath = path.join(examplesDir, dir.name, 'plugin.json');
    assert.ok(fs.existsSync(manifestPath), `missing plugin.json in ${dir.name}`);
    const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
    validateManifestAgainstSchema(manifest, pluginSchema);
    if (manifest.entry) {
      const entryPath = path.join(examplesDir, dir.name, manifest.entry);
      assert.ok(fs.existsSync(entryPath), `missing entry ${manifest.entry} in ${dir.name}`);
    }
  }
});
