// Inspection runs locally in the isolated world. No connection or lookup
// until a toolbar action, shortcut or click on the generic field button.
function usernameHint(field) {
  // Only infer a missing marker. Don't reinterpret an address, code or
  // other explicitly classified input as a username.
  const purpose = field.getAttribute('autocomplete')?.trim().toLowerCase();
  if (purpose && purpose !== 'on' && purpose !== 'off') return false;
  if (field.type === 'email') return true;
  // A step before can leave an email address in a hidden field. Other hidden
  // values are often only numbers of the website.
  return (field.type === 'text' || (field.type === 'hidden' && field.value.includes('@'))) &&
    namedLikeUsername(field);
}

function namedLikeUsername(field) {
  const login = /^(?:user(?:name|id|login|email)?|login(?:name|id|email)?|email(?:address)?)$/i;
  return [field.name, field.id].some(value => login.test(value.replace(/[-_.\[\]]/g, '')));
}

// Some sites name the field after what they call it, such as a bank with its own
// customer numbers. If a form has nothing but one field and then a password to
// fill in, that field is the user name, unless something says otherwise.
function besidePassword(field, password, visible) {
  const purpose = field.getAttribute('autocomplete')?.trim().toLowerCase();
  if (purpose && purpose !== 'on' && purpose !== 'off') return false;
  const others = [...password.form.elements].filter(it => it !== field && it !== password &&
    it.matches('input, textarea, select') && visible(it) &&
    !['checkbox', 'radio', 'submit', 'button', 'image', 'reset'].includes(it.type));
  if (others.length || field.closest('search, [role=search], [role=searchbox]') ||
      field.inputMode === 'search') return false;
  // Some pages put a trap for programs far outside of what people see.
  const { right, bottom } = field.getBoundingClientRect();
  if (right + scrollX <= 0 || bottom + scrollY <= 0) return false;
  // One-time codes and PINs are short.
  if (field.maxLength >= 0 && field.maxLength < (field.inputMode === 'numeric' ? 7 : 6)) return false;
  const names = (field.name + ' ' + field.id).replace(/([a-z])([A-Z])/g, '$1 $2').toLowerCase();
  const long = new RegExp('captcha|2fa|mfa|token|code|factor|verif|challenge|confirm|answer|secret|' +
    'search|keyword|query|title|subject|website|coupon|voucher|card|cvv|cvc|' +
    'company|tenant|domain|workspace|realm');
  const short = /^(?:q|s|otp|tan|sms|pin|term|find|cc|url|org)$/;
  return !long.test(names) && !names.split(/[^a-z]+/).some(name => short.test(name)) &&
    Boolean(field.compareDocumentPosition(password) & Node.DOCUMENT_POSITION_FOLLOWING);
}

// An embedded page has to belong to the same site as every page above it. This
// only skips what can't qualify. AuthPass decides, as it knows all shared
// hosts and country domains, where this knows just the common ones.
function maybeSameSite(one, other) {
  const end = host => host.split('.').slice(
    /(?:^|\.)(?:ac|co|com|edu|gov|ne|net|or|org)\.[a-z]{2}$/.test(host) ? -3 : -2).join('.');
  return end(one) === end(other);
}

function embeddable() {
  return [...location.ancestorOrigins].every(origin => {
    const above = URL.parse(origin);
    return above?.protocol === 'https:' && maybeSameSite(above.hostname, location.hostname);
  });
}

// Hosts that this page embeds only where AuthPass fills nothing: in frames that
// are hidden, tiny or sandboxed without an origin. Many sites check a session
// that way. This is only a hint from the page, so that nobody is asked for
// access in vain. It never decides what is filled.
function unusableHosts() {
  const usable = new Map();
  for (const frame of document.querySelectorAll('iframe')) {
    const host = URL.parse(frame.src)?.hostname;
    usable.set(host, usable.get(host) || (frame.clientWidth >= 120 && frame.clientHeight >= 28 &&
      frame.checkVisibility({ opacityProperty: true, visibilityProperty: true }) &&
      (!frame.hasAttribute('sandbox') || frame.sandbox.contains('allow-same-origin'))));
  }
  return [...usable].filter(([host, it]) => host && !it).map(([host]) => host);
}

// AutoFill rule: password-fields (docs/autofill/rules.md). Keep the same
// distinctions as PopupPlan.kt, including clues split across name and label.
function clues(field) {
  const words = [field.id, field.name, field.placeholder, field.getAttribute('aria-label'),
    ...Array.from(field.labels ?? [], label => label.textContent),
    ...Array.from(field.ariaLabelledByElements ?? [], label => label.textContent)]
    .join(' ').replace(/([a-z])([A-Z])/g, '$1 $2');
  const text = words.toLowerCase();
  const flat = text.replace(/[^a-z0-9]/g, '');
  const passcode = flat.includes('passcode');
  // "ccv" and "cc" need a start of a word, because "acc_verification_code" is for a code.
  // Splitting CVCVerificationCode helps, but splitting CVVsecurityCode hides CVV.
  // Check each spelling separately so a trailing "cc" cannot match the start of the other copy.
  const split = words.replace(/([A-Z])([A-Z][a-z])/g, '$1 $2').toLowerCase();
  const card = [text, split].some(it =>
    /cvv|(?:^|[^a-z])(?:cvc|csc|ccv|cvn)\d*(?:[^a-z]|$)/.test(it) ||
    /(?:^|[^a-z])(?:cc|cvc|csc|ccv|cvn)[^a-z]*(?:security|verification)/.test(it)) ||
    /cardnumber|creditcard|cardverification|cardsecurity/.test(flat) ||
    /(?:^|\s)cc-/.test(field.autocomplete);
  const otp = /(?:^|[^a-z])(?:otp|totp|mfa|2fa|tan)(?:[^a-z]|$)/.test(text) ||
    /onetime|(?:verification|confirmation|authenticator|authentication|auth|login|security|sms|email|twofactor)code/.test(flat);
  const unsafe = card || otp || /(?:^|[^a-z])code(?:[^a-z]|$)/.test(text) ||
    (passcode && /sms|mail|security|verif|confirmation|onetime/.test(flat));
  return { unsafe, passcode, card, otp };
}

function inspectLogin(requested = false) {
  // Chrome also hides a page while another window covers it, as AuthPass
  // does during a request. Only starting one needs a visible page.
  if (!embeddable() || location.protocol !== 'https:' || window.origin !== location.origin ||
      (document.hidden && !requested) || document.prerendering) return false;
  // Nobody can see a form in a tiny frame.
  if (window !== top && (innerWidth < 120 || innerHeight < 28)) return false;
  const url = location.href;
  const visible = field => field.isConnected &&
    !field.closest('[inert]') && field.offsetWidth && field.offsetHeight &&
    field.checkVisibility({ opacityProperty: true, visibilityProperty: true });
  const usable = field => !field.matches(':disabled, [readonly]') && visible(field);

  // Classify each form separately. A newsletter, sign-up or verification
  // widget elsewhere on the page must not become part of this login.
  const groups = new Map();
  for (const field of document.querySelectorAll('input')) {
    if (!usable(field)) continue;
    if (!groups.has(field.form)) groups.set(field.form, []);
    groups.get(field.form).push(field);
  }
  const token = (field, name) => field.autocomplete.toLowerCase().split(/\s+/).includes(name);
  const candidates = [...groups.values()].filter(group =>
    !group.some(f => token(f, 'new-password') || token(f, 'one-time-code')) &&
    group.some(f => f.type === 'password' ||
      (['email', 'text', 'tel'].includes(f.type) && token(f, 'username'))));
  function findLogin() {
    // Keep the toolbar and the field button consistent. Do not guess which
    // of two sign-in forms to fill. Email on its own can be a subscription.
    if (candidates.length !== 1) return;
    const [inputs] = candidates;
    const passwords = inputs.filter(f => f.type === 'password');
    const users = inputs.filter(f => ['email', 'text', 'tel'].includes(f.type) &&
      (token(f, 'username') || token(f, 'email')));
    if (passwords.length > 1 || users.length > 1 || !(passwords.length || users.length)) return;
    const [password] = passwords;
    // A masked field can be a checkout security code. Reject conflicting
    // purposes even if the form has a separate, valid email field.
    // AutoFill rule: password-fields (docs/autofill/rules.md)
    if (password) {
      const purpose = password.getAttribute('autocomplete')?.trim() || '';
      if (clues(password).unsafe ||
          (purpose && !/^(?:on|off|(?:section-\S+\s+)?current-password(?:\s+webauthn)?)$/i.test(purpose))) {
        return;
      }
      if (inputs.some(f => clues(f).card) &&
          !inputs.some(f => token(f, 'username') || token(f, 'current-password'))) return;
    }
    let [username] = users;
    if (!username && password?.form) {
      const identifiers = inputs.filter(field => ['text', 'email', 'tel'].includes(field.type));
      if (identifiers.some(usernameHint)) {
        if (identifiers.length !== 1) return;
        [username] = identifiers;
      } else if (identifiers.length === 1 && besidePassword(identifiers[0], password, visible)) {
        [username] = identifiers;
      }
    }
    if (username && clues(username).card) username = undefined;
    if (!username && !password) return;
    if (!password && (clues(username).unsafe || clues(username).passcode ||
        inputs.some(field => field !== username &&
          !['checkbox', 'radio', 'submit', 'button', 'image', 'reset', 'hidden'].includes(field.type)))) return;
    if (!password && username.value && !username.matches(':autofill')) {
      if (window !== top || !username.value.trim() || username.value.length > 100 ||
          /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(username.value)) return;
      return { username, step: 'remember-username' };
    }
    if (password?.value && !password.matches(':autofill')) {
      return typed(password, username);
    }
    return { username, password, step: password ? username ? 'both' : 'password' : 'username' };
  }

  // AutoFill rule: code-fields. Never guess from a short numeric field alone.
  function findCode() {
    const marked = [...groups.values()].filter(group => group.some(f =>
      token(f, 'one-time-code') || clues(f).otp));
    if (marked.length !== 1) return;
    const [{ form }] = marked[0];
    // Many pages have a box for each digit, and mark only the first or enable
    // them one by one. Count even locked, filled digit boxes so the check
    // below rejects partial codes. Ignore a username shown for reference.
    const [code, ...others] = [...document.querySelectorAll('input, textarea')].filter(field =>
      field.form === form && visible(field) && (field.maxLength === 1 || usable(field) || !field.value) &&
      !['checkbox', 'radio', 'submit', 'button', 'image', 'reset'].includes(field.type));
    // The marker can also be on a checkbox or button beside another field.
    // Some sites use it to keep password managers away from other fields, so a
    // masked one is not for a code.
    if (!code || !(token(code, 'one-time-code') || clues(code).otp)) return;
    const digits = [code, ...others];
    if (marked[0].some(f => token(f, 'one-time-code') && !digits.includes(f))) return;
    if (!digits.every(f => usable(f) && !f.value && !clues(f).card &&
        ['text', 'tel', 'number'].includes(f.type) &&
        /^(?:on|off|(?:section-\S+\s+)?one-time-code)?$/i.test(f.getAttribute('autocomplete')?.trim() ?? ''))) return;
    if (digits.length === 1) {
      if (code.maxLength < 0 || code.maxLength >= 6) return { code, step: 'code' };
      return;
    }
    if (digits.length < 6 || digits.length > 10 || !digits.every(f =>
        f.maxLength === 1 && f.type !== 'number' && f.minLength <= 1)) return;
    return { code, others, step: 'code' };
  }

  // Only send on an explicit request. A change form may identify the
  // account by the old password instead of a visible username.
  function typed(password, username, current, confirmation, signup = false) {
    const all = [...document.querySelectorAll('input')].filter(f => f.form === password.form);
    const secrets = [password, current, confirmation].filter(Boolean);
    if (all.some(f => (f.type === 'password' && !secrets.includes(f)) ||
        token(f, 'one-time-code') || clues(f).card || clues(f).otp ||
        (f !== username && (token(f, 'username') || token(f, 'email') || usernameHint(f)) &&
          f.value && f.value !== username?.value))) return;
    if (secrets.some(f => !usable(f) || f.type !== 'password' || clues(f).unsafe ||
        clues(f).passcode || !f.value || f.value.length > 1024 ||
        (f.maxLength >= 0 && f.maxLength < 6))) return;
    if (confirmation && confirmation.value !== password.value) return;
    if (password.matches(':autofill') || username && !usable(username)) return;
    const name = username?.value ?? '';
    if (!signup && !username && !current && window === top && soloPassword(password)) {
      return { password, step: 'save-password' };
    }
    if (!name.trim() && !current || name.length > 100 || /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(name)) return;
    return { username, password, current, confirmation, name,
      replace: !signup && !current, step: 'save-login' };
  }

  // A form for a new account or password, by the page's own markers. Nothing
  // guesses here, because AuthPass saves a login before it fills this.
  function findNewLogin() {
    const marked = [...groups.values()].filter(group => group.some(f => token(f, 'new-password')));
    if (marked.length !== 1) return;
    const [{ form }] = marked[0];
    // Also what the page hides or disables. A current password means that an
    // account gets another one, which must not become a second login.
    const all = [...document.querySelectorAll('input, textarea, select')].filter(field => field.form === form);
    if (all.some(f => token(f, 'one-time-code') || clues(f).card || clues(f).otp)) return;
    const old = all.filter(f => token(f, 'current-password'));
    if (old.length > 1) return;
    const [current] = old;
    // A hidden password may be the current one or a confirmation. Don't save
    // unless we can fill them all. Chrome can also conceal a filled value.
    const passwords = all.filter(f => f !== current && (f.type === 'password' || token(f, 'new-password')));
    if (!passwords.length || passwords.length > 2 ||
        !passwords.every(f => f.type === 'password' && token(f, 'new-password') &&
          !clues(f).unsafe && !clues(f).passcode && usable(f) && !f.matches(':autofill'))) return;
    const lengths = passwords.map(f => f.maxLength).filter(length => length >= 0);
    const maxLength = lengths.length ? Math.min(...lengths) : undefined;
    // That is a PIN.
    if (maxLength < 6) return;
    const least = Math.max(...passwords.map(f => f.minLength));
    if (least > (maxLength ?? 128)) return;
    const minLength = least > 0 ? least : undefined;

    const texts = all.filter(f => ['email', 'text', 'tel'].includes(f.type) && visible(f));
    // An email address beside a marked user name is just one more field.
    const named = texts.filter(f => token(f, 'username'));
    const users = named.length ? named : texts.filter(f => token(f, 'email') || usernameHint(f));
    if (users.length > 1) return;
    let [username] = users;
    // The page can know the account from a step before. Don't let AuthPass ask
    // for the name then, or it could save the password for another account.
    const hidden = all.filter(f => ['email', 'text', 'tel', 'hidden'].includes(f.type) &&
      !visible(f) && f.value.trim());
    const stated = hidden.filter(f => token(f, 'username'));
    if (username) {
      if (stated.some(f => f.value !== username.value)) return;
    } else {
      const names = stated.length ? stated : hidden.filter(f => token(f, 'email') || usernameHint(f));
      if (new Set(names.map(f => f.value)).size > 1) return;
      [username] = names;
    }
    const [password, confirmation] = passwords;
    if (current || password.value) {
      if (password.value.length < least || password.value.length > maxLength) return;
      return typed(password, username, current, confirmation, true);
    }
    const found = { password, confirmation, minLength, maxLength, step: 'new-login' };
    if (!username?.value) return username && !usable(username) ? undefined : { ...found, username };
    // AuthPass shows and saves this name. Nothing in it may mislead there.
    const name = username.value;
    if (!name.trim() || name.length > 100 || /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(name)) return;
    return { ...found, known: username, name };
  }

  // Don't mix accounts when this page already identifies one, even in a
  // hidden or disabled field. Ignore unrelated submit controls and CSRF tokens.
  function soloPassword(password) {
    return [...document.querySelectorAll('input, textarea, select')].every(f =>
      f === password || f.form !== password.form ||
      ['checkbox', 'radio', 'submit', 'button', 'image', 'reset'].includes(f.type) ||
      (f.type === 'hidden' && !token(f, 'username') && !token(f, 'email') && !namedLikeUsername(f)));
  }

  // A login on the same page comes first.
  let found = candidates.length ? findLogin() : findCode() ?? findNewLogin();
  // Many sites fill in or remember the user name and only want the password.
  // Leave that name alone, but keep an eye on it: it decides the account.
  if (found?.password && found.step !== 'save-login' && found.username?.value &&
      !found.password.matches(':autofill')) {
    const { username: known, password } = found;
    // Chrome may have filled in the password that belongs to this name. It
    // hides that until somebody uses the page, so the field only looks empty.
    found = { known, name: known.value, password, step: 'password' };
  }
  // Until somebody uses the page, a whole login that Chrome filled in looks
  // empty too. Whoever clicks AuthPass there wants its login instead.
  if (!found || !['save-login', 'save-password', 'remember-username'].includes(found.step) &&
      loginFields(found).some(field => field.value &&
      !field.matches(':autofill'))) return false;
  found.solo = found.step === 'password' && window === top && soloPassword(found.password);
  const [{ form }] = loginFields(found);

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
  return { ...found, form, url, original };
}

// The fields to fill.
function loginFields({ username, password, confirmation, current, code, others = [] }) {
  return [username, password, confirmation, current, code, ...others].filter(Boolean);
}

function saveOptions({ name, password, current, replace }) {
  return JSON.stringify({ username: name, password: password.value, current: current?.value, replace });
}

// What AuthPass has to know about a form for a new login. The user name is
// empty if AuthPass should fill it, and missing if the form has no field for it.
function newLoginOptions({ username, name, minLength, maxLength }) {
  return JSON.stringify({ username: username ? '' : name, minLength, maxLength });
}

// Preserve the original binding even if a page reverts changes before the
// observer runs. A matching final snapshot alone cannot detect those edits.
function watchLogin(login) {
  const { username, password, confirmation, code, known, name, minLength, maxLength, form, url, original } = login;
  const bound = [...loginFields(login), known, form, ...original.map(r => r.button)].filter(Boolean);
  const values = loginFields(login).map(f => f.value);
  const containsBound = parent => bound.some(node => Node.prototype.contains.call(parent, node));
  const sensitive = new Set([
    'id', 'name', 'type', 'autocomplete', 'value', 'readonly', 'disabled', 'hidden', 'inert',
    'form', 'method', 'action', 'enctype', 'target', 'formmethod', 'formaction', 'formenctype',
    'formtarget', 'maxlength', 'minlength', 'placeholder', 'aria-label', 'aria-labelledby',
  ]);
  function invalidates(record) {
    const { target, attributeName } = record;
    if (record.type === 'attributes') {
      if (target instanceof HTMLBaseElement) return true;
      if (bound.includes(target) && sensitive.has(attributeName)) return true;
      return ['inert', 'hidden', 'disabled'].includes(attributeName) && containsBound(target);
    }
    if ([...record.removedNodes].some(containsBound)) return true;
    // A temporary base URL can change every relative form destination.
    for (const node of [...record.addedNodes, ...record.removedNodes]) {
      if (node instanceof HTMLBaseElement ||
          (node instanceof Element && Element.prototype.querySelector.call(node, 'base'))) return true;
    }
    return false;
  }
  return records => {
    if (records.some(invalidates)) return false;
    const current = inspectLogin(true);
    return current && current.step === login.step && current.solo === login.solo &&
      current.url === url && current.form === form &&
      loginFields(current).length === values.length &&
      loginFields(current).every((f, i) => f === bound[i] && f.value === values[i]) &&
      current.username === username && current.password === password && current.code === code &&
      current.confirmation === confirmation &&
      current.minLength === minLength && current.maxLength === maxLength &&
      current.known === known && current.name === name &&
      current.original.length === original.length &&
      current.original.every(({ button, method, url }, i) =>
        button === original[i].button && method === original[i].method && url === original[i].url);
  };
}

// A site can replace its input while the person is editing the account.
// Listen above the form and leave a same-document password step alone.
function watchUsername(field, runtime) {
  const original = field.value;
  const lifetime = new AbortController();
  const { signal } = lifetime;
  function forget() {
    lifetime.abort();
    runtime.sendMessage('username-edited').catch(() => {});
  }
  function changed({ target }) {
    if (target instanceof HTMLInputElement && ['text', 'email', 'tel'].includes(target.type) &&
        (target !== field || target.value !== original)) forget();
  }
  addEventListener('input', changed, { capture: true, signal });
  addEventListener('change', changed, { capture: true, signal });
  addEventListener('popstate', forget, { signal });
  addEventListener('pageshow', event => { if (event.persisted) forget(); }, { signal });
  addEventListener('pagehide', event => { if (!event.persisted) lifetime.abort(); }, { signal });
  setTimeout(() => lifetime.abort(), 300000);
}

// Both extensions bind the same fields, recheck the document and fill all
// digits before notifying the page. Firefox also requires a visible tab and
// sends the step inside its per-click port instead of naming the port after it.
function bindLogin(login, fromField, onEnd, firefox) {
  const { username, password, confirmation, code, maxLength, step } = login;
  const fields = loginFields(login);
  const stillBound = watchLogin(login);
  const action = login.solo ? 'next-password' : step;
  const runtime = firefox?.runtime ?? chrome.runtime;
  const port = runtime.connect({ name: firefox?.token ?? (fromField ? 'field:' + action : action) });
  let active = true;
  const observer = new MutationObserver(records => {
    if (!stillBound(records)) cancel();
  });
  function edited(event) {
    if (event.target === login.known || fields.includes(event.target)) cancel();
  }
  function cancel(received = false) {
    if (!active) return;
    active = false;
    observer.disconnect();
    if (firefox) removeEventListener('visibilitychange', cancel, true);
    removeEventListener('pagehide', cancel, true);
    removeEventListener('input', edited, true);
    // Let Firefox deliver the receipt before the background closes its port.
    if (!firefox || received !== true) port.disconnect();
    onEnd();
  }
  function acknowledge() {
    port.postMessage(true);
    if (firefox) cancel(true);
  }
  port.onDisconnect.addListener(() => cancel(true));
  observer.observe(document, { subtree: true, childList: true, attributes: true });
  // The worker ends the request when the person switches tabs.
  if (firefox) addEventListener('visibilitychange', cancel, true);
  addEventListener('pagehide', cancel, true);
  addEventListener('input', edited, true);
  port.onMessage.addListener(answer => {
    if (!active) return;
    try {
      if ((firefox && !firefox.visible()) || !stillBound(observer.takeRecords())) return;
      if (step === 'remember-username' || step === 'save-password') {
        if (step === 'remember-username' && answer.remembered === true) {
          watchUsername(username, runtime);
          acknowledge();
        } else if (step === 'save-password' && answer.saved === true) {
          acknowledge();
        }
        return;
      }
      if (step === 'save-login' && answer.saved === true) {
        acknowledge();
        return;
      }
      if (step === 'save-login' && !login.replace ||
          Boolean(username) !== (typeof answer.username === 'string') ||
          Boolean(password) !== (typeof answer.password === 'string') ||
          Boolean(code) !== (typeof answer.code === 'string') ||
          (code && (!/^\d{6,10}$/.test(answer.code) || (login.others
            ? answer.code.length !== fields.length
            : code.maxLength >= 0 && answer.code.length > code.maxLength))) ||
          (maxLength !== undefined && answer.password.length > maxLength)) return;
      // Set every field before dispatching any page code. Never submit.
      removeEventListener('input', edited, true);
      const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      if (username) set.call(username, answer.username);
      if (password) set.call(password, answer.password);
      if (confirmation) set.call(confirmation, answer.password);
      if (login.others) fields.forEach((f, i) => set.call(f, answer.code[i]));
      else if (code) set.call(code, answer.code);
      for (const field of fields) {
        field.dispatchEvent(new Event('input', { bubbles: true }));
        field.dispatchEvent(new Event('change', { bubbles: true }));
      }
      if (step === 'username' && window === top) {
        if (username.value !== answer.username) return;
        watchUsername(username, runtime);
      }
      acknowledge();
    } finally {
      cancel();
    }
  });
  let options;
  if (step === 'new-login') options = newLoginOptions(login);
  if (step === 'save-login') options = saveOptions(login);
  if (step === 'remember-username') options = username.value;
  if (step === 'save-password') options = password.value;
  if (firefox) port.postMessage({ step: action, options });
  else if (options !== undefined) port.postMessage(options);
}
