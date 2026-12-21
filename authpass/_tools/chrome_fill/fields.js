// Inspection runs locally in the isolated world. No connection or lookup
// until a toolbar action or a click on the generic field button.
function inspectLogin() {
  if (window !== top || window.origin !== DEMO_ORIGIN ||
      document.hidden || document.prerendering) return false;
  const url = location.href;
  const usable = field => field.isConnected && !field.matches(':disabled, [readonly]') &&
    !field.closest('[inert]') && field.offsetWidth && field.offsetHeight &&
    field.checkVisibility({ opacityProperty: true, visibilityProperty: true });

  const inputs = [...document.querySelectorAll('input')].filter(usable);
  const token = (field, name) => field.autocomplete.toLowerCase().split(/\s+/).includes(name);
  if (inputs.some(f => token(f, 'new-password') || token(f, 'one-time-code'))) return false;
  const passwords = inputs.filter(f => f.type === 'password');
  const users = inputs.filter(f => ['email', 'text', 'tel'].includes(f.type) &&
    (token(f, 'username') || token(f, 'email')));
  if (passwords.length > 1 || users.length > 1 || !(passwords.length || users.length)) return false;
  const [password] = passwords;
  const [username] = users;
  if (username?.value || password?.value) return false;
  if (username && password && username.form !== password.form) return false;
  const form = (password ?? username).form;
  const step = password ? username ? 'both' : 'password' : 'username';

  // Stay narrower than P23 until there is UI for risky destinations.
  const attr = (node, key) => Element.prototype.getAttribute.call(node, key);
  function routes() {
    if (!form) return [];
    const buttons = [...document.querySelectorAll('button,input')].filter(button =>
      button.form === form && ['submit', 'image'].includes(button.type));
    return [null, ...buttons].map(button => {
      const effective = name => (button && attr(button, 'form' + name)) ?? attr(form, name);
      const method = effective('method')?.toLowerCase();
      const action = URL.parse(effective('action') || document.URL, document.baseURI);
      if ((method !== undefined && method !== 'post') ||
          action?.protocol !== 'https:' || action.origin !== window.origin) throw Error();
      return { button, method, url: action.href };
    });
  }

  let original;
  try {
    original = routes();
  } catch {
    return false;
  }
  return { username, password, form, step, url, routes, original, usable };
}

function bindLogin(login, fromField, onEnd) {
  const { username, password, form, step, url, routes, original, usable } = login;
  const port = chrome.runtime.connect({ name: fromField ? 'field:' + step : step });
  let active = true;
  const observer = new MutationObserver(cancel);
  function cancel() {
    if (!active) return;
    active = false;
    observer.disconnect();
    removeEventListener('pagehide', cancel, true);
    removeEventListener('visibilitychange', cancel, true);
    removeEventListener('input', cancel, true);
    port.disconnect();
    onEnd();
  }
  port.onDisconnect.addListener(cancel);
  // A deliberately conservative rule for the static fixture. Even a temporary
  // detach, route edit or replacement that gets undone invalidates the prompt.
  observer.observe(document, { subtree: true, childList: true, attributes: true });
  for (const event of ['pagehide', 'visibilitychange', 'input']) {
    addEventListener(event, cancel, true);
  }
  port.onMessage.addListener(answer => {
    if (!active) return;
    try {
      const current = routes();
      const fields = [username, password].filter(Boolean);
      if (document.hidden || location.href !== url || observer.takeRecords().length ||
          fields.some(f => !usable(f) || f.form !== form || f.value !== '') ||
          current.length !== original.length || current.some(({ button, method, url }, i) =>
            button !== original[i].button || method !== original[i].method || url !== original[i].url) ||
          Boolean(username) !== (typeof answer.username === 'string') ||
          Boolean(password) !== (typeof answer.password === 'string')) return;
      // Set both before dispatching any page code. Never submit.
      removeEventListener('input', cancel, true);
      const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      if (username) set.call(username, answer.username);
      if (password) set.call(password, answer.password);
      for (const field of fields) {
        field.dispatchEvent(new Event('input', { bubbles: true }));
        field.dispatchEvent(new Event('change', { bubbles: true }));
      }
      port.postMessage(true);
    } finally {
      cancel();
    }
  });
}
