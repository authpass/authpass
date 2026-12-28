import { createHash, generateKeyPairSync } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

// Chrome Web Store item owned by AuthPass. Never derive the expected
// identity from the very manifest used to configure the native host.
export const storeId = 'ihihmaghjcnhlgihikkiopeikigoicli';

export function extensionId(key) {
  return createHash('sha256').update(key).digest('hex').slice(0, 32)
    .replace(/./g, digit => String.fromCharCode(97 + parseInt(digit, 16)));
}

const source = name => readFileSync(join(import.meta.dirname, '../src', name));
export function readManifest() {
  const manifest = JSON.parse(readFileSync(join(import.meta.dirname, 'manifest.json')));
  const key = Buffer.from(manifest.key, 'base64');
  if (key.toString('base64') !== manifest.key || extensionId(key) !== storeId) {
    throw Error('Manifest key does not match the AuthPass Chrome Web Store ID');
  }
  return manifest;
}

// Keep the same allowlist for the signed app, the smoke tests and the store.
// Embed the field icon so no extension resources are exposed to the sites
// people sign in to. Only the help page on authpass.app may open pair.html.
export function assemble(directory, manifest) {
  mkdirSync(directory);
  const files = ['site.js', 'fields.js', 'profile.js', 'passkeys.js', 'webauthn.js', 'pair.html', 'pair.css',
    'pair.js', 'icon16.png', 'icon32.png', 'icon48.png', 'icon128.png'];
  for (const name of files) writeFileSync(join(directory, name), source(name));
  // An unpacked upgrade can start a cached worker against the new manifest.
  // Give each release a distinct script URL, keeping the same profile ID.
  const worker = 'worker-' + manifest.version + '.js';
  if (!/^\d+\.\d+\.\d+$/.test(manifest.version) || manifest.background.service_worker !== worker) {
    throw Error('Update the Chrome worker URL with the manifest version');
  }
  writeFileSync(join(directory, worker), source('worker.js'));
  const logo = 'data:image/png;base64,' + source('icon32.png').toString('base64');
  writeFileSync(join(directory, 'button.js'),
    'const fieldLogo = ' + JSON.stringify(logo) + ';\n' + source('button.js'));
  writeFileSync(join(directory, 'manifest.json'), JSON.stringify(manifest, null, 2));
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [resource, extension, mode] = process.argv.slice(2);
  const manifest = readManifest();
  // Desktop releases need only the registered identity. Never bundle the
  // browser client or generate an alternative key in a release build.
  if (resource === '--host') {
    if (mode !== undefined) throw Error('Expected --host [public-key-file]');
    if (extension) writeFileSync(extension, Buffer.from(manifest.key, 'base64'));
    console.log('chrome-extension://' + storeId + '/');
  } else {
    buildUnpacked(manifest, resource, extension, mode);
  }
}

function buildUnpacked(manifest, resource, extension, mode) {
  // Only the interactive build pins the Store identity. A build with
  // simulated presence gets a different key and native origin every time.
  if (mode === '--chooser-smoke') {
    const { publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
    manifest.key = publicKey.export({ type: 'spki', format: 'der' }).toString('base64');
  } else if (mode !== '--chooser') {
    throw Error('Expected chooser build mode');
  }
  const key = Buffer.from(manifest.key, 'base64');
  const id = extensionId(key);
  if (mode === '--chooser-smoke' && id === storeId) {
    throw Error('Smoke build cannot use the Chrome Web Store ID');
  }
  // Test kits serve a sample page on this computer. The Store package must
  // never request this host.
  manifest.host_permissions = ['https://login.example.com/*'];
  manifest.content_scripts = [{
    matches: manifest.host_permissions, js: ['site.js', 'fields.js', 'button.js'], run_at: 'document_end',
    all_frames: true,
  }, ...[['webauthn.js', 'MAIN'], ['passkeys.js', 'ISOLATED']].map(([script, world]) => ({
    matches: manifest.host_permissions, js: [script], run_at: 'document_start', world,
  }))];
  assemble(extension, manifest);
  writeFileSync(resource, key, { flag: 'wx' });
  console.log('chrome-extension://' + id + '/');
}
