// Shared by the extension setup page and worker. Nothing in this file runs in
// a content script. IndexedDB can store non-exportable CryptoKeys directly.
const bytes = text => new TextEncoder().encode(text);
const encode = data => btoa(String.fromCharCode(...new Uint8Array(data)));
const decode = text => Uint8Array.from(atob(text), c => c.charCodeAt(0));

async function profileStore(value) {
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
      const request = value ? store.put(value, 'human') : store.get('human');
      tx.oncomplete = () => resolve(request.result);
      tx.onabort = () => reject(new Error('Profile unavailable'));
    });
  } finally {
    db.close();
  }
}

async function signedRequest(profile, step, origin = DEMO_ORIGIN, nonce = crypto.randomUUID()) {
  const body = JSON.stringify({
    run: DEMO_RUN, app: profile.app, origin, step, nonce,
  });
  const signature = await crypto.subtle.sign('Ed25519', profile.signing, bytes(body));
  return { body, signature: encode(signature) };
}

async function openReply(profile, request, reply) {
  if (typeof reply?.sealed !== 'string' || Object.keys(reply).length !== 1) throw Error();
  const combined = decode(reply.sealed);
  const plain = await crypto.subtle.decrypt({
    name: 'AES-GCM', iv: combined.slice(0, 12), additionalData: bytes(request.body),
  }, profile.replies, combined.slice(12));
  return JSON.parse(new TextDecoder().decode(plain));
}
