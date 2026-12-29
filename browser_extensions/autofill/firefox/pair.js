const button = document.querySelector('#pair');
const retry = document.querySelector('#retry');
const code = document.querySelector('output');
const state = document.querySelector('#state');
document.querySelector('#version').textContent = 'Firefox preview · ' + browser.runtime.getManifest().version;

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
      'Click AuthPass in the toolbar on a sign-in page.' +
      (status.locked ? ' AuthPass will ask you to unlock first.' : ''));
  } catch {
    button.hidden = false;
    show('attention', 'Connection unconfirmed', 'Check your pairing',
      'Open the desktop preview, select Firefox and choose Pair browser. Compare the codes again if needed.');
  } finally {
    code.textContent = '';
    retry.hidden = false;
    button.disabled = retry.disabled = false;
  }
}

button.onclick = () => check(true);
retry.onclick = () => check(false);
void check(false);
