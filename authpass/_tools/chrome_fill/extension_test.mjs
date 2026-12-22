import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtemp, readFile, readdir, rm } from 'node:fs/promises';
import { join } from 'node:path';
import test from 'node:test';
import { extensionId } from './extension_key.mjs';

test('independent builds share one demo identity and isolate simulated authentication', async t => {
  const root = await mkdtemp(join(process.argv[2], 'pack-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  async function pack(name, mode) {
    const directory = join(root, name);
    const resource = directory + '.der';
    const origin = execFileSync(process.execPath, [
      join(import.meta.dirname, 'extension_key.mjs'), resource, directory, mode,
    ], { encoding: 'utf8' }).trim();
    const manifest = JSON.parse(await readFile(join(directory, 'manifest.json')));
    const key = await readFile(resource);
    assert.equal(manifest.key, key.toString('base64'));
    assert.equal(origin, 'chrome-extension://' + extensionId(key) + '/');
    assert.deepEqual(manifest.host_permissions, ['https://login.example.com/*']);
    assert.deepEqual(manifest.permissions, ['webNavigation', 'nativeMessaging']);
    const files = await readdir(directory);
    assert.deepEqual(files.sort(), [
      'button.js', 'fields.js', 'manifest.json', 'pair.html', 'pair.js',
      'profile.js', 'site.js', 'worker.js',
    ]);
    return origin;
  }
  const first = await pack('one', '--chooser');
  assert.equal(first, 'chrome-extension://gbcoinhcbgjejclfmmoacjciahhbhbcc/');
  assert.equal(await pack('two', '--chooser'), first);
  assert.notEqual(await pack('smoke', '--chooser-smoke'), first);
});
