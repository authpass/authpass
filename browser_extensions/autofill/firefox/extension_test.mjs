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
  assert.deepEqual(files, ['background.js', 'button.js', 'content.js', 'fields.js', 'icon128.png', 'icon16.png',
    'icon32.png', 'icon48.png', 'manifest.json', 'pair.css', 'pair.html', 'pair.js']);
  for (const file of files.filter(file => file.endsWith('.js'))) new Script(readFileSync(join(build, file), 'utf8'));
  assert.equal(manifest.browser_specific_settings.gecko.id, 'autofill@authpass.app');
  assert.deepEqual(manifest.permissions, ['activeTab', 'scripting', 'webNavigation', 'nativeMessaging']);
  const series = version => version.split('.').slice(0, 2).join('.');
  assert.equal(series(manifest.version), series(JSON.parse(read('../chrome/manifest.json')).version));
  assert.deepEqual(manifest.optional_host_permissions, ['https://*/*']);
  for (const key of ['host_permissions', 'content_scripts', 'web_accessible_resources']) {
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

test('Firefox binds typed saves and empty code boxes, never partially filled codes', () => {
  const url = new URL('https://login.example.com/start');
  const window = { origin: url.origin };
  const code = { value: '' };
  for (const [login, allowed] of [
    [{ step: 'save-login', password: { value: 'sample' } }, true],
    [{ step: 'password', password: { value: 'sample' } }, false],
    [{ step: 'code', code, others: [{ value: '' }] }, true],
    [{ step: 'code', code, others: [{ value: '1' }] }, false],
    [{ step: 'code', code }, true],
  ]) {
    let bound = false;
    const fill = runInNewContext(read('content.js') + '\nfirefoxLogin', {
      location: url, window, top: window, browser: { runtime: {} },
      document: { readyState: 'complete', visibilityState: 'visible' },
      inspectLogin: () => login,
      loginFields: form => [form.password ?? form.code, ...form.others ?? []],
      bindLogin(form, field, end, context) {
        assert.equal(form, login);
        assert.equal(field, false);
        assert.equal(context.token, 'test');
        bound = true;
      },
    });
    assert.equal(fill(url.href, 'test'), allowed);
    assert.equal(bound, allowed);
  }
});

// Exercise missing metadata that the real browser won't let a page forge.
function fixture() {
  const event = () => ({ addListener(handler) { this.fire = handler; } });
  const url = 'https://accounts.example.com/start';
  const origins = new Set();
  const scripts = new Map();
  const register = async list => list.forEach(script => scripts.set(script.id, script));
  const tab = { id: 1, windowId: 2, active: true, incognito: false, status: 'complete', url };
  const frame = { frameId: 0, parentFrameId: -1, url, documentId: 'original' };
  const result = { frameId: 0, documentId: frame.documentId, result: true };
  const runtime = { id: manifest.browser_specific_settings.gecko.id, getManifest: () => manifest,
    getURL: path => 'moz-extension://test/' + path, onStartup: event(),
    onConnect: event(), onMessage: event(), onInstalled: event(), openOptionsPage() {} };
  const action = { onClicked: event(), setBadgeText: async () => {}, setTitle: async () => {} };
  const browser = {
    runtime, action, windows: { onFocusChanged: event(), WINDOW_ID_NONE: -1 },
    permissions: { getAll: async () => ({ origins: [...origins] }), onAdded: event(), onRemoved: event() },
    tabs: { query: async () => [tab], sendMessage: async () => {},
      onActivated: event(), onDetached: event(), onUpdated: event(), onRemoved: event() },
    webNavigation: { getFrame: async () => frame, onBeforeNavigate: event(), onCommitted: event(),
      onHistoryStateUpdated: event(), onReferenceFragmentUpdated: event() },
    scripting: {
      getRegisteredContentScripts: async () => [...scripts.values()],
      registerContentScripts: register, updateContentScripts: register,
      unregisterContentScripts: async ({ ids }) => ids.forEach(id => scripts.delete(id)),
      executeScript: async ({ target }) => {
        assert.equal(target.tabId, 1);
        assert.equal(target.documentIds.join(), 'original');
        return [result];
      },
    },
  };
  const page = { sender: { id: runtime.id, tab, url, frameId: 0,
    documentId: frame.documentId, origin: new URL(url).origin },
    onMessage: event(), onDisconnect: event(), disconnect() { this.closed = true; } };
  const signed = [];
  const sealed = [];
  const got = [];
  page.postMessage = value => got.push(value);
  const status = { splitLogin: true, saveKey: 'key' };
  const host = { onDisconnect: event(), onMessage: event(), disconnect() {},
    postMessage: value => signed.push(value) };
  runtime.connectNative = () => host;
  const context = { browser, chrome: browser, crypto, URL, clearTimeout() {}, setTimeout() {},
    profileStore: async () => ({ app: 'paired' }), discoverRun: async () => 'run',
    pairingStatus: async () => status,
    signedRequest: async (_, step, origin, nonce, run, above, options) => ({ step, origin, nonce, options }),
    sealLogin: async (key, origin, value) => {
      assert.equal(key, 'key');
      assert.equal(origin, new URL(url).origin);
      sealed.push(JSON.parse(value));
      return 'sealed';
    },
    openReply: async (_, signed, reply) => reply };
  const request = runInNewContext(read('../src/site.js') + read('background.js') + '\n() => pending', context);
  return { tab, frame, result, page, request, signed, sealed, got, host, status, origins, scripts,
    sync: () => runtime.onMessage.fire('sync-fields', { url: runtime.getURL('pair.html') }),
    revoke: origin => browser.permissions.onRemoved.fire({ origins: [origin] }),
    async inline() {
      page.name = 'field';
      runtime.onConnect.fire(page);
      page.onMessage.fire({ step: 'both' });
      await new Promise(resolve => setImmediate(resolve));
    },
    navigate: details => browser.webNavigation.onCommitted.fire({
      tabId: tab.id, frameId: 0, url, ...details,
    }),
    click: () => action.onClicked.fire({ ...tab }),
    async ask(step, options) {
      await this.click();
      this.connect();
      page.onMessage.fire({ step, options });
      await new Promise(resolve => setImmediate(resolve));
    },
    connect() {
      page.name = request()?.token;
      runtime.onConnect.fire(page);
    } };
}

test('Firefox limits inline access to active grants and cancels pending fills on removal', async () => {
  const site = 'https://accounts.example.com/*';
  const denied = fixture();
  denied.origins.add('https://other.example.com/*');
  await denied.inline();
  assert.equal(denied.signed.length, 0);
  assert.equal(denied.page.closed, true);
  const it = fixture();
  it.origins.add(site);
  it.origins.add('https://*/*');
  await it.sync();
  const script = () => it.scripts.get('field-buttons');
  assert.equal(script().matches.join(), 'https://*/*');
  it.origins.delete('https://*/*');
  await it.sync();
  assert.equal(script().matches.join(), site);
  assert.equal(script().allFrames, false);
  assert.equal(script().js.join(), 'fields.js,content.js,button.js');
  await it.inline();
  assert.equal(it.signed[0].step, 'both');
  it.origins.clear();
  await it.revoke(site);
  await it.sync();
  assert.equal(it.scripts.size, 0);
  assert.equal(it.page.closed, true);
  await it.host.onMessage.fire({ username: 'sam', password: 'synthetic' });
  assert.equal(it.got.length, 0);
});

test('Firefox seals typed saves and limits choosing a different account to sign-in', async () => {
  const ordinary = { username: 'sam', password: 'synthetic', replace: true };
  const older = fixture();
  delete older.status.saveKey;
  await older.ask('save-login', JSON.stringify(ordinary));
  assert.equal(older.signed.length, 0);
  for (const login of [ordinary, { ...ordinary, replace: false },
    { ...ordinary, replace: false, current: 'previous' }]) {
    const it = fixture();
    await it.ask('save-login', JSON.stringify(login));
    assert.deepEqual(it.sealed, [login]);
    assert.equal(it.signed[0].options, 'sealed');
    await it.host.onMessage.fire({ username: 'different', password: 'other' });
    assert.equal(it.got.length, login.replace ? 1 : 0);
    const save = fixture();
    await save.ask('save-login', JSON.stringify(login));
    await save.host.onMessage.fire({ saved: true });
    assert.equal(save.got[0].saved, true);
  }
});

test('Firefox continues a confirmed username once and never returns both fields', async () => {
  const it = fixture();
  await it.ask('username');
  await it.host.onMessage.fire({ username: 'sam' });
  it.page.onMessage.fire(true);
  await it.ask('next-password');
  assert.equal(it.signed[1].step, 'password');
  assert.equal(it.signed[1].options, it.signed[0].nonce);
  assert.equal(it.signed[1].options.length, 36);
  await it.host.onMessage.fire({ username: 'sam', password: 'stored' });
  assert.equal(it.got.length, 1);
  await it.ask('next-password');
  assert.equal(it.signed[2].options, undefined);
});

test('Firefox drops a typed username on reload or same-origin history traversal', async () => {
  for (const details of [{ transitionType: 'reload' }, { transitionQualifiers: ['forward_back'] }]) {
    const it = fixture();
    await it.ask('remember-username', 'sam');
    it.page.onMessage.fire(true);
    it.navigate(details);
    await it.ask('save-password', 'synthetic');
    assert.equal(it.sealed.length, 0);
    assert.equal(it.signed.length, 0);
  }
});

test('Firefox saves a typed pair only after two clicks and a sealed key', async () => {
  for (const enabled of [false, true]) {
    const it = fixture();
    if (!enabled) delete it.status.saveKey;
    await it.ask('remember-username', 'sam');
    assert.equal(it.got[0].remembered, true);
    assert.equal(it.signed.length, 0);
    it.page.onMessage.fire(true);
    await it.ask('save-password', 'synthetic');
    if (!enabled) {
      assert.equal(it.signed.length, 0);
      assert.equal(it.sealed.length, 0);
      continue;
    }
    assert.equal(it.signed[0].step, 'save-login');
    assert.equal(it.signed[0].options, 'sealed');
    assert.deepEqual(it.sealed, [{ username: 'sam', password: 'synthetic', replace: false }]);
    await it.host.onMessage.fire({ saved: true });
    assert.equal(it.got[1].saved, true);
    it.page.onMessage.fire(true);
    await it.ask('save-password', 'different');
    assert.equal(it.signed.length, 1);
  }
});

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
