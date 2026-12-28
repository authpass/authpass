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
