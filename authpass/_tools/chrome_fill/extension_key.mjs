import { createHash, generateKeyPairSync } from 'node:crypto';
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

export function extensionId(key) {
  return createHash('sha256').update(key).digest('hex').slice(0, 32)
    .replace(/./g, digit => String.fromCharCode(97 + parseInt(digit, 16)));
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [resource, extension, mode] = process.argv.slice(2);
  const manifest = JSON.parse(readFileSync(join(import.meta.dirname, 'manifest.json')));
  // The committed public key gives the unpacked demo one stable ID. A test
  // build with simulated presence must never use that identity.
  if (mode === '--chooser-smoke') {
    const { publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
    manifest.key = publicKey.export({ type: 'spki', format: 'der' }).toString('base64');
  } else if (mode !== '--chooser') {
    throw Error('Expected chooser build mode');
  }
  mkdirSync(extension);
  for (const name of ['site.js', 'fields.js', 'button.js', 'worker.js', 'profile.js', 'pair.html', 'pair.js']) {
    copyFileSync(join(import.meta.dirname, name), join(extension, name));
  }
  writeFileSync(join(extension, 'manifest.json'), JSON.stringify(manifest, null, 2));
  const key = Buffer.from(manifest.key, 'base64');
  writeFileSync(resource, key, { flag: 'wx' });
  console.log('chrome-extension://' + extensionId(key) + '/');
}
