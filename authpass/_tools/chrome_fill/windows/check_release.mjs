// Installed app, machine-wide Chrome Stable and a disposable, unpaired
// profile. No fixture permissions or simulated authentication in this test.
import assert from 'node:assert/strict';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { assemble, readManifest, storeId } from '../../../../browser_extensions/autofill/chrome/extension_key.mjs';
import { withChrome } from '../../s11/chrome.mjs';

const [chrome, work, mode] = process.argv.slice(2);
const extension = join(work, 'review-extension');
const manifest = readManifest();
assemble(extension, manifest);
await withChrome(chrome, work, async (_, product, { send, attach }) => {
  const { id } = await send('Extensions.loadUnpacked', { path: extension });
  assert.equal(id, storeId);
  const url = 'chrome-extension://' + id + '/' + manifest.background.service_worker;
  let start = mode === '--start';
  for (let attempt = 0; attempt < 120; attempt++) {
    const { targetInfos } = await send('Target.getTargets');
    const worker = targetInfos.find(t => t.type === 'service_worker' && t.url === url);
    if (worker) {
      const session = await attach(worker.targetId);
      if (start) {
        const reply = await session('Runtime.evaluate', {
          expression: 'typeof startApp === "function" && startApp().then(() => true)',
          awaitPromise: true, returnByValue: true,
        });
        // Edge can announce the service worker before its script runs.
        // Only wait for readiness. Never retry a failed launch.
        if (reply.result.value === false) {
          await delay(100);
          continue;
        }
        assert.equal(reply.result.value, true, 'Browser could not start AuthPass');
        start = false;
        console.log(product + ' launched AuthPass');
      }
      const { result } = await session('Runtime.evaluate', {
        expression: 'typeof discoverRun === "function" && discoverRun().then(() => true)',
        awaitPromise: true, returnByValue: true,
      });
      if (result.value === true) {
        console.log(product + ' discovered the installed AuthPass bridge');
        return;
      }
    }
    await delay(100);
  }
  assert.fail('Could not discover the installed AuthPass bridge');
}, { headed: true, args: ['--enable-unsafe-extension-debugging'] });
