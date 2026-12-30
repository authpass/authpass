import assert from 'node:assert/strict';
import { createHash, generateKeyPairSync, verify } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { signedFeed } from './sign.mjs';

const bytes = Buffer.from('synthetic setup');
const { publicKey, privateKey } = generateKeyPairSync('ed25519');
const key = Buffer.from(publicKey.export({ format: 'jwk' }).x, 'base64url').toString('base64');
const secret = privateKey.export({ type: 'pkcs8', format: 'der' }).toString('base64');
const installer = 'AuthPass-setup-2.0.0_3190.exe';
const sha = 'a'.repeat(40);
const manifest = {
  schema: 2, artifact: installer, format: 'exe', platform: 'windows',
  sha256: createHash('sha256').update(bytes).digest('hex'),
  gitSha: sha, dirty: false, buildNumberAssigned: true,
  versionName: '2.0.0', buildNumber: 3190,
};

test('CLI signs the exact installer from stdin key and preserves legacy feed fields', t => {
  const root = mkdtempSync(join(tmpdir(), 'authpass-update-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const tools = join(root, '_tools/windows/updates');
  mkdirSync(tools, { recursive: true });
  mkdirSync(join(root, 'windows'));
  const cli = join(tools, 'sign.mjs');
  copyFileSync(new URL('./sign.mjs', import.meta.url), cli);
  writeFileSync(join(root, 'windows/winsparkle.json'), JSON.stringify({ AUTHPASS_WIN_UPDATE_KEY: key }));
  writeFileSync(join(root, installer), bytes);
  writeFileSync(join(root, installer + '.manifest.json'), JSON.stringify(manifest));
  const child = spawnSync(process.execPath, [cli, installer], {
    input: secret + '\r\n', cwd: root, env: { ...process.env, GITHUB_SHA: sha }, encoding: 'utf8',
  });
  assert.equal(child.status, 0, child.stderr);
  const feed = readFileSync(join(root, 'appcast.xml'), 'utf8');
  assert.ok(!(feed + child.stdout + child.stderr).includes(secret));
  assert.ok(feed.includes('url="https://data.authpass.app/data/artifacts/' + installer + '"'));
  assert.ok(feed.includes('sparkle:version="3190"'));
  assert.ok(feed.includes('sparkle:shortVersionString="2.0.0+3190"'));
  assert.ok(feed.includes('length="' + bytes.length + '"'));
  const signature = Buffer.from(feed.match(/sparkle:edSignature="([^"]+)"/)[1], 'base64');
  assert.ok(verify(null, bytes, publicKey, signature));
  const changed = Buffer.from(bytes);
  changed[0] ^= 1;
  assert.ok(!verify(null, changed, publicKey, signature));
});

test('rejects the wrong key or an absent secret', () => {
  assert.throws(() => signedFeed(installer, bytes, manifest, sha, secret, 'wrong'), /key/);
  assert.throws(() => signedFeed(installer, bytes, manifest, sha, '', key));
});

test('rejects mismatched, dirty and unassigned builds', () => {
  for (const change of [
    { dirty: true }, { buildNumberAssigned: false }, { gitSha: 'b'.repeat(40) },
    { sha256: '0'.repeat(64) }, { versionName: '1.9.14' }, { buildNumber: 2385 },
    { artifact: 'other.exe' }, { platform: 'linux' }, { format: 'zip' }, { schema: 1 },
  ]) {
    assert.throws(() => signedFeed(installer, bytes, { ...manifest, ...change }, sha, secret, key), /manifest/);
  }
});
