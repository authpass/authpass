const button = document.querySelector('button');
const code = document.querySelector('output');
const message = document.querySelector('#status');
const link = document.querySelector('a');

async function compare() {
  const signing = await crypto.subtle.generateKey('Ed25519', false, ['sign', 'verify']);
  const box = await crypto.subtle.generateKey('X25519', false, ['deriveBits']);
  const hello = {
    run: DEMO_RUN,
    signing: encode(await crypto.subtle.exportKey('raw', signing.publicKey)),
    box: encode(await crypto.subtle.exportKey('raw', box.publicKey)),
  };
  const { app } = await chrome.runtime.sendNativeMessage('app.authpass.demo', hello);
  const peer = await crypto.subtle.importKey('raw', decode(app), 'X25519', false, []);
  const shared = await crypto.subtle.deriveBits({ name: 'X25519', public: peer }, box.privateKey, 256);
  const key = await crypto.subtle.importKey('raw', shared, 'HKDF', false, ['deriveBits', 'deriveKey']);
  const salt = bytes(['AuthPass demo 1', DEMO_RUN, app, hello.signing, hello.box].join('\n'));
  const params = label => ({ name: 'HKDF', hash: 'SHA-256', salt, info: bytes(label) });
  const replies = await crypto.subtle.deriveKey(params('replies'), key,
    { name: 'AES-GCM', length: 256 }, false, ['decrypt']);
  const comparison = await crypto.subtle.deriveBits(params('compare'), key, 256);
  code.textContent = [...new Uint8Array(comparison, 0, 4)]
    .map(b => b.toString(16).padStart(2, '0')).join('').toUpperCase();
  message.textContent = 'Only if both codes match, select databases and confirm in AuthPass.';
  const profile = { app, replies, signing: signing.privateKey };
  const proof = await signedRequest(profile, 'pair');
  const reply = await chrome.runtime.sendNativeMessage('app.authpass.demo', proof);
  const { challenge } = await openReply(profile, proof, reply);
  if (typeof challenge !== 'string') throw Error();
  await profileStore(profile);
  const stored = await profileStore();
  const receipt = await signedRequest(stored, 'stored', DEMO_ORIGIN, challenge);
  const result = await chrome.runtime.sendNativeMessage('app.authpass.demo', receipt);
  if ((await openReply(stored, receipt, result)).paired !== true) throw Error();
}

function connected() {
  document.querySelector('h1').textContent = 'Chrome connected';
  button.hidden = true;
  message.textContent = 'Choose accounts in AuthPass. Unlock there when prompted.';
  link.href = DEMO_ORIGIN + '/';
  link.hidden = false;
}

// A local key alone does not mean the app still authorizes this profile.
async function restore() {
  try {
    const profile = await profileStore();
    if (!profile) return;
    const request = await signedRequest(profile, 'status');
    const reply = await chrome.runtime.sendNativeMessage('app.authpass.demo', request);
    if ((await openReply(profile, request, reply)).paired !== true) throw Error();
    connected();
  } catch {
    message.textContent = 'Connection unavailable. Check AuthPass, then reload or start a new pairing there.';
  } finally {
    button.disabled = button.hidden;
  }
}

button.onclick = async () => {
  button.disabled = true;
  try {
    await compare();
    connected();
  } catch {
    message.textContent = 'Pairing did not finish. Cancel or disconnect in AuthPass and start again there.';
    button.disabled = false;
  } finally {
    code.textContent = '';
  }
};
void restore();
