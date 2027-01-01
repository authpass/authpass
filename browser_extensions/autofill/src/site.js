// The v1 bridge signs pairing and status messages for this origin, so it
// has to match the desktop app. It is also the local test kit's sample page.
const DEMO_ORIGIN = 'https://login.example.com:8443';
// The local test kit adds this host to its manifest. The Store package has
// no site access at install time.
const DEMO_PATTERN = 'https://login.example.com/*';
// Optional. Chrome asks for it only when the user wants the button everywhere.
const ALL_SITES = 'https://*/*';
const FIELD_SCRIPTS = ['site.js', 'fields.js', 'button.js'];
const PASSKEY_SCRIPTS = [
  // In the page's own world, because websites call its functions.
  { js: ['webauthn.js'], world: 'MAIN' },
  { js: ['passkeys.js'], world: 'ISOLATED' },
];

function sampleKit() {
  return Boolean(chrome.runtime.getManifest().host_permissions?.includes(DEMO_PATTERN));
}

function eligibleOrigin(value) {
  try {
    const url = new URL(value);
    if (url.protocol !== 'https:' || url.username || url.password ||
        !url.hostname.includes('.') || url.hostname.endsWith('.') ||
        /(^|\.)xn--|\.(localhost|\d+)$/.test(url.hostname) ||
        !url.hostname.split('.').every(label => /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(label))) return;
    return url.origin;
  } catch {
    return;
  }
}

// Accept a single literal DNS name, never a match pattern, URL path or
// alternate port. Chrome host permissions cover every port on the host.
function fieldPattern(input) {
  const host = input.trim().toLowerCase().replace(/^https:\/\//, '').replace(/\/$/, '');
  const origin = 'https://' + host;
  if (host.includes(':') || host === new URL(DEMO_ORIGIN).hostname || eligibleOrigin(origin) !== origin) return;
  return origin + '/*';
}

// Single sites the user added. They stay when access to all sites ends.
async function fieldSites() {
  const { origins } = await chrome.permissions.getAll();
  return origins.filter(pattern => pattern.endsWith('/*') &&
    fieldPattern(pattern.slice(0, -2)) === pattern).sort();
}

// Everywhere the user allowed the field button.
async function fieldMatches() {
  const { origins } = await chrome.permissions.getAll();
  return origins.includes(ALL_SITES) ? [ALL_SITES] : fieldSites();
}

// Access to all sites still leaves out other ports and unusual hosts.
function offersField(matches, origin) {
  const pattern = fieldPattern(origin);
  return Boolean(pattern) && (matches.includes(ALL_SITES) || matches.includes(pattern));
}

// Instantiate only in the background. A worker restart loses the hint.
// One successful username receipt, for one subsequent top-level action.
function splitLogin() {
  let first, timer;
  function clear() {
    clearTimeout(timer);
    first = undefined;
  }
  function remember(tab, origin, documentId, app, username, nonce) {
    clear();
    if (!app || !documentId || !origin || typeof username !== 'string' ||
        !username.trim() || username.length > 100 || /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(username)) return;
    first = { id: tab.id, windowId: tab.windowId, documentId, origin, app,
      username, nonce, until: Date.now() + 300000 };
    timer = setTimeout(clear, 300000);
  }
  function take(tab, origin, app) {
    const match = first;
    clear();
    if (match && match.id === tab.id && match.windowId === tab.windowId &&
        match.origin === origin && match.app === app && Date.now() < match.until) return match;
  }
  function navigate(id, url, { transitionType, transitionQualifiers = [] } = {}) {
    // History traversal and reload can rebuild the page without its edit listener.
    if (first && first.id === id &&
        (transitionType === 'reload' || transitionQualifiers.includes('forward_back') ||
          first.origin !== eligibleOrigin(url))) clear();
  }
  function edited(id, documentId) {
    if (first?.id === id && first.documentId === documentId) clear();
  }
  return { remember, take, navigate, edited, clear };
}

// A password-only save can never overwrite fields on the page. A different
// username on that page, or a recycled value, requires a new selection.
function combinedLogin(first, password) {
  if (!first || typeof password !== 'string' || !password || password.length > 1024 ||
      password === first.username || Date.now() >= first.until) return;
  return JSON.stringify({ username: first.username, password, replace: false });
}
