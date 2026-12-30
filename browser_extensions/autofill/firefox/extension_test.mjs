import assert from 'node:assert/strict';
import { existsSync, mkdtempSync, readFileSync, readdirSync, renameSync, rmSync,
  symlinkSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import test from 'node:test';
import { runInNewContext, Script } from 'node:vm';
import { assemble } from './package.mjs';
import { watchRegistration } from './linux_registration.mjs';

const read = file => readFileSync(join(import.meta.dirname, file), 'utf8');
const manifest = JSON.parse(read('manifest.json'));

test('release packaging keeps the pinned ID, limited permissions and data disclosures', t => {
  const dir = mkdtempSync(join(process.argv[2], 'preview-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const build = join(dir, 'extension');
  assemble(build);
  assert.deepEqual(JSON.parse(readFileSync(join(build, 'manifest.json'))), manifest);
  assert.equal(manifest.name, 'AuthPass for Firefox');
  assert.equal(manifest.browser_specific_settings.gecko.strict_min_version, '162.0');
  assert.deepEqual(manifest.browser_specific_settings.gecko.data_collection_permissions, {
    required: ['authenticationInfo', 'personallyIdentifyingInfo', 'browsingActivity', 'websiteContent'],
  });
  const preview = join(dir, 'preview');
  assemble(preview, { preview: true });
  assert.equal(JSON.parse(readFileSync(join(preview, 'manifest.json'))).name, 'AuthPass for Firefox (Preview)');
  const files = readdirSync(build).sort();
  assert.deepEqual(files, ['background.js', 'content.js', 'fields.js', 'icon128.png', 'icon16.png',
    'icon32.png', 'icon48.png', 'manifest.json', 'pair.css', 'pair.html', 'pair.js']);
  for (const file of files.filter(file => file.endsWith('.js'))) new Script(readFileSync(join(build, file), 'utf8'));
  assert.equal(manifest.browser_specific_settings.gecko.id, 'autofill@authpass.app');
  assert.deepEqual(manifest.permissions, ['activeTab', 'scripting', 'webNavigation', 'nativeMessaging']);
  for (const key of ['host_permissions', 'optional_host_permissions', 'content_scripts', 'web_accessible_resources']) {
    assert(!Object.hasOwn(manifest, key));
  }
  assert.equal(manifest.incognito, 'not_allowed');
  assert.deepEqual(manifest.background, { scripts: ['background.js'] });
});

test('Linux smoke cleanup handles success and startup failure without deleting replacements',
  { skip: process.platform === 'win32' }, t => {
    const dir = mkdtempSync(join(process.argv[2], 'registration-'));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    const path = join(dir, 'app.authpass.demo.json');
    const helper = join(dir, 'authpass-firefox');
    const data = {
      name: 'app.authpass.demo', description: 'AuthPass for Firefox', path: helper,
      type: 'stdio', allowed_extensions: ['autofill@authpass.app'],
    };
    const begin = () => watchRegistration(path, helper);
    for (const ready of [true, false]) {
      const registration = begin();
      writeFileSync(path, JSON.stringify(data));
      assert.throws(begin);
      if (ready) registration.verify();
      registration.remove();
      assert(!existsSync(path));
    }
    for (const change of [{ path: helper + '-other' }, { allowed_extensions: ['other'] },
      { type: 'other' }, { name: 'other' }]) {
      const registration = begin();
      const foreign = JSON.stringify({ ...data, ...change });
      writeFileSync(path, foreign);
      assert.throws(registration.remove);
      assert.equal(readFileSync(path, 'utf8'), foreign);
      rmSync(path);
    }
    const registration = begin();
    writeFileSync(path, JSON.stringify(data));
    registration.verify();
    writeFileSync(path + '.new', JSON.stringify(data));
    renameSync(path + '.new', path);
    assert.throws(registration.remove);
    assert(existsSync(path));
    rmSync(path);
    symlinkSync(helper, path);
    assert.throws(begin);
  });

test('Firefox recognizes exact form markers even with an empty autocomplete property', () => {
  const token = runInNewContext(read('content.js') + '\nfirefoxAutocomplete');
  const field = (attribute, autocomplete = '') => ({ autocomplete,
    getAttribute(name) { assert.equal(name, 'autocomplete'); return attribute; } });
  for (const marker of ['username', 'new-password', 'current-password', 'one-time-code']) {
    assert.equal(token(field(' ' + marker.toUpperCase() + ' ')), marker);
  }
  for (const marker of [null, 'off', 'username one-time-code', 'not-username', 'name']) {
    assert.equal(token(field(marker)), '');
  }
  assert.equal(token(field('section-login username', 'section-login username')), 'section-login username');
});

test('Firefox refuses typed saves, prefilled fields and split or inferred codes before connecting', () => {
  const url = new URL('https://login.example.com/start');
  const window = { origin: url.origin };
  const code = { getAttribute: () => 'one-time-code', value: '' };
  for (const login of [
    { step: 'save-login', password: { value: 'sample' } },
    { step: 'password', password: { value: 'sample' } },
    { step: 'code', code, others: [{ value: '' }] },
    { step: 'code', code: { getAttribute: () => null, autocomplete: '', value: '' } },
  ]) {
    const fill = runInNewContext(read('content.js') + '\nfirefoxLogin', {
      location: url, window, top: window,
      document: { readyState: 'complete', visibilityState: 'visible' },
      inspectLogin: () => login,
      loginFields: form => [form.password ?? form.code],
      watchLogin() { assert.fail('Unexpected form binding'); },
    });
    assert.equal(fill(url.href, 'test'), false);
  }
});

// Exercise missing metadata that the real browser won't let a page forge.
function fixture() {
  const event = () => ({ addListener(handler) { this.fire = handler; } });
  const url = 'https://login.example.com/start';
  const tab = { id: 1, windowId: 2, active: true, incognito: false, status: 'complete', url };
  const frame = { frameId: 0, parentFrameId: -1, url, documentId: 'original' };
  const result = { frameId: 0, documentId: frame.documentId, result: true };
  const runtime = { id: manifest.browser_specific_settings.gecko.id, getManifest: () => manifest,
    onConnect: event(), onInstalled: event(), openOptionsPage() {} };
  const action = { onClicked: event(), setBadgeText: async () => {}, setTitle: async () => {} };
  const browser = {
    runtime, action, windows: { onFocusChanged: event(), WINDOW_ID_NONE: -1 },
    tabs: { query: async () => [tab], onActivated: event(), onDetached: event(), onUpdated: event(), onRemoved: event() },
    webNavigation: { getFrame: async () => frame, onBeforeNavigate: event(), onCommitted: event(),
      onHistoryStateUpdated: event(), onReferenceFragmentUpdated: event() },
    scripting: { executeScript: async ({ target }) => {
      assert.equal(target.tabId, 1);
      assert.equal(target.documentIds.join(), 'original');
      return [result];
    } },
  };
  const page = { sender: { id: runtime.id, tab, url, frameId: 0,
    documentId: frame.documentId, origin: new URL(url).origin },
    onMessage: event(), onDisconnect: event(), disconnect() { this.closed = true; } };
  const context = { browser, crypto, URL, clearTimeout() {}, setTimeout() {}, profileStore: async () => ({}) };
  const request = runInNewContext(read('../src/site.js') + read('background.js') + '\n() => pending', context);
  return { tab, frame, result, page, request, click: () => action.onClicked.fire({ ...tab }),
    connect() {
      page.name = request()?.token;
      runtime.onConnect.fire(page);
    } };
}

test('only the clicked top document can open a fill port', async () => {
  const valid = fixture();
  await valid.click();
  valid.connect();
  assert.equal(valid.request().page, valid.page);
  for (const change of [{ id: 'foreign' }, { origin: 'null' }, { origin: undefined }, { frameId: 1 },
    { url: 'https://login.example.com/elsewhere' }, { documentId: undefined }, { documentId: 'replacement' },
    { documentLifecycle: 'cached' }, { documentLifecycle: 'prerender' }]) {
    const attempt = fixture();
    await attempt.click();
    Object.assign(attempt.page.sender, change);
    attempt.connect();
    assert.equal(attempt.page.closed, true);
    assert.equal(attempt.request().page, undefined);
  }
  const unsolicited = fixture();
  unsolicited.connect();
  assert.equal(unsolicited.page.closed, true);
});

test('missing document or positive visibility check stops before form inspection', async () => {
  for (const [part, changes] of [
    ['tab', { incognito: true }], ['tab', { active: false }], ['tab', { hidden: true }],
    ['tab', { status: 'loading' }], ['tab', { url: 'http://login.example.com/start' }],
    ['frame', { documentId: undefined }], ['frame', { documentLifecycle: 'cached' }],
    ['frame', { errorOccurred: true }], ['frame', { parentFrameId: 1 }],
    ['result', { result: false }], ['result', { documentId: 'replacement' }],
    ['result', { documentId: undefined }], ['result', { frameId: 1 }],
  ]) {
    const attempt = fixture();
    Object.assign(attempt[part], changes);
    await attempt.click();
    assert.equal(attempt.request(), undefined);
  }
});
