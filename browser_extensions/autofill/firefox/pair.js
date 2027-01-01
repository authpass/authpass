const button = document.querySelector('#pair');
const retry = document.querySelector('#retry');
const code = document.querySelector('output');
const state = document.querySelector('#state');
const manifest = browser.runtime.getManifest();
document.querySelector('#version').textContent = 'Firefox · ' + manifest.version;
if (manifest.name.endsWith('(Preview)')) {
  document.querySelector('#install').textContent =
    'Temporary test build. Use a disposable Firefox profile and made-up logins only.';
}

function show(kind, label, heading, detail) {
  state.dataset.state = kind;
  state.textContent = label;
  document.querySelector('h1').textContent = heading;
  document.querySelector('#status').textContent = detail;
}

async function check(pair) {
  button.disabled = retry.disabled = true;
  button.hidden = retry.hidden = false;
  try {
    if (pair) await compare();
    const profile = await profileStore();
    if (!profile) {
      show('setup', 'Set up autofill', 'Connect to AuthPass',
        'Choose Pair browser in AuthPass, then click Compare codes here.');
      return;
    }
    const status = await pairingStatus(profile);
    button.hidden = true;
    show('connected', 'Connected to AuthPass', 'Ready to fill',
      'Click AuthPass in the toolbar or in a sign-in field on a site you enabled.' +
      (status.locked ? ' AuthPass will ask you to unlock first.' : ''));
  } catch {
    button.hidden = false;
    show('attention', 'Connection unconfirmed', 'Check your pairing',
      'Open AuthPass, choose Settings → AutoFill and select Firefox. Choose Pair browser and compare the codes again if needed.');
  } finally {
    code.textContent = '';
    retry.hidden = false;
    button.disabled = retry.disabled = false;
  }
}

button.onclick = () => check(true);
retry.onclick = () => check(false);
void check(false);
