import { createHash, generateKeyPairSync } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

export function extensionId(key) {
  return createHash('sha256').update(key).digest('hex').slice(0, 32)
    .replace(/./g, digit => String.fromCharCode(97 + parseInt(digit, 16)));
}

const source = name => readFileSync(join(import.meta.dirname, '../src', name));
export function readManifest() {
  return JSON.parse(readFileSync(join(import.meta.dirname, 'manifest.json')));
}

// Keep the same allowlist for the signed app, the smoke tests and the store.
// Embed the field icon so no extension resources are exposed to websites.
export function assemble(directory, manifest) {
  mkdirSync(directory);
  const files = ['site.js', 'fields.js', 'worker.js', 'profile.js', 'pair.html', 'pair.css',
    'pair.js', 'icon16.png', 'icon32.png', 'icon48.png', 'icon128.png'];
  for (const name of files) writeFileSync(join(directory, name), source(name));
  const logo = 'data:image/png;base64,' + source('icon32.png').toString('base64');
  writeFileSync(join(directory, 'button.js'),
    'const fieldLogo = ' + JSON.stringify(logo) + ';\n' + source('button.js'));
  writeFileSync(join(directory, 'manifest.json'), JSON.stringify(manifest, null, 2));
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [resource, extension, mode] = process.argv.slice(2);
  const manifest = readManifest();
  // The committed public key gives the unpacked demo one stable ID. A test
  // build with simulated presence must never use that identity.
  if (mode === '--chooser-smoke') {
    const { publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
    manifest.key = publicKey.export({ type: 'spki', format: 'der' }).toString('base64');
  } else if (mode !== '--chooser') {
    throw Error('Expected chooser build mode');
  }
  assemble(extension, manifest);
  const key = Buffer.from(manifest.key, 'base64');
  writeFileSync(resource, key, { flag: 'wx' });
  console.log('chrome-extension://' + extensionId(key) + '/');
}
