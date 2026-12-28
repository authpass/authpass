// Runs the real extension in headless Chrome on a made-up page that signs in
// with a passkey. Needs no AuthPass or pairing: a stand-in in the worker
// records each request and answers it. Chrome's virtual authenticator stands
// in for the passkeys of Chrome.
import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { assemble, readManifest } from '../../../browser_extensions/autofill/chrome/extension_key.mjs';
import { withChrome } from '../s11/chrome.mjs';
import { embedding, withSample } from './sample.mjs';

const [chrome, scratch] = process.argv.slice(2);
const root = await mkdtemp(join(resolve(scratch), 'passkeys-test-'));
const site = 'https://accounts.example.com';

async function until(label, probe) {
  for (let i = 0; i < 200; i++) {
    const value = await probe();
    if (value) return value;
    await delay(25);
  }
  throw Error('Timeout waiting for ' + label);
}

// Made up, but in the form of a real answer.
const text = value => Buffer.from(value).toString('base64url');
const signed = JSON.stringify({
  id: 'AQID', rawId: 'AQID', type: 'public-key', authenticatorAttachment: 'platform', clientExtensionResults: {},
  response: { clientDataJSON: text('{"type":"webauthn.get"}'), authenticatorData: text('data'),
    signature: text('signature'), userHandle: text('sam') },
});

const created = JSON.stringify({
  id: 'AQID', rawId: 'AQID', type: 'public-key', authenticatorAttachment: 'platform',
  clientExtensionResults: { credProps: { rk: true } },
  response: { clientDataJSON: text('{"type":"webauthn.create"}'), attestationObject: text('attestation'),
    authenticatorData: text('data'), publicKey: text('key'), publicKeyAlgorithm: -7, transports: ['internal', 'hybrid'] },
});

const standIn = `{
  globalThis.asked = [];
  globalThis.status = { paired: true, locked: false, passkeys: ['get', 'create'] };
  const stored = {};
  profileStore = async (value, key = 'human') => value ? stored[key] = value : key === 'human' ? {} : stored[key];
  pairingStatus = async () => status;
  signedRequest = async (_, step, origin, nonce, run, above, options) => {
    asked.push({ step, origin, options: JSON.parse(options) });
    return {};
  };
  openReply = async (_, __, reply) => reply;
  chrome.runtime.connectNative = () => ({
    onDisconnect: { addListener(end) { globalThis.lose = end; } }, postMessage() {},
    disconnect() { globalThis.withdrawn = true; },
    onMessage: { addListener(receive) { globalThis.answer = receive; } },
  });
  chrome.runtime.openOptionsPage = async () => {};
  true;
}`;

try {
  await withSample(root, true, async (_, args) => {
    const directory = join(root, 'extension');
    const manifest = readManifest();
    // Stands in for access that a person allows in Chrome.
    manifest.host_permissions = ['https://*/*'];
    assemble(directory, manifest);
    await withChrome(chrome, root, (_, product, api) => run(directory, product, api),
      { args: [...args, '--enable-unsafe-extension-debugging'] });
  });
} finally {
  await rm(root, { recursive: true, force: true, maxRetries: 5 });
}

async function run(directory, product, api) {
  const { targetId } = await until('first tab', async () =>
    (await api.send('Target.getTargets')).targetInfos.find(t => t.type === 'page'));
  const tab = await api.attach(targetId);
  const seen = new Set();
  async function load() {
    const { id } = await api.send('Extensions.loadUnpacked', { path: directory });
    // The old worker can still be there after an update.
    const target = await until('worker', async () => (await api.send('Target.getTargets')).targetInfos
      .find(it => it.url.startsWith('chrome-extension://' + id + '/worker') && !seen.has(it.targetId)));
    seen.add(target.targetId);
    const extension = await api.attach(target.targetId);
    const worker = async expression => {
      const { result, exceptionDetails } = await extension('Runtime.evaluate',
        { expression, returnByValue: true, awaitPromise: true });
      assert(!exceptionDetails, exceptionDetails?.exception?.description);
      return result.value;
    };
    await until('start of the worker', () => worker('typeof chrome === "object" && typeof askPasskey === "function"'));
    return worker;
  }
  let worker = await load();
  async function page(expression) {
    const { result, exceptionDetails } = await tab('Runtime.evaluate',
      { expression, returnByValue: true, awaitPromise: true });
    assert(!exceptionDetails, exceptionDetails?.exception?.description);
    return result.value;
  }
  async function visit(url = site + '/') {
    await tab('Page.navigate', { url });
    await until('page', () => page('document.readyState === "complete" && location.href.startsWith(' +
      JSON.stringify(url) + ')'));
    // A website with a passkey button, which looks closely at the answer.
    await page(`{
      const bytes = text => new TextEncoder().encode(text);
      globalThis.sign = (more = {}, options = {}) => navigator.credentials.get({ ...options, publicKey: {
        challenge: bytes('0123456789abcdef'), rpId: location.hostname, ...more } }).then(it => ({
          id: it.id, real: it instanceof PublicKeyCredential && it.response instanceof AuthenticatorAssertionResponse,
          raw: new Uint8Array(it.rawId).join(), user: it.response.userHandle && new TextDecoder().decode(it.response.userHandle),
          type: JSON.parse(new TextDecoder().decode(it.response.clientDataJSON)).type,
          json: it.toJSON().id, extensions: Object.keys(it.getClientExtensionResults()).length,
        }), error => ({ error: error.name, message: error.message }));
      globalThis.create = (more = {}, options = {}) => navigator.credentials.create({ ...options, publicKey: {
        challenge: bytes('0123456789abcdef'), rp: { name: 'Site' },
        user: { id: bytes('sam'), name: 'sam@example.com', displayName: 'Sam' },
        pubKeyCredParams: [{ type: 'public-key', alg: -7 }], ...more } }).then(it => ({
          id: it.id, real: it instanceof PublicKeyCredential && it.response instanceof AuthenticatorAttestationResponse,
          type: JSON.parse(new TextDecoder().decode(it.response.clientDataJSON)).type,
          parts: [it.response.attestationObject, it.response.getAuthenticatorData(), it.response.getPublicKey()]
            .map(it => new TextDecoder().decode(it)).join(),
          algorithm: it.response.getPublicKeyAlgorithm(), transports: it.response.getTransports().join(),
          json: it.toJSON().id, resident: it.getClientExtensionResults().credProps?.rk,
        }), error => ({ error: error.name, message: error.message }));
      globalThis.act = () => sign();
      onclick = () => { globalThis.result = undefined; act().then(it => { globalThis.result = it; }); };
      true;
    }`);
  }
  async function click() {
    // Two events in quick succession count as one click.
    await delay(600);
    for (const type of ['mousePressed', 'mouseReleased']) {
      await tab('Input.dispatchMouseEvent', { type, x: 5, y: 5, button: 'left', clickCount: 1 });
    }
  }
  const fresh = () => worker('asked = []; withdrawn = false; nextPasskey.at = 0; true');
  const result = label => until(label, () => page('globalThis.result'));
  const asked = () => worker('asked');
  async function start(act = 'sign()') {
    await fresh();
    await page('act = () => ' + act + '; true');
    await click();
  }

  // From here on, Chrome only has the passkeys of this test, and none at first.
  await tab('WebAuthn.enable');
  // What the page gets to hear about this computer.
  const abilities = () => page(`Promise.all([
    PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable(), PublicKeyCredential.getClientCapabilities()])`);

  // Before AuthPass says that it does passkeys, pages stay as they are.
  await until('field button', () => worker('chrome.scripting.getRegisteredContentScripts().then(it => it.length)'));
  await visit();
  assert.match(await page('navigator.credentials.get.toString()'), /native code/);
  const [available, capabilities] = await abilities();
  assert.deepEqual([available, capabilities.userVerifyingPlatformAuthenticator], [false, false]);
  await worker(standIn);
  await worker('learnPasskeys(status)');
  await visit();
  assert.doesNotMatch(await page('navigator.credentials.get.toString()'), /native code/);
  assert.deepEqual(await abilities(), [true,
    { ...capabilities, passkeyPlatformAuthenticator: true, userVerifyingPlatformAuthenticator: true }]);
  console.log('Told the website that it can offer passkeys');

  // Chrome's own passkey for the site.
  const { authenticatorId } = await tab('WebAuthn.addVirtualAuthenticator', { options: {
    protocol: 'ctap2', transport: 'internal', hasResidentKey: true, hasUserVerification: true, isUserVerified: true,
  } });
  const { privateKey } = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign']);
  await tab('WebAuthn.addCredential', { authenticatorId, credential: {
    credentialId: Buffer.from('chrome').toString('base64'), isResidentCredential: true, rpId: 'accounts.example.com',
    privateKey: Buffer.from(await crypto.subtle.exportKey('pkcs8', privateKey)).toString('base64'),
    userHandle: Buffer.from('sam').toString('base64'), signCount: 0,
  } });
  const byChrome = it => assert.equal(it.id, text('chrome'), JSON.stringify(it));

  await start();
  await until('request', () => worker('asked.length'));
  assert.deepEqual(await asked(), [{ step: 'passkey-get', origin: site, options: { publicKey: {
    challenge: text('0123456789abcdef'), rpId: 'accounts.example.com' } } }]);
  await worker(`answer({ response: ${JSON.stringify(signed)} })`);
  assert.deepEqual(await result('AuthPass'), { id: 'AQID', real: true, raw: '1,2,3', user: 'sam',
    type: 'webauthn.get', json: 'AQID', extensions: 0 });
  console.log(product + ' took the answer of AuthPass for a real one');

  await start();
  await until('request', () => worker('asked.length'));
  // Longer than the click counts for Chrome.
  await delay(6000);
  await worker(`answer({ use: 'browser' })`);
  byChrome(await result('another passkey'));
  console.log('Chrome continued with another passkey, long after the click');

  for (const [name, act, expected] of [
    ['a suggestion in a field', `sign({}, { mediation: 'conditional' })`],
    ['a payment', `sign({ extensions: { payment: { isPayment: true } } })`],
    ['a security key', `sign({ hints: ['security-key'] })`],
    ['credentials on security keys only',
      `sign({ allowCredentials: [{ type: 'public-key', id: new TextEncoder().encode('chrome'), transports: ['usb'] }] },
        { signal: AbortSignal.timeout(500) })`, 'TimeoutError'],
    ['a short challenge', `sign({ challenge: new Uint8Array(8) })`],
    ['an option beside it', `sign({}, { password: true })`],
    ['no passkey at all', `navigator.credentials.get({}).then(String, error => ({ error: error.name }))`, 'NotSupportedError'],
    ['a mistake', `sign({ challenge: 'text' })`, 'TypeError'],
  ]) {
    await start(act);
    const got = await result(name);
    if (expected) assert.equal(got.error, expected, name + JSON.stringify(got));
    await delay(50);
    assert.deepEqual(await asked(), [], name);
  }
  // No click, and a second request after the same one.
  await fresh();
  await visit();
  byChrome(await page('sign()'));
  await start('sign().then(() => sign())');
  await until('request', () => worker('asked.length'));
  await worker(`answer({ response: ${JSON.stringify(signed)} })`);
  byChrome(await result('second request'));
  assert.equal((await asked()).length, 1);
  console.log('Left everything else to Chrome');

  await start(`create({ excludeCredentials: [{ type: 'public-key', id: new Uint8Array([1, 2, 3]) }],
    authenticatorSelection: { authenticatorAttachment: 'platform', residentKey: 'required' },
    extensions: { credProps: true } })`);
  await until('request', () => worker('asked.length'));
  assert.deepEqual(await asked(), [{ step: 'passkey-create', origin: site, options: { publicKey: {
    challenge: text('0123456789abcdef'), rp: {}, user: { id: text('sam'), name: 'sam@example.com' },
    pubKeyCredParams: [{ type: 'public-key', alg: -7 }], excludeCredentials: [{ type: 'public-key', id: 'AQID' }],
    authenticatorSelection: { authenticatorAttachment: 'platform' }, extensions: { credProps: true } } } }]);
  await worker(`answer({ response: ${JSON.stringify(created)} })`);
  assert.deepEqual(await result('new passkey'), { id: 'AQID', real: true, type: 'webauthn.create',
    parts: 'attestation,data,key', algorithm: -7, transports: 'internal,hybrid', json: 'AQID', resident: true });
  for (const [end, error] of [[`answer({ error: 'InvalidStateError' })`, 'InvalidStateError'],
    [`answer({ error: 'NotAllowedError' })`, 'NotAllowedError'], ['lose()', 'NotAllowedError']]) {
    await start('create()');
    await until('request', () => worker('asked.length'));
    await worker(end + '; true');
    assert.equal((await result(error)).error, error);
    await until('end', () => worker('!pending'));
  }
  await start('create({ pubKeyCredParams: [] })');
  await until('request with the usual algorithms', () => worker('asked.length'));
  await worker(`answer({ use: 'browser' })`);
  const own = await result('passkey of Chrome');
  assert(own.id && own.id !== 'AQID', JSON.stringify(own));
  for (const [name, act, expected] of [
    ['only RSA', `create({ pubKeyCredParams: [{ type: 'public-key', alg: -257 }] },
      { signal: AbortSignal.timeout(500) })`],
    ['a security key', `create({ authenticatorSelection: { authenticatorAttachment: 'cross-platform' } },
      { signal: AbortSignal.timeout(500) })`, 'TimeoutError'],
    ['a company', `create({ attestation: 'enterprise' })`],
    ['required storage', `create({ extensions: { largeBlob: { support: 'required' } } },
      { signal: AbortSignal.timeout(500) })`],
    ['a long user id', `create({ user: { id: new Uint8Array(65), name: 'a', displayName: 'a' } })`, 'TypeError'],
    ['no user name', `create({ user: { id: new Uint8Array(5) } })`, 'TypeError'],
  ]) {
    await start(act);
    const got = await result(name);
    if (expected) assert.equal(got.error, expected, name + JSON.stringify(got));
    await delay(50);
    assert.deepEqual(await asked(), [], name);
  }
  console.log('Created passkeys with AuthPass and with Chrome');

  for (const [name, end] of [['refused', `answer({ error: 'NotAllowedError' })`], ['silent', 'lose()'],
    ['malformed', `answer({ response: '{}' })`]]) {
    await start();
    await until('request', () => worker('asked.length'));
    await worker(end + '; true');
    assert.equal((await result(name)).error, 'NotAllowedError', name);
    await until('end', () => worker('!pending'));
  }
  await start('(globalThis.stop = new AbortController(), sign({}, { signal: stop.signal }))');
  await until('request', () => worker('asked.length'));
  await page('stop.abort(); true');
  assert.equal((await result('abort')).error, 'AbortError');
  await until('withdrawal', () => worker('withdrawn && !pending'));
  // A change of the address stays in the document, a reload doesn't.
  await start();
  await until('request', () => worker('asked.length'));
  await page('history.pushState(null, "", "/signing-in"); true');
  await delay(200);
  await worker(`answer({ response: ${JSON.stringify(signed)} })`);
  assert.equal((await result('new address')).id, 'AQID');
  await start();
  await until('request', () => worker('asked.length'));
  await visit(site + '/?again');
  await until('withdrawal', () => worker('withdrawn && !pending'));
  console.log('Ended refused, silent and abandoned requests without asking Chrome');

  // An embedded page that may use passkeys. Another site around it gives it a
  // process of its own, and with that a target.
  await visit('https://www.example.org' + embedding({ src: site + '/', allow: 'publickey-credentials-get *' }));
  const inner = await until('embedded page', async () => (await api.send('Target.getTargets')).targetInfos
    .find(it => it.type === 'iframe' && it.url.startsWith(site)));
  const frame = await api.attach(inner.targetId);
  const { result: embedded } = await frame('Runtime.evaluate',
    { expression: 'navigator.credentials.get.toString()', returnByValue: true });
  assert.match(embedded.value, /native code/);

  await visit();
  await start();
  await until('request', () => worker('asked.length'));
  await worker(`answer({ use: 'browser', always: true })`);
  byChrome(await result('always Chrome'));
  await until('settings', () => worker('passkeySettings().then(it => it.chrome.length)'));
  await start();
  byChrome(await result('open page'));
  assert.deepEqual(await asked(), []);
  await visit();
  assert.match(await page('navigator.credentials.get.toString()'), /native code/);
  assert.match(await page('PublicKeyCredential.getClientCapabilities.toString()'), /native code/);
  await worker(`useChrome('accounts.example.com', false)`);
  await visit();
  assert.doesNotMatch(await page('navigator.credentials.get.toString()'), /native code/);
  console.log('Stayed out of embedded pages and of websites where the user prefers Chrome');

  // The next version of the extension, while the page stays open.
  worker = await load();
  await page('act = () => sign(); true');
  await click();
  byChrome(await result('page from before the update'));
  await worker(standIn);
  await worker('learnPasskeys(status)');
  await visit();
  await start();
  await until('request after the update', () => worker('asked.length'));
  await worker(`answer({ response: ${JSON.stringify(signed)} })`);
  assert.equal((await result('new version')).id, 'AQID');
  console.log('Open pages went back to Chrome after an update');
}
