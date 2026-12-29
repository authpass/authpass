// Write an isolated Windows VM scenario containing only the reviewed client,
// driver and synthetic pages. The VM controller enforces the final size limit.
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { gzipSync } from 'node:zlib';

if (process.argv.length !== 3) throw Error('Usage: node windows_scenario.mjs NEW_SCENARIO.ps1');
const files = [
  ...['check.mjs', 'fixture.mjs', 'package.mjs', 'manifest.json', 'background.js',
    'content.js', 'pair.js', 'pair.html'].map(file => 'browser_extensions/autofill/firefox/' + file),
  ...['site.js', 'profile.js', 'pair.js', 'fields.js', 'pair.css', 'icon16.png', 'icon32.png',
    'icon48.png', 'icon128.png'].map(file => 'browser_extensions/autofill/src/' + file),
  'authpass/_tools/chrome_fill/sample.mjs', 'authpass/_tools/chrome_fill/fixture.html',
  'authpass/web/autofill-test.html', 'authpass/web/autofill-test-sign-up.html',
];
const archive = gzipSync(execFileSync('tar', ['-cf', '-', ...files], {
  cwd: join(import.meta.dirname, '../../..'), env: { ...process.env, COPYFILE_DISABLE: '1' },
}), { level: 9 });
const template = readFileSync(join(import.meta.dirname, 'windows.ps1'), 'utf8');
const parts = template.split('@ARCHIVE@');
if (parts.length !== 2) throw Error('Expected one archive placeholder');
writeFileSync(process.argv[2], parts.join(archive.toString('base64')), { flag: 'wx' });
console.log(files.join('\n'));
