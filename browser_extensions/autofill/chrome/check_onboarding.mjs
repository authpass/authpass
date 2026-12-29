// Isolated browser profile, no paired account. Use only a scratch directory.
import assert from 'node:assert/strict';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { withChrome } from '../../../authpass/_tools/s11/chrome.mjs';
import { assemble, readManifest } from './extension_key.mjs';

const [executable, scratch, name, screenshot] = process.argv.slice(2);
assert(['Chrome', 'Brave', 'Microsoft Edge'].includes(name));
const root = await mkdtemp(join(scratch, 'onboarding-'));
try {
  const path = join(root, 'extension');
  const manifest = readManifest();
  // A test ID cannot reach the installed host.
  delete manifest.key;
  assemble(path, manifest);
  await withChrome(executable, root, async (_, product, api) => {
    const { id } = await api.send('Extensions.loadUnpacked', { path });
    const url = 'chrome-extension://' + id + '/pair.html';
    const { targetId } = await api.send('Target.createTarget', { url });
    const page = await api.attach(targetId);
    await page('Emulation.setDeviceMetricsOverride', {
      width: 1120, height: 900, deviceScaleFactor: 1, mobile: false,
    });
    for (let attempt = 0; attempt < 120; attempt++) {
      const { result } = await page('Runtime.evaluate', {
        expression: `document.readyState === 'complete' && typeof retry !== 'undefined' && !retry.disabled &&
          [document.title, document.querySelector('#version').textContent, message.textContent,
           ...Array.from(document.querySelectorAll('[data-browser]'), el => el.textContent)]`,
        returnByValue: true,
      });
      if (Array.isArray(result.value)) {
        if (screenshot) {
          const { data } = await page('Page.captureScreenshot');
          await writeFile(screenshot, Buffer.from(data, 'base64'));
        }
        const [title, version, help, ...labels] = result.value;
        assert.equal(title, 'AuthPass for ' + name);
        assert.equal(version, name + ' · ' + manifest.version);
        assert(help.includes('select ' + name + ' and choose Pair browser'));
        assert(labels.length > 4 && labels.every(label => label === name));
        console.log(product + ' verified ' + name + ' pairing instructions');
        return;
      }
      await delay(100);
    }
    assert.fail('Pairing page did not finish loading');
  }, { args: ['--enable-unsafe-extension-debugging'] });
} finally {
  await rm(root, { recursive: true, force: true, maxRetries: 5 });
}
