import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { copyFile, mkdtemp, readFile, readdir, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import test from 'node:test';
import { Script, runInNewContext } from 'node:vm';
import { extensionId, readManifest, storeId } from './extension_key.mjs';
import { release } from './release.mjs';

const expected = [
  'button.js', 'fields.js', 'icon128.png', 'icon16.png', 'icon32.png', 'icon48.png',
  'manifest.json', 'pair.css', 'pair.html', 'pair.js', 'passkeys.js', 'profile.js', 'site.js', 'webauthn.js',
  readManifest().background.service_worker,
];

test('interactive builds pin the Store origin and isolate simulated authentication', async t => {
  const root = await mkdtemp(join(process.argv[2], 'pack-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  async function pack(name, mode) {
    const directory = join(root, name);
    const resource = directory + '.der';
    const origin = execFileSync(process.execPath, [
      join(import.meta.dirname, 'extension_key.mjs'), resource, directory, mode,
    ], { encoding: 'utf8' }).trim();
    const manifest = JSON.parse(await readFile(join(directory, 'manifest.json')));
    const key = await readFile(resource);
    assert.equal(manifest.key, key.toString('base64'));
    assert.equal(origin, 'chrome-extension://' + extensionId(key) + '/');
    assert.deepEqual(manifest.host_permissions, ['https://login.example.com/*']);
    assert.deepEqual(manifest.content_scripts[0].matches, manifest.host_permissions);
    assert.deepEqual(manifest.optional_host_permissions, ['https://*/*']);
    assert.deepEqual(manifest.permissions, ['webNavigation', 'nativeMessaging', 'activeTab', 'scripting']);
    const files = await readdir(directory);
    assert.deepEqual(files.sort(), expected);
    return origin;
  }
  const first = await pack('one', '--chooser');
  assert.equal(first, 'chrome-extension://ihihmaghjcnhlgihikkiopeikigoicli/');
  assert.equal(await pack('two', '--chooser'), first);
  const smoke = await pack('smoke', '--chooser-smoke');
  assert.notEqual(smoke, first);
  assert.notEqual(await pack('another-smoke', '--chooser-smoke'), smoke);
});

test('desktop releases pin the Store identity without staging an extension', async t => {
  const root = await mkdtemp(join(process.argv[2], 'host-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  const script = join(import.meta.dirname, 'extension_key.mjs');
  const key = join(root, 'extension.der');
  for (const args of [[], [key]]) {
    const origin = execFileSync(process.execPath, [script, '--host', ...args], { encoding: 'utf8' });
    assert.equal(origin.trim(), 'chrome-extension://ihihmaghjcnhlgihikkiopeikigoicli/');
  }
  assert.equal((await readFile(key)).toString('base64'), readManifest().key);
  assert.throws(() => execFileSync(process.execPath, [
    script, '--host', key, '--chooser-smoke',
  ], { stdio: 'pipe' }), /Expected --host/);
  assert.deepEqual(await readdir(root), ['extension.der']);
});

test('a different key stops the build before it can configure the native host', async t => {
  const root = await mkdtemp(join(process.argv[2], 'mismatch-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  const script = join(root, 'extension_key.mjs');
  await copyFile(join(import.meta.dirname, 'extension_key.mjs'), script);
  const manifest = readManifest();
  const other = Buffer.from(manifest.key, 'base64');
  other[other.length - 8] ^= 1;
  manifest.key = other.toString('base64');
  await writeFile(join(root, 'manifest.json'), JSON.stringify(manifest));
  assert.throws(() => execFileSync(process.execPath, [
    script, '--host', join(root, 'extension.der'),
  ], { stdio: 'pipe' }), /Manifest key does not match/);
  assert.throws(() => execFileSync(process.execPath, [
    script, join(root, 'extension.der'), join(root, 'extension'), '--chooser',
  ], { stdio: 'pipe' }), /Manifest key does not match/);
  assert.deepEqual((await readdir(root)).sort(), ['extension_key.mjs', 'manifest.json']);
});

test('release verifies the ZIP, submits only this version and leaves publishing to a person', async t => {
  const root = await mkdtemp(join(process.argv[2], 'release-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  const { version } = readManifest();
  const name = execFileSync(process.execPath, [join(import.meta.dirname, 'package.mjs'), root],
    { encoding: 'utf8' }).trim();
  const path = join(root, name);
  const bytes = await readFile(path);
  const env = { CWS_PUBLISHER_ID: 'publisher', CWS_ACCESS_TOKEN: 'synthetic' };
  const item = { itemId: storeId, name: 'publishers/publisher/items/' + storeId };
  const base = 'https://chromewebstore.googleapis.com/';
  const calls = [];
  let status = {};
  let upload = { uploadState: 'SUCCEEDED', crxVersion: version };
  async function send(url, options) {
    calls.push(url);
    assert.equal(options.headers.Authorization, 'Bearer synthetic');
    assert.equal(options.redirect, 'error');
    if (url === base + 'v2/' + item.name + ':fetchStatus') {
      assert.equal(options.method, 'GET');
      return Response.json({ ...item, ...status });
    }
    assert.equal(options.method, 'POST');
    if (url === base + 'upload/v2/' + item.name + ':upload?uploadType=media') {
      assert.equal(options.headers['Content-Type'], 'application/zip');
      assert.deepEqual(options.body, bytes);
      return Response.json({ ...item, ...upload });
    }
    assert.equal(url, base + 'v2/' + item.name + ':publish');
    assert.deepEqual(JSON.parse(options.body),
      { publishType: 'STAGED_PUBLISH', blockOnWarnings: true });
    if (refused) return Response.json({ error: { message: 'synthetic' } }, { status: 400 });
    status = {
      submittedItemRevisionStatus: { state, distributionChannels: [{ crxVersion: drafted }] },
    };
    return Response.json({ ...item, state });
  }
  let state = 'PENDING_REVIEW';
  let drafted = version;
  let refused = false;
  const run = (...args) => release(args, env, send);
  const submit = () => run('submit', '--confirm-submit', version);
  assert.equal((await run('check', path)).version, version);
  await assert.rejects(run(), /Usage/);
  await assert.rejects(run('draft'), /Usage/);
  await assert.rejects(run('draft', ''), /Usage/);
  await assert.rejects(run('submit'), /Usage/);
  await assert.rejects(run('submit', version), /Usage/);
  await assert.rejects(run('submit', '--confirm-submit', 'wrong'), /Usage/);
  await assert.rejects(run('publish', path, '--confirm-publish', version), /Usage/);
  await assert.rejects(release(['status'], {}, send), /CWS_PUBLISHER_ID/);
  assert.equal(calls.length, 0);
  assert.equal((await run('status')).storeId, storeId);
  assert.equal((await run('draft', path)).draft, true);
  assert.equal(calls.length, 3);
  // Somebody can change the texts in the dashboard before this.
  assert.equal((await submit()).state, 'PENDING_REVIEW');
  assert.equal(calls.length, 6);
  assert.equal(calls.filter(url => url.includes(':upload')).length, 1);
  for (const pending of ['PENDING_REVIEW', 'STAGED']) {
    calls.length = 0;
    status = { submittedItemRevisionStatus: { state: pending } };
    await assert.rejects(submit(), /pending/);
    await assert.rejects(run('draft', path), /pending/);
    assert.equal(calls.length, 2);
  }
  status = { submittedItemRevisionStatus: { state: 'CANCELLED' } };
  drafted = '0.0.1';
  await assert.rejects(submit(), /not confirmed as version/);
  status = {};
  drafted = version;
  state = 'PUBLISHED';
  await assert.rejects(submit(), /Unexpected submission state/);
  // Google refuses a draft with warnings. Nothing is in review then.
  status = {};
  state = 'PENDING_REVIEW';
  refused = true;
  calls.length = 0;
  await assert.rejects(submit(), /^Error: publish failed with HTTP 400$/);
  assert.equal(calls.length, 2);
  refused = false;
  // A failed request never shows what was sent.
  await assert.rejects(release(['status'], env, () => Promise.reject(Error('Bearer synthetic'))),
    /^Error: fetchStatus failed\. Check the dashboard before retrying\.$/);
  status = {};
  calls.length = 0;
  for (upload of [
    { uploadState: 'IN_PROGRESS' },
    { uploadState: 'SUCCEEDED', crxVersion: 'wrong' },
    { uploadState: 'SUCCEEDED', crxVersion: version, itemId: 'different' },
  ]) await assert.rejects(run('draft', path), /did not confirm|Unexpected Web Store item/);
  assert(!calls.some(url => url.endsWith(':publish')));
  const before = calls.length;
  await writeFile(path, 'modified');
  await assert.rejects(run('draft', path), /ZIP differs/);
  assert.equal(calls.length, before);
});

test('store archive is reproducible and contains only the client', async t => {
  const root = await mkdtemp(join(process.argv[2], 'store-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  const manifest = readManifest();
  assert.match(manifest.version, /^\d+\.\d+\.\d+$/);
  assert(manifest.description.length <= 132 && manifest.name.length <= 75);
  assert.equal(manifest.name, 'AuthPass Password Manager');
  // Only the local test kit may reach its sample page.
  assert.equal(manifest.host_permissions, undefined);
  assert.equal(manifest.content_scripts, undefined);
  // Only the help page may find and open the pairing page. Nobody may frame it.
  assert.deepEqual(manifest.web_accessible_resources,
    [{ resources: ['pair.html', 'icon16.png'], matches: ['https://authpass.app/*'] }]);
  assert.match(manifest.content_security_policy.extension_pages, /frame-ancestors 'none'/);
  delete manifest.key;
  function build(name) {
    const output = join(root, name);
    execFileSync(process.execPath, [join(import.meta.dirname, 'package.mjs'), output]);
    return join(output, 'authpass-autofill-chrome-' + manifest.version + '.zip');
  }
  const archive = build('one');
  const bytes = await readFile(archive);
  assert.deepEqual(bytes, await readFile(build('two')));
  // Sequential readers need the sizes up front for stored entries.
  let offset = 0;
  for (const file of expected) {
    assert.equal(bytes.readUInt32LE(offset), 0x04034b50, file);
    assert.equal(bytes.readUInt16LE(offset + 6) & 8, 0, 'Unexpected data descriptor for ' + file);
    const size = bytes.readUInt32LE(offset + 18);
    const nameSize = bytes.readUInt16LE(offset + 26);
    const extraSize = bytes.readUInt16LE(offset + 28);
    offset += 30 + nameSize + extraSize + size;
  }
  assert.equal(bytes.readUInt32LE(offset), 0x02014b50);
  const unzip = (...args) => execFileSync('unzip', args);
  assert.deepEqual(unzip('-Z1', archive).toString().trim().split('\n'), expected);
  // The copy for manual installation differs only in the key for its ID.
  const manual = join(root, 'manual', execFileSync(process.execPath,
    [join(import.meta.dirname, 'package.mjs'), join(root, 'manual'), '--manual'], { encoding: 'utf8' }).trim());
  assert.equal(manual, join(root, 'manual', 'authpass-autofill-chrome-' + manifest.version + '-manual.zip'));
  assert.deepEqual(unzip('-Z1', manual).toString().trim().split('\n'), expected);
  assert.deepEqual(JSON.parse(unzip('-p', manual, 'manifest.json')), readManifest());
  for (const file of expected.filter(name => name !== 'manifest.json')) {
    assert.deepEqual(unzip('-p', manual, file), unzip('-p', archive, file), file);
  }
  const read = name => unzip('-p', archive, name);
  assert.deepEqual(JSON.parse(read('manifest.json')), manifest);
  for (const [size, file] of Object.entries(manifest.icons)) {
    const png = read(file);
    assert.equal(png.toString('ascii', 1, 4), 'PNG');
    assert.equal(png.readUInt32BE(16), Number(size));
    assert.equal(png.readUInt32BE(20), Number(size));
  }
  for (const file of expected.filter(file => file.endsWith('.js'))) {
    new Script(read(file).toString(), { filename: file });
  }
  assert(read('button.js').includes(read('icon32.png').toString('base64')));
  assert(read('site.js').includes("DEMO_ORIGIN = 'https://login.example.com:8443'"));
});

test('only exact HTTPS host grants register field buttons and revocation cancels delivery', async () => {
  const { fieldPattern, syncFields, fieldAllowed, reserve, active, revoke, scripts, grant } = await testWorker();
  const origin = 'https://accounts.example.com';
  const pattern = origin + '/*';
  assert.equal(fieldPattern(' Accounts.Example.COM '), pattern);
  assert.equal(fieldPattern(origin + '/'), pattern);
  for (const host of ['http://example.org', 'foo', '*.example.org', 'example.org/*', 'a@b.org',
    'https://foo.org:8443', 'foo.org#x', 'foo.org?u=1', 'foo.org/sign-in', '127.0.0.1',
    'xn--bad.org', 'local.localhost', 'login.example.com', 'foo..com', 'foo.org.', 'https://*/*']) {
    assert.equal(fieldPattern(host), undefined, host);
  }
  grant('https://*.example.com/*', 'https://login.example.com/*');
  await syncFields();
  assert.equal(scripts.size, 0);
  assert.equal(await fieldAllowed(origin), false);
  const sample = 'https://login.example.com:8443';
  assert.equal(await fieldAllowed(sample), false);
  const kit = await testWorker({ ...readManifest(), host_permissions: ['https://login.example.com/*'] });
  assert.equal(await kit.fieldAllowed(sample), true);
  await grant(pattern);
  const [script] = scripts.values();
  assert.deepEqual([...script.matches], [pattern]);
  assert.deepEqual([...script.js], ['site.js', 'fields.js', 'button.js']);
  assert.equal(script.allFrames, true);
  assert.equal(await fieldAllowed(origin), true);
  assert.equal(await fieldAllowed(origin + ':8444'), false);
  assert.equal(await fieldAllowed('https://sub.accounts.example.com'), false);
  const second = 'https://signin.example.org/*';
  await grant(second);
  assert.deepEqual([...scripts.get(script.id).matches], [pattern, second]);
  const request = reserve({ id: 8 });
  request.field = true;
  request.origin = origin;
  await revoke(pattern);
  assert(!active());
  assert.deepEqual([...scripts.get(script.id).matches], [second]);
  assert.equal(await fieldAllowed(origin), false);
  await revoke(second);
  assert.equal(scripts.size, 0);
});

test('access to all sites offers the button everywhere and ending it keeps single sites', async () => {
  const { fieldAllowed, reserve, active, revoke, scripts, grant, messages } = await testWorker();
  const all = 'https://*/*';
  const single = 'https://accounts.example.com';
  const other = 'https://signin.example.org';
  await grant(single + '/*');
  await grant(all);
  const [script] = scripts.values();
  assert.deepEqual([...script.matches], [all]);
  // The test kit injects its sample page itself.
  assert.deepEqual([...script.excludeMatches], ['https://login.example.com/*']);
  for (const origin of [single, other]) {
    assert.equal(await fieldAllowed(origin), true, origin);
  }
  for (const origin of ['http://signin.example.org', other + ':8444', 'https://127.0.0.1', 'https://localhost',
    'https://xn--bad.org', 'https://login.example.com', 'https://login.example.com:8443']) {
    assert.equal(await fieldAllowed(origin), false, origin);
  }
  function request(origin) {
    const request = reserve({ id: 8 });
    request.field = true;
    request.origin = origin;
    return request;
  }
  // Removing one of two grants for a site changes nothing there.
  const kept = request(single);
  await revoke(single + '/*');
  assert.equal(active(), kept);
  assert.deepEqual([...messages.pop().matches], [all]);
  await grant(single + '/*');
  await revoke(all);
  assert.equal(active(), kept);
  assert.deepEqual([...scripts.get(script.id).matches], [single + '/*']);
  assert.deepEqual([...messages.pop().matches], [single + '/*']);
  assert.equal(await fieldAllowed(other), false);
  await grant(all);
  request(other);
  await revoke(all);
  assert(!active());
});

async function testWorker(manifest = readManifest()) {
  const source = await readFile(join(import.meta.dirname, '../src/worker.js'), 'utf8');
  const common = await readFile(join(import.meta.dirname, '../src/site.js'), 'utf8') +
    await readFile(join(import.meta.dirname, '../src/fields.js'), 'utf8');
  const injections = [];
  const event = { addListener() {} };
  const profile = { stored: undefined, opened: 0, runs: 0 };
  const scripts = new Map();
  const origins = new Set();
  const messages = [];
  let added, removed, installed, received, connected, navigating, activated;
  const url = 'https://login.example.com:8444/path?test=true';
  const tab = { id: 8, active: true, url, status: 'complete' };
  // What Chrome reports for the tab. The first one is the page itself.
  const frames = [{ frameId: 0, parentFrameId: -1, documentId: 'original', documentLifecycle: 'active',
    frameType: 'outermost_frame', url }];
  const signed = [];
  // How long a request may take, until it ends.
  const limits = new Set();
  const host = { onDisconnect: event, postMessage() {}, disconnect() {} };
  const settled = () => new Promise(resolve => setTimeout(resolve, 5));
  const chrome = {
    action: { onClicked: event, setBadgeText: async () => {}, setTitle: async ({ title }) => { profile.title = title; } },
    tabs: { onUpdated: event, onActivated: { addListener(callback) { activated = callback; } }, onReplaced: event,
      onRemoved: event, query: async () => [tab],
      get: async () => tab,
      sendMessage: async (_, message) => { messages.push(message); } },
    runtime: { onConnect: { addListener(callback) { connected = callback; } }, onStartup: event, getManifest: () => manifest, connectNative: () => host,
      onInstalled: { addListener(callback) { installed = callback; } },
      onMessage: { addListener(callback) { received = callback; } },
      getURL: path => 'chrome-extension://id/' + path,
      openOptionsPage: async () => { profile.opened++; } },
    permissions: {
      getAll: async () => ({ origins: [...origins] }),
      onAdded: { addListener(callback) { added = callback; } },
      onRemoved: { addListener(callback) { removed = callback; } },
    },
    webNavigation: {
      onBeforeNavigate: { addListener(callback) { navigating = callback; } },
      onCommitted: { addListener() {} },
      getAllFrames: async () => structuredClone(frames),
    },
    scripting: {
      getRegisteredContentScripts: async () => [...scripts.values()],
      registerContentScripts: async ([script]) => scripts.set(script.id, script),
      updateContentScripts: async ([script]) => {
        assert(scripts.has(script.id));
        scripts.set(script.id, script);
      },
      unregisterContentScripts: async ({ ids }) => ids.forEach(id => scripts.delete(id)),
      async executeScript(args) {
        injections.push(args);
        if (!args.files && !args.args) return [{ result: profile.unusable ?? [] }];
        const [id] = args.target.documentIds;
        return [{ result: profile.form === true || profile.form?.includes(id) ? 'both'
          : profile.signUps?.includes(id) ? 'new-login' : null }];
      },
    },
  };
  const worker = runInNewContext(common + '\n' + source +
    '\n({siteFor, chainOf, start, clicked, unanswered, fieldPattern, syncFields, fieldAllowed, reserve, connect, active: () => pending})', {
    passkeySettings: async change => {
      profile.passkeys ??= { available: false, chrome: [] };
      if (change) Object.assign(profile.passkeys, change(profile.passkeys));
      return profile.passkeys;
    },
    sealLogin: async (key, origin, options) => {
      assert.equal(origin, 'https://login.example.com:8443');
      assert.equal(key, 'key');
      assert.equal(JSON.parse(options).password, 'synthetic');
      return 'sealed';
    },
    IncompatibleBridge: class extends Error {},
    manualVersion: Promise.resolve(undefined),
    versionSupport: undefined,
    discoverRun: async () => {
      profile.runs++;
      if (profile.closed) throw Error();
      return 'run';
    },
    startApp: async () => {
      profile.starts = (profile.starts ?? 0) + 1;
      if (!profile.start) throw Error();
    },
    startedRun: wanted => profile.start(wanted),
    signedRequest: async (_, step, origin, nonce, run, above, options) => {
      assert.equal(run, 'run');
      signed.push({ step, origin, above: above && [...above], ...options && { options } });
      return { body: 'a'.repeat(profile.size ?? 0) };
    }, openReply: async () => profile.answer, bytes: text => new TextEncoder().encode(text),
    // An open request must not keep the test process waiting for its timeout.
    chrome, URL, crypto, importScripts() {}, setTimeout: (call, delay) => {
      const timer = setTimeout(call, delay).unref();
      if (delay === 5 * 60000) limits.add(timer);
      return timer;
    }, clearTimeout: timer => {
      limits.delete(timer);
      clearTimeout(timer);
    }, profileStore: async () => profile.stored,
    pairingStatus: async (_, run) => {
      profile.askedFor = run;
      if (!profile.status) throw Error();
      return profile.status;
    },
  });
  return { limits,
    ...worker, profile, scripts, injections, messages, tab, url, frames, signed,
    install: reason => installed({ reason }),
    navigate: frameId => navigating({ tabId: tab.id, frameId }),
    // A page of this frame asks, as Chrome describes it. Resolves to a
    // function that delivers the answer of AuthPass to the page.
    // The page sends options right after it connected.
    async asks(frameId, name = 'field:both', change = {}, options) {
      const { documentId, documentLifecycle, url } = frames.find(it => it.frameId === frameId);
      let deliver, send;
      const got = [];
      host.onMessage = { addListener(callback) { deliver = callback; } };
      profile.stored = { app: 'paired' };
      profile.answer = { username: 'sam', password: 'demo' };
      const asked = connected({ name, disconnect() {}, postMessage: message => got.push(message),
        onDisconnect: event, onMessage: { addListener(callback) { send = callback; } },
        sender: { tab, frameId, documentId, documentLifecycle, url, origin: new URL(url).origin, ...change } });
      if (options !== undefined) send?.(options);
      await asked;
      return async (receipt = false) => {
        await deliver?.({});
        if (receipt && got.length) send(true);
        return got[0];
      };
    },
    // A website asks to sign in with a passkey. Returns what it got so far,
    // and how AuthPass can answer or end the connection.
    async passkey(options = '{}', change = {}, kind = 'get') {
      const got = [], ended = [];
      let send, deliver, end, closed = false;
      host.onMessage = { addListener(callback) { deliver = callback; } };
      host.onDisconnect = { addListener(callback) { end = callback; } };
      const port = {
        name: 'passkey:' + kind, onDisconnect: { addListener(callback) { ended.push(callback); } }, disconnect() { closed = true; },
        onMessage: { addListener(callback) { send = callback; } },
        postMessage(message) { got.push({ ...message }); send('done'); },
        sender: { tab, frameId: 0, documentId: 'original', documentLifecycle: 'active', url: tab.url,
          origin: new URL(tab.url).origin, ...change },
      };
      connected(port);
      send(options);
      await settled();
      return {
        got, closed: () => closed,
        async answer(answer) {
          profile.answer = answer;
          await deliver({});
          await settled();
          return got;
        },
        async leave() {
          for (const end of ended) end();
          await settled();
        },
        async lose() {
          end();
          await settled();
          return got;
        },
      };
    },
    // The user goes to another tab of the same window.
    leaveTab() {
      tab.active = false;
      activated({ tabId: 9, windowId: tab.windowId });
    },
    // What the page gets if AuthPass answers its request with this.
    async answered(step, answer) {
      let received, sent;
      host.onMessage = { addListener(callback) { received = callback; } };
      profile.stored = {};
      profile.answer = answer;
      const request = worker.reserve(tab);
      Object.assign(request, { chain: worker.chainOf(frames, 0), origin: 'https://login.example.com:8444',
        page: { postMessage: message => { sent = message; }, disconnect() {} } });
      await worker.connect(request, step);
      await received({});
      assert.equal(Boolean(worker.active()), Boolean(sent));
      return sent;
    },
    // Only the synchronous answers of the worker.
    ask: (message, url = 'chrome-extension://id/pair.html') => {
      let answer;
      received(message, { url }, reply => { answer = reply; });
      return answer;
    },
    grant: (...patterns) => {
      patterns.forEach(pattern => origins.add(pattern));
      return added({ origins: patterns });
    },
    revoke: pattern => {
      origins.delete(pattern);
      return removed({ origins: [pattern] });
    },
  };
}

test('a toolbar action only injects into an eligible HTTPS document', async () => {
  const { siteFor, start, injections, tab, url } = await testWorker();
  assert.equal(siteFor(tab), 'https://login.example.com:8444');
  for (const change of [
    { active: false }, { incognito: true }, { pendingUrl: url }, { status: 'loading' },
    ...['http://example.com', 'https://user@example.com', 'https://127.0.0.1',
      'https://localhost', 'https://xn--bad.com', 'chrome://extensions', 'data:text/plain,x']
      .map(url => ({ url })),
  ]) {
    await start({ ...tab, ...change });
  }
  assert.equal(injections.length, 0);
  await start(tab);
  assert.equal(injections.length, 2);
  for (const { target } of injections) {
    assert.equal(target.tabId, tab.id);
    assert.deepEqual([...target.documentIds], ['original']);
  }
  assert.deepEqual([...injections[0].files], ['fields.js']);
  assert.equal(injections[1].args[0], url);
});

test('the toolbar shows how to connect until this profile is paired', async () => {
  const { clicked, injections, profile, tab } = await testWorker();
  await clicked(tab);
  assert.equal(profile.opened, 1);
  assert.equal(injections.length, 0);
  profile.stored = {};
  await clicked({ ...tab, url: 'chrome://newtab/' });
  assert.equal(profile.opened, 2);
  profile.form = true;
  await clicked(tab);
  assert.equal(profile.opened, 2);
  assert.equal(injections.length, 2);
});

test('only a new installation opens the extension page', async () => {
  const { install, profile } = await testWorker();
  for (const reason of ['update', 'chrome_update', 'shared_module_update']) await install(reason);
  assert.equal(profile.opened, 0);
  await install('install');
  assert.equal(profile.opened, 1);
});

test('a page loses its button as soon as nothing allows it any more', async () => {
  const read = file => readFile(join(import.meta.dirname, '../src', file), 'utf8');
  const listeners = {};
  let receive;
  let watching = false;
  const element = () => ({
    style: {}, append() {}, prepend() {}, setAttribute() {}, addEventListener() {}, remove() {},
  });
  class Observer {
    observe() { watching = true; }
    disconnect() { watching = false; }
  }
  class HTMLInputElement {
    type = 'text';
    value = '';
  }
  const page = {
    origin: 'https://accounts.example.com', URL, AbortController, HTMLInputElement, MutationObserver: Observer,
    addEventListener() {}, inspectLogin: () => undefined, embeddable: () => true,
    document: {
      activeElement: null, createElement: element, createTextNode: data => ({ data }),
      addEventListener(type, listener, { signal }) {
        listeners[type] = listener;
        signal.addEventListener('abort', () => delete listeners[type]);
      },
    },
    location: { href: 'https://accounts.example.com/sign-in' }, fieldLogo: '',
    chrome: {
      extension: { inIncognitoContext: false },
      runtime: { onMessage: { addListener(callback) { receive = callback; } }, getManifest: readManifest },
    },
  };
  page.window = page.top = page;
  runInNewContext(await read('site.js') + await read('button.js'), page);
  const focus = () => listeners.focusin?.({ target: new HTMLInputElement() });
  focus();
  assert(watching);
  receive({ matches: ['https://*/*'] });
  receive({ matches: ['https://accounts.example.com/*'] });
  assert(watching);
  receive({ matches: ['https://signin.example.org/*'] });
  assert(!watching);
  assert.deepEqual(Object.keys(listeners), []);
});

test('a page without a sign-in form opens the extension page', async () => {
  const { clicked, active, ask, profile, tab } = await testWorker();
  assert.equal(ask('notice'), null);
  profile.stored = {};
  await clicked(tab);
  assert.equal(profile.opened, 1);
  assert(!active());
  assert.match(profile.title, /No sign-in form/);
  // The page explains it once. No other page can ask.
  assert.equal(ask('notice', 'https://example.com/pair.html'), undefined);
  assert.equal(ask('notice'), 'no-form');
  assert.equal(ask('notice'), null);
  // Nobody expects a form on a page Chrome keeps to itself.
  await clicked({ ...tab, url: 'chrome://newtab/' });
  assert.equal(ask('notice'), null);
});

test('an unanswered request opens the extension page unless AuthPass confirms the pairing', async () => {
  const { unanswered, reserve, active, profile, tab } = await testWorker();
  profile.stored = {};
  profile.status = { paired: true, locked: false };
  await unanswered(reserve(tab));
  assert.equal(profile.opened, 0);
  assert(!active());
  assert.match(profile.title, /did not fill/);
  profile.status = undefined;
  const request = reserve(tab);
  await unanswered(request);
  assert.equal(profile.opened, 1);
  // A finished request must not open it again.
  await unanswered(request);
  assert.equal(profile.opened, 1);
});

test('a click starts AuthPass if it is closed, and nothing else does', async () => {
  const manifest = { ...readManifest(), host_permissions: ['https://login.example.com/*'] };
  async function closed() {
    const it = await testWorker(manifest);
    it.frames[0].url = it.tab.url = 'https://login.example.com:8443/';
    const started = Promise.withResolvers();
    Object.assign(it.profile, { closed: true, status: { paired: true, locked: true, passkeys: ['get'] },
      start: wanted => {
        it.profile.wanted = wanted;
        return started.promise;
      } });
    return { ...it, started };
  }

  // The request goes on once AuthPass answers.
  const it = await closed();
  const asking = it.asks(0);
  await new Promise(setImmediate);
  assert.deepEqual([it.profile.starts, it.profile.wanted(), it.signed.length], [1, true, 0]);
  it.started.resolve('run');
  assert.deepEqual(await (await asking)(), { username: 'sam', password: 'demo' });

  // Whoever leaves the page wants nothing any more.
  const left = await closed();
  const gone = left.asks(0);
  await new Promise(setImmediate);
  left.navigate(0);
  assert.equal(left.profile.wanted(), false);
  left.started.resolve('run');
  await gone;
  assert.deepEqual([left.signed.length, left.profile.opened], [0, 0]);

  // Only once for a new login, although that asks for the status first.
  const signUp = await closed();
  signUp.profile.status.newLogin = true;
  const saving = signUp.asks(0, 'field:new-login', {}, '{}');
  await new Promise(setImmediate);
  assert.deepEqual([signUp.profile.starts, signUp.profile.askedFor, signUp.signed.length], [1, undefined, 0]);
  signUp.started.resolve('run');
  await saving;
  assert.deepEqual([signUp.profile.starts, signUp.profile.askedFor, signUp.signed.length], [1, 'run', 1]);

  // Older versions stay closed. Then the setup page says what to do.
  const old = await closed();
  old.profile.status = undefined;
  old.started.reject(Error());
  await old.asks(0);
  assert.deepEqual([old.profile.starts, old.signed.length, old.profile.opened, old.active()], [1, 0, 1, undefined]);
  // The next click doesn't wait again.
  assert.deepEqual((await old.passkey()).got, [{ browser: true }]);
  assert.deepEqual([old.profile.starts, old.signed.length], [1, 0]);

  // The same for passkeys, but there Chrome goes on instead.
  const passkey = await closed();
  Object.assign(passkey.profile, { stored: {}, passkeys: { available: true, chrome: [] } });
  const page = await passkey.passkey();
  assert.deepEqual([passkey.profile.starts, page.got, passkey.signed.length], [1, [], 0]);
  const [limit] = passkey.limits;
  passkey.started.resolve('run');
  await new Promise(resolve => setTimeout(resolve, 5));
  // AuthPass gets the whole time, however long it took to start.
  assert.equal(passkey.limits.size, 1);
  assert(!passkey.limits.has(limit));
  assert.deepEqual(await page.answer({ response: '{}' }), [{ response: '{}' }]);
  // A page that takes its request back can't start it again at once.
  const again = await closed();
  Object.assign(again.profile, { stored: {}, passkeys: { available: true, chrome: [] } });
  const first = await again.passkey();
  await first.leave();
  assert.equal(again.active(), undefined);
  again.started.resolve('run');
  assert((await again.passkey()).closed());
  assert.deepEqual([again.profile.starts, again.signed.length, first.got], [1, 0, []]);
  const chrome = await closed();
  chrome.profile.stored = {};
  chrome.started.reject(Error());
  assert.deepEqual((await chrome.passkey()).got, [{ browser: true }]);

  // Checking on its own, for example after Chrome started.
  const quiet = await closed();
  quiet.profile.stored = {};
  await quiet.install('update');
  assert.equal(quiet.profile.starts, undefined);
});

test('a new request waits until AuthPass has answered whether it is still paired', async () => {
  for (const answer of ['resolve', 'reject']) {
    const { unanswered, reserve, asks, signed, active, profile, tab, frames } = await testWorker(
      { ...readManifest(), host_permissions: ['https://login.example.com/*'] });
    frames[0].url = tab.url = 'https://login.example.com:8443/';
    const status = Promise.withResolvers();
    profile.stored = {};
    profile.status = status.promise;
    const ended = unanswered(reserve(tab));
    const next = asks(0);
    await new Promise(setImmediate);
    assert(active());
    assert.equal(signed.length, 0);
    status[answer]({ paired: true, locked: true });
    await ended;
    assert.deepEqual(await (await next)(), { username: 'sam', password: 'demo' });
    assert.equal(signed.length, 1);
    assert.equal(profile.opened, 0);
  }
});

test('a cancelled version check must finish before the next fill', async () => {
  for (const answer of ['resolve', 'reject']) {
    const { asks, navigate, profile, signed, answered } = await signUpWorker();
    const status = Promise.withResolvers();
    profile.status = status.promise;
    const first = asks(0, 'field:username');
    await new Promise(setImmediate);
    assert.equal(profile.askedFor, 'run');
    navigate(0);
    profile.status = { paired: true, locked: false, extensionVersion: true };
    const login = { username: 'sam', password: 'demo' };
    const next = answered('both', login);
    await new Promise(setImmediate);
    assert.equal(profile.runs, 1);
    assert.equal(signed.length, 0);
    status[answer](profile.status);
    await first;
    assert.deepEqual(await next, login);
    assert.deepEqual(signed.map(it => it.step), ['both']);
    assert.equal(profile.opened, 0);
  }
});

test('an AuthPass that cannot fill codes asks for an update, but only for a code', async () => {
  const { unanswered, reserve, ask, profile, tab } = await testWorker();
  profile.stored = {};
  async function refuse(step, status) {
    profile.status = status;
    await unanswered(Object.assign(reserve(tab), { step }));
  }
  // The answer of AuthPass 1.10.0.
  const old = { paired: true, locked: false };
  await refuse('both', old);
  await refuse('code', { ...old, codes: true });
  assert.equal(profile.opened, 0);
  assert.match(profile.title, /did not fill/);
  assert.equal(ask('notice'), null);
  await refuse('code', old);
  assert.equal(profile.opened, 1);
  assert.match(profile.title, /Update AuthPass/);
  assert.equal(ask('notice'), 'old-app');
});

// Adds pages to those that Chrome reports, each inside the one before it.
function embed(frames, ...urls) {
  for (const url of urls) {
    const frameId = frames.length;
    frames.push({ frameId, parentFrameId: frameId - 1, documentId: 'embedded' + frameId,
      documentLifecycle: 'active', frameType: 'sub_frame', url });
  }
}

test('an embedded page counts only below pages that could be of the same site', async () => {
  const { chainOf, frames } = await testWorker();
  const top = 'https://login.example.com:8444';
  function chain(...urls) {
    frames.length = 1;
    embed(frames, ...urls);
    return chainOf(frames, urls.length)?.map(({ origin }) => origin);
  }
  assert.deepEqual([...chain()], [top]);
  assert.deepEqual([...chain('https://accounts.example.com/a')], ['https://accounts.example.com', top]);
  assert.deepEqual([...chain('https://a.example.com/', 'https://b.example.com/')],
    ['https://b.example.com', 'https://a.example.com', top]);
  for (const urls of [
    ['https://accounts.example.org/'], ['http://accounts.example.com/'], ['about:srcdoc'], ['about:blank'],
    ['data:text/html,x'], ['blob:https://accounts.example.com/x'], [undefined],
    // The same site again, but inside another one.
    ['https://example.org/', 'https://accounts.example.com/'],
    ['http://example.com/', 'https://accounts.example.com/'],
    Array(5).fill('https://accounts.example.com/'),
  ]) assert.equal(chain(...urls), undefined, String(urls));
  for (const change of [{ documentLifecycle: 'prerender' }, { frameType: 'fenced_frame' }, { documentId: undefined }]) {
    chain('https://accounts.example.com/');
    Object.assign(frames[1], change);
    assert.equal(chainOf(frames, 1), undefined);
  }
  // The top of another page in the same tab.
  chain('https://accounts.example.com/');
  frames[1].parentFrameId = -1;
  assert.equal(chainOf(frames, 1), undefined);
  frames[0].url = 'https://shop.example.co.uk/';
  assert(chain('https://accounts.example.co.uk/'));
  assert.equal(chain('https://ads.other.co.uk/'), undefined);
});

test('the toolbar fills the only embedded form, and asks for access to its host', async () => {
  const { clicked, active, ask, grant, revoke, frames, injections, profile, tab } = await testWorker();
  profile.stored = {};
  embed(frames, 'https://accounts.example.com/a', 'https://accounts.example.com/b');
  frames[2].parentFrameId = 0;
  embed(frames, 'https://tracker.example.org/', 'about:blank');
  profile.form = ['embedded1'];
  await clicked(tab);
  // Only the page itself was looked at.
  assert(injections.every(({ target }) => target.documentIds[0] === 'original'));
  assert.equal(profile.opened, 1);
  assert.deepEqual([...ask('notice').hosts], ['accounts.example.com']);
  await grant('https://accounts.example.com/*');
  injections.length = 0;
  await clicked(tab);
  assert.equal(profile.opened, 1);
  assert.equal(active().chain[0].documentId, 'embedded1');
  const documents = injections.map(({ target }) => target.documentIds[0]);
  assert.deepEqual([...new Set(documents)].sort(), ['embedded1', 'embedded2', 'original']);
  // Only one of them gets to fill anything.
  assert.deepEqual(injections.filter(({ args }) => args?.[1].length).map(({ target }) => target.documentIds[0]),
    ['original', 'embedded1']);
  // The form hasn't connected yet when Chrome withdraws the access.
  await revoke('https://accounts.example.com/*');
  assert(!active());
  for (const form of [[], ['embedded1', 'embedded2']]) {
    const other = await testWorker();
    other.profile.stored = {};
    other.frames.push(...frames.slice(1));
    await other.grant('https://accounts.example.com/*');
    other.profile.form = form;
    await other.clicked(other.tab);
    assert(!other.active());
    assert.equal(other.ask('notice'), 'no-form');
  }
});

test('the toolbar prefers a login to a sign-up form, wherever they are on the page', async () => {
  for (const [form, signUps, expected] of [
    [['original'], ['embedded1'], 'original'],
    [['embedded1'], ['original'], 'embedded1'],
    [['embedded1'], ['embedded2'], 'embedded1'],
    [['embedded1'], ['original', 'embedded2'], 'embedded1'],
    [['embedded1', 'embedded2'], ['original']],
    [[], ['original'], 'original'],
    [[], ['original', 'embedded1'], 'original'],
    [[], ['embedded1'], 'embedded1'],
    [[], ['embedded1', 'embedded2']],
  ]) {
    const { clicked, active, ask, grant, frames, injections, profile, tab } = await testWorker();
    Object.assign(profile, { stored: {}, form, signUps });
    embed(frames, 'https://accounts.example.com/a', 'https://accounts.example.com/b');
    frames[2].parentFrameId = 0;
    await grant('https://accounts.example.com/*');
    await clicked(tab);
    const name = JSON.stringify({ form, signUps });
    assert.equal(active()?.chain[0].documentId, expected, name);
    if (!expected) {
      assert.equal(ask('notice'), 'no-form', name);
      continue;
    }
    // Only a form of the kind that was found may start.
    const { target, args } = injections.at(-1);
    assert.equal(target.documentIds[0], expected, name);
    assert(args[1].includes(form.includes(expected) ? 'both' : 'new-login'), name);
    assert(!args[1].includes(form.includes(expected) ? 'new-login' : 'both'), name);
  }
});

test('the toolbar asks for access to few hosts, and only if a form could be there', async () => {
  async function noticeFor(hosts, unusable) {
    const { clicked, ask, frames, profile, tab } = await testWorker();
    Object.assign(profile, { stored: {}, form: [], unusable });
    embed(frames, ...hosts.map(host => 'https://' + host + '/'));
    for (const frame of frames.slice(1)) frame.parentFrameId = 0;
    await clicked(tab);
    const notice = ask('notice');
    return notice?.hosts ? [...notice.hosts] : notice;
  }
  const three = ['a.example.com', 'b.example.com', 'c.example.com'];
  assert.deepEqual(await noticeFor(three), three);
  assert.deepEqual(await noticeFor(three, ['b.example.com']), ['a.example.com', 'c.example.com']);
  assert.equal(await noticeFor(three, three), 'no-form');
  assert.equal(await noticeFor([...three, 'd.example.com']), 'no-form');
});

test('a request from an embedded page names the pages above it and ends with any of them', async () => {
  const top = 'https://login.example.com:8444';
  const origin = 'https://accounts.example.com';
  async function open(change) {
    const it = await testWorker();
    // Chrome hides the address of a tab without access to its top page.
    delete it.tab.url;
    embed(it.frames, 'https://www.example.com/', origin + '/sign-in');
    await it.grant(origin + '/*');
    return { ...it, answer: await it.asks(2, 'field:both', change) };
  }
  const login = { username: 'sam', password: 'demo' };
  const allowed = await open();
  assert.deepEqual(allowed.signed, [{ step: 'both', origin, above: ['https://www.example.com', top] }]);
  assert.deepEqual(await allowed.answer(), login);

  for (const frameId of [0, 1, 2]) {
    const { navigate, answer, active, frames } = await open();
    navigate(7);
    assert(active());
    navigate(frameId);
    assert(!active(), 'Navigation of ' + frameId);
    assert.equal(await answer(), undefined);
    for (const change of [{ documentId: 'other' }, { url: 'https://www.example.com/other' },
      { documentLifecycle: 'cached' }]) {
      const { answer, frames } = await open();
      Object.assign(frames[frameId], change);
      assert.equal(await answer(), undefined, frameId + JSON.stringify(change));
    }
  }
  const revoked = await open();
  await revoked.revoke(origin + '/*');
  assert.equal(await revoked.answer(), undefined);

  // What a sandboxed, replaced or imitated page looks like.
  for (const change of [{ origin: 'null' }, { origin: undefined }, { origin: top }, { documentId: 'other' },
    { documentLifecycle: 'prerender' }, { url: origin + '/other' }, { frameId: 0 }, { frameId: undefined }]) {
    const { signed, active } = await open(change);
    assert.deepEqual(signed, [], JSON.stringify(change));
    assert(!active());
  }
  // The page itself still asks as it did before.
  const plain = await testWorker({ ...readManifest(), host_permissions: ['https://login.example.com/*'] });
  plain.frames[0].url = plain.tab.url = 'https://login.example.com:8443/';
  assert.deepEqual(await (await plain.asks(0))(), login);
  assert.deepEqual(plain.signed, [{ step: 'both', origin: 'https://login.example.com:8443', above: undefined }]);
});

test('an AuthPass that cannot fill embedded pages asks for an update, but only for those', async () => {
  const { unanswered, reserve, chainOf, frames, ask, profile, tab } = await testWorker();
  embed(frames, 'https://accounts.example.com/');
  profile.stored = {};
  async function refuse(frameId, status) {
    profile.status = { paired: true, locked: false, ...status };
    await unanswered(Object.assign(reserve(tab), { step: 'both', chain: chainOf(frames, frameId) }));
    return ask('notice');
  }
  assert.equal(await refuse(0, {}), null);
  assert.equal(await refuse(1, { frames: true }), null);
  assert.equal(profile.opened, 0);
  assert.equal(await refuse(1, {}), 'old-app-frame');
  assert.equal(profile.opened, 1);
});

// A worker that may ask for a new login on the page in its tab.
async function signUpWorker(status) {
  const it = await testWorker({ ...readManifest(), host_permissions: ['https://login.example.com/*'] });
  it.frames[0].url = it.tab.url = 'https://login.example.com:8443/';
  it.profile.status = { paired: true, locked: false, ...status };
  return it;
}

test('one username receipt applies only to the same tab, origin, profile and time window', async () => {
  const source = await readFile(join(import.meta.dirname, '../src/site.js'), 'utf8');
  let now = 100;
  const hints = runInNewContext(source + '\nsplitLogin()', {
    URL, Date: { now: () => now }, clearTimeout() {}, setTimeout() {},
  });
  const site = 'https://login.example.com';
  const tab = { id: 2, windowId: 3 };
  const start = () => hints.remember(tab, site, 'doc', 'app', 'sam', 'token');
  const take = () => hints.take(tab, site, 'app');
  start();
  hints.navigate(tab.id, site + '/password');
  assert.equal(take().nonce, 'token');
  assert.equal(take(), undefined);
  for (const change of [
    () => hints.take({ ...tab, id: 4 }, site, 'app'),
    () => hints.take({ ...tab, windowId: 4 }, site, 'app'),
    () => hints.take(tab, site + ':8443', 'app'),
    () => hints.take(tab, site, 'repaired'),
    () => hints.navigate(tab.id, 'https://other.example.com'),
    () => hints.navigate(tab.id, site + '/username', { transitionQualifiers: ['forward_back'] }),
    () => hints.navigate(tab.id, site + '/username', { transitionType: 'reload' }),
    () => hints.edited(tab.id, 'doc'),
    () => { now += 300000; },
  ]) {
    start();
    assert.equal(change(), undefined);
    assert.equal(take(), undefined);
  }
});

test('only an acknowledged username offers continuation, with a compatible app', async () => {
  for (const enabled of [true, false]) {
    const it = await signUpWorker({ splitLogin: enabled });
    const deliver = await it.asks(0, 'field:username');
    it.profile.answer = { username: 'sam' };
    assert.equal((await deliver(true)).username, 'sam');
    it.frames[0].documentId = 'next';
    it.reserve(it.tab).chain = it.chainOf(it.frames, 0);
    const second = await it.asks(0, 'next-password');
    assert.equal(it.signed.at(-1).step, 'password');
    if (enabled) assert.match(it.signed.at(-1).options, /^[a-f0-9-]{36}$/);
    else assert.equal(it.signed.at(-1).options, undefined);
    it.profile.answer = { password: 'stored' };
    assert.equal((await second(true)).password, 'stored');
  }
});

test('a split save needs both clicks and can never fill a replacement', async () => {
  const it = await signUpWorker({ saveKey: 'key' });
  const remember = await it.asks(0, 'field:remember-username', {}, 'sam');
  assert.equal((await remember(true)).remembered, true);
  assert.equal(it.signed.length, 0);
  it.frames[0].documentId = 'next';
  it.reserve(it.tab).chain = it.chainOf(it.frames, 0);
  const deliver = await it.asks(0, 'save-password', {}, 'synthetic');
  assert.deepEqual(it.signed, [{ step: 'save-login', origin: 'https://login.example.com:8443',
    above: undefined, options: 'sealed' }]);
  assert.equal(await deliver(), undefined);
  it.reserve(it.tab).chain = it.chainOf(it.frames, 0);
  await it.asks(0, 'save-password', {}, 'synthetic');
  assert.equal(it.signed.length, 1);
});

test('typed logins never reach an older app or the relay in clear', async () => {
  const typed = JSON.stringify({ username: 'sam', password: 'synthetic', replace: true });
  const older = await signUpWorker({ newLogin: true });
  await older.asks(0, 'field:save-login', {}, typed);
  assert.deepEqual(older.signed, []);
  assert.equal(older.ask('notice'), 'old-app-save');
  for (const replace of [false, true]) {
    for (const reply of [{ saved: true }, { username: 'sam', password: 'other' }]) {
      const { asks, signed, profile } = await signUpWorker({ saveKey: 'key' });
      const deliver = await asks(0, 'field:save-login', {}, JSON.stringify({ ...JSON.parse(typed), replace }));
      assert.deepEqual(signed, [{ step: 'save-login', origin: 'https://login.example.com:8443',
        above: undefined, options: 'sealed' }]);
      profile.answer = reply;
      assert.deepEqual(JSON.parse(JSON.stringify(await deliver() ?? null)), reply.saved || replace ? reply : null);
    }
  }
});

test('the save payload is encrypted and bound to the exact origin', async () => {
  const source = await readFile(join(import.meta.dirname, '../src/profile.js'), 'utf8');
  const seal = runInNewContext(source + '; sealLogin', { crypto, TextEncoder, atob, btoa, chrome: {} });
  const raw = crypto.getRandomValues(new Uint8Array(32));
  const key = await crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['decrypt']);
  const site = 'https://example.com:8443';
  const data = Buffer.from(await seal(Buffer.from(raw).toString('base64'), site, 'synthetic'), 'base64');
  const open = origin => crypto.subtle.decrypt({
    name: 'AES-GCM', iv: data.subarray(0, 12), additionalData: Buffer.from(origin),
  }, key, data.subarray(12));
  assert.equal(Buffer.from(await open(site)).toString(), 'synthetic');
  await assert.rejects(open('https://example.com'));
});

test('a new login goes to AuthPass with what the page says about it', async () => {
  const login = { username: 'sam', password: 'demo' };
  for (const [options, answer, wrong] of [
    ['{"username":"","maxLength":20}', login, { password: 'demo' }],
    ['{"username":"sam@example.com"}', { password: 'demo' }, login],
    ['{}', { password: 'demo' }, login],
  ]) {
    for (const reply of [answer, wrong, {}, { username: 'sam' }]) {
      const { asks, signed, profile } = await signUpWorker({ newLogin: true });
      const deliver = await asks(0, 'field:new-login', {}, options);
      assert.deepEqual(signed, [{ step: 'new-login', origin: 'https://login.example.com:8443', above: undefined, options }]);
      // AuthPass can restart in between, and be another version then.
      assert.equal(profile.askedFor, 'run');
      assert.equal(profile.runs, 1);
      profile.answer = reply;
      assert.deepEqual(await deliver(), reply === answer ? answer : undefined, options);
      assert.equal(profile.opened, 0);
    }
  }
});

test('an AuthPass that cannot save new logins is asked for nothing but an update', async () => {
  for (const status of [{}, { newLogin: 'yes' }]) {
    const { asks, ask, signed, active, profile } = await signUpWorker(status);
    await asks(0, 'field:new-login', {}, '{"username":"sam@example.com"}');
    assert.deepEqual(signed, []);
    assert(!active());
    assert.equal(ask('notice'), 'old-app-new-login');
    assert.equal(profile.opened, 1);
    assert.match(profile.title, /Update AuthPass/);
  }
  // It still fills every form that it did before.
  const { asks, signed } = await signUpWorker({});
  assert.deepEqual(await (await asks(0))(), { username: 'sam', password: 'demo' });
  assert.deepEqual(signed, [{ step: 'both', origin: 'https://login.example.com:8443', above: undefined }]);
});

test('a new login needs a description and an AuthPass that answers', async () => {
  for (const options of [true, false, null, { username: '' }]) {
    const { asks, signed, active, profile } = await signUpWorker({ newLogin: true });
    await asks(0, 'field:new-login', {}, options);
    assert.deepEqual(signed, [], JSON.stringify(options));
    assert(!active());
    assert.equal(profile.opened, 0);
  }
  const { asks, signed, active, profile } = await signUpWorker();
  profile.status = undefined;
  await asks(0, 'field:new-login', {}, '{}');
  assert.deepEqual(signed, []);
  assert(!active());
  assert.equal(profile.opened, 1);
});

test('only the answer to the request reaches the page, and a code only as digits', async () => {
  const { answered } = await testWorker();
  const login = { username: 'sam', password: 'demo' };
  assert.deepEqual(await answered('both', login), login);
  assert.deepEqual(await answered('code', { code: '012345' }), { code: '012345' });
  for (const [step, answer] of [
    ['code', {}], ['code', login], ['code', { code: 12345678 }], ['code', { code: '12345' }],
    ['code', { code: 'otpauth://totp/x' }], ['code', { code: '012345', password: 'demo' }],
    ['both', { code: '012345' }], ['password', { code: '012345' }],
  ]) {
    assert.equal(await answered(step, answer), undefined, step);
  }
});

// A worker that is paired and may ask on the page in its tab.
async function passkeyWorker() {
  const it = await testWorker();
  it.tab.url = it.frames[0].url = 'https://accounts.example.com/sign-in';
  it.profile.stored = {};
  it.profile.status = { paired: true, locked: true, passkeys: ['get'] };
  await it.grant('https://accounts.example.com/*');
  return it;
}
const chromeContinues = [{ browser: true }];

test('scripts for passkeys are only where AuthPass answers and the user wants it', async () => {
  const { scripts, grant, revoke, profile, ask } = await passkeyWorker();
  const ids = () => [...scripts.keys()].sort();
  assert.deepEqual(ids(), ['field-buttons']);
  const settled = () => new Promise(resolve => setTimeout(resolve, 5));
  const learn = async status => { ask({ status }); await settled(); };
  await learn({ passkeys: ['get'] });
  assert.deepEqual(ids(), ['field-buttons', 'passkeys-isolated', 'passkeys-main']);
  const main = scripts.get('passkeys-main');
  assert.deepEqual([main.world, main.runAt, main.allFrames, ...main.js], ['MAIN', 'document_start', false, 'webauthn.js']);
  assert.deepEqual([...main.matches], ['https://accounts.example.com/*']);
  await grant('https://*/*');
  profile.passkeys.chrome = ['www.example.org'];
  await grant('https://signin.example.org/*');
  for (const id of ['passkeys-main', 'passkeys-isolated']) {
    assert.deepEqual([...scripts.get(id).matches], ['https://*/*']);
    assert(scripts.get(id).excludeMatches.includes('https://www.example.org/*'));
  }
  assert(!scripts.get('field-buttons').excludeMatches.includes('https://www.example.org/*'));
  ask({ askAgain: 'www.example.org' });
  await settled();
  assert(!scripts.get('passkeys-main').excludeMatches.includes('https://www.example.org/*'));
  // As on a Mac, or after going back to an older AuthPass.
  await learn({});
  assert.deepEqual(ids(), ['field-buttons']);
  await learn({ passkeys: ['get'] });
  for (const site of ['https://*/*', 'https://signin.example.org/*', 'https://accounts.example.com/*']) await revoke(site);
  assert.deepEqual(ids(), []);
});

test('a passkey request goes to AuthPass, and only its answer comes back', async () => {
  const { passkey, signed, active } = await passkeyWorker();
  const request = await passkey('{"publicKey":{}}');
  assert.deepEqual(signed, [{ step: 'passkey-get', origin: 'https://accounts.example.com', above: undefined,
    options: '{"publicKey":{}}' }]);
  assert.deepEqual(request.got, []);
  assert.deepEqual(await request.answer({ response: 'signed' }), [{ response: 'signed' }]);
  assert(!active());
});

test('creating a passkey is a request of its own', async () => {
  // AuthPass can be too old for it.
  const old = await passkeyWorker();
  assert.deepEqual((await old.passkey('{}', {}, 'create')).got, chromeContinues);
  assert.deepEqual(old.signed, []);

  const { passkey, profile, signed, active } = await passkeyWorker();
  profile.status.passkeys = ['get', 'create'];
  const request = await passkey('{"publicKey":{}}', {}, 'create');
  assert.deepEqual(signed.map(it => it.step), ['passkey-create']);
  assert.deepEqual(await request.answer({ response: 'created' }), [{ response: 'created' }]);
  assert(!active());
  const known = await passkey('{}', {}, 'create');
  assert.deepEqual(await known.answer({ error: 'InvalidStateError' }), [{ registered: true }]);
  // Signing in never tells that.
  const other = await passkey();
  assert.deepEqual(await other.answer({ error: 'InvalidStateError' }), []);
});

test('a new passkey reaches its website from another tab, a sign-in does not', async () => {
  for (const kind of ['create', 'get']) {
    const { passkey, profile, leaveTab, active } = await passkeyWorker();
    profile.status.passkeys = ['get', 'create'];
    const request = await passkey('{}', {}, kind);
    leaveTab();
    assert.equal(Boolean(active()), kind === 'create');
    assert.deepEqual(await request.answer({ response: 'signed' }), kind === 'create' ? [{ response: 'signed' }] : []);
    assert(!active());
    if (kind === 'get') continue;
    // It still belongs to that document only, and has to start in front.
    assert.deepEqual((await passkey('{}', {}, kind)).got, chromeContinues);
    const other = await passkeyWorker();
    other.profile.status.passkeys = ['get', 'create'];
    const left = await other.passkey('{}', {}, kind);
    other.leaveTab();
    other.navigate(0);
    assert(!other.active());
    assert.deepEqual(await left.answer({ response: 'signed' }), []);
  }
});

test('Chrome continues before AuthPass was asked', async () => {
  for (const [name, change] of Object.entries({
    'an embedded page': { sender: { frameId: 1 } },
    'another origin than its address': { sender: { origin: 'null' } },
    'a page that is not shown': { sender: { documentLifecycle: 'prerender' } },
    'another document now': { sender: { documentId: 'old' } },
    'a site without access': { sender: { url: 'https://www.example.org/', origin: 'https://www.example.org' } },
    'another port': { sender: { url: 'https://accounts.example.com:8443/', origin: 'https://accounts.example.com:8443' } },
    'an incognito tab': { tab: { incognito: true } },
    'a tab in the background': { tab: { active: false } },
    'a tab that goes elsewhere': { tab: { pendingUrl: 'https://www.example.org/' } },
    'no pairing': { profile: { stored: undefined } },
    'a closed AuthPass': { profile: { status: undefined } },
    'an AuthPass without passkeys': { profile: { status: { paired: true, locked: false } } },
    'the choice of the user': { profile: { passkeys: { available: true, chrome: ['accounts.example.com'] } } },
  })) {
    const { passkey, signed, active, tab, profile } = await passkeyWorker();
    Object.assign(tab, change.tab);
    Object.assign(profile, change.profile);
    const { got } = await passkey('{}', change.sender);
    assert.deepEqual(got, chromeContinues, name);
    assert.deepEqual(signed, [], name);
    assert(!active(), name);
  }
  const { passkey, reserve, tab } = await passkeyWorker();
  reserve(tab);
  assert.deepEqual((await passkey()).got, chromeContinues);
});

test('afterwards, Chrome continues only if AuthPass says so', async () => {
  for (const always of [undefined, true]) {
    const { passkey, profile, scripts, ask } = await passkeyWorker();
    ask({ status: profile.status });
    const request = await passkey();
    assert.deepEqual(await request.answer({ use: 'browser', always }), chromeContinues);
    assert.deepEqual([...profile.passkeys.chrome], always ? ['accounts.example.com'] : []);
    assert.equal(scripts.get('passkeys-main').excludeMatches.includes('https://accounts.example.com/*'), Boolean(always));
  }
  for (const [name, act] of Object.entries({
    refused: request => request.answer({ error: 'NotAllowedError' }),
    empty: request => request.answer({}),
    malformed: request => request.answer({ response: { id: 1 } }),
    silent: request => request.lose(),
    'left for another page': (request, { navigate }) => navigate(0),
    'without access any more': (request, { revoke }) => revoke('https://accounts.example.com/*'),
    'in another document': (request, { frames }) => {
      frames[0].documentId = 'other';
      return request.answer({ response: 'signed' });
    },
    'in the background': (request, { tab }) => {
      tab.active = false;
      return request.answer({ response: 'signed' });
    },
  })) {
    const it = await passkeyWorker();
    const request = await it.passkey();
    await act(request, it);
    assert.deepEqual(request.got, [], name);
    assert(request.closed(), name);
    assert(!it.active(), name);
  }
});

test('after a refusal the same website has to wait', async () => {
  const { passkey, signed } = await passkeyWorker();
  await (await passkey()).answer({ error: 'NotAllowedError' });
  const again = await passkey();
  assert.deepEqual(again.got, []);
  assert(again.closed());
  assert.equal(signed.length, 1);
  // Also if the page withdrew the first one itself, maybe with a download,
  // which starts like leaving the page but leaves the document there.
  for (const withdraw of [request => request.leave(), (_, { navigate }) => navigate(0)]) {
    const other = await passkeyWorker();
    await withdraw(await other.passkey(), other);
    assert(!other.active());
    assert((await other.passkey()).closed());
    assert.equal(other.signed.length, 1);
  }
  // Not after an answer, or if Chrome takes over.
  for (const answer of [{ response: 'signed' }, { use: 'browser' }]) {
    const other = await passkeyWorker();
    await (await other.passkey()).answer(answer);
    assert(!(await other.passkey()).closed());
    assert.equal(other.signed.length, 2);
  }
});

test('a request that is too long for AuthPass goes to Chrome', async () => {
  const { passkey, profile, active } = await passkeyWorker();
  profile.size = 17000;
  assert.deepEqual((await passkey()).got, chromeContinues);
  assert(!active());
});

test('accept v1 discovery and fail closed on incompatible or malformed hosts', async () => {
  const run = '01234567-89ab-4567-89ab-0123456789ab';
  const source = await readFile(join(import.meta.dirname, '../src/profile.js'), 'utf8');
  const probe = reply => runInNewContext(source + '\ndiscoverRun()', {
    TextEncoder, chrome: { runtime: { sendNativeMessage: async () => reply } },
  });
  assert.equal(await probe({ run }), run);
  assert.equal(await probe({ run, protocol: 1 }), run);
  for (const protocol of [0, 2, null, '1']) await assert.rejects(probe({ run, protocol }));
  await assert.rejects(probe({ run, extra: true }));
  await assert.rejects(probe({ run: 'invalid' }));
});

test('wait for an AuthPass that starts only as long as somebody wants it', async () => {
  const run = '01234567-89ab-4567-89ab-0123456789ab';
  const source = await readFile(join(import.meta.dirname, '../src/profile.js'), 'utf8');
  function page(answer) {
    let now = 0, asked = 0;
    const timers = new Set();
    const context = runInNewContext(source + '\n({ startApp, startedRun, IncompatibleBridge })', {
      TextEncoder, Date: { now: () => now },
      setTimeout: (call, delay) => {
        const timer = { call, at: now + delay };
        timers.add(timer);
        // The next one is due once nothing else happens.
        setImmediate(() => {
          const [next] = [...timers].sort((a, b) => a.at - b.at);
          if (!next) return;
          timers.delete(next);
          now = Math.max(now, next.at);
          next.call();
        });
        return timer;
      },
      clearTimeout: timer => timers.delete(timer),
      chrome: { runtime: { sendNativeMessage: async message => {
        asked++;
        const reply = await answer(asked);
        if (!reply) throw Error('Native host has exited.');
        return reply;
      } } },
    });
    return { ...context, asked: () => asked, now: () => now };
  }
  await page(() => ({ started: true })).startApp();
  // Anything else is no answer from the helper.
  for (const reply of [undefined, {}, { run }, { started: 'true' }]) {
    await assert.rejects(page(() => reply).startApp());
  }
  const later = page(asked => asked === 4 && { run });
  assert.equal(await later.startedRun(() => true), run);
  assert.equal(later.asked(), 4);
  const never = page(() => {});
  await assert.rejects(never.startedRun(() => true));
  assert.equal(never.asked(), 60);
  // It takes the message, but never replies.
  const silent = page(() => new Promise(() => {}));
  await assert.rejects(silent.startedRun(() => true));
  assert.deepEqual([silent.asked(), silent.now()], [1, 30000]);
  const left = page(() => {});
  let looks = 0;
  await assert.rejects(left.startedRun(() => ++looks < 3));
  assert.equal(left.asked(), 2);
  const newer = page(() => ({ run, protocol: 2 }));
  await assert.rejects(newer.startedRun(() => true), newer.IncompatibleBridge);
  assert.equal(newer.asked(), 1);
});

test('pair only with a key that AuthPass fixed before seeing ours', async () => {
  const run = '01234567-89ab-4567-89ab-0123456789ab';
  const app = Buffer.alloc(32, 7).toString('base64');
  // SHA-256 of 'AuthPass pairing 2', run and app, one per line. The app makes
  // it in Demo.swift on Mac and in windows/channel.dart.
  const commitment = 'njSV/v33iY1sPnh1s+ARFjEBxgOs5AgS/yKhYdGvvVo=';
  const source = await readFile(join(import.meta.dirname, '../src/profile.js'), 'utf8');
  const sent = [];
  const page = pairing => runInNewContext(source + '\n({ pairingOffer, checkCommitment, IncompatibleBridge })', {
    TextEncoder, btoa, crypto,
    chrome: { runtime: { sendNativeMessage: async (_, message) => {
      sent.push(JSON.parse(JSON.stringify(message)));
      return message.pairing ? pairing() : { run };
    } } },
  });
  const current = page(() => ({ run, commitment }));
  const offer = await current.pairingOffer();
  assert.deepEqual({ ...offer }, { run, commitment });
  assert.deepEqual(sent, [{ discover: true }, { discover: true, pairing: 2 }]);
  await current.checkCommitment(offer, app);
  for (const other of [Buffer.alloc(32, 8).toString('base64'), app + ' ', '', undefined]) {
    await assert.rejects(current.checkCommitment(offer, other));
  }
  await assert.rejects(current.checkCommitment({ ...offer, run: run.replace('0', '1') }, app));
  // AuthPass is open but not waiting, or somebody else answered.
  for (const reply of [{ run }, { run: run.replace('0', '1'), commitment }, undefined]) {
    const { pairingOffer, IncompatibleBridge } = page(() => reply);
    await assert.rejects(pairingOffer(), error => !(error instanceof IncompatibleBridge));
  }
  // An older AuthPass closes the connection. Never pair with it anyway.
  const old = page(() => { throw Error('Native host has exited.'); });
  await assert.rejects(old.pairingOffer(), error => error instanceof old.IncompatibleBridge);
});

test('the pairing page shows no code unless AuthPass kept its commitment', async () => {
  const read = file => readFile(join(import.meta.dirname, '../src', file), 'utf8');
  const source = await read('site.js') + await read('profile.js') + await read('pair.js');
  const run = '01234567-89ab-4567-89ab-0123456789ab';
  const encode = data => Buffer.from(data).toString('base64');
  const key = async () => {
    const { publicKey } = await crypto.subtle.generateKey('X25519', false, ['deriveBits']);
    return encode(await crypto.subtle.exportKey('raw', publicKey));
  };
  const promised = await key();
  const commitment = encode(await crypto.subtle.digest('SHA-256',
    Buffer.from(['AuthPass pairing 2', run, promised].join('\n'))));

  async function pair(app) {
    const elements = {};
    const element = () => ({ dataset: {}, style: {}, textContent: '', append() {}, replaceChildren() {} });
    const sent = [];
    const nothing = { addListener() {} };
    const page = {
      TextEncoder, TextDecoder, URL, btoa, atob, crypto, addEventListener() {},
      document: { querySelector: name => elements[name] ??= element(), createElement: element },
      // Nothing is stored, so the page only offers to pair.
      indexedDB: { open() { throw Error('Unavailable'); } },
      chrome: {
        action: { getUserSettings: async () => ({ isOnToolbar: true }) },
        commands: { getAll: async () => [] },
        permissions: { getAll: async () => ({ origins: [] }), onAdded: nothing, onRemoved: nothing },
        runtime: { getManifest: readManifest, getPlatformInfo: async () => ({ os: 'win' }), sendNativeMessage: async (_, message) => {
          sent.push(Object.keys(message).join());
          if (message.signing) return { app };
          if (message.pairing) return { run, commitment };
          if (message.discover) return { run };
          throw Error('Native host has exited.');
        } },
      },
    };
    const compare = runInNewContext(source + '\ncompare', page);
    await new Promise(resolve => setImmediate(resolve));
    sent.length = 0;
    await assert.rejects(compare());
    return { code: elements.output.textContent, sent };
  }

  const offer = ['discover', 'discover,pairing', 'run,commitment,signing,box'];
  // The person has to confirm the code, which this AuthPass never does.
  const kept = await pair(promised);
  assert.match(kept.code, /^[0-9A-F]{4} [0-9A-F]{4}$/);
  assert.deepEqual(kept.sent, [...offer, 'body,signature']);
  // Another valid key ends the attempt before anybody can compare codes.
  const broken = await pair(await key());
  assert.equal(broken.code, '');
  assert.deepEqual(broken.sent, offer);
});

test('the pairing page opens AuthPass and waits for somebody to start pairing there', async () => {
  const read = file => readFile(join(import.meta.dirname, '../src', file), 'utf8');
  const source = await read('site.js') + await read('profile.js') + await read('pair.js');
  const run = '01234567-89ab-4567-89ab-0123456789ab';
  const next = () => new Promise(resolve => setImmediate(resolve));
  // Making a key takes longer on a busy machine, so count what isn't done yet.
  let busy = 0;
  const subtle = new Proxy(crypto.subtle, {
    get: (target, name) => async (...args) => {
      busy++;
      try {
        return await target[name](...args);
      } finally {
        busy--;
      }
    },
  });

  async function open(os, app) {
    const elements = {};
    const element = () => ({ dataset: {}, style: {}, textContent: '', append() {}, replaceChildren() {} });
    const nothing = { addListener() {} };
    const timers = [];
    const listeners = {};
    const sent = [];
    const page = {
      TextEncoder, TextDecoder, URL, btoa, atob, location: {},
      crypto: { subtle, randomUUID: () => crypto.randomUUID() },
      addEventListener: (name, call) => { listeners[name] = call; },
      setTimeout: (call, delay) => {
        const timer = { call, delay };
        timers.push(timer);
        return timer;
      },
      clearTimeout: timer => {
        if (timers.includes(timer)) timers.splice(timers.indexOf(timer), 1);
      },
      document: { querySelector: name => elements[name] ??= element(), createElement: element },
      indexedDB: { open: () => {
        // An empty store.
        const request = {};
        const get = {};
        const tx = { objectStore: () => ({ get: () => get }) };
        request.result = { transaction: () => (setImmediate(() => tx.oncomplete()), tx), close() {} };
        setImmediate(() => request.onsuccess());
        return request;
      } },
      chrome: {
        action: { getUserSettings: async () => ({ isOnToolbar: true }) },
        commands: { getAll: async () => [] },
        permissions: { getAll: async () => ({ origins: [] }), onAdded: nothing, onRemoved: nothing },
        runtime: { getManifest: readManifest, getPlatformInfo: async () => ({ os }), sendNativeMessage: async (_, message) => {
          sent.push(Object.keys(message).join());
          return app(message);
        } },
      },
    };
    runInNewContext(source, page);
    const settle = async () => {
      for (let quiet = 0; quiet < 20; quiet = busy ? 0 : quiet + 1) await next();
    };
    await settle();
    sent.length = 0;
    return {
      sent, page, title: () => elements.h1.textContent, shown: name => elements[name].hidden === false,
      async click(name) {
        void elements[name].onclick();
        await settle();
      },
      async second() {
        const due = timers.filter(it => it.delay <= 1000);
        for (const timer of due) {
          page.clearTimeout(timer);
          timer.call();
        }
        await settle();
      },
      async focus() {
        void listeners.focus();
        await settle();
      },
    };
  }
  const closed = () => {
    throw Error('Native host has exited.');
  };

  // AuthPass is open. Pairing only starts once it says so.
  let waiting = false;
  const app = message => message.open || message.discover
    ? { run, ...waiting && message.pairing ? { commitment: 'promise' } : {} } : closed();
  const it = await open('win', app);
  assert.deepEqual([it.title(), it.shown('#open'), it.shown('#pair')], ['Connect to AuthPass', true, true]);
  await it.click('#open');
  assert.deepEqual([it.title(), it.sent, it.shown('#open')], ['Choose Pair browser in AuthPass', ['open'], false]);
  await it.second();
  await it.second();
  assert.deepEqual(it.sent, ['open', 'discover,pairing', 'discover,pairing']);
  waiting = true;
  await it.second();
  assert(it.sent.includes('run,commitment,signing,box'));
  assert.deepEqual([it.title(), it.shown('#open')], ['Try pairing again', true]);
  // It doesn't try again by itself.
  it.sent.length = 0;
  await it.second();
  assert.deepEqual(it.sent, []);

  // Checking the connection ends the wait.
  waiting = false;
  await it.click('#open');
  await it.click('#retry');
  it.sent.length = 0;
  await it.second();
  assert.deepEqual(it.sent, []);

  // Whoever goes to AuthPass without the button sees the code on return.
  const back = await open('win', app);
  await back.focus();
  assert.deepEqual([back.title(), back.sent], ['Connect to AuthPass', ['discover,pairing']]);
  waiting = true;
  await back.focus();
  assert(back.sent.includes('run,commitment,signing,box'));
  waiting = false;

  // Also if AuthPass was closed before.
  let started = false;
  const start = await open('linux', message => started ? app(message) : closed());
  assert.equal(start.title(), 'Can’t reach AuthPass');
  started = waiting = true;
  await start.focus();
  assert(start.sent.includes('run,commitment,signing,box'));
  waiting = false;

  // The click that brings somebody back can land on the button. The code stays,
  // whatever AuthPass answers, and nothing keeps waiting.
  for (const answer of [() => ({ run }), closed]) {
    let reply;
    const both = await open('win', message => message.open
      ? new Promise(resolve => { reply = resolve; }).then(answer) : app(message));
    waiting = true;
    await both.click('#open');
    await both.focus();
    assert.equal(both.title(), 'Try pairing again');
    reply();
    both.sent.length = 0;
    await both.second();
    await both.second();
    assert.equal(both.title(), 'Try pairing again');
    assert(!both.sent.includes('discover,pairing'));
    waiting = false;
  }

  // Somebody can close AuthPass while the page is open.
  for (const [os, link] of [['win', true], ['mac', true]]) {
    let alive = true;
    const gone = await open(os, message => alive ? app(message) : closed());
    alive = false;
    await gone.click('#open');
    assert.deepEqual([gone.title(), gone.shown('#open')], ['Can’t reach AuthPass', link]);
  }

  // An older AuthPass closes the connection.
  const old = await open('mac', message => message.open ? closed() : app(message));
  await old.click('#open');
  assert.deepEqual([old.title(), old.shown('#open'), old.shown('#pair')], ['Continue in AuthPass', false, true]);
  assert.equal(old.page.location.href, undefined);

  // The helper starts AuthPass, which then opens where pairing starts.
  for (const os of ['win', 'linux', 'mac']) {
    let alive = false;
    const it = await open(os, message => {
      if (message.start) return { started: true };
      return alive ? app(message) : closed();
    });
    assert.deepEqual([it.title(), it.shown('#open')], ['Can’t reach AuthPass', true]);
    await it.click('#open');
    assert.deepEqual([it.title(), it.sent], ['Starting AuthPass…', ['start']]);
    // Coming back meanwhile changes nothing.
    await it.focus();
    await it.second();
    assert.equal(it.title(), 'Starting AuthPass…');
    alive = true;
    await it.second();
    assert.deepEqual([it.title(), it.sent.at(-1)], ['Choose Pair browser in AuthPass', 'open']);
    assert.equal(it.page.location.href, undefined);
  }

  // A check that is still waiting must not cover the code.
  waiting = false;
  let answer;
  const slow = await open('win', message => message.discover && !message.pairing && answer !== false
    ? new Promise(resolve => { answer = resolve; }) : app(message));
  const late = answer;
  answer = false;
  waiting = true;
  await slow.click('#pair');
  assert.equal(slow.title(), 'Try pairing again');
  late({ run });
  await slow.second();
  assert.equal(slow.title(), 'Try pairing again');
  waiting = false;

  // Older helpers can't, so the button would do nothing the next time.
  const helper = await open('win', closed);
  await helper.click('#open');
  assert.deepEqual([helper.title(), helper.shown('#open'), helper.shown('#get')], ['Can’t reach AuthPass', false, true]);

  // Without a helper, only a Mac has a link that starts AuthPass.
  let running = false;
  const later = message => {
    if (running) return app(message);
    throw Error('Specified native messaging host not found.');
  };
  for (const os of ['win', 'linux']) {
    const other = await open(os, later);
    assert.deepEqual([other.title(), other.shown('#open'), other.shown('#get')], ['Can’t reach AuthPass', false, true]);
  }
  const mac = await open('mac', later);
  assert.deepEqual([mac.title(), mac.shown('#open'), mac.shown('#get')], ['Can’t reach AuthPass', true, true]);
  await mac.click('#open');
  assert.equal(mac.page.location.href, 'authpass://open/autofill');
  await mac.second();
  assert.equal(mac.title(), 'Can’t reach AuthPass');
  running = true;
  await mac.second();
  assert.equal(mac.title(), 'Connect to AuthPass');
  waiting = true;
  await mac.second();
  assert(mac.sent.includes('run,commitment,signing,box'));

  // One from before the commitment only answers the first question.
  running = waiting = false;
  const older = await open('mac', message => running && !message.pairing && message.discover ? { run } : closed());
  await older.click('#open');
  running = true;
  await older.second();
  assert.equal(older.title(), 'Connect to AuthPass');
});

test('only an extension installed by hand sends its version to an older app', async () => {
  const source = await readFile(join(import.meta.dirname, '../src/profile.js'), 'utf8');
  const body = async (getSelf, above = '') => JSON.parse(await runInNewContext(source + `
    signedRequest({ app: 'app', signing }, 'both', 'https://example.com', 'nonce', 'run'${above}).then(r => r.body)`, {
    TextEncoder, btoa, signing: {}, crypto: { subtle: { sign: async () => new ArrayBuffer(64) } },
    chrome: { management: { getSelf }, runtime: { getManifest: readManifest } },
  }));
  const usual = { run: 'run', app: 'app', origin: 'https://example.com', step: 'both', nonce: 'nonce' };
  assert.deepEqual(await body(async () => ({ installType: 'normal' })), usual);
  assert.deepEqual(await body(async () => { throw Error(); }), usual);
  assert.deepEqual(await body(async () => ({ installType: 'development' })),
    { ...usual, manual: readManifest().version });
  assert.deepEqual(await body(async () => ({ installType: 'normal' }), ', ["https://www.example.com"]'),
    { ...usual, above: ['https://www.example.com'] });
});

test('store version is signed only for actions on a compatible app run', async () => {
  const source = await readFile(join(import.meta.dirname, '../src/profile.js'), 'utf8');
  const probes = [];
  const signed = [];
  const { request, check } = runInNewContext(source + `
    const profile = { app: 'app' };
    ({
      request: (step, run, options) => signedRequest(profile, step, DEMO_ORIGIN, 'nonce', run, undefined, options),
      check: run => pairingStatus(profile, run),
    })
  `, {
    TextEncoder, TextDecoder, btoa, atob, DEMO_ORIGIN: 'https://example.com',
    crypto: { randomUUID: () => 'status-nonce', subtle: {
      sign: async (_, key, bytes) => { signed.push(new TextDecoder().decode(bytes)); return new ArrayBuffer(64); },
      decrypt: async () => new TextEncoder().encode(JSON.stringify({
        paired: true, locked: false, extensionVersion: probes.at(-1) === 'new',
      })),
    } },
    chrome: { runtime: {
      getManifest: readManifest,
      sendNativeMessage: async (_, message) => {
        const probe = JSON.parse(message.body);
        probes.push(probe.run);
        if (probe.run === 'offline') throw Error();
        return { sealed: btoa('synthetic reply') };
      },
    } },
  });
  const body = async (step, run = 'new') => {
    const result = await request(step, run);
    assert.equal(result.body, signed.at(-1));
    return JSON.parse(result.body);
  };
  assert(!('version' in await body('both')));
  await check('new');
  for (const step of ['both', 'password', 'username', 'new-login', 'code', 'passkey-get', 'passkey-create']) {
    const message = await body(step);
    assert.equal(message.version, readManifest().version);
    assert(!('manual' in message));
  }
  assert.deepEqual(probes, ['new']);
  const size = value => new TextEncoder().encode(JSON.stringify(value)).length;
  const empty = await request('passkey-get', 'new', '');
  const large = await request('passkey-get', 'new', 'x'.repeat(16 * 1024 + 1 - size(empty)));
  assert(size(large) <= 16 * 1024);
  assert(!('version' in JSON.parse(large.body)));
  for (const step of ['pair', 'stored', 'status']) assert(!('version' in await body(step)));
  assert(!('version' in await body('both', 'older')));
  await check('older');
  assert(!('version' in await body('code', 'older')));
  await assert.rejects(check('offline'));
  assert(!('version' in await body('both', 'offline')));
  assert.deepEqual(probes, ['new', 'older', 'offline']);
  for (const probe of signed.map(s => JSON.parse(s)).filter(m => m.step === 'status')) {
    assert(!('version' in probe));
    assert.equal(probe.origin, 'https://example.com');
  }
});
