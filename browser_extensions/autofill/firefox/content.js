function firefoxAutocomplete(field) {
  const marker = field.getAttribute('autocomplete')?.trim().toLowerCase();
  // Some Firefox builds expose an empty property even for a single
  // recognized token. Accept only the explicit, unambiguous markers.
  return ['username', 'new-password', 'current-password', 'one-time-code'].includes(marker)
    ? marker : field.autocomplete;
}

// Only a toolbar click or a trusted click on the opt-in field button
// can bind the top document. Keep Firefox's additional visibility checks.
function firefoxLogin(url, token, onEnd = () => {}, login = inspectLogin()) {
  function visible() {
    return window === top && location.href === url && window.origin === location.origin &&
      document.readyState === 'complete' && document.visibilityState === 'visible' &&
      !document.prerendering;
  }
  if (!visible() || !login) return false;
  const saving = ['remember-username', 'save-password', 'save-login'].includes(login.step);
  if (!saving && loginFields(login).some(field => field.value)) return false;
  bindLogin(login, token === 'field', onEnd, { runtime: browser.runtime, token, visible });
  return true;
}

function firefoxField(login, _, done) {
  if (!firefoxLogin(login.url, 'field', done, login)) done();
}
