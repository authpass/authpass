// Checks what webauthn.js passes on, out of reach of the page. Everything in a
// message counts as said by the page. The worker checks the address, whether
// the user allowed the site, and asks AuthPass.
{
  // One click opens at most one window. Clicking a button or pressing a key can
  // cause two of these events.
  let clicked = -Infinity;
  let used = -Infinity;
  for (const type of ['pointerdown', 'keydown', 'click']) {
    addEventListener(type, event => {
      if (!event.isTrusted || (type === 'click' && event.pointerType)) return;
      if (event.timeStamp - clicked > 500) clicked = event.timeStamp;
    }, true);
  }

  // Anything else goes to Chrome. AuthPass checks what matters again.
  function supported(step, { mediation, publicKey }) {
    if (![undefined, 'optional', 'required'].includes(mediation)) return false;
    const { challenge, allowCredentials = [], hints = [], extensions = {} } = publicKey;
    // 16 to 1024 bytes.
    if (challenge.length < 22 || challenge.length > 1366) return false;
    if (hints[0] === 'security-key' || hints[0] === 'hybrid') return false;
    if ('payment' in extensions) return false;
    if (step === 'create') {
      const { attestation, authenticatorSelection, pubKeyCredParams, user } = publicKey;
      // 1 to 64 bytes.
      return user.id.length > 1 && user.id.length <= 86 && attestation !== 'enterprise' && extensions.largeBlob !== 'required' &&
        extensions.enforceCredentialProtectionPolicy !== true &&
        [undefined, 'platform'].includes(authenticatorSelection?.authenticatorAttachment) &&
        // Nothing in the list stands for the usual algorithms. -7 is ES256.
        (!pubKeyCredParams.length || pubKeyCredParams.some(it => it.type === 'public-key' && it.alg === -7));
    }
    // A website that knows only of security keys can't mean AuthPass.
    return !allowCredentials.length || allowCredentials.some(({ transports }) =>
      !transports?.length || transports.some(it => it === 'internal' || it === 'hybrid'));
  }

  function usable(step, options) {
    return ['get', 'create'].includes(step) && window === top && isSecureContext && options.length <= 12 * 1024 &&
      navigator.userActivation.isActive && clicked > used && document.hasFocus() &&
      // Without this check, a page could do more than its site allows.
      document.featurePolicy?.allowsFeature('publickey-credentials-' + step) === true &&
      supported(step, JSON.parse(options));
  }

  // Chrome only continues in a page that has the focus, which AuthPass gives
  // back just after its answer.
  async function focused() {
    for (let i = 0; i < 50 && !document.hasFocus(); i++) {
      await new Promise(resolve => setTimeout(resolve, 100));
    }
  }

  const open = new Map();
  document.addEventListener('authpass-passkey', event => {
    let id;
    const answer = message => document.dispatchEvent(
      new CustomEvent('authpass-passkey-answer', { detail: JSON.stringify({ id, ...message }) }));
    try {
      const message = JSON.parse(event.detail);
      ({ id } = message);
      if (message.abort) {
        open.get(id)?.();
        return;
      }
      if (open.size || !usable(message.step, message.options)) return;
      // Fails if the extension was updated or removed since the page opened.
      const port = chrome.runtime.connect({ name: 'passkey:' + message.step });
      used = clicked;
      // From now on, only an explicit answer may lead to Chrome. Silence can
      // mean anything.
      const end = message => {
        if (!open.delete(id)) return;
        answer(message);
      };
      let answered = false;
      open.set(id, () => {
        open.delete(id);
        port.disconnect();
      });
      port.onDisconnect.addListener(() => {
        if (!answered) end({});
      });
      port.onMessage.addListener(async message => {
        if (answered) return;
        answered = true;
        port.postMessage('done');
        if (message.browser) await focused();
        end(message);
      });
      port.postMessage(message.options);
      answer({ taken: true });
    } catch {
      // Not taken, so Chrome continues.
      open.delete(id);
    }
  });
}
