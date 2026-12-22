import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtemp, rm } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { withChrome } from '../../../authpass/_tools/s11/chrome.mjs';

// This profile has no registered host. Verify the actual upload archive
// before its first installation under a Chrome Web Store identity.
const [chrome, scratch] = process.argv.slice(2);
const root = await mkdtemp(join(resolve(scratch), 'store-check-'));
try {
  const name = execFileSync(process.execPath, [join(import.meta.dirname, 'package.mjs'), root],
    { encoding: 'utf8' }).trim();
  const path = join(root, 'extension');
  execFileSync('unzip', ['-q', join(root, name), '-d', path]);
  await withChrome(chrome, root, async (_, product, api) => {
    const { id } = await api.send('Extensions.loadUnpacked', { path });
    const { targetInfos } = await api.send('Target.getTargets');
    const page = await api.attach(targetInfos.find(t => t.type === 'page' && t.url === 'about:blank').targetId);
    const url = 'chrome-extension://' + id + '/pair.html';
    const { errorText } = await page('Page.navigate', { url });
    assert(!errorText);
    for (const width of [1280, 640, 320]) {
      await page('Emulation.setDeviceMetricsOverride', {
        width, height: 800, deviceScaleFactor: 1, mobile: false,
      });
      let ready = false;
      for (let i = 0; i < 80 && !ready; i++) {
        const { result } = await page('Runtime.evaluate', {
          expression: `document.readyState === 'complete' && typeof retry !== 'undefined' &&
            !retry.disabled && button.hidden && link.hidden && title.textContent === 'AuthPass unavailable' &&
            !chrome.runtime.getManifest().key && document.documentElement.scrollWidth <= innerWidth &&
            [...document.images].every(img => img.naturalWidth > 0)`,
        });
        ready = result.value === true;
        if (!ready) await delay(50);
      }
      assert(ready, 'Check setup without the companion app at ' + width + 'px');
    }
    console.log(product + ' loaded the store package and displayed connection help');
  }, { args: ['--enable-unsafe-extension-debugging'] });
} finally {
  await rm(root, { recursive: true, force: true, maxRetries: 3 });
}
