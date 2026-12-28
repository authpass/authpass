import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';

export async function checkDirectLaunch(host, id, screen) {
  for (const [caller, expected] of [['wrong', 64], [id, 77]]) {
    const child = spawn(host, ['chrome-extension://' + caller + '/'], {
      timeout: 8000, stdio: ['pipe', 'pipe', 'ignore'],
    });
    let bytes = 0;
    child.stdout.on('data', chunk => bytes += chunk.length);
    const [status] = await once(child, 'close');
    assert.equal(status, expected, 'Unexpected direct launch status');
    assert.equal(bytes, 0, 'Unexpected direct reply');
    assert.equal(screen(), 'idle', 'Unexpected chooser');
  }
  console.log('Rejected wrong extension and direct launch with pinned extension ID.');
}

// Chrome asks the helper to start AuthPass, which runs without the driver here.
export async function checkStart(site, copies, until) {
  assert.deepEqual(copies(), [], 'AuthPass still runs');
  // Chrome only notices the end of the helper if AuthPass didn't get its pipe.
  const start = `new Promise(resolve => {
    let reply;
    const port = chrome.runtime.connectNative('app.authpass.demo');
    port.onMessage.addListener(message => { reply = message; });
    port.onDisconnect.addListener(() => resolve(reply?.started === true));
    port.postMessage({ start: true });
  })`;
  assert.deepEqual(await site(`Promise.all([${start}, ${start}])`), [true, true], 'The helper did not start AuthPass');
  const started = copies();
  try {
    assert.equal(started.length, 1, 'Expected one copy of AuthPass');
    await until('started AuthPass', () => site('discoverRun().then(() => true, () => false)'));
    assert.equal(await site(start), true, 'The helper did not find AuthPass');
    assert.deepEqual(copies(), started, 'Started another copy of AuthPass');
  } finally {
    await endCopies(copies, until);
  }
  console.log('Started AuthPass once from Chrome');
}

// The driver only knows the copy that it started itself.
export async function endCopies(copies, until) {
  for (const pid of copies()) process.kill(pid);
  await until('end of AuthPass', () => !copies().length);
}

// Exercise the same pinned ID and a valid pairing offer from Chrome for Testing.
// A manifest lookup or launch error must not count as a host rejection.
export async function checkUntrustedBrowser(worker, driver, screen, until) {
  driver.write('start\nwait-for-chrome\n');
  await until('open pairing window', () => screen() === 'waiting');
  assert(await worker(`(async () => {
    const signing = await crypto.subtle.generateKey('Ed25519', false, ['sign', 'verify']);
    const box = await crypto.subtle.generateKey('X25519', false, ['deriveBits']);
    const offer = {
      run: crypto.randomUUID(),
      signing: encode(await crypto.subtle.exportKey('raw', signing.publicKey)),
      box: encode(await crypto.subtle.exportKey('raw', box.publicKey)),
    };
    const port = chrome.runtime.connectNative('app.authpass.demo');
    const rejected = new Promise(resolve => {
      port.onMessage.addListener(() => resolve(false));
      port.onDisconnect.addListener(() => {
        resolve(chrome.runtime.lastError?.message === 'Native host has exited.');
      });
    });
    port.postMessage(offer);
    return rejected;
  })()`), 'Expected the native host to reject the test browser');
  assert.equal(screen(), 'waiting', 'Unexpected chooser');
  console.log('Untrusted browser reached the host and was rejected.');
}

export async function checkPairing(site, page, worker, driver, screen, until, persist = false) {
  await until('setup page', () => site('typeof compare === "function" && !button.disabled'));
  await site('button.click(); true');
  await until('denied unsolicited pairing', () =>
    site('!button.disabled && /^(Pairing did not|AuthPass wasn)/.test(message.textContent)'));

  async function start() {
    driver.write('start\nwait-for-chrome\n');
    await until('app-initiated pairing', () => screen() === 'waiting');
    await site('button.click(); true');
    // Compare the rendered codes via the private test pipe, never the log.
    const code = await until('extension comparison', () => site('code.textContent'));
    // Version 0.4.0, used for the upgrade test, does not group the code.
    assert(/^[0-9A-F]{4} ?[0-9A-F]{4}$/.test(code), 'Unexpected comparison format');
    driver.write('compare ' + code.replace(' ', '') + '\n');
    await until('matching codes', () => screen() === 'matched');
  }
  async function approve(databases) {
    driver.write(databases + '\napprove\n');
    // Version 0.4.0, used for the upgrade test, does not ask about login fields.
    if (await site('typeof later === "undefined"')) {
      await until('encrypted pairing acknowledgement', () => site('!link.hidden'));
    } else {
      await until('question after pairing', () => site('!later.hidden && !everywhere.hidden && link.hidden'));
      await site('later.click(); true');
      assert(await site('later.hidden && everywhere.hidden && !link.hidden && !retry.hidden'));
      assert(await worker('fieldMatches().then(sites => !sites.includes(ALL_SITES))'), 'Declining granted access');
    }
    assert.equal(screen(), 'presence', 'Missing pairing authentication');
    assert(await worker('profileStore().then(p => !p.signing.extractable && !p.replies.extractable)'));
  }

  await start();
  if (persist) {
    await approve('personal');
    driver.write('every\nwait-every\n');
    await until('saved frequency', () => screen() === 'every');
    console.log('Saved Personal only with a check before every fill');
    return;
  }
  driver.write('approve\nstop\nwait-for-reset\n');
  await until('pairing cancellation', () => screen() === 'idle');
  await until('cancelled extension', () => site('!button.disabled && link.hidden'));
  await start();
  driver.write('personal\nsimulate deny\napprove\nwait-for-reset\n');
  await until('denied pairing', () => screen() === 'idle');
  await until('no pairing after denial', () => site('!button.disabled && link.hidden'));
  assert(await worker('profileStore().then(p => !p)'), 'Denied profile stored');
  console.log('Authentication failure cancelled pairing.');
  // Simulate an IndexedDB failure after the person approves. The original
  // profile keys still cannot open a chooser without the storage receipt.
  await start();
  await site(`globalThis.store = profileStore;
    profileStore = async profile => { globalThis.unsaved = profile; throw Error(); }; true`);
  driver.write('personal\napprove\n');
  await until('failed storage', () => site('!button.disabled && link.hidden && !!globalThis.unsaved'));
  assert(await site(`(async () => {
    profileStore = store;
    const request = await signedRequest(unsaved, 'both');
    delete globalThis.unsaved;
    return chrome.runtime.sendNativeMessage('app.authpass.demo', request)
      .then(() => false, error => error.message === 'Native host has exited.');
  })()`), 'Unstored profile received a reply');
  driver.write('stop\nwait-for-reset\n');
  await until('reset after failed storage', () => screen() === 'idle');
  console.log('Blocked access after profile storage failed.');
  await start();
  await approve('personal');
  // Tightening takes effect without a prompt, even inside the fresh window.
  driver.write('every\nwait-every\nsimulate hold\n');
  await until('every fill selected', () => screen() === 'simulated');
  await worker(`(async () => {
    globalThis.oldProfile = await profileStore();
    globalThis.scopedPort = chrome.runtime.connectNative('app.authpass.demo');
    globalThis.scopedResult = new Promise(resolve => {
      scopedPort.onMessage.addListener(() => resolve(false));
      scopedPort.onDisconnect.addListener(() => resolve(true));
    });
    scopedPort.postMessage(await signedRequest(oldProfile, 'both'));
  })()`);
  await until('scoped chooser', () => screen() === 'prompt');
  driver.write('check-personal\n');
  await until('Personal only', () => screen() === 'scoped');
  driver.write('personal@example.com\n');
  await until('pending check before every fill', () => screen() === 'presence');
  driver.write('disconnect\nwait-for-reset\n');
  await until('revocation', () => screen() === 'idle');
  assert(await worker('scopedResult'), 'Revoked chooser replied');
  console.log('Required app initiation, matching codes and consent. Scoped to Personal and revoked mid-fill.');

  await page('Page.reload');
  await until('fresh setup page', () => site('typeof button !== "undefined" && !button.disabled'));
  await start();
  await approve('personal\nwork');
  driver.write('simulate deny\n');
  await until('ready to deny setting change', () => screen() === 'simulated');
  driver.write('never\n');
  await until('fresh check to loosen policy', () => screen() === 'presence');
}

export async function checkBridge(worker, driver, screen, until) {
  // Give each probe its own CDP timeout. Keep signed data inside Chrome
  // and return only a fixed diagnostic, never the message or its reply.
  const cases = {
    discovery: '{ discover: true, extra: true }',
    pairing: '{ discover: true, pairing: 1 }',
    unsigned: "{ origin: DEMO_ORIGIN, run: await discoverRun(), step: 'both' }",
    revoked: "await signedRequest(oldProfile, 'both')",
    signature: "await signedRequest({ ...profile, signing: oldProfile.signing }, 'both')",
    origin: "await signedRequest(profile, 'both', 'https://other.example.com')",
    step: "await signedRequest(profile, 'other')",
    modified: "await valid().then(r => ({ ...r, body: r.body.replace('both', 'username') }))",
    extra: '{ ...await valid(), extra: true }',
    oversized: "{ ...await valid(), body: 'x'.repeat(1025) }",
  };
  for (const [name, expression] of Object.entries(cases)) {
    const failure = await worker(`(async () => {
      const profile = await profileStore();
      const valid = () => signedRequest(profile, 'both');
      const message = ${expression};
      const port = chrome.runtime.connectNative('app.authpass.demo');
      return new Promise(resolve => {
        port.onMessage.addListener(() => resolve('unexpected reply'));
        port.onDisconnect.addListener(() => {
          const error = chrome.runtime.lastError?.message;
          if (error === 'Native host has exited.') return resolve(null);
          resolve(error === 'Error when communicating with the native messaging host.'
            ? 'transport error' : 'unexpected disconnect');
        });
        port.postMessage(message);
      });
    })()`).catch(error => {
      throw new Error('Failed invalid request probe: ' + name, { cause: error });
    });
    assert.equal(failure, null, 'Expected host exit for ' + name);
  }
  assert.equal(screen(), 'presence', 'Unexpected chooser');
  await worker(`(async () => {
    globalThis.recorded = await signedRequest(await profileStore(), 'both');
    globalThis.probe = chrome.runtime.connectNative('app.authpass.demo');
    probe.postMessage(recorded);
  })()`);
  await until('bridge probe', () => screen() === 'prompt');
  await worker('probe.disconnect(); delete globalThis.probe');
  await until('withdrawal on disconnect', () => screen() === 'idle');
  assert(await worker(`chrome.runtime.sendNativeMessage('app.authpass.demo', recorded)
    .then(() => false, error => error.message === 'Native host has exited.')`), 'Replay accepted');
  // Test response binding with a cancellation so no field values are involved.
  await worker(`(async () => {
    const profile = await profileStore();
    const request = await signedRequest(profile, 'both');
    globalThis.bound = chrome.runtime.sendNativeMessage('app.authpass.demo', request)
      .then(async reply => {
        const plain = await openReply(profile, request, reply);
        const refused = (who, what) => openReply(who, what, reply).then(() => false, () => true);
        return Object.keys(plain).length === 0 &&
          await refused(oldProfile, request) && await refused(profile, recorded);
      });
  })()`);
  await until('encrypted cancellation probe', () => screen() === 'prompt');
  driver.write('cancel\n');
  assert(await worker('bound'), 'Reply was not bound to the profile and request');
  await until('cancelled chooser', () => screen() === 'idle');
  console.log('Rejected stale keys, invalid messages, replay and mismatched replies.');
}
