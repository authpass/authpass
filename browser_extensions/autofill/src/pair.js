const button = document.querySelector('#pair');
const openApp = document.querySelector('#open');
const code = document.querySelector('output');
const message = document.querySelector('#status');
const link = document.querySelector('a');
const retry = document.querySelector('#retry');
const get = document.querySelector('#get');
const pin = document.querySelector('#pin');
const embedded = document.querySelector('#embedded');
const everywhere = document.querySelector('#everywhere');
const later = document.querySelector('#later');
const title = document.querySelector('h1');
const state = document.querySelector('#state');
// Presentation only. The native host independently verifies its caller.
function browserName(agent) {
  const brands = agent?.userAgentData?.brands ?? [];
  if (brands.some(b => b.brand === 'Microsoft Edge') || /\bEdg\//.test(agent?.userAgent)) return 'Microsoft Edge';
  if (agent?.brave?.isBrave || brands.some(b => b.brand === 'Brave')) return 'Brave';
  return 'Chrome';
}
const browser = browserName(globalThis.navigator);
document.querySelector('#version').textContent = browser + ' · ' + chrome.runtime.getManifest().version;
if (browser !== 'Chrome') {
  document.title = 'AuthPass for ' + browser;
  for (const label of document.querySelectorAll('[data-browser]')) label.textContent = browser;
  for (const previous of document.querySelectorAll('[data-legacy]')) previous.hidden = true;
  const edge = browser === 'Microsoft Edge';
  pin.textContent = edge
    ? 'Open Extensions in the Edge toolbar and choose Show in toolbar next to AuthPass.'
    : 'Open Extensions in the Brave toolbar and pin AuthPass.';
  document.querySelector('#folder').textContent = edge ? 'Microsoft Edge' : 'Google Chrome (also used by Brave)';
}

function show(kind, label, heading, detail) {
  state.dataset.state = kind;
  state.textContent = label;
  title.textContent = heading.replace('Pair Chrome', 'Pair ' + browser);
  message.textContent = browser === 'Chrome' ? detail : detail
    .replace(' (Preferences → Chrome autofill in version 1.10.0)', '')
    .replaceAll('Chrome', browser);
}

function updateApp() {
  show('attention', 'Update required', 'Incompatible versions',
    'Update the AuthPass desktop app and extension, then check the connection again.');
}

async function compare() {
  const offer = await pairingOffer();
  const { run } = offer;
  const signing = await crypto.subtle.generateKey('Ed25519', false, ['sign', 'verify']);
  const box = await crypto.subtle.generateKey('X25519', false, ['deriveBits']);
  const hello = {
    ...offer,
    signing: encode(await crypto.subtle.exportKey('raw', signing.publicKey)),
    box: encode(await crypto.subtle.exportKey('raw', box.publicKey)),
  };
  const { app } = await chrome.runtime.sendNativeMessage('app.authpass.demo', hello);
  await checkCommitment(offer, app);
  const peer = await crypto.subtle.importKey('raw', decode(app), 'X25519', false, []);
  const shared = await crypto.subtle.deriveBits({ name: 'X25519', public: peer }, box.privateKey, 256);
  const key = await crypto.subtle.importKey('raw', shared, 'HKDF', false, ['deriveBits', 'deriveKey']);
  const salt = bytes(['AuthPass demo 2', run, app, hello.signing, hello.box].join('\n'));
  const params = label => ({ name: 'HKDF', hash: 'SHA-256', salt, info: bytes(label) });
  const replies = await crypto.subtle.deriveKey(params('replies'), key,
    { name: 'AES-GCM', length: 256 }, false, ['decrypt']);
  const comparison = await crypto.subtle.deriveBits(params('compare'), key, 256);
  // AuthPass shows it in the same groups.
  code.textContent = [...new Uint8Array(comparison, 0, 4)]
    .map(b => b.toString(16).padStart(2, '0')).join('').toUpperCase().replace(/....(?=.)/, '$& ');
  show('pairing', 'Pairing in progress', 'Check the code',
    'Switch to AuthPass. If it shows the same code, choose your vaults and confirm there. If not, choose Cancel there.');
  button.hidden = retry.hidden = true;
  const profile = { app, replies, signing: signing.privateKey };
  const proof = await signedRequest(profile, 'pair', DEMO_ORIGIN, crypto.randomUUID(), run);
  const reply = await chrome.runtime.sendNativeMessage('app.authpass.demo', proof);
  const { challenge } = await openReply(profile, proof, reply);
  if (typeof challenge !== 'string') throw Error();
  await profileStore(profile);
  const stored = await profileStore();
  const receipt = await signedRequest(stored, 'stored', DEMO_ORIGIN, challenge, run);
  const result = await chrome.runtime.sendNativeMessage('app.authpass.demo', receipt);
  if ((await openReply(stored, receipt, result)).paired !== true) throw Error();
}

function connected(locked = false) {
  turn++;
  openApp.hidden = button.hidden = true;
  show('connected', 'Connected to AuthPass', 'Ready to fill',
    (allSites.checked ? 'Click into an empty login field, then click the AuthPass button.'
      : 'Click AuthPass in the toolbar on a sign-in page.') +
    (locked ? ' AuthPass will ask you to unlock first.' : ''));
  link.href = sampleKit() ? DEMO_ORIGIN + '/' : 'https://web.authpass.app/autofill-test.html';
  link.hidden = false;
}

// The worker opens this page if it could not fill anything. It keeps the
// reason until this page can show it.
async function explain() {
  if (state.dataset.state !== 'connected' || !everywhere.hidden) return;
  const notice = await chrome.runtime.sendMessage('notice').catch(() => {});
  if (notice) embedded.hidden = true;
  if (notice === 'no-form') {
    show('connected', 'Connected to AuthPass', 'No supported form found',
      'To fill a code, clear all its boxes first. To save a login, type the username and password before clicking AuthPass.');
  } else if (notice === 'old-app-save') {
    show('connected', 'Connected to AuthPass', 'Update AuthPass to save passwords',
      'The desktop app needs an update to save or change passwords you type on a website. Your password stayed in the browser.');
    get.hidden = false;
  } else if (notice === 'old-app') {
    show('connected', 'Connected to AuthPass', 'Update AuthPass to fill one-time codes',
      'Your version of the AuthPass app can only fill usernames and passwords. After the update, click AuthPass on the page again.');
    get.hidden = false;
  } else if (notice === 'old-app-frame') {
    show('connected', 'Connected to AuthPass', 'Update AuthPass to fill this page',
      'The sign-in form is embedded from another address of the same website. Your version of the AuthPass app can’t fill it yet. After the update, click AuthPass on the page again.');
    get.hidden = false;
  } else if (notice === 'old-app-new-login') {
    show('connected', 'Connected to AuthPass', 'Update AuthPass to save new logins',
      'This page asks for a new password. Your version of the AuthPass app can’t create a login for it yet. After the update, click AuthPass on the page again.');
    get.hidden = false;
  } else if (notice?.hosts) {
    const hosts = notice.hosts.join(', ');
    show('connected', 'Connected to AuthPass', 'Look for the sign-in form in an embedded page?',
      'AuthPass found no empty sign-in form on the page itself. If the password is already filled in, clear it and click AuthPass again. The page also embeds ' + hosts +
      '. To look there, AuthPass needs access in Chrome. Its button then appears in login fields there, too.');
    link.hidden = true;
    embedded.hidden = false;
    embedded.onclick = async () => {
      embedded.disabled = true;
      const added = await changeSite(notice.hosts.map(host => 'https://' + host + '/*'), true);
      embedded.disabled = false;
      if (!added) return;
      embedded.hidden = true;
      show('connected', 'Connected to AuthPass', 'Ready to fill',
        'Go back to the sign-in page and click AuthPass again.');
    };
  }
}

async function showPin() {
  pin.hidden = (await chrome.action.getUserSettings()).isOnToolbar;
}

// Ask right after each pairing. The switch below changes the answer later.
function askEverywhere() {
  button.hidden = retry.hidden = link.hidden = true;
  everywhere.hidden = later.hidden = false;
  show('connected', 'Connected to AuthPass', 'Show AuthPass in login fields?',
    'A button can appear when you click into an empty login field on any website. Chrome will ask to let AuthPass read and change your data on all websites, because it has to look for sign-in forms there. The toolbar works either way.');
}

function answered() {
  everywhere.hidden = later.hidden = true;
  retry.hidden = false;
  connected();
}

everywhere.onclick = async () => {
  everywhere.disabled = later.disabled = true;
  const added = await changeSite(ALL_SITES, true);
  everywhere.disabled = later.disabled = false;
  answered();
  if (added) {
    message.textContent = 'AuthPass now appears when you click into an empty login field. Reload pages that are already open.';
  }
};
later.onclick = answered;

// The link that starts AuthPass only exists on a Mac, where it also works before
// Chrome knows the helper.
const mac = chrome.runtime.getPlatformInfo().then(({ os }) => os === 'mac', () => false);
let reachable = false;
// Whether the helper is there, and an attempt to start AuthPass with it failed.
let helper = false;
let failed = false;

// Waits until somebody chooses Pair Chrome in AuthPass, which only works there.
// Ends if anything else happens here.
let turn = 0;
async function waitForPairing() {
  const mine = ++turn;
  for (let i = 0; i < 180; i++) {
    await new Promise(resolve => setTimeout(resolve, 1000));
    if (mine !== turn) return;
    if (reachable) {
      await pairIfOffered();
    } else if (await running()) {
      // AuthPass just started. Older versions only answer this.
      if (mine === turn) await restore();
    }
  }
  if (mine === turn) await restore();
}

const running = () => discoverRun().then(() => true, () => false);

// Shows the code as soon as somebody chose Pair Chrome in AuthPass.
async function pairIfOffered() {
  const mine = turn;
  const offer = await chrome.runtime.sendNativeMessage(
    'app.authpass.demo', { discover: true, pairing: 2 }).catch(() => {});
  if (offer?.commitment && mine === turn) await pair();
}

// Returns whether AuthPass answers now.
async function startHere() {
  const mine = ++turn;
  openApp.disabled = retry.disabled = true;
  get.hidden = true;
  show('checking', 'Connection', 'Starting AuthPass…', '');
  let started = false;
  try {
    await startApp();
    started = true;
    await startedRun(() => mine === turn);
    return reachable = mine === turn;
  } catch {
    if (mine !== turn) return false;
    const useLink = !started && await mac;
    // Chrome asks first. The page itself stays open.
    if (useLink) location.href = 'authpass://open/autofill';
    failed = true;
    await restore();
    if (useLink && !reachable && mine === turn) void waitForPairing();
    return false;
  } finally {
    openApp.disabled = false;
    if (!pairing) retry.disabled = false;
  }
}

openApp.onclick = async () => {
  if (!reachable) {
    if (!await startHere()) return;
    if (await profileStore().catch(() => {})) return restore();
  }
  openApp.disabled = true;
  // The click can also be what brings somebody back to this page, which may
  // already show the code before AuthPass answers here.
  const mine = turn;
  try {
    const { run } = await chrome.runtime.sendNativeMessage('app.authpass.demo', { open: 'pairing' });
    if (mine !== turn) return;
    if (typeof run !== 'string') throw Error();
    openApp.hidden = button.hidden = true;
    show('setup', 'Set up autofill', 'Choose Pair Chrome in AuthPass',
      'The code to compare then appears here by itself.');
    void waitForPairing();
  } catch {
    // Somebody may have closed it since the last look.
    const open = await running();
    if (mine !== turn) return;
    if (!open) return restore();
    // Older versions can't, and others not while they ask something.
    openApp.hidden = true;
    show('setup', 'Set up autofill', 'Continue in AuthPass',
      'Finish any open request there. Then choose Settings → AutoFill → Pair Chrome (Preferences → Chrome autofill in version 1.10.0), and click Compare codes here.');
  } finally {
    openApp.disabled = false;
  }
};

let checks = 0;
let pairing = false;
// A local key alone does not mean the app still authorizes this profile.
async function restore() {
  const mine = ++checks;
  const before = turn;
  // Another check or pairing began meanwhile, and shows something newer.
  const over = () => mine !== checks || before !== turn;
  retry.disabled = button.disabled = true;
  openApp.hidden = button.hidden = link.hidden = get.hidden = embedded.hidden = true;
  show('checking', 'Connection', 'Checking AuthPass…', '');
  try {
    reachable = false;
    const run = await discoverRun();
    if (over()) return;
    reachable = true;
    failed = false;
    const profile = await profileStore();
    if (over()) return;
    if (profile) {
      try {
        const status = await pairingStatus(profile, run);
        void learned(status);
        await sitesShown;
        if (over()) return;
        connected(status.locked);
        return await explain();
      } catch {
        if (over()) return;
        // A stored key can outlive a disconnected or reset pairing.
        show('attention', 'Connection unconfirmed', 'Check your pairing',
          'Finish any open request in AuthPass, then check again. If you disconnected, open AuthPass and choose Pair Chrome.');
      }
    } else {
      show('setup', 'Set up autofill', 'Connect to AuthPass',
        'Open AuthPass and choose Pair Chrome there. Then compare the codes in both.');
    }
    openApp.hidden = button.hidden = false;
  } catch (error) {
    if (over()) return;
    if (error instanceof IncompatibleBridge) {
      updateApp();
    } else {
      // Chrome says something else if it can't find or start the helper.
      helper = /has exited|communicating/.test(error?.message);
      // Someone who has paired before only needs to start AuthPass.
      const paired = Boolean(await profileStore().catch(() => {}));
      const onMac = await mac;
      if (over()) return;
      show('attention', 'Not connected', 'Can’t reach AuthPass', paired
        ? 'Open AuthPass, then come back here. If it’s already open, look at Settings → AutoFill there (Preferences → Chrome autofill in version 1.10.0).'
        : 'Open AuthPass and choose Pair Chrome there. It’s in Settings → AutoFill (Preferences → Chrome autofill in version 1.10.0). Don’t have it yet? Get AuthPass.');
      get.hidden = paired;
      openApp.hidden = !onMac && (!helper || failed);
    }
  } finally {
    if (mine === checks && !pairing) {
      button.disabled = button.hidden;
      retry.disabled = false;
    }
  }
}

async function pair() {
  turn++;
  pairing = true;
  openApp.hidden = true;
  retry.disabled = button.disabled = true;
  try {
    await compare();
    // AuthPass is still finishing the last request.
    setTimeout(() => profileStore().then(profile => pairingStatus(profile)).then(learned).catch(() => {}), 1000);
    if ((await fieldMatches()).includes(ALL_SITES)) connected();
    else askEverywhere();
  } catch (error) {
    if (error instanceof IncompatibleBridge) {
      updateApp();
    } else {
      show('attention', 'Not connected', 'Try pairing again',
        'AuthPass wasn’t waiting for Chrome, or pairing was cancelled or took longer than 90 seconds. Open AuthPass and choose Pair Chrome again.');
      openApp.hidden = false;
    }
    button.hidden = false;
    button.disabled = false;
  } finally {
    pairing = false;
    code.textContent = '';
    retry.hidden = !everywhere.hidden;
    retry.disabled = false;
  }
}
button.onclick = pair;
retry.onclick = () => {
  turn++;
  return restore();
};
// People leave this page to start or set up AuthPass. Look again when they
// return, and go on if they chose Pair Chrome there.
addEventListener('focus', async () => {
  void showPin();
  void explain();
  if (retry.disabled) return;
  if (state.dataset.state === 'attention' && button.hidden) await restore();
  if (!button.hidden && !button.disabled) await pairIfOffered();
});
chrome.commands.getAll().then(commands => {
  const shortcut = commands.find(c => c.name === '_execute_action')?.shortcut;
  if (shortcut) {
    const keys = document.createElement('kbd');
    keys.textContent = shortcut;
    document.querySelector('#shortcut').replaceChildren(' or press ', keys);
  }
});
void showPin();

const siteList = document.querySelector('#sites');
const siteInput = document.querySelector('#site');
const siteStatus = document.querySelector('#site-status');
const siteForm = document.querySelector('#add-site');
const allSites = document.querySelector('#all-sites');
const singleSites = document.querySelector('#single-sites');

async function showSites() {
  const sites = await fieldSites();
  // Single sites change nothing while the button appears everywhere.
  allSites.checked = singleSites.hidden = (await fieldMatches()).includes(ALL_SITES);
  siteList.replaceChildren(...sites.map(pattern =>
    siteRow(new URL(pattern).hostname, 'Remove', 'Remove ', () => changeSite(pattern, false))));
}

function siteRow(host, text, label, action) {
  const item = document.createElement('li');
  const button = document.createElement('button');
  button.textContent = text;
  button.setAttribute('aria-label', label + host);
  button.onclick = action;
  item.append(host, button);
  return item;
}

async function showPasskeys() {
  const { available, chrome: hosts } = await passkeySettings();
  document.querySelector('#passkeys').hidden = !available;
  const list = document.querySelector('#chrome-passkeys');
  list.hidden = !hosts.length;
  document.querySelector('#chrome-passkeys ul').replaceChildren(...hosts.map(host =>
    siteRow(host, 'Ask again', 'Ask again on ', async () => {
      await chrome.runtime.sendMessage({ askAgain: host }).catch(() => {});
      await showPasskeys();
    })));
}

// The worker adds or removes what passkeys need on websites.
async function learned(status) {
  await chrome.runtime.sendMessage({ status }).catch(() => {});
  await showPasskeys().catch(() => {});
}

// Takes one pattern or several. Returns whether the change took effect.
async function changeSite(pattern, add) {
  siteStatus.textContent = '';
  const access = { origins: [pattern].flat() };
  try {
    // Request directly from the user's gesture, before any async work.
    if (add && !await chrome.permissions.request(access)) {
      siteStatus.textContent = 'Site access was not granted.';
      return false;
    }
    if (!add) await chrome.permissions.remove(access);
    if (!await chrome.runtime.sendMessage('sync-fields')) throw Error();
    const { origins } = await chrome.permissions.getAll();
    if (access.origins.some(it => origins.includes(it) !== add)) throw Error();
    if (pattern === ALL_SITES) {
      siteStatus.textContent = add ? 'On for all websites. Reload open sign-in pages to see the button.'
        : 'Off for all websites. You can still use the toolbar.';
    } else if (!Array.isArray(pattern)) {
      siteInput.value = '';
      siteStatus.textContent = add ? 'Site added. Reload its sign-in page to see the button.'
        : 'Site removed. You can still use the toolbar.';
    }
    return true;
  } catch {
    siteStatus.textContent = 'Could not update the button. Check site access in ' + browser + ' and try again.';
    return false;
  } finally {
    await showSites();
  }
}

siteForm.onsubmit = event => {
  event.preventDefault();
  const pattern = fieldPattern(siteInput.value);
  if (!pattern) {
    siteStatus.textContent = 'Enter a single HTTPS hostname without a port, path or wildcard.';
    return;
  }
  void changeSite(pattern, true);
};
allSites.onchange = () => changeSite(ALL_SITES, allSites.checked);
chrome.permissions.onRemoved.addListener(showSites);
chrome.permissions.onAdded.addListener(showSites);
const sitesShown = showSites();
void restore();
