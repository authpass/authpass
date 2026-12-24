import { execFileSync } from 'node:child_process';
import { chmodSync, constants, copyFileSync, mkdirSync, mkdtempSync, readdirSync, rmSync, utimesSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { assemble, readManifest } from './extension_key.mjs';

const [directory, option, ...rest] = process.argv.slice(2);
if (!directory || rest.length || ![undefined, '--manual'].includes(option)) {
  throw Error('Usage: node package.mjs OUTPUT_DIRECTORY [--manual]');
}
const manual = option === '--manual';
const output = resolve(directory);
const manifest = readManifest();
// The Store supplies the identity. A copy that people load by hand needs the
// manifest key, or Chrome gives it an ID that AuthPass rejects.
if (!manual) delete manifest.key;
const name = 'authpass-autofill-chrome-' + manifest.version + (manual ? '-manual' : '') + '.zip';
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
