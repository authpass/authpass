// Render the Store screenshots from the packaged client in a temporary
// profile. There is no desktop app, pairing key, code or account involved.
// The connected state calls the options page's own function for that state.
import assert from 'node:assert/strict';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { withChrome } from '../../../authpass/_tools/s11/chrome.mjs';
import { assemble, readManifest } from './extension_key.mjs';

const [chrome, output] = process.argv.slice(2);
const out = resolve(output);
await mkdir(out, { recursive: true });
const root = await mkdtemp(join(out, 'shots-'));
const testPage = 'https://web.authpass.app/autofill-test.html';

async function until(page, expression, description) {
  for (let tries = 0; tries < 200; tries++) {
    const { result } = await page('Runtime.evaluate', { expression });
    if (result.value === true) return;
    await delay(50);
  }
  throw Error('Timed out waiting for ' + description);
}

try {
  const extension = join(root, 'extension');
  const manifest = readManifest();
  // Stand in for choosing Add site, which needs a person to approve.
  manifest.host_permissions = ['https://web.authpass.app/*'];
  assemble(extension, manifest);
  await withChrome(chrome, root, async (_, product, api) => {
    const { id } = await api.send('Extensions.loadUnpacked', { path: extension });
    const { targetInfos } = await api.send('Target.getTargets');
    const page = await api.attach(targetInfos.find(t => t.type === 'page' && t.url === 'about:blank').targetId);
    await page('Emulation.setDeviceMetricsOverride', {
      width: 1280, height: 800, deviceScaleFactor: 1, mobile: false,
    });
    async function capture(name) {
      const { data } = await page('Page.captureScreenshot', { format: 'png' });
      await writeFile(join(out, name + '.png'), Buffer.from(data, 'base64'), { flag: 'wx' });
    }
    await page('Page.navigate', { url: 'chrome-extension://' + id + '/pair.html' });
    await until(page, `document.readyState === 'complete' && typeof retry !== 'undefined' && !retry.disabled &&
      [...document.images].every(img => img.naturalWidth)`, 'the options page');
    // Hide the scratch grant. Someone installing the extension has no sites.
    // The page can check the connection again at any time before that.
    await until(page, `!retry.disabled && (() => {
      siteList.replaceChildren();
      allSites.checked = singleSites.hidden = false;
      pin.hidden = get.hidden = true;
      connected();
      return true;
    })()`, 'an idle page');
    await until(page, `state.dataset.state === 'connected' && link.href === ${JSON.stringify(testPage)}`,
      'the connected state');
    await capture('connected');
    await page('Runtime.evaluate', {
      expression: `link.hidden = true; button.hidden = button.disabled = false;
        show('setup', 'Set up autofill', 'Connect to AuthPass',
          'First choose Settings → AutoFill → Pair Chrome in AuthPass (Preferences → Chrome autofill in version 1.10.0). Then click Compare codes here.')`,
    });
    await capture('connect');

    await page('Page.navigate', { url: testPage });
    await until(page, `location.href === ${JSON.stringify(testPage)} && document.readyState === 'complete' &&
      document.forms.length === 1`, 'the test page');
    await page('Page.bringToFront');
    await page('Runtime.evaluate', { expression: 'document.forms[0].elements[0].focus()' });
    await until(page, `document.querySelector('button[aria-label] img')?.naturalWidth === 32`, 'the field button');
    const { result } = await page('Runtime.evaluate', {
      expression: `[...document.querySelectorAll('input')].every(input => !input.value)`,
    });
    assert.equal(result.value, true, 'Never publish a filled form');
    await capture('fill');
    console.log(product + ' rendered connect, connected and fill in ' + out);
  }, { args: ['--enable-unsafe-extension-debugging'] });
} finally {
  await rm(root, { recursive: true, force: true, maxRetries: 3 });
}
