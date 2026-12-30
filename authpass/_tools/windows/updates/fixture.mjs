// Disposable GUI test only. Serve one locally built installer on loopback.
import { createHash, generateKeyPairSync } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { basename } from 'node:path';
import { signedFeed } from './sign.mjs';

const [, , file, ready, sha] = process.argv;
const bytes = readFileSync(file);
const installer = basename(file);
const manifest = {
  schema: 2, platform: 'windows', format: 'exe', dirty: false,
  gitSha: sha, artifact: installer, versionName: '2.0.0', buildNumber: 9999,
  buildNumberAssigned: true, sha256: createHash('sha256').update(bytes).digest('hex'),
};
const { privateKey, publicKey } = generateKeyPairSync('ed25519');
const key = Buffer.from(publicKey.export({ format: 'jwk' }).x, 'base64url').toString('base64');
const xml = signedFeed(installer, bytes, manifest, sha,
  privateKey.export({ format: 'der', type: 'pkcs8' }).toString('base64'), key);
const tampered = Buffer.from(bytes);
tampered[tampered.length - 1] ^= 1;

const server = createServer((req, res) => {
  const match = /^\/(legacy|valid|tampered|unsigned)\/(.+)$/.exec(req.url);
  if (!match) return res.writeHead(404).end();
  const [, mode, name] = match;
  if (name === 'appcast.xml') {
    // Use the VM's current-user install and avoid any external release notes.
    let feed = xml.replace(/<sparkle:releaseNotesLink>.*<\/sparkle:releaseNotesLink>/, '')
      .replace('https://data.authpass.app/data/artifacts/', origin + '/' + mode + '/')
      .replace('/SILENT', '/CURRENTUSER /VERYSILENT /SUPPRESSMSGBOXES /NORESTART');
    if (mode === 'unsigned') feed = feed.replace(/sparkle:edSignature="[^"]+"/, '');
    res.writeHead(200, { 'Content-Type': 'application/xml', 'Content-Length': Buffer.byteLength(feed) });
    return res.end(feed);
  }
  if (name !== installer) return res.writeHead(404).end();
  console.log(mode, 'requested installer');
  res.writeHead(200, { 'Content-Type': 'application/octet-stream', 'Content-Length': bytes.length });
  res.end(mode === 'tampered' ? tampered : bytes);
});
let origin;
server.listen(0, '127.0.0.1', () => {
  origin = 'http://127.0.0.1:' + server.address().port;
  writeFileSync(ready, JSON.stringify({ origin, key, digest: manifest.sha256 }));
});
