// Runs in the page's own world, so the page can see, change and imitate all of
// this. It only translates and passes messages on, and says that there can be
// passkeys. passkeys.js, the worker and AuthPass decide, and never believe
// anything that comes from here.
(() => {
  const own = navigator.credentials;
  if (typeof own?.get !== 'function' || typeof PublicKeyCredential !== 'function') return;
  const nativeGet = own.get;
  const nativeCreate = own.create;

  function encode(source) {
    if (!ArrayBuffer.isView(source) && !(source instanceof ArrayBuffer)) throw TypeError();
    const data = ArrayBuffer.isView(source)
      ? new Uint8Array(source.buffer, source.byteOffset, source.byteLength) : new Uint8Array(source);
    if (data.length > 4096) throw RangeError();
    return btoa(String.fromCharCode(...data)).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
  }
  const decode = text => Uint8Array.from(
    atob(text.replaceAll('-', '+').replaceAll('_', '/')), c => c.charCodeAt(0)).buffer;

  const list = items => items && Array.from(items,
    ({ type, id, transports }) => ({ type, id: encode(id), transports }));
  // Only which ones there are, and what the website insists on.
  const extensions = values => values && Object.fromEntries(Object.entries(values).map(
    ([name, value]) => [name, typeof value === 'boolean' ? value : value?.support === 'required' ? 'required' : true]));

  function describeGet(publicKey) {
    return {
      challenge: encode(publicKey.challenge),
      rpId: publicKey.rpId,
      allowCredentials: list(publicKey.allowCredentials),
      hints: publicKey.hints && Array.from(publicKey.hints),
      extensions: extensions(publicKey.extensions),
    };
  }

  function describeCreate({ rp, user, authenticatorSelection: selection, ...publicKey }) {
    // Chrome refuses a request without these.
    for (const text of [rp.name, user.name, user.displayName]) {
      if (typeof text !== 'string') throw TypeError();
    }
    return {
      challenge: encode(publicKey.challenge),
      rp: { id: rp.id },
      user: { id: encode(user.id), name: user.name },
      pubKeyCredParams: Array.from(publicKey.pubKeyCredParams, ({ type, alg }) => ({ type, alg })),
      excludeCredentials: list(publicKey.excludeCredentials),
      authenticatorSelection: selection && { authenticatorAttachment: selection.authenticatorAttachment },
      attestation: publicKey.attestation,
      hints: publicKey.hints && Array.from(publicKey.hints),
      extensions: extensions(publicKey.extensions),
    };
  }

  // Undefined if this isn't only about a passkey. Chrome also reports mistakes
  // in the options better than we could.
  function describe(options, details) {
    if (!options?.publicKey) return;
    const { publicKey, mediation } = options;
    const known = ['publicKey', 'mediation', 'signal'];
    for (const key in options) {
      if (!known.includes(key) && options[key] !== undefined) return;
    }
    return JSON.stringify({ mediation, publicKey: details(publicKey) });
  }

  // Looks like the answer of Chrome, which nobody can create directly.
  function imitate(type, values) {
    return Object.create(type.prototype, Object.fromEntries(Object.entries(values).map(
      ([name, value]) => [name, { value, enumerable: true, configurable: true }])));
  }
  function credential(text) {
    const json = JSON.parse(text);
    const { clientDataJSON, authenticatorData, signature, userHandle, attestationObject } = json.response;
    // Every call returns a new copy, as in Chrome.
    const response = attestationObject ? imitate(AuthenticatorAttestationResponse, {
      clientDataJSON: decode(clientDataJSON),
      attestationObject: decode(attestationObject),
      getAuthenticatorData: () => decode(authenticatorData),
      getPublicKey: () => decode(json.response.publicKey),
      getPublicKeyAlgorithm: () => json.response.publicKeyAlgorithm,
      getTransports: () => [...json.response.transports],
    }) : imitate(AuthenticatorAssertionResponse, {
      clientDataJSON: decode(clientDataJSON),
      authenticatorData: decode(authenticatorData),
      signature: decode(signature),
      userHandle: userHandle ? decode(userHandle) : null,
    });
    return imitate(PublicKeyCredential, {
      id: json.id,
      rawId: decode(json.rawId),
      type: json.type,
      authenticatorAttachment: json.authenticatorAttachment,
      response,
      getClientExtensionResults: () => JSON.parse(text).clientExtensionResults ?? {},
      toJSON: () => JSON.parse(text),
    });
  }

  // Events stay within this document. A window message could come from an
  // embedded page of somebody else.
  const send = message =>
    document.dispatchEvent(new CustomEvent('authpass-passkey', { detail: JSON.stringify(message) }));
  const waiting = new Map();
  document.addEventListener('authpass-passkey-answer', event => {
    const { id, ...answer } = JSON.parse(event.detail);
    waiting.get(id)?.(answer);
  });

  function ask(step, options, signal, native) {
    const id = crypto.randomUUID();
    let taken = false;
    const answer = new Promise((resolve, reject) => {
      function abort() {
        waiting.delete(id);
        send({ id, abort: true });
        reject(signal.reason);
      }
      waiting.set(id, answer => {
        if (answer.taken) {
          taken = true;
          return;
        }
        // The first answer counts.
        waiting.delete(id);
        signal?.removeEventListener('abort', abort);
        if (answer.browser) {
          resolve(native());
        } else {
          try {
            resolve(credential(answer.response));
          } catch {
            reject(answer.registered
              ? new DOMException('The authenticator was previously registered.', 'InvalidStateError')
              : new DOMException('The operation either timed out or was not allowed.', 'NotAllowedError'));
          }
        }
      });
      send({ id, step, options });
      if (taken) signal?.addEventListener('abort', abort, { once: true });
      else waiting.delete(id);
    });
    // Nobody took it, for example after an update of the extension. This runs
    // before the page gets anything back, as if we weren't here.
    return taken ? answer : native();
  }

  function answer(self, args, chrome, step, details) {
    const native = () => Reflect.apply(chrome, self, args);
    const [options] = args;
    let text;
    try {
      if (self === own && !options?.signal?.aborted) text = describe(options, details);
    } catch {
      // Chrome reports what is wrong.
    }
    return text ? ask(step, text, options.signal, native) : native();
  }
  const { get, create } = {
    get() {
      return answer(this, arguments, nativeGet, 'get', describeGet);
    },
    create() {
      return answer(this, arguments, nativeCreate, 'create', describeCreate);
    },
  };
  try {
    // Another extension can have locked them. That one answers then.
    own.get = get;
    if (typeof nativeCreate === 'function') own.create = create;
  } catch {}
  if (own.get !== get) return;

  // Many websites ask first whether this computer can use passkeys, and don't
  // offer them otherwise. Without Windows Hello, and on Linux, Chrome says no.
  const {
    isUserVerifyingPlatformAuthenticatorAvailable: nativeAvailable,
    getClientCapabilities: nativeCapabilities,
  } = PublicKeyCredential;
  const { isUserVerifyingPlatformAuthenticatorAvailable, getClientCapabilities } = {
    async isUserVerifyingPlatformAuthenticatorAvailable() {
      await Reflect.apply(nativeAvailable, this, arguments);
      return true;
    },
    async getClientCapabilities() {
      return {
        ...await Reflect.apply(nativeCapabilities, this, arguments),
        passkeyPlatformAuthenticator: true,
        userVerifyingPlatformAuthenticator: true,
      };
    },
  };
  try {
    Object.assign(PublicKeyCredential, { isUserVerifyingPlatformAuthenticatorAvailable, getClientCapabilities });
  } catch {}
})();
