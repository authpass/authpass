// The sample is the only site enabled at install time.
const DEMO_ORIGIN = 'https://login.example.com:8443';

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

async function fieldSites() {
  const { origins } = await chrome.permissions.getAll();
  return origins.filter(pattern => pattern.endsWith('/*') &&
    fieldPattern(pattern.slice(0, -2)) === pattern).sort();
}
