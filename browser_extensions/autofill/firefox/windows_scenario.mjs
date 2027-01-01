// Write an isolated Windows VM scenario containing only the reviewed client,
// driver and synthetic pages. The VM controller enforces the final size limit.
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { assemble } from './package.mjs';

if (process.argv.length !== 3) throw Error('Usage: node windows_scenario.mjs NEW_SCENARIO.ps1');
const files = [
  ...['check.mjs', 'marionette.mjs', 'fixture.mjs'].map(file => 'browser_extensions/autofill/firefox/' + file),
  'authpass/_tools/chrome_fill/sample.mjs', 'authpass/_tools/chrome_fill/fixture.html',
  'authpass/web/autofill-test.html', 'authpass/web/autofill-test-sign-up.html',
];
// Ship the assembled add-on so unused Chromium sources don't consume the
// VM runner's limited dispatch payload.
const dir = mkdtempSync(join(dirname(resolve(process.argv[2])), 'bundle-'));
let archive;
try {
  const extension = join(dir, 'extension');
  assemble(extension);
  // Leave standalone comments out of this size-constrained VM copy only.
  for (const name of ['background.js', 'button.js', 'content.js', 'fields.js', 'pair.js']) {
    const file = join(extension, name);
    const source = readFileSync(file, 'utf8');
    const compact = source.replace(/^[ \t]*\/\/.*$/gm, '');
    if (source === compact) throw Error('Review VM packaging for ' + name);
    writeFileSync(file, compact);
  }
  archive = execFileSync('tar', ['-cJf', '-', ...files, '-C', dir, 'extension'], {
    cwd: join(import.meta.dirname, '../../..'), env: { ...process.env, COPYFILE_DISABLE: '1' },
  });
} finally {
  rmSync(dir, { recursive: true, force: true });
}
const template = readFileSync(join(import.meta.dirname, 'windows.ps1'), 'utf8');
const parts = template.split('@ARCHIVE@');
if (parts.length !== 2) throw Error('Expected one archive placeholder');
writeFileSync(process.argv[2], parts.join(archive.toString('base64')), { flag: 'wx' });
console.log(files.join('\n'));
