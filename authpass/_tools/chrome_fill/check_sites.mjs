// Standalone permission test. No native registration, website accounts or
// credentials. Approve the accounts.example.com prompt, then the one for all
// websites. Both apply only to the disposable test profile.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtemp, rm } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { withChrome } from '../s11/chrome.mjs';
import { withSample } from './sample.mjs';

const [chrome, scratch] = process.argv.slice(2);
const root = await mkdtemp(join(resolve(scratch), 'field-test-'));
const extension = join(root, 'extension');
const url = 'https://accounts.example.com/';
const subdomain = 'https://sub.accounts.example.com/';

async function until(page, expression, description) {
  for (let tries = 0; tries < 200; tries++) {
    const { result } = await page('Runtime.evaluate', { expression, awaitPromise: true });
    if (result.value === true) return;
    await delay(100);
  }
  throw Error('Timed out waiting for ' + description);
}

async function exercise(_, product, api) {
  const { id } = await api.send('Extensions.loadUnpacked', { path: extension });
  const { targetInfos } = await api.send('Target.getTargets');
  const page = await api.attach(targetInfos.find(t => t.url === 'about:blank').targetId);
  const options = await api.attach((await api.send('Target.createTarget', {
    url: 'chrome-extension://' + id + '/pair.html',
  })).targetId);
  const button = 'document.querySelector("button[aria-label]")';
  async function visit(address, offered) {
    await page('Page.bringToFront');
    await page('Page.navigate', { url: address });
    await until(page, 'location.href === ' + JSON.stringify(address) +
      ' && document.readyState === "complete" && typeof submissions === "number"', 'loopback page');
    await page('Runtime.evaluate', { expression: 'form.elements[0].focus()' });
    await until(page, 'Boolean(' + button + ') === ' + offered, 'expected field button state');
  }
  await visit(url, false);
  await options('Page.bringToFront');
  await until(options, 'typeof siteInput !== "undefined" && !retry.disabled', 'settings');
  console.log(product + ' ready. Approve the accounts.example.com prompt in the test profile.');
  await options('Runtime.evaluate', {
    userGesture: true,
    expression: 'siteInput.value = "accounts.example.com"; siteForm.requestSubmit()',
  });
  await until(options, 'siteStatus.textContent.startsWith("Site added") && siteList.children.length === 1',
    'Chrome site access');
  await visit(subdomain, false);
  await visit('https://accounts.example.com:8444/', false);
  await visit(url, true);
  await page('Runtime.evaluate', { expression: button + '.click()' });
  await until(page, 'Boolean(' + button + ') && inputs === 0 && submissions === 0', 'ignored scripted click');
  await options('Runtime.evaluate', { expression: 'siteList.querySelector("button").click()' });
  await until(options, 'siteStatus.textContent.startsWith("Site removed") && !siteList.children.length',
    'access removal');
  await until(page, '!' + button, 'removal on the open page');
  await page('Runtime.evaluate', { expression: 'form.elements[1].focus()' });
  await until(page, '!' + button, 'no offer on refocus');
  await visit(url, false);
  console.log('Verified exact-site grant, subdomain and port exclusion, and removal before and after reload');

  await options('Page.bringToFront');
  await options('Runtime.evaluate', {
    userGesture: true,
    expression: 'siteInput.value = "accounts.example.com"; siteForm.requestSubmit()',
  });
  await until(options, 'siteStatus.textContent.startsWith("Site added")', 'the single site again');
  console.log('Approve the prompt for all websites.');
  await options('Runtime.evaluate', { expression: 'askEverywhere()' });
  await options('Runtime.evaluate', { userGesture: true, expression: 'everywhere.click()' });
  await until(options, 'allSites.checked && singleSites.hidden && everywhere.hidden && later.hidden && ' +
    'state.dataset.state === "connected" && message.textContent.startsWith("AuthPass now appears")', 'access to all sites');
  await visit(url, true);
  await visit('https://accounts.example.com:8444/', false);
  await visit(subdomain, true);
  await options('Page.bringToFront');
  await options('Runtime.evaluate', { userGesture: true, expression: 'allSites.click()' });
  await until(options, '!allSites.checked && !singleSites.hidden && siteList.children.length === 1 && ' +
    'siteStatus.textContent.startsWith("Off for all")', 'the single site after turning off all sites');
  await until(page, '!' + button, 'removal on the open subdomain');
  await visit(subdomain, false);
  await visit(url, true);
  console.log('Verified the question, access to all sites, port exclusion, and the single site left after turning it off');
}

try {
  const origin = execFileSync(process.execPath, [
    resolve(import.meta.dirname, '../../../browser_extensions/autofill/chrome/extension_key.mjs'),
    join(root, 'public.der'), extension, '--chooser-smoke',
  ], { encoding: 'utf8' }).trim();
  assert.match(origin, /^chrome-extension:\/\/[a-p]{32}\/$/);
  await withSample(root, true, (_, args) => withChrome(chrome, root, exercise, {
    headed: true, args: [...args, '--enable-unsafe-extension-debugging'],
  }));
} finally {
  await rm(root, { recursive: true, force: true, maxRetries: 5 });
}
