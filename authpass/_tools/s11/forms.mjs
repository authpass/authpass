// Executed in an isolated world. Return categories only. Never read field
// values, text, cookies or storage, or return URLs, IDs or page-supplied labels.
export function observe() {
  // Inertness follows the rendered tree across slots and shadow hosts.
  // Read the native properties even on forms with inputs named after them.
  function isInert(element) {
    while (element) {
      if (Element.prototype.hasAttribute.call(element, 'inert')) return true;
      const parent = Reflect.get(Element.prototype, 'assignedSlot', element) ??
        Reflect.get(Node.prototype, 'parentNode', element);
      if (parent instanceof Document) break;
      element = parent instanceof ShadowRoot ? parent.host : parent;
    }
    return false;
  }

  const visible = field => !field.matches(':disabled, [readonly]') &&
    !isInert(field) &&
    field.checkVisibility({ opacityProperty: true, visibilityProperty: true }) &&
    field.offsetWidth > 0 && field.offsetHeight > 0;

  function role(field) {
    const tokens = field.autocomplete.toLowerCase().split(/\s+/);
    if (tokens.includes('new-password')) return 'new';
    if (tokens.includes('one-time-code')) return 'otp';
    if (field.type === 'password' || tokens.includes('current-password')) return 'password';
    if (tokens.includes('username')) return 'user';
    if (tokens.includes('email')) return 'email';
    // Measure fallback hints independently of the v1 rules.
    if (field.type === 'email') return 'emailType';
    if (/user|login|mail/i.test(field.name) || /user|login|mail/i.test(field.id)) {
      return 'nameHint';
    }
    return ['text', 'tel'].includes(field.type) ? 'otherText' : null;
  }

  // Named inputs can shadow form.action, form.method and even form.getAttribute.
  const attr = (node, key) => Element.prototype.getAttribute.call(node, key);
  function route(form, button) {
    const override = key => button ? attr(button, 'form' + key) : null;
    const raw = override('method') ?? attr(form, 'method');
    let method = raw?.toLowerCase() ?? 'missing';
    if (raw !== null && !['get', 'post', 'dialog'].includes(method)) method = 'invalid';
    const action = override('action') ?? attr(form, 'action');
    const target = URL.parse(action || document.URL, document.baseURI);
    let destination = 'unsupported';
    if (target && ['http:', 'https:'].includes(target.protocol)) {
      destination = target.origin === window.origin ? 'same' :
        target.protocol === 'https:' ? 'cross' : 'http';
    }
    return { method, destination };
  }

  const roots = [document];
  for (const root of roots) {
    for (const element of root.querySelectorAll('*')) {
      if (element.shadowRoot) roots.push(element.shadowRoot);
    }
  }
  const groups = new Map();
  for (const field of roots.flatMap(root => [...root.querySelectorAll('input')])) {
    if (!['text', 'email', 'tel', 'password', 'number'].includes(field.type) ||
        !visible(field)) continue;
    const kind = role(field);
    if (!kind) continue;
    const owner = field.form ?? field.getRootNode();
    if (!groups.has(owner)) groups.set(owner, []);
    groups.get(owner).push(kind);
  }
  const buttons = roots.flatMap(root => [...root.querySelectorAll('button, input')]).filter(button =>
    ['submit', 'image'].includes(button.type) && !button.matches(':disabled'));
  const forms = [];
  for (const [form, fields] of groups) {
    if (fields.every(kind => kind === 'otherText')) continue;
    const submitters = buttons.filter(button => button.form === form);
    const routes = !(form instanceof HTMLFormElement) ? [] : submitters.length
      ? submitters.map(button => route(form, button)) : [route(form)];
    forms.push({ fields: fields.sort(), routes });
  }
  return {
    top: window === window.top,
    https: window.origin.startsWith('https://'),
    status: performance.getEntriesByType('navigation')[0]?.responseStatus,
    loading: document.readyState === 'loading',
    forms,
  };
}

// Estimates of the submission rules only. No account or fill authorization.
export function classify({ top, https }, { fields, routes }) {
  const password = fields.includes('password');
  const user = fields.includes('user') || fields.includes('email');
  const fallback = fields.includes('emailType') || fields.includes('nameHint');
  const stage = fields.includes('new') ? 'new/change' :
    password ? (user ? 'both' : 'password') :
    user ? 'identifier' : fields.includes('otp') ? 'otp' : 'hint-only';
  const baseline = ['both', 'password', 'identifier'].includes(stage);
  const reasons = new Set();
  if (!top) reasons.add('frame');
  if (!https) reasons.add('non-https');
  if (!baseline) reasons.add(stage);
  if (!routes.length) reasons.add('no-form');
  for (const { method, destination } of routes) {
    if (method !== 'post') reasons.add(method);
    if (destination !== 'same') reasons.add(destination);
  }
  const blocked = !top || !https || !baseline ||
    reasons.has('unsupported') || reasons.has('dialog');
  const confirm = ['get', 'invalid', 'cross', 'http'].some(r => reasons.has(r));
  return {
    stage, fallback: fallback && !user,
    human: blocked ? 'exclude' : confirm ? 'confirm' : 'allow',
    agent: reasons.size ? 'exclude' : 'allow',
    reasons: [...reasons].sort(),
  };
}
