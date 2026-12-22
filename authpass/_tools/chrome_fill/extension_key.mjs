import { createHash, generateKeyPairSync } from 'node:crypto';
import { writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

export function extensionId(key) {
  return createHash('sha256').update(key).digest('hex').slice(0, 32)
    .replace(/./g, digit => String.fromCharCode(97 + parseInt(digit, 16)));
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const key = publicKey.export({ type: 'spki', format: 'der' });
  writeFileSync(process.argv[2], key, { flag: 'wx' });
  console.log('chrome-extension://' + extensionId(key) + '/');
}
