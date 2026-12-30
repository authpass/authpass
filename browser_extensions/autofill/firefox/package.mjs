import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const local = name => join(import.meta.dirname, name);
const shared = name => local('../src/' + name);
const read = file => readFileSync(file, 'utf8');

// Use the same pairing transcript and storage receipt as Chrome. Keep the
// Chrome upload independent of the Firefox package.
function comparison() {
  const page = read(shared('pair.js'));
  const start = page.indexOf('async function compare() {');
  const end = page.indexOf('\nfunction connected(', start);
  if (start < 0 || end < 0) throw Error('Review the shared pairing flow');
  return page.slice(start, end);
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
  for (const file of ['pair.css', 'icon16.png', 'icon32.png', 'icon48.png', 'icon128.png']) {
    copyFileSync(shared(file), join(directory, file));
  }
  // Firefox's promise API lives under browser. Expose just runtime to
  // profile.js so a temporary add-on never advertises a Chrome manual build.
  const common = [read(shared('site.js')), read(shared('profile.js'))];
  for (const file of ['background.js', 'pair.js']) {
    const scripts = ['((chrome) => {', ...common, file === 'pair.js' ? comparison() : '',
      read(local(file)), '})({ runtime: browser.runtime });', ''];
    writeFileSync(join(directory, file), scripts.join('\n'));
  }
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const release = process.argv[3] === '--release';
  if (process.argv.length !== (release ? 4 : 3)) throw Error('Usage: node package.mjs NEW_DIRECTORY [--release]');
  assemble(resolve(process.argv[2]), { preview: !release });
}
