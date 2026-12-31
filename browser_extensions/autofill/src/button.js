// The page can see and imitate this control. It contains no account data
// and can only ask the separate AuthPass window to show the chooser.
if (embeddable() && !chrome.extension.inIncognitoContext &&
    eligibleOrigin(location.href) === window.origin &&
    (window.origin === DEMO_ORIGIN || fieldPattern(window.origin))) {
  const lifetime = new AbortController();
  const { signal } = lifetime;
  const button = document.createElement('button');
  button.type = 'button';
  // Keep the offer in tab order without shifting the site's form.elements.
  button.setAttribute('form', '');
  const label = document.createTextNode('AuthPass');
  button.append(label);
  button.style.cssText = `
    all: initial; position: fixed; z-index: 2147483647;
    display: inline-flex; gap: 5px; align-items: center; cursor: pointer;
    font: 600 13px/1 system-ui; color: #343879; background: #eeefff;
    border: 1px solid #ced2ff; border-radius: 7px; padding: 5px 9px;
    transform: translate(-100%, -50%);
  `;
  const icon = document.createElement('img');
  icon.width = icon.height = 16;
  icon.alt = '';
  icon.src = fieldLogo;
  icon.draggable = false;
  button.prepend(icon);

  let field;
  let busy = false;
  function hide() {
    // Removing a focused button synchronously fires another focusout.
    if (!field) return;
    // Inserting the button can itself change a :last-child rule or make
    // the site remove it. Never reinsert in response to that removal.
    changes.disconnect();
    field = undefined;
    button.remove();
  }
  function dismiss() {
    const origin = document.activeElement === button ? field : null;
    hide();
    // Restore keyboard focus now. A later cancellation must never steal it
    // from another control or transfer it to a replacement field.
    if (!origin || document.activeElement !== document.body) return;
    const login = inspectLogin();
    if (!login || !loginFields(login).includes(origin)) return;
    busy = true;
    try {
      origin.focus({ preventScroll: true });
    } finally {
      busy = false;
    }
  }
  function position() {
    if (!field) return;
    const rect = field.getBoundingClientRect();
    const compact = window.origin !== DEMO_ORIGIN || rect.width < 230;
    if (rect.width < 120 || rect.height < 28) return hide();
    // Leave room for password visibility controls on unfamiliar layouts.
    label.data = compact ? '' : 'AuthPass';
    button.style.padding = compact ? '4px' : '5px 9px';
    button.style.left = rect.right - (compact && field.type === 'password' ? 40 : 7) + 'px';
    button.style.top = rect.top + rect.height / 2 + 'px';
  }
  function offer(target) {
    if (busy || signal.aborted || target === button) return;
    if (!(target instanceof HTMLInputElement)) return hide();
    const login = inspectLogin();
    if (!login || !loginFields(login).includes(target)) return hide();
    button.title = login.code ? 'Choose a one-time code in AuthPass'
      : login.step === 'remember-username' ? 'Use this username on the next step'
      : ['save-password', 'save-login'].includes(login.step) ? 'Save or update this login in AuthPass'
      : login.step === 'new-login' ? 'Create a login in AuthPass' : 'Choose a login in AuthPass';
    button.setAttribute('aria-label', button.title);
    if (field === target && button.isConnected) return position();
    hide();
    field = target;
    position();
    if (!field) return;
    // Keep Tab order and avoid nesting a second control inside a label.
    (field.closest('label') ?? field).after(button);
  }

  function request(target) {
    if (busy || signal.aborted) return false;
    dismiss();
    const login = inspectLogin();
    if (!login || (target && !loginFields(login).includes(target))) return false;
    busy = true;
    bindLogin(login, Boolean(target), () => {
      busy = false;
      if (document.hasFocus()) offer(document.activeElement);
    });
    return true;
  }
  // Keep the input focused until the click. A pointer press on macOS can
  // otherwise blur it without focusing the button, removing the click target.
  button.addEventListener('mousedown', event => event.preventDefault());
  button.addEventListener('click', event => {
    if (event.isTrusted && field && button.isConnected) request(field);
  });
  button.addEventListener('focus', () => { button.style.outline = '2px solid #525abb'; });
  button.addEventListener('blur', () => { button.style.outline = ''; });
  // A framework may finish mounting a form after auto-focusing its first
  // input. Only watch while a field has focus. Escape stops the
  // observer too, so background rendering cannot reopen a dismissed offer.
  const changes = new MutationObserver(() => {
    if (field && !button.isConnected) return hide();
    if (document.activeElement instanceof HTMLInputElement) offer(document.activeElement);
  });
  function focus(target) {
    changes.disconnect();
    if (target instanceof HTMLInputElement &&
        ['text', 'email', 'tel', 'password', 'number'].includes(target.type) && !busy) {
      changes.observe(document, {
        childList: true, subtree: true, attributes: true,
        attributeFilter: ['autocomplete', 'disabled', 'readonly', 'type', 'name', 'hidden', 'form', 'method', 'action'],
      });
    }
    offer(target);
  }
  const capture = { capture: true, signal };
  document.addEventListener('focusin', event => focus(event.target), capture);
  document.addEventListener('focusout', event => {
    changes.disconnect();
    if (event.relatedTarget !== button) hide();
  }, capture);
  document.addEventListener('click', event => {
    if (!field && event.target instanceof HTMLInputElement &&
        event.target === document.activeElement) focus(event.target);
  }, capture);
  document.addEventListener('input', event => {
    const target = event.target;
    if (target === document.activeElement && target instanceof HTMLInputElement) {
      focus(target);
    } else {
      changes.disconnect();
      hide();
    }
  }, capture);
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape' && field) {
      changes.disconnect();
      dismiss();
    }
  }, capture);
  addEventListener('resize', position, { signal });
  addEventListener('scroll', position, capture);
  addEventListener('pagehide', () => {
    changes.disconnect();
    hide();
  }, { signal });
  chrome.runtime.onMessage.addListener(message => {
    if (message.matches && window.origin !== DEMO_ORIGIN && !offersField(message.matches, window.origin)) {
      lifetime.abort();
      changes.disconnect();
      hide();
    }
  });
  focus(document.activeElement);
}
