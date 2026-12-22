import { execFileSync } from 'node:child_process';
import { chmodSync, constants, copyFileSync, mkdirSync, mkdtempSync, readdirSync, rmSync, utimesSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { assemble, readManifest } from './extension_key.mjs';

if (process.argv.length !== 3) throw Error('Usage: node package.mjs OUTPUT_DIRECTORY');
const output = resolve(process.argv[2]);
const manifest = readManifest();
// The Store supplies the identity. Only local builds need the manifest key.
delete manifest.key;
const name = 'authpass-autofill-chrome-' + manifest.version + '.zip';
mkdirSync(output, { recursive: true });
const staging = mkdtempSync(join(output, 'package-'));
try {
  const cwd = join(staging, 'extension');
  assemble(cwd, manifest);
  // Stable order, permissions and UTC timestamps, no extra attributes.
  const files = readdirSync(cwd).sort();
  for (const file of files) {
    chmodSync(join(cwd, file), 0o644);
    utimesSync(join(cwd, file), 946684800, 946684800);
  }
  // A seekable output lets zip write sizes in the local headers. Streaming
  // stored entries with trailing data descriptors fails Store validation.
  const archive = join(staging, name);
  execFileSync('zip', ['-X', '-0', '-q', archive, ...files],
    { cwd, env: { PATH: process.env.PATH, TZ: 'UTC' } });
  copyFileSync(archive, join(output, name), constants.COPYFILE_EXCL);
  console.log(name);
} finally {
  rmSync(staging, { recursive: true, force: true });
}
