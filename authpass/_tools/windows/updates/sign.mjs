// WinSparkle signs the complete, final installer. Never pass the key on argv.
import { createHash, createPrivateKey, createPublicKey, sign, verify } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export function signedFeed(installer, bytes, manifest, sha, secret, publicKey) {
  const match = /^AuthPass-setup-(\d+\.\d+\.\d+)_([1-9]\d*)\.exe$/.exec(installer);
  if (!match || manifest.schema !== 2 || manifest.platform !== 'windows' ||
      manifest.format !== 'exe' || manifest.artifact !== installer ||
      manifest.dirty !== false || manifest.buildNumberAssigned !== true ||
      manifest.versionName !== match[1] || manifest.buildNumber !== Number(match[2]) ||
      !/^[a-f0-9]{40}$/.test(sha) || manifest.gitSha !== sha ||
      !bytes.length || manifest.sha256 !== createHash('sha256').update(bytes).digest('hex')) {
    throw new Error('Expected a clean Windows setup manifest matching this build and installer');
  }
  const key = createPrivateKey({ key: Buffer.from(secret, 'base64'), format: 'der', type: 'pkcs8' });
  const pub = createPublicKey(key);
  if (pub.asymmetricKeyType !== 'ed25519' ||
      Buffer.from(pub.export({ format: 'jwk' }).x, 'base64url').toString('base64') !== publicKey) {
    throw new Error('Signing key does not match the embedded WinSparkle key');
  }
  const signature = sign(null, bytes, key);
  if (!verify(null, bytes, pub, signature)) throw new Error('Invalid installer signature');
  const label = match[1] + '+' + match[2];
  return `<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>AuthPass for Windows</title>
    <item>
      <title>Version ${label}</title>
      <sparkle:releaseNotesLink>https://raw.githubusercontent.com/authpass/authpass/${sha}/authpass/CHANGELOG.md</sparkle:releaseNotesLink>
      <enclosure url="https://data.authpass.app/data/artifacts/${installer}"
        sparkle:version="${match[2]}" sparkle:shortVersionString="${label}"
        sparkle:os="windows" sparkle:installerArguments="/SILENT /SP- /NOICONS"
        sparkle:edSignature="${signature.toString('base64')}"
        length="${bytes.length}" type="application/octet-stream" />
    </item>
  </channel>
</rss>
`;
}

if (process.argv[1] && fileURLToPath(import.meta.url) === resolve(process.argv[1])) {
  const file = process.argv[2];
  const config = new URL('../../../windows/winsparkle.json', import.meta.url);
  const feed = signedFeed(
    basename(file), readFileSync(file), JSON.parse(readFileSync(file + '.manifest.json')),
    process.env.GITHUB_SHA, readFileSync(0, 'utf8').trim(),
    JSON.parse(readFileSync(config)).AUTHPASS_WIN_UPDATE_KEY,
  );
  writeFileSync(join(dirname(file), 'appcast.xml'), feed, { flag: 'wx' });
}
