import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const local = name => join(import.meta.dirname, name);
const shared = name => local('../src/' + name);
const read = file => readFileSync(file, 'utf8');

// Use the same pairing transcript and storage receipt as Chrome. Keep the
// Chrome upload independent of the Firefox package.
function settings() {
  const page = read(shared('pair.js'));
  function part(first, after) {
    const start = page.indexOf(first);
    const end = page.indexOf(after, start);
    if (start < 0 || end < 0) throw Error('Review shared pairing page at ' + first);
    return page.slice(start, end);
  }
  return [
    part('async function compare() {', '\nfunction connected('),
    // The Chrome UI uses "browser" for the human-readable browser name.
    '((browser) => {',
    part('const siteList =', 'async function showPasskeys()'),
    part('async function changeSite(', 'void restore();'),
    '})("Firefox");',
  ].join('\n');
}

// Firefox 162 can expose an empty autocomplete property for form markers.
// Change only the token reader in the Firefox copy. Keep the shared form
// checks, including the second inspection just before writing.
function fields() {
  const source = read(shared('fields.js'));
  const parts = source.split('field.autocomplete.toLowerCase()');
  if (parts.length !== 2) throw Error('Review Firefox autocomplete handling');
  return parts.join('firefoxAutocomplete(field).toLowerCase()');
}

export function assemble(directory, { preview = false } = {}) {
  mkdirSync(directory);
  const manifest = JSON.parse(read(local('manifest.json')));
  if (preview) manifest.name += ' (Preview)';
  writeFileSync(join(directory, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
  for (const file of ['pair.html', 'content.js']) {
    copyFileSync(local(file), join(directory, file));
  }
  writeFileSync(join(directory, 'fields.js'), fields());
  // Use the same trusted-click and focus handling, with Firefox's own port
  // checks. No externally accessible extension resource is needed for the icon.
  const logo = 'data:image/png;base64,' + readFileSync(shared('icon32.png')).toString('base64');
  writeFileSync(join(directory, 'button.js'), [
    '((chrome, bindLogin) => {', read(shared('site.js')),
    'if (window !== top || !fieldPattern(window.origin)) return;',
    'const fieldLogo = ' + JSON.stringify(logo) + ';', read(shared('button.js')),
    '})(browser, firefoxField);', '',
  ].join('\n'));
  for (const file of ['pair.css', 'icon16.png', 'icon32.png', 'icon48.png', 'icon128.png']) {
    copyFileSync(shared(file), join(directory, file));
  }
  // Firefox's promise API lives under browser. Keep management out of
  // profile.js so a temporary add-on never advertises a Chrome manual build.
  const common = [read(shared('site.js')), read(shared('profile.js'))];
  for (const file of ['background.js', 'pair.js']) {
    const scripts = ['((chrome) => {', ...common, file === 'pair.js' ? settings() : '',
      read(local(file)), '})({ runtime: browser.runtime, permissions: browser.permissions });', ''];
    writeFileSync(join(directory, file), scripts.join('\n'));
  }
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const release = process.argv[3] === '--release';
  if (process.argv.length !== (release ? 4 : 3)) throw Error('Usage: node package.mjs NEW_DIRECTORY [--release]');
  assemble(resolve(process.argv[2]), { preview: !release });
}
