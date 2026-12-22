const button = document.querySelector('#pair');
const code = document.querySelector('output');
const message = document.querySelector('#status');
const link = document.querySelector('a');
const retry = document.querySelector('#retry');
const title = document.querySelector('h1');
const state = document.querySelector('#state');
document.querySelector('#version').textContent = 'Chrome · ' + chrome.runtime.getManifest().version;

function show(kind, label, heading, detail) {
  state.dataset.state = kind;
  state.textContent = label;
  title.textContent = heading;
  message.textContent = detail;
}

async function compare() {
  const run = await discoverRun();
  const signing = await crypto.subtle.generateKey('Ed25519', false, ['sign', 'verify']);
  const box = await crypto.subtle.generateKey('X25519', false, ['deriveBits']);
  const hello = {
    run,
    signing: encode(await crypto.subtle.exportKey('raw', signing.publicKey)),
    box: encode(await crypto.subtle.exportKey('raw', box.publicKey)),
  };
  const { app } = await chrome.runtime.sendNativeMessage('app.authpass.demo', hello);
  const peer = await crypto.subtle.importKey('raw', decode(app), 'X25519', false, []);
  const shared = await crypto.subtle.deriveBits({ name: 'X25519', public: peer }, box.privateKey, 256);
  const key = await crypto.subtle.importKey('raw', shared, 'HKDF', false, ['deriveBits', 'deriveKey']);
  const salt = bytes(['AuthPass demo 1', run, app, hello.signing, hello.box].join('\n'));
  const params = label => ({ name: 'HKDF', hash: 'SHA-256', salt, info: bytes(label) });
  const replies = await crypto.subtle.deriveKey(params('replies'), key,
    { name: 'AES-GCM', length: 256 }, false, ['decrypt']);
  const comparison = await crypto.subtle.deriveBits(params('compare'), key, 256);
  code.textContent = [...new Uint8Array(comparison, 0, 4)]
    .map(b => b.toString(16).padStart(2, '0')).join('').toUpperCase();
  show('pairing', 'Pairing in progress', 'Check the code',
    'If the codes match, select your sample databases and confirm in AuthPass. Otherwise, cancel in the app.');
  button.hidden = true;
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
  button.hidden = true;
  show('connected', 'Connected to this Mac', locked ? 'AuthPass locked' : 'Ready to fill',
    locked ? 'Request a login on the sample page, then unlock your sample databases in AuthPass.'
      : 'This Chrome profile is paired. Choose a login in AuthPass each time you want to fill the form.');
  link.href = DEMO_ORIGIN + '/';
  link.hidden = false;
}

// A local key alone does not mean the app still authorizes this profile.
async function restore() {
  retry.disabled = button.disabled = true;
  button.hidden = link.hidden = true;
  show('checking', 'Connection', 'Checking AuthPass…', '');
  try {
    const run = await discoverRun();
    const profile = await profileStore();
    if (profile) {
      try {
        const request = await signedRequest(profile, 'status', DEMO_ORIGIN, crypto.randomUUID(), run);
        const reply = await chrome.runtime.sendNativeMessage('app.authpass.demo', request);
        const status = await openReply(profile, request, reply);
        if (status.paired !== true || typeof status.locked !== 'boolean') throw Error();
        return connected(status.locked);
      } catch {
        // A stored key can outlive a disconnected or reset pairing.
        show('attention', 'Connection unconfirmed', 'Check your pairing',
          'Finish any open request in AuthPass, then check again. If you disconnected, choose Pair Chrome in the app.');
      }
    } else {
      show('setup', 'Set up autofill', 'Connect to AuthPass',
        'Choose Pair Chrome in the Mac app. Then select Compare codes here to link this Chrome profile.');
    }
    button.hidden = false;
  } catch (error) {
    if (error instanceof IncompatibleBridge) {
      show('attention', 'Update required', 'Incompatible versions',
        'Update the AuthPass preview app and extension, then check the connection again.');
    } else {
      show('attention', 'Not connected', 'AuthPass unavailable',
        'Open AuthPass Chrome Demo on your Mac. For first-time setup, choose Register helper in the app.');
    }
  } finally {
    button.disabled = button.hidden;
    retry.disabled = false;
  }
}

button.onclick = async () => {
  retry.disabled = button.disabled = true;
  try {
    await compare();
    connected();
  } catch {
    show('attention', 'Not connected', 'Try pairing again',
      'Pairing did not finish. Cancel any open request in AuthPass, then choose Pair Chrome in the app.');
    button.hidden = false;
    button.disabled = false;
  } finally {
    code.textContent = '';
    retry.disabled = false;
  }
};
retry.onclick = restore;
chrome.commands.getAll().then(commands => {
  const shortcut = commands.find(c => c.name === '_execute_action')?.shortcut;
  if (shortcut) {
    const keys = document.createElement('kbd');
    keys.textContent = shortcut;
    document.querySelector('#shortcut').replaceChildren('press ', keys);
  }
});
void restore();
