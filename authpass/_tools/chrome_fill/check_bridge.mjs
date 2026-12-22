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

// Exercise the same pinned ID and a valid request from Chrome for Testing.
// A manifest lookup or launch error must not count as a host rejection.
export async function checkUntrustedBrowser(worker, screen) {
  assert(await worker(`new Promise(resolve => {
    const port = chrome.runtime.connectNative('app.authpass.demo');
    port.onMessage.addListener(() => resolve(false));
    port.onDisconnect.addListener(() => {
      resolve(chrome.runtime.lastError?.message === 'Native host has exited.');
    });
    port.postMessage({ origin: DEMO_ORIGIN, run: DEMO_RUN, step: 'both' });
  })`), 'Expected the native host to reject the test browser');
  assert.equal(screen(), 'idle', 'Unexpected chooser');
  console.log('Untrusted browser reached the host and was rejected.');
}

// Only Chrome can start the chooser bridge. Exercise the protocol from the
// disposable extension worker and return booleans only.
export async function checkBridge(worker, screen, until) {
  assert(await worker(`(async () => {
    const request = { origin: DEMO_ORIGIN, run: DEMO_RUN, step: 'both' };
    for (const invalid of [
      { ...request, run: 'stale' }, { ...request, origin: 'https://other.example.com' },
      { ...request, step: 'other' }, { ...request, extra: true }, { ...request, run: 'x'.repeat(1025) },
    ]) {
      const port = chrome.runtime.connectNative('app.authpass.demo');
      const rejected = new Promise(resolve => {
        port.onMessage.addListener(() => resolve(false));
        port.onDisconnect.addListener(() => {
          resolve(chrome.runtime.lastError?.message === 'Native host has exited.');
        });
      });
      port.postMessage(invalid);
      if (!await rejected) return false;
    }
    return true;
  })()`), 'Expected the native host to exit without replying to an invalid request');
  assert.equal(screen(), 'idle', 'Unexpected chooser');
  await worker(`globalThis.probe = chrome.runtime.connectNative('app.authpass.demo');
    probe.postMessage({ origin: DEMO_ORIGIN, run: DEMO_RUN, step: 'both' }); true`);
  await until('bridge probe', () => screen() === 'prompt');
  await worker('probe.disconnect(); delete globalThis.probe');
  await until('withdrawal on disconnect', () => screen() === 'idle');
  console.log('Rejected invalid messages and withdrew on port close.');
}
