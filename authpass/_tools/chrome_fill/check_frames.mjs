// Runs the real extension in headless Chrome on made-up pages that embed each
// other. Shows what Chrome reports about frames, and what the extension makes
// of it. Needs no AuthPass or pairing: a stand-in in the worker records each
// request and answers it.
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { assemble, readManifest } from '../../../browser_extensions/autofill/chrome/extension_key.mjs';
import { withChrome } from '../s11/chrome.mjs';
import { embed, embedding, withSample } from './sample.mjs';

const [chrome, scratch] = process.argv.slice(2);
const root = await mkdtemp(join(resolve(scratch), 'frames-test-'));

const top = 'https://www.example.com';
const accounts = 'https://accounts.example.com';
const sso = 'https://sso.example.com';
const other = 'https://www.example.org';
const inside = (outer, ...frames) => outer + embedding(...frames);
const page = (outer, src, attributes) => inside(outer, { src, ...attributes });
const both = (origin, ...above) => ({ step: 'both', origin, above });

// What the toolbar asks AuthPass for, if anything.
const cases = [
  ['another host of the site', page(top, accounts + '/'), both(accounts, top)],
  ['the same origin', page(top, top + '/'), both(top, top)],
  ['a page in a page', page(top, page(sso, accounts + '/')), both(accounts, sso, top)],
  ['a code', page(top, accounts + '/code'), { step: 'code', origin: accounts, above: [top] }],
  ['a page beside another site', inside(top, { src: other + '/' }, { src: accounts + '/' }), both(accounts, top)],
  ['a sandbox that keeps the origin', page(top, accounts + '/', { sandbox: 'allow-scripts allow-same-origin' }),
    both(accounts, top)],
  // Only AuthPass knows that these are different customers, and refuses.
  ['a shared host', page('https://one.github.io', 'https://two.github.io/'),
    both('https://two.github.io', 'https://one.github.io')],
  ['another site', page(top, other + '/')],
  ['a page inside another site', page(other, accounts + '/')],
  ['the same site inside another one', page(top, page(other, accounts + '/'))],
  ['a page without encryption', page('http://plain.example.com', accounts + '/')],
  ['a sandbox', page(top, accounts + '/', { sandbox: 'allow-scripts' })],
  ['a page inside a sandbox', page(top, page(sso, accounts + '/'), { sandbox: 'allow-scripts' })],
  ['a document without an address', inside(top, { srcdoc: '<form method=post><input autocomplete=username>' +
    '<input type=password></form>' })],
  ['a tiny frame', page(top, accounts + '/', { width: 1, height: 1 })],
  ['a hidden frame', page(top, accounts + '/', { style: 'display:none' })],
  ['two forms', inside(top, { src: accounts + '/' }, { src: sso + '/' })],
];

async function until(label, probe) {
  for (let i = 0; i < 200; i++) {
    const value = await probe();
    if (value) return value;
    await delay(25);
  }
  throw Error('Timeout waiting for ' + label);
}

async function withExtension(name, hosts, args, run) {
  const directory = join(root, name);
  const manifest = readManifest();
  // Stands in for access that a person allows in Chrome.
  manifest.host_permissions = hosts;
  assemble(directory, manifest);
  await withChrome(chrome, root, async (_, product, api) => {
    const target = await until('first tab', async () =>
      (await api.send('Target.getTargets')).targetInfos.find(t => t.type === 'page'));
    const { id } = await api.send('Extensions.loadUnpacked', { path: directory });
    const find = url => async () => (await api.send('Target.getTargets')).targetInfos.find(t => t.url.startsWith(url));
    // The extension opens its page after the installation.
    await until('setup page', find('chrome-extension://' + id + '/pair.html'));
    const extension = await api.attach((await until('worker',
      find('chrome-extension://' + id + '/worker'))).targetId);
    const tab = await api.attach(target.targetId);
    async function worker(expression) {
      const { result, exceptionDetails } = await extension('Runtime.evaluate',
        { expression, returnByValue: true, awaitPromise: true });
      assert(!exceptionDetails, exceptionDetails?.exception?.description);
      return result.value;
    }
    await worker(`{
      globalThis.asked = [];
      profileStore = async () => ({ app: 'sample' });
      discoverRun = async () => 'run';
      signedRequest = async (_, step, origin, nonce, run, above, options) => {
        if (step === 'username') globalThis.usernameNonce = nonce;
        asked.push({ step, origin, above, options });
        return { step };
      };
      // The extension also asks for this a second after each fill.
      pairingStatus = async () => ({ paired: true, locked: false, newLogin: true, splitLogin: true,
        saveKey: encode(new Uint8Array(32)) });
      openReply = async (_, { step }) => step === 'save-login' ? { saved: true }
        : step === 'username' ? { username: 'sam' }
        : step === 'password' ? { password: 'demo' }
        : step === 'code' ? { code: '012345' } : { username: 'sam', password: 'demo' };
      chrome.runtime.connectNative = () => ({
        onDisconnect: { addListener() {} }, postMessage() {}, disconnect() {},
        onMessage: { addListener(receive) { globalThis.answer = () => receive({}); } },
      });
      chrome.runtime.openOptionsPage = async () => {};
      true;
    }`);
    let visits = 0;
    async function visit(url) {
      const address = url + '&visit=' + ++visits;
      const { errorText } = await tab('Page.navigate', { url: address });
      assert(!errorText, url + ' ' + errorText);
      // Chrome gives the address only with access to the page.
      await until('page ' + url, () => worker(`(async () => {
        const [tab] = await chrome.tabs.query({ active: true });
        const frames = await framesIn(tab);
        return ready(tab) && frames?.some(it => it.frameId === 0 && it.url.endsWith('&visit=${visits}'));
      })()`));
      await worker('nextFieldPrompt = 0; asked = []; true');
    }
    const start = () => worker('chrome.tabs.query({ active: true }).then(([tab]) => start(tab))');
    // Runs a function in each document that Chrome lets the extension read.
    const read = (func, ...args) => worker(`(async () => {
      const [{ id }] = await chrome.tabs.query({ active: true });
      const all = await Promise.all((await framesIn({ id })).map(({ documentId }) =>
        chrome.scripting.executeScript({ target: { tabId: id, documentIds: [documentId] },
          func: ${func}, args: ${JSON.stringify(args)} }).catch(() => [])));
      return all.map(it => it[0]?.result).filter(Boolean);
    })()`);
    const values = async () => (await read(() =>
      [...document.querySelectorAll('input:not([type=hidden])')].map(f => f.value).join())).join(' ');
    await run({ worker, tab, id, visit, start, read, values, product });
  }, {
    args: [...args, '--enable-unsafe-extension-debugging'],
    // Chrome would refuse to open a page without encryption.
    async prepare(profile) {
      await mkdir(join(profile, 'Default'), { recursive: true });
      await writeFile(join(profile, 'Default/Preferences'),
        JSON.stringify({ https_only_mode_enabled: false, https_first_balanced_mode_enabled: false }));
    },
  });
}

const plain = createServer(embed).listen(0, '127.0.0.1');
try {
  await once(plain, 'listening');
  await withSample(root, true, async (_, args) => {
    // Chrome tries https first. Nothing answers there, so it stays with http.
    const mapped = args.map(it => it.replace('--host-resolver-rules=', '--host-resolver-rules=' +
      'MAP plain.example.com:80 127.0.0.1:' + plain.address().port + ', MAP plain.example.com 127.0.0.1:1, '));
    await Promise.all([
      withExtension('everywhere', ['https://*/*'], mapped, everywhere),
      withExtension('top', [top + '/*'], mapped, topOnly),
    ]);
  });
} finally {
  plain.close();
  plain.closeAllConnections();
  await rm(root, { recursive: true, force: true, maxRetries: 5 });
}

async function everywhere({ worker, tab, visit, start, read, values, product }) {
  const idle = () => worker('!pending');
  for (const [name, url, expected] of cases) {
    await visit(url);
    const reason = await start();
    assert.equal(reason, expected || url.startsWith('http:') ? undefined : 'no-form', name);
    if (expected) await until(name, () => worker('asked.length'));
    assert.deepEqual(await worker('asked'), expected ? [expected] : [], name);
    assert.equal(Boolean(expected), !await idle(), name);
    if (!expected) continue;
    assert.equal((await values()).replaceAll(/[, ]/g, ''), '', name);
    await worker('answer()');
    await until('end of ' + name, idle);
    assert.equal((await values()).replaceAll(/^[, ]+|[, ]+$/g, ''), expected.step === 'code' ? '012345' : 'sam,demo', name);
  }
  console.log(product + ' asked for the right one of ' + cases.length + ' embedded pages');

  // A form on the page itself comes first.
  await visit(page(top, accounts + '/'));
  await tab('Runtime.evaluate', { expression: `document.body.insertAdjacentHTML('beforeend',
    '<form method="post"><input autocomplete="username"><input type="password"></form>')` });
  await start();
  await until('page itself', () => worker('asked.length'));
  assert.deepEqual(await worker('asked'), [{ step: 'both', origin: top }]);

  const signUp = `
    '<form method="post"><input type="email" autocomplete="username">' +
    '<input type="password" autocomplete="new-password" maxlength="20">'.repeat(2) + '</form>'`;
  const addSignUp = () => tab('Runtime.evaluate',
    { expression: `document.body.insertAdjacentHTML('beforeend', ${signUp})` });
  // Replaces the form of an embedded page, once Chrome has loaded that.
  const embedSignUp = origin => until('embedded sign-up form', () => worker(`(async () => {
    const [{ id }] = await chrome.tabs.query({ active: true });
    const frame = (await framesIn({ id })).find(it => it.frameId && it.url.startsWith('${origin}'));
    if (!frame) return false;
    const [{ result }] = await chrome.scripting.executeScript({
      target: { tabId: id, documentIds: [frame.documentId] },
      func: html => {
        if (!document.querySelector('form')) return false;
        document.body.innerHTML = html;
        return true;
      },
      args: [${signUp}],
    });
    return result;
  })()`));
  // A login or code comes first, also from an embedded page.
  for (const [name, url, expected, change] of [
    ['a sign-up form around a login', page(top, accounts + '/'), both(accounts, top), addSignUp],
    ['a sign-up form around a code', page(top, accounts + '/code'),
      { step: 'code', origin: accounts, above: [top] }, addSignUp],
    ['a sign-up form beside a login', inside(top, { src: accounts + '/' }, { src: sso + '/' }), both(sso, top),
      () => embedSignUp(accounts)],
    ['only an embedded sign-up form', page(top, accounts + '/'),
      { step: 'new-login', origin: accounts, above: [top], options: '{"username":"","maxLength":20}' },
      () => embedSignUp(accounts)],
    ['two embedded sign-up forms', inside(top, { src: accounts + '/' }, { src: sso + '/' }), undefined,
      () => embedSignUp(accounts).then(() => embedSignUp(sso))],
  ]) {
    await visit(url);
    await change();
    assert.equal(await start(), expected ? undefined : 'no-form', name);
    if (expected) await until(name, () => worker('asked.length'));
    assert.deepEqual(await worker('asked'), expected ? [expected] : [], name);
    if (!expected) continue;
    await worker('answer()');
    await until('end of ' + name, idle);
  }
  console.log('Preferred a login to a sign-up form in another frame');

  await visit(inside(top));
  await addSignUp();
  await start();
  await until('sign-up form', () => worker('asked.length'));
  assert.deepEqual(await worker('asked'),
    [{ step: 'new-login', origin: top, options: '{"username":"","maxLength":20}' }]);
  await worker('answer()');
  await until('end of the sign-up form', idle);
  assert.equal((await values()).trim(), 'sam,demo,demo');
  console.log('Asked for a new login on a sign-up form and filled both passwords');

  await visit(inside(top));
  await tab('Runtime.evaluate', { expression: `document.body.innerHTML =
    '<form method="post"><input autocomplete="username" value="sam">' +
    '<input type="password" value="synthetic"></form>'` });
  await start();
  await until('encrypted save', () => worker('asked.length'));
  const [save] = await worker('asked');
  assert.equal(save.step, 'save-login');
  assert.equal(save.origin, top);
  assert(!save.options.includes('synthetic'));
  const data = Buffer.from(save.options, 'base64');
  const key = await crypto.subtle.importKey('raw', new Uint8Array(32), 'AES-GCM', false, ['decrypt']);
  const clear = await crypto.subtle.decrypt({
    name: 'AES-GCM', iv: data.subarray(0, 12), additionalData: Buffer.from(top),
  }, key, data.subarray(12));
  assert.deepEqual(JSON.parse(Buffer.from(clear).toString()),
    { username: 'sam', password: 'synthetic', replace: true });
  await worker('answer()');
  await until('save confirmation', idle);
  assert.equal((await values()).trim(), 'sam,synthetic');
  console.log('Encrypted the typed login and left the completed form alone');

  async function separate(field, value = '') {
    await visit(inside(top));
    const type = field === 'username' ? 'text' : 'password';
    const marker = type === 'text' ? 'username' : 'current-password';
    await tab('Runtime.evaluate', { expression: `document.body.innerHTML =
      '<form method="post"><input type="${type}" autocomplete="${marker}" value="${value}"></form>'` });
    await start();
  }
  await separate('username');
  await until('username', () => worker('asked.length'));
  await worker('answer()');
  await until('username receipt', idle);
  assert.equal(await values(), 'sam');
  await separate('password');
  await until('password', () => worker('asked.length'));
  assert(await worker("asked[0].step === 'password' && usernameNonce && asked[0].options === usernameNonce"));
  await worker('answer()');
  await until('password receipt', idle);
  assert.equal(await values(), 'demo');
  await separate('username', 'sam');
  await until('remember username', idle);
  assert.equal(await worker('asked.length'), 0);
  await separate('password', 'synthetic');
  await until('encrypted split save', () => worker('asked.length'));
  const [split] = await worker('asked');
  assert.equal(split.step, 'save-login');
  const payload = Buffer.from(split.options, 'base64');
  const pair = await crypto.subtle.decrypt({
    name: 'AES-GCM', iv: payload.subarray(0, 12), additionalData: Buffer.from(top),
  }, key, payload.subarray(12));
  assert.deepEqual(JSON.parse(Buffer.from(pair).toString()),
    { username: 'sam', password: 'synthetic', replace: false });
  await worker('answer()');
  await until('split save receipt', idle);
  assert.equal(await values(), 'synthetic');
  console.log('Verified username continuation and sealed saving across separate pages');

  const documentId = () => worker(`(async () => {
    const [active] = await chrome.tabs.query({ active: true });
    return (await framesIn(active)).find(frame => frame.frameId === 0)?.documentId;
  })()`);
  for (const edit of [
    'reload',
    () => {
      const field = document.querySelector('input');
      const replacement = field.cloneNode();
      field.replaceWith(replacement);
      replacement.value = 'other';
      replacement.dispatchEvent(new Event('input'));
    },
    () => {
      dispatchEvent(new PageTransitionEvent('pagehide', { persisted: true }));
      dispatchEvent(new PageTransitionEvent('pageshow', { persisted: true }));
    },
  ]) {
    await separate('username', 'sam');
    await until('first step', idle);
    if (edit === 'reload') {
      const before = await documentId();
      await tab('Page.reload');
      await until('reloaded username page', async () => {
        const after = await documentId();
        return after && after !== before;
      });
    } else {
      await read(edit);
    }
    await separate('password', 'synthetic');
    await until('discarded username', async () => await idle() || await worker('asked.length'));
    assert.equal(await worker('asked.length'), 0);
    assert.equal(await values(), 'synthetic');
  }
  console.log('Rejected stale usernames after reload, field replacement and cached page restoration');

  const nested = page(top, page(sso, accounts + '/'));
  const go = (index, change) => worker(`chrome.webNavigation.getAllFrames({ tabId: pending.tab.id }).then(frames =>
    chrome.scripting.executeScript({ target: { tabId: pending.tab.id,
      documentIds: [frames.find(it => it.frameId === pending.chain[${index}].frameId).documentId] },
      func: change => { location.assign(change); }, args: [${JSON.stringify(change)}] })).then(() => true)`);
  for (const index of [0, 1, 2]) {
    for (const change of ['/password', '#moved']) {
      await visit(nested);
      await start();
      await until('nested request', () => worker('Boolean(pending?.host)'));
      await go(index, change);
      await delay(200);
      await worker('answer()');
      await until('end after ' + index + change, idle);
      assert(!/sam|demo/.test(await values()), 'Filled after ' + index + change);
    }
  }
  console.log('Cancelled when the frame or a page above it went elsewhere');

  // The button beside a field, with real clicks through the outer page.
  async function click(x, y) {
    for (const type of ['mousePressed', 'mouseReleased']) {
      await tab('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1 });
    }
  }
  const place = async selector => (await read(selector => {
    const rect = document.querySelector(selector)?.getBoundingClientRect();
    return rect && { x: rect.x + rect.width / 2, y: rect.y + rect.height / 2 };
  }, selector))[0];
  // The only frame starts in the corner of the page, below its own border.
  const border = 2;
  for (const [name, url, expected] of [
    ['another host of the site', page(top, accounts + '/'), both(accounts, top)],
    ['a page inside another site', page(other, accounts + '/')],
    ['a page without encryption', page('http://plain.example.com', accounts + '/')],
    ['a sandbox', page(top, accounts + '/', { sandbox: 'allow-scripts' })],
  ]) {
    await visit(url);
    const field = await until('field', () => place('input'));
    await click(field.x + border, field.y + border);
    await delay(300);
    const icon = await place('button[aria-label]');
    assert.equal(Boolean(icon), Boolean(expected), name);
    if (!expected) continue;
    await click(icon.x + border, icon.y + border);
    await until('request from the field', () => worker('asked.length'));
    assert.deepEqual(await worker('asked'), [expected]);
    await worker('answer()');
    await until('end of the field request', idle);
    assert.equal((await values()).trim(), 'sam,demo');
  }
  console.log('Showed the field button only in embedded pages of the same site');
}

// The toolbar has access to the page itself, as with activeTab.
async function topOnly({ worker, tab, id, visit, start }) {
  await visit(inside(top, { src: accounts + '/' }, { src: other + '/' }));
  assert.deepEqual(await start(), { hosts: ['accounts.example.com'] });
  assert.deepEqual(await worker('asked'), []);
  for (const attributes of [{ width: 1, height: 1 }, { style: 'display:none' }, { style: 'visibility:hidden' },
    { sandbox: 'allow-scripts' }]) {
    await visit(page(top, accounts + '/', attributes));
    assert.equal(await start(), 'no-form', JSON.stringify(attributes));
  }
  await visit(inside(top, { src: accounts + '/', width: 1, height: 1 }, { src: accounts + '/' }));
  assert.deepEqual(await start(), { hosts: ['accounts.example.com'] });
  await visit(page(top, top + '/'));
  await start();
  await until('same origin', () => worker('asked.length'));
  assert.deepEqual(await worker('asked'), [both(top, top)]);
  console.log('Named only the host of the same site that needs access');

  // The setup page explains it, with stand-ins for AuthPass and for Chrome's
  // question, which only a person can answer.
  const site = async expression => {
    const { result, exceptionDetails } = await tab('Runtime.evaluate',
      { expression, returnByValue: true, awaitPromise: true, userGesture: true });
    assert(!exceptionDetails, exceptionDetails?.exception?.description);
    return result.value;
  };
  await worker(`notice = { hosts: ['accounts.example.com', 'sso.example.com'] }; true`);
  await tab('Page.navigate', { url: 'chrome-extension://' + id + '/pair.html' });
  await until('setup page', () => site('typeof restore === "function" && !retry.disabled'));
  await site(`(async () => {
    globalThis.requested = [];
    globalThis.allow = false;
    const { origins } = await chrome.permissions.getAll();
    chrome.permissions.request = async access => { requested.push(...access.origins); return allow; };
    chrome.permissions.getAll = async () => ({ origins: allow ? [...origins, ...requested] : origins });
    discoverRun = async () => 'run';
    profileStore = async () => ({});
    pairingStatus = async () => ({ paired: true, locked: false });
    await restore();
  })()`);
  assert(await site('!embedded.hidden && message.textContent.includes("accounts.example.com, sso.example.com")'));
  if (process.env.FRAMES_SCREENSHOT) {
    const { data } = await tab('Page.captureScreenshot');
    await writeFile(process.env.FRAMES_SCREENSHOT, data, 'base64');
  }
  await site('embedded.onclick()');
  assert(await site('!embedded.hidden && !embedded.disabled'), 'A refusal should leave the offer');
  assert.deepEqual(await site('requested'), [accounts + '/*', sso + '/*']);
  await site('allow = true; embedded.onclick()');
  assert(await site('embedded.hidden && title.textContent === "Ready to fill"'));
  console.log('Asked Chrome for access to the named hosts only');
}
