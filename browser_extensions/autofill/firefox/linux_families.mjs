import assert from 'node:assert/strict';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { withChrome } from '../../../authpass/_tools/s11/chrome.mjs';
import { until } from './marionette.mjs';

// Probe only public discovery. Both real browsers launch their own helper.
// A missing browser, invalid manifest or launch failure cannot count as a
// refusal. AuthPass must identify the other executable on the live socket.
export async function checkFamilies(kit, scratch, evaluate, write, wait) {
  const name = 'app.authpass.demo.json';
  const registration = JSON.parse(readFileSync(join(kit, name)));
  assert.equal(registration.path, 'authpass-bridge');
  registration.path = join(kit, registration.path);
  const probe = ".runtime.sendNativeMessage('app.authpass.demo', {discover:true})" +
    ".then(reply => reply?.run ?? 'unexpected', () => null)";
  const firefox = () => evaluate('return window.browser' + probe);
  const run = await firefox();
  assert(typeof run === 'string' && run.length === 36, 'Firefox discovery failed');
  await withChrome('/opt/google/chrome/chrome', scratch, async (_, product, { send, attach }) => {
    const { id } = await send('Extensions.loadUnpacked', { path: join(kit, 'extension') });
    assert.deepEqual(registration.allowed_origins, ['chrome-extension://' + id + '/']);
    const target = await until('Chrome extension', async () =>
      (await send('Target.getTargets')).targetInfos.find(t =>
        t.type === 'service_worker' && t.url.startsWith('chrome-extension://' + id + '/')));
    const worker = await attach(target.targetId);
    async function chrome() {
      const { result, exceptionDetails } = await worker('Runtime.evaluate', {
        expression: 'chrome' + probe, awaitPromise: true, returnByValue: true,
      });
      assert(!exceptionDetails, 'Chrome discovery failed');
      return result.value;
    }

    write('select-chrome');
    await wait('select-chrome');
    assert(await chrome() === run, 'Chrome did not reach the same app');
    assert.equal(await firefox(), null);
    await wait('rejected-other-helper');
    write('select-firefox');
    await wait('select-firefox');
    assert(await firefox() === run, 'Firefox did not reach the same app');
    assert.equal(await chrome(), null);
    await wait('rejected-other-helper');
    console.log(product, 'and Firefox helpers rejected in both wrong-family cases');
  }, {
    args: ['--enable-unsafe-extension-debugging'],
    prepare(profile) {
      const hosts = join(profile, 'NativeMessagingHosts');
      mkdirSync(hosts);
      writeFileSync(join(hosts, name), JSON.stringify(registration), { flag: 'wx' });
    },
  });
}
