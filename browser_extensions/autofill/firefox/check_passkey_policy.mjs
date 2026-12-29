// Diagnostic only. No native messaging or vault. Install the two unmodified
// Chrome scripts on one loopback test host and always defer to Firefox.
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { once } from 'node:events';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:https';
import { connect } from 'node:net';
import { join, resolve } from 'node:path';
import { session, until } from './marionette.mjs';

const [firefox, scratch] = process.argv.slice(2);
if (!firefox || !scratch || process.platform !== 'linux' || process.getuid() === 0) {
  throw Error('Run as an unprivileged user on disposable Linux: node check_passkey_policy.mjs FIREFOX SCRATCH');
}
const host = 'login.example.com';
const matches = ['https://' + host + '/*'];
const dir = mkdtempSync(resolve(scratch, 'policy-'));
const addon = join(dir, 'addon');
const steps = ['create', 'get'];
const policies = new Map([['default', {}]]);
policies.set('allow', {
  'Permissions-Policy': 'publickey-credentials-create=(self), publickey-credentials-get=(self)',
});
policies.set('deny-both', {
  'Permissions-Policy': 'publickey-credentials-create=(), publickey-credentials-get=()',
});
for (const step of steps) {
  const name = 'publickey-credentials-' + step;
  policies.set('deny-' + step, { 'Permissions-Policy': name + '=()' });
  policies.set('legacy-' + step, { 'Feature-Policy': name + " 'none'" });
}

// Test extension. Compare network event provenance to the content script's
// sender. Only a browser handoff is possible even if the script accepts.
function background() {
  // Every test navigation has its own URL. Use it only to locate the
  // candidate event, then test for a browser-supplied document identity.
  const responses = new Map();
  const starts = new Map();
  const completions = new Map();
  const filter = { urls: ['https://login.example.com/*'], types: ['main_frame'] };
  browser.webRequest.onResponseStarted.addListener(details => {
    starts.set(details.requestId, { tabId: details.tabId, documentId: details.documentId });
  }, filter);
  browser.webRequest.onHeadersReceived.addListener(details => {
    const { requestId, url, tabId, documentId, responseHeaders } = details;
    responses.set(url, { requestId, tabId, documentId,
      policyHeader: responseHeaders?.some(h => /^(permissions|feature)-policy$/i.test(h.name)) });
  }, filter, ['responseHeaders']);
  browser.webRequest.onCompleted.addListener(details => {
    completions.set(details.requestId, { tabId: details.tabId, documentId: details.documentId });
  }, filter);
  browser.runtime.onMessage.addListener((_, sender) => {
    const matches = event => !event?.documentId ? 'unknown' :
      event.documentId === sender.documentId && event.tabId === sender.tab.id;
    const response = responses.get(sender.url);
    const started = starts.get(response?.requestId);
    const completed = completions.get(response?.requestId);
    return Promise.resolve({
      hasSenderId: Boolean(sender.documentId),
      policyHeader: response?.policyHeader ?? 'unknown',
      sameDocument: matches(response),
      started: started ? matches(started) : 'unseen',
      completed: completed ? matches(completed) : 'unseen',
    });
  });
  browser.runtime.onConnect.addListener(port => {
    port.onMessage.addListener(() => port.postMessage({ browser: true }));
  });
}

// Read the actual isolated-world APIs. The diagnostic DOM output is only
// for the test runner on its own page, never a source of policy for a fill.
function inspect() {
  const steps = ['create', 'get'];
  const check = (api, name) => api?.allowsFeature?.(name) ?? 'missing';
  const inspectStep = async step => {
    const name = 'publickey-credentials-' + step;
    let query;
    try {
      query = (await navigator.permissions.query({ name })).state;
    } catch (error) {
      query = error.name;
    }
    return [step, { feature: check(document.featurePolicy, name),
      permissions: check(document.permissionsPolicy, name), query }];
  };
  const results = Promise.all(steps.map(inspectStep));
  addEventListener('click', async event => {
    const trusted = event.isTrusted && navigator.userActivation.isActive && document.hasFocus() &&
      document.visibilityState === 'visible' && isSecureContext && window === top;
    document.body.dataset.test = JSON.stringify({
      trusted, ...Object.fromEntries(await results), ...await browser.runtime.sendMessage('headers'),
    });
  }, true);
}

function install() {
  mkdirSync(addon);
  for (const script of ['passkeys.js', 'webauthn.js']) {
    copyFileSync(join(import.meta.dirname, '../src', script), join(addon, script));
  }
  writeFileSync(join(addon, 'background.js'), '(' + background + ')()');
  writeFileSync(join(addon, 'inspect.js'), '(' + inspect + ')()');
  writeFileSync(join(addon, 'manifest.json'), JSON.stringify({
    manifest_version: 3, name: 'AuthPass policy test', version: '1.0',
    browser_specific_settings: { gecko: { id: 'policy-test@authpass.invalid' } },
    permissions: ['webRequest'], host_permissions: matches,
    background: { scripts: ['background.js'] },
    content_scripts: [
      { matches, run_at: 'document_start', world: 'MAIN', js: ['webauthn.js'] },
      { matches, run_at: 'document_start', world: 'ISOLATED', js: ['inspect.js', 'passkeys.js'] },
    ],
  }));
}

// Only the fixture sees credential IDs. Nothing from a WebAuthn response
// leaves the page. Store the first credential for subsequent get controls.
function page() {
  const result = document.body.dataset;
  document.addEventListener('authpass-passkey', () => { result.bridge = 'yes'; });
  document.addEventListener('authpass-passkey-answer', event => {
    if (JSON.parse(event.detail).taken) result.taken = 'yes';
  });
  document.querySelector('button').onclick = async () => {
    const step = location.pathname.split('/')[2];
    const bytes = size => crypto.getRandomValues(new Uint8Array(size));
    const publicKey = { challenge: bytes(32), timeout: 5000 };
    if (step === 'create') {
      publicKey.rp = { name: 'Synthetic RP' };
      publicKey.user = { id: bytes(16), name: 'sample', displayName: 'Sample' };
      publicKey.pubKeyCredParams = [{ type: 'public-key', alg: -7 }];
    } else {
      publicKey.allowCredentials = [{ type: 'public-key', id: new Uint8Array(JSON.parse(sessionStorage.sample)) }];
    }
    try {
      const credential = await navigator.credentials[step]({ publicKey });
      if (step === 'create' && !sessionStorage.sample) {
        sessionStorage.sample = JSON.stringify([...new Uint8Array(credential.rawId)]);
      }
      result.native = credential instanceof PublicKeyCredential ? 'ok' : 'invalid';
    } catch (error) {
      result.native = error.name;
    }
  };
}

async function run(origin, mode) {
  const profile = join(dir, mode);
  mkdirSync(profile);
  const db = 'sql:' + profile;
  execFileSync('certutil', ['-N', '-d', db, '--empty-password']);
  execFileSync('certutil', ['-A', '-d', db, '-n', 'Synthetic', '-t', 'C,,', '-i', join(dir, 'ca.pem')]);
  const prefs = {
    'marionette.port': 0, 'network.dns.localDomains': host, 'network.proxy.type': 0,
    'network.trr.mode': 5, 'browser.shell.checkDefaultBrowser': false,
    'security.webauth.webauthn_enable_softtoken': true,
    'security.webauth.webauthn_enable_usbtoken': false,
    // Independent controls only. Never change a user's preferences.
    ...(mode === 'api' || mode === 'both' ? { 'dom.security.permissionsPolicy.webidl.enabled': true } : {}),
    ...(mode === 'header' || mode === 'both' ? { 'dom.security.permissionsPolicy.header.enabled': true } : {}),
  };
  writeFileSync(join(profile, 'user.js'), Object.entries(prefs).map(([name, value]) =>
    'user_pref(' + JSON.stringify(name) + ', ' + JSON.stringify(value) + ');').join('\n'));
  const child = spawn(firefox, ['-headless', '-no-remote', '-profile', profile,
    '--marionette', 'about:blank'], { stdio: 'ignore' });
  const closed = once(child, 'close');
  let pipe;
  try {
    const active = join(profile, 'MarionetteActivePort');
    await until('Marionette', () => {
      if (child.exitCode !== null) throw Error('Firefox exited');
      return existsSync(active);
    });
    pipe = connect(Number(readFileSync(active)), '127.0.0.1');
    pipe.setTimeout(20000, () => pipe.destroy());
    const send = await session(pipe);
    const info = await send('WebDriver:NewSession', {});
    console.log('Firefox', info.capabilities.browserVersion, mode);
    await send('WebAuthn:AddVirtualAuthenticator', {
      protocol: 'ctap2', transport: 'usb', hasResidentKey: true, hasUserVerification: true,
      isUserConsenting: true, isUserVerified: true,
    });
    await send('Addon:Install', { path: addon, temporary: true });
    for (const name of policies.keys()) {
      for (const step of steps) {
        await send('WebDriver:Navigate', { url: origin + '/' + name + '/' + step });
        const button = await send('WebDriver:FindElement', { using: 'css selector', value: 'button' });
        await send('WebDriver:ElementClick', { id: Object.values(button.value)[0] });
        const data = await until('page result ' + name + ' ' + step, async () => {
          const { value } = await send('WebDriver:ExecuteScript', {
            script: 'return {...document.body.dataset}', args: [],
          });
          return value.native && value.test && value;
        });
        const probe = JSON.parse(data.test);
        const { feature, permissions, query } = probe[step];
        console.log(name, step, JSON.stringify({ feature, permissions, query, header: probe.policyHeader,
          bound: probe.sameDocument, started: probe.started, completed: probe.completed,
          trusted: probe.trusted, bridge: data.bridge === 'yes',
          taken: data.taken === 'yes', native: data.native }));
        assert(probe.trusted && data.bridge === 'yes', 'Expected a trusted click and bridge event');
        assert(probe.hasSenderId, 'Missing content script document identity');
        if (feature !== true) assert(!data.taken, 'Unverified request taken');
        if (name === 'default' || name === 'allow') assert.equal(data.native, 'ok');
        if (mode === 'both') {
          const denied = name === 'deny-' + step || name === 'deny-both';
          assert.equal(feature, !denied);
          assert.equal(data.taken === 'yes', !denied);
          assert.equal(data.native, denied ? 'NotAllowedError' : 'ok');
        }
      }
    }
    await send('Marionette:Quit', { flags: ['eForceQuit'] });
  } finally {
    pipe?.destroy();
    const timeout = setTimeout(() => child.kill(), 2000);
    await closed;
    clearTimeout(timeout);
  }
}

let server;
try {
  install();
  const openssl = (...args) => execFileSync('openssl', args, { cwd: dir, stdio: 'ignore' });
  openssl('req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1',
    '-subj', '/CN=Disposable test CA', '-addext', 'basicConstraints=critical,CA:TRUE',
    '-keyout', 'ca.key', '-out', 'ca.pem');
  openssl('req', '-new', '-newkey', 'rsa:2048', '-nodes', '-subj', '/CN=' + host,
    '-keyout', 'key.pem', '-out', 'request.pem');
  writeFileSync(join(dir, 'extensions'), 'basicConstraints=CA:FALSE\nsubjectAltName=DNS:' + host);
  openssl('x509', '-req', '-in', 'request.pem', '-CA', 'ca.pem', '-CAkey', 'ca.key',
    '-CAcreateserial', '-days', '1', '-extfile', 'extensions', '-out', 'cert.pem');
  server = createServer({ cert: readFileSync(join(dir, 'cert.pem')), key: readFileSync(join(dir, 'key.pem')) },
    (req, res) => {
      res.writeHead(200, { 'Content-Type': 'text/html', 'Cache-Control': 'no-store',
        ...policies.get(req.url.split('/')[1]) });
      res.end('<!doctype html><link rel="icon" href="data:,"><button>Test</button><script>(' + page + ')()</script>');
    });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const origin = 'https://' + host + ':' + server.address().port;
  for (const mode of ['default', 'header', 'api', 'both']) await run(origin, mode);
} finally {
  server?.close();
  server?.closeAllConnections();
  rmSync(dir, { recursive: true, force: true, maxRetries: 5 });
}
