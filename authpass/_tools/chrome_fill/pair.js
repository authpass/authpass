const button = document.querySelector('button');
const code = document.querySelector('output');
const message = document.querySelector('#status');
const link = document.querySelector('a');
const retry = document.querySelector('#retry');
const title = document.querySelector('h1');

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
  message.textContent = 'Only if both codes match, select databases and confirm in AuthPass.';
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
  title.textContent = locked ? 'AuthPass locked' : 'Chrome connected';
  button.hidden = true;
  message.textContent = locked
    ? 'Request a fill and unlock in AuthPass to choose an account.'
    : 'Choose accounts in AuthPass when prompted.';
  link.href = DEMO_ORIGIN + '/';
  link.hidden = false;
}

// A local key alone does not mean the app still authorizes this profile.
async function restore() {
  retry.disabled = button.disabled = true;
  button.hidden = link.hidden = true;
  title.textContent = 'Checking AuthPass…';
  message.textContent = '';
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
        title.textContent = 'Check pairing';
        message.textContent = 'Finish any pending request and check again. If disconnected, start Pair Chrome in AuthPass.';
      }
    } else {
      title.textContent = 'Pair this Chrome profile';
      message.textContent = 'Click Pair Chrome in AuthPass, then compare the codes in both windows.';
    }
    button.hidden = false;
  } catch {
    title.textContent = 'AuthPass unavailable';
    message.textContent = 'Open AuthPass Chrome Demo. If needed, register the helper there, then check the connection again.';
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
    message.textContent = 'Pairing did not finish. Cancel or disconnect in AuthPass and start again there.';
    button.disabled = false;
  } finally {
    code.textContent = '';
    retry.disabled = false;
  }
};
retry.onclick = restore;
chrome.commands.getAll().then(commands => {
  const shortcut = commands.find(c => c.name === '_execute_action')?.shortcut;
  document.querySelector('#shortcut').textContent = shortcut
    ? 'Fill shortcut · ' + shortcut
    : 'Set a fill shortcut in chrome://extensions/shortcuts.';
});
void restore();
