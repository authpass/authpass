// Shared by the extension setup page and worker. Nothing in this file runs in
// a content script. IndexedDB can store non-exportable CryptoKeys directly.
const bytes = text => new TextEncoder().encode(text);
const encode = data => btoa(String.fromCharCode(...new Uint8Array(data)));
const decode = text => Uint8Array.from(atob(text), c => c.charCodeAt(0));

async function profileStore(value, key = 'human') {
  const db = await new Promise((resolve, reject) => {
    const request = indexedDB.open('authpass-demo', 1);
    request.onupgradeneeded = () => request.result.createObjectStore('profiles');
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(new Error('Profile unavailable'));
  });
  try {
    return await new Promise((resolve, reject) => {
      const tx = db.transaction('profiles', value ? 'readwrite' : 'readonly');
      const store = tx.objectStore('profiles');
      // One human pairing per demo extension and Chrome profile. The run ID
      // changes on every launch and belongs only in the signed requests.
      const request = value ? store.put(value, key) : store.get(key);
      tx.oncomplete = () => resolve(request.result);
      tx.onabort = () => reject(new Error('Profile unavailable'));
    });
  } finally {
    db.close();
  }
}

// Whether AuthPass can sign in with passkeys on this computer, as far as we
// know, and the hosts where the user prefers Chrome. Only the worker writes it.
let changing = Promise.resolve();
async function passkeySettings(change) {
  const read = async () => ({ available: false, chrome: [], ...await profileStore(undefined, 'passkeys') });
  if (!change) return read();
  // One after the other, so that none gets lost.
  changing = changing.catch(() => {}).then(async () => {
    const current = await read();
    await profileStore({ ...current, ...change(current) }, 'passkeys');
  });
  return changing;
}

class IncompatibleBridge extends Error {}

// A probe retrieves only a public, per-process nonce. It grants no access.
// Never cache it or replay a request after a disconnect.
async function discoverRun() {
  const reply = await chrome.runtime.sendNativeMessage('app.authpass.demo', { discover: true });
  // The original v1 host returns just the run ID. Never negotiate a
  // different protocol or relax approval based on an unsigned probe.
  if (reply && Object.hasOwn(reply, 'protocol') && reply.protocol !== 1) {
    throw new IncompatibleBridge();
  }
  if (typeof reply?.run !== 'string' || Object.keys(reply).some(k => !['run', 'protocol'].includes(k)) ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(reply.run)) {
    throw Error('AuthPass unavailable');
  }
  return reply.run;
}

// Starts AuthPass. Only call this right after a click, never because a page
// loads. The helpers of older versions can't do it, and leave it closed.
async function startApp() {
  const { started } = await chrome.runtime.sendNativeMessage('app.authpass.demo', { start: true });
  if (started !== true) throw Error('AuthPass unavailable');
}

// Waits until the AuthPass that just started answers, as long as wanted() says
// so. It can also run without answering, so don't wait forever, also not for a
// single reply.
async function startedRun(wanted) {
  for (const end = Date.now() + 30000; Date.now() < end;) {
    await new Promise(resolve => setTimeout(resolve, 500));
    if (!wanted()) break;
    let timer;
    try {
      return await Promise.race([discoverRun(), new Promise((_, reject) => {
        timer = setTimeout(() => reject(Error('AuthPass unavailable')), end - Date.now());
      })]);
    } catch (error) {
      if (error instanceof IncompatibleBridge) throw error;
    } finally {
      clearTimeout(timer);
    }
  }
  throw Error('AuthPass unavailable');
}

// AuthPass has to fix its key before it sees ours. Without that, a program in
// between could pick keys that make both sides show the same code. Never fall
// back to pairing without the commitment, whoever claims to need it.
async function pairingOffer() {
  const run = await discoverRun();
  let reply;
  try {
    reply = await chrome.runtime.sendNativeMessage('app.authpass.demo', { discover: true, pairing: 2 });
  } catch {
    // It just answered. An AuthPass from before the commitment stays silent.
    throw new IncompatibleBridge();
  }
  // Without a commitment, AuthPass isn't waiting for Chrome.
  if (reply?.run !== run || typeof reply.commitment !== 'string') throw Error();
  return { run, commitment: reply.commitment };
}

async function checkCommitment({ run, commitment }, app) {
  const promise = await crypto.subtle.digest('SHA-256', bytes(['AuthPass pairing 2', run, app].join('\n')));
  if (typeof app !== 'string' || encode(promise) !== commitment) throw Error();
}

// Chrome updates copies from the store by itself, but not one that somebody
// installed by hand. Give AuthPass its version, so it can say when to update.
const manualVersion = Promise.resolve(chrome.management?.getSelf()).then(
  self => self?.installType === 'development' ? chrome.runtime.getManifest().version : undefined,
  () => undefined);

// Old apps reject extra fields. Only a verified status for this run can
// enable the version on a store install. Never cache it across app restarts.
let versionSupport;

// The origins above an embedded page go along only if there are any. AuthPass
// 1.10.0 and earlier refuse such a request.
async function signedRequest(profile, step, origin = DEMO_ORIGIN, nonce = crypto.randomUUID(), run, above, options) {
  run ??= await discoverRun();
  const manual = await manualVersion;
  const action = !['pair', 'stored', 'status'].includes(step);
  const version = !manual && action && versionSupport?.run === run && versionSupport.enabled
    ? chrome.runtime.getManifest().version : undefined;
  const fields = { run, app: profile.app, origin, step, nonce, manual, version, above, options };
  let body = JSON.stringify(fields);
  // Keep the entire 16 KiB helper frame available to valid requests. The
  // signature takes 88 base64 characters including padding.
  if (version && bytes(JSON.stringify({ body, signature: 'x'.repeat(88) })).length > 16 * 1024) {
    delete fields.version;
    body = JSON.stringify(fields);
  }
  const signature = await crypto.subtle.sign('Ed25519', profile.signing, bytes(body));
  return { body, signature: encode(signature) };
}

// Rejects unless AuthPass still recognizes this pairing.
async function pairingStatus(profile, run, forSave = false) {
  run ??= await discoverRun();
  const request = await signedRequest(profile, 'status', DEMO_ORIGIN, crypto.randomUUID(), run);
  const reply = await chrome.runtime.sendNativeMessage('app.authpass.demo', request);
  const status = await openReply(profile, request, reply);
  if (status.paired !== true || typeof status.locked !== 'boolean') throw Error();
  versionSupport = { run, enabled: status.extensionVersion === true };
  if (!forSave) delete status.saveKey;
  return status;
}

// The signed envelope is visible to the native relay. Use a single-use key
// delivered inside the paired app's sealed status. Existing pairs have a
// decrypt-only reply key, so saving never needs to export or replace it.
async function sealLogin(saveKey, origin, options) {
  const raw = decode(saveKey);
  if (raw.length !== 32) throw Error();
  const key = await crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['encrypt']);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ciphertext = await crypto.subtle.encrypt({
    name: 'AES-GCM', iv, additionalData: bytes(origin),
  }, key, bytes(options));
  return encode(new Uint8Array([...iv, ...new Uint8Array(ciphertext)]));
}

async function openReply(profile, request, reply) {
  if (typeof reply?.sealed !== 'string' || Object.keys(reply).length !== 1) throw Error();
  const combined = decode(reply.sealed);
  const plain = await crypto.subtle.decrypt({
    name: 'AES-GCM', iv: combined.slice(0, 12), additionalData: bytes(request.body),
  }, profile.replies, combined.slice(12));
  return JSON.parse(new TextDecoder().decode(plain));
}
