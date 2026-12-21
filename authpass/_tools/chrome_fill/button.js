// The page can see and imitate this control. It contains no account data
// and can only ask the separate AuthPass window to show the chooser.
if (window === top && window.origin === DEMO_ORIGIN) {
  const button = document.createElement('button');
  button.type = 'button';
  button.textContent = 'AuthPass';
  button.setAttribute('aria-label', 'Choose a login in AuthPass');
  button.title = 'Choose a login in AuthPass';
  button.style.cssText = `
    all: initial; position: fixed; z-index: 2147483647;
    display: inline-flex; gap: 5px; align-items: center; cursor: pointer;
    font: 600 13px/1 system-ui; color: #00574d; background: #d7f4ed;
    border-radius: 6px; padding: 7px 10px; transform: translate(-100%, -50%);
  `;
  const icon = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  icon.setAttribute('width', '16');
  icon.setAttribute('height', '16');
  icon.setAttribute('aria-hidden', 'true');
  const key = document.createElementNS(icon.namespaceURI, 'path');
  key.setAttribute('d', 'M8 8a3.5 3.5 0 1 1-7 0 3.5 3.5 0 1 1 7 0M8 8h7v3m-3-3v2');
  key.setAttribute('fill', 'none');
  key.setAttribute('stroke', 'currentColor');
  key.setAttribute('stroke-width', '1.6');
  icon.append(key);
  button.prepend(icon);

  let field;
  let busy = false;
  function hide() {
    // Removing a focused button synchronously fires another focusout.
    if (!field) return;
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
    if (!login || (origin !== login.username && origin !== login.password)) return;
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
    if (rect.width < 180 || rect.height < 32) return hide();
    button.style.left = rect.right - 7 + 'px';
    button.style.top = rect.top + rect.height / 2 + 'px';
  }
  function offer(target) {
    if (busy || target === button) return;
    hide();
    if (!(target instanceof HTMLInputElement)) return;
    const login = inspectLogin();
    if (!login || (target !== login.username && target !== login.password)) return;
    field = target;
    // Keep Tab order and avoid nesting a second control inside a label.
    (field.closest('label') ?? field).after(button);
    position();
  }

  function request(target) {
    if (busy) return false;
    dismiss();
    const login = inspectLogin();
    if (!login || (target && target !== login.username && target !== login.password)) return false;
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
  button.addEventListener('focus', () => { button.style.outline = '2px solid #00695c'; });
  button.addEventListener('blur', () => { button.style.outline = ''; });
  document.addEventListener('focusin', event => offer(event.target), true);
  document.addEventListener('focusout', event => {
    if (event.relatedTarget !== button) hide();
  }, true);
  document.addEventListener('click', event => {
    if (!field && event.target instanceof HTMLInputElement &&
        event.target === document.activeElement) offer(event.target);
  }, true);
  document.addEventListener('input', event => {
    const target = event.target;
    if (target === document.activeElement && target instanceof HTMLInputElement && !target.value) {
      offer(target);
    } else {
      hide();
    }
  }, true);
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape' && field) dismiss();
  }, true);
  addEventListener('resize', position);
  addEventListener('scroll', position, true);
  addEventListener('pagehide', hide);
  chrome.runtime.onMessage.addListener((message, sender, reply) => {
    if (message === 'toolbar' && sender.id === chrome.runtime.id && !sender.tab) reply(request());
  });
  offer(document.activeElement);
}
