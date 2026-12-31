function firefoxAutocomplete(field) {
  const marker = field.getAttribute('autocomplete')?.trim().toLowerCase();
  // Some Firefox builds expose an empty property even for a single
  // recognized token. Accept only the explicit, unambiguous markers.
  return ['username', 'new-password', 'current-password', 'one-time-code'].includes(marker)
    ? marker : field.autocomplete;
}

// Isolated world, loaded only into the clicked top document. A pagehide
// ends the binding permanently, even when Firefox later restores the page.
function firefoxLogin(url, token) {
  function visible() {
    return window === top && location.href === url && window.origin === location.origin &&
      document.readyState === 'complete' && document.visibilityState === 'visible' &&
      !document.prerendering;
  }
  if (!visible()) return false;
  const login = inspectLogin();
  if (!login) return false;
  const { username, password, confirmation, code, maxLength, step } = login;
  // A split save has a receipt only. Never replace typed fields in Firefox.
  const saving = step === 'save-password' || step === 'remember-username';
  if (step === 'save-login' || (code && (login.others?.length ||
      !firefoxAutocomplete(code).toLowerCase().split(/\s+/).includes('one-time-code')))) return false;
  const fields = loginFields(login);
  if (!saving && fields.some(field => field.value)) return false;
  const stillBound = watchLogin(login);
  const page = browser.runtime.connect({ name: token });
  let active = true;
  const observer = new MutationObserver(records => {
    if (!stillBound(records)) cancel();
  });
  function edited(event) {
    if (event.target === login.known || fields.includes(event.target)) cancel();
  }
  function cancel(disconnected = false) {
    if (!active) return;
    active = false;
    observer.disconnect();
    removeEventListener('visibilitychange', cancel, true);
    removeEventListener('pagehide', cancel, true);
    removeEventListener('input', edited, true);
    if (disconnected !== true) page.disconnect();
  }
  observer.observe(document, { subtree: true, childList: true, attributes: true });
  addEventListener('visibilitychange', cancel, true);
  addEventListener('pagehide', cancel, true);
  addEventListener('input', edited, true);
  page.onDisconnect.addListener(() => cancel(true));
  page.onMessage.addListener(answer => {
    if (!active) return;
    try {
      if (!visible() || !stillBound(observer.takeRecords())) return;
      if (saving) {
        if (step === 'remember-username' && answer.remembered === true) {
          watchUsername(username, browser.runtime);
        } else if (step !== 'save-password' || answer.saved !== true) return;
        page.postMessage(true);
        cancel(true);
        return;
      }
      if (Boolean(username) !== (typeof answer.username === 'string') ||
          Boolean(password) !== (typeof answer.password === 'string') ||
          Boolean(code) !== (typeof answer.code === 'string') ||
          (code?.maxLength >= 0 && answer.code.length > code.maxLength) ||
          (maxLength !== undefined && answer.password.length > maxLength)) return;
      removeEventListener('input', edited, true);
      const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      if (username) set.call(username, answer.username);
      if (password) set.call(password, answer.password);
      if (confirmation) set.call(confirmation, answer.password);
      if (code) set.call(code, answer.code);
      for (const field of fields) {
        field.dispatchEvent(new Event('input', { bubbles: true }));
        field.dispatchEvent(new Event('change', { bubbles: true }));
      }
      if (step === 'username') {
        if (username.value !== answer.username) return;
        watchUsername(username, browser.runtime);
      }
      page.postMessage(true);
      // Let the background close the port after reading the receipt.
      cancel(true);
    } finally {
      cancel();
    }
  });
  page.postMessage({ step: login.solo ? 'next-password' : step,
    options: saving ? (username ?? password).value : step === 'new-login' ? newLoginOptions(login) : undefined });
  return true;
}
