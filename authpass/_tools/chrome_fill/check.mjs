import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { setTimeout as delay } from 'node:timers/promises';
import { readManifest } from '../../../browser_extensions/autofill/chrome/extension_key.mjs';
import { checkBridge, checkPairing, checkStart, checkUntrustedBrowser, endCopies } from './check_bridge.mjs';
import { embedding } from './sample.mjs';

export async function until(label, probe) {
  for (let attempt = 0; attempt < (process.platform === 'darwin' ? 120 : 400); attempt++) {
    const value = await probe();
    if (value) return value;
    await delay(50);
  }
  throw Error('Timeout waiting for ' + label);
}

// The code of a sample login, see generate.dart. An earlier one has steps < 0.
export function sampleCode(period, digits, steps = 0) {
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 1000 / period) + steps));
  const hash = createHmac('sha1', '12345678901234567890').update(counter).digest();
  const number = hash.readUInt32BE(hash.at(-1) & 15) & 0x7fffffff;
  return String(number % 10 ** digits).padStart(digits, '0');
}

// Inspect booleans only. Do not copy field values or page errors into logs.
function evaluate(session) {
  return async expression => {
    const { result, exceptionDetails } = await session('Runtime.evaluate', {
      expression, returnByValue: true, awaitPromise: true,
    });
    assert(!exceptionDetails, 'Evaluation failed');
    return result.value;
  };
}

export async function check({ send, attach }, page, id, origin, driver, screen, rejectParent, phase, restart, passkeys) {
  const upgrading = phase && process.env.AUTHPASS_TEST_UPGRADE === '1';
  const previous = upgrading && phase === 'pair';
  const manifest = readManifest();
  const script = previous ? 'worker-0.4.0.js' : manifest.background.service_worker;
  const target = await until('extension', async () =>
    (await send('Target.getTargets')).targetInfos.find(t =>
      t.type === 'service_worker' && t.url === 'chrome-extension://' + id + '/' + script));
  const worker = evaluate(await attach(target.targetId));
  const site = evaluate(page);
  await until('worker initialization', () => worker('typeof start === "function"'));
  if (upgrading) {
    const version = await worker('chrome.runtime.getManifest().version');
    assert.equal(version, previous ? '0.4.0' : manifest.version);
    console.log('Verified extension version ' + version);
  }
  // Version 0.4.0, used for the upgrade test, never sends its version.
  assert(previous || await worker('manualVersion') === manifest.version,
    'Chrome does not report a manual installation');
  assert(await worker('DEMO_ORIGIN === ' + JSON.stringify(origin) + ' && typeof DEMO_RUN === "undefined"'),
    'Stale worker configuration');
  if (rejectParent) return checkUntrustedBrowser(worker, driver, screen, until);
  const shortcut = process.platform === 'darwin' ? '⇧⌘Y' : 'Ctrl+Shift+Y';
  assert(await worker(`chrome.commands.getAll().then(commands =>
    commands.some(c => c.name === '_execute_action' && c.shortcut === '${shortcut}'))`),
    'Missing Chrome action shortcut');
  console.log('Chrome registered the action shortcut');
  if (phase === 'pair') {
    await checkPairing(site, page, worker, driver, screen, until, true);
    await site(`(async () => {
      globalThis.oldProof = await signedRequest(await profileStore(), 'status');
    })()`);
    await restart(async copies => {
      await site('retry.click(); true');
      // The upgrade test begins with version 0.4.0 and its older wording.
      await until('closed app', () => site(
        `!retry.disabled && link.hidden && (title.textContent === 'AuthPass unavailable' ||
          title.textContent === 'Can’t reach AuthPass' && get.hidden)`));
      await checkStart(site, copies, until);
    });
    assert(await site(`chrome.runtime.sendNativeMessage('app.authpass.demo', oldProof)
      .then(() => false, () => true)`), 'Pre-restart signature accepted');
    await site('retry.click(); true');
    await until('independent reconnect', () => site(
      '!link.hidden && (title.textContent === "AuthPass locked" || message.textContent.endsWith("unlock first."))'));
    console.log('Same extension detected closed app, rejected stale request and reconnected locked');
    return;
  }
  if (phase === 'browser-only') {
    await until('Chrome-only restart', () =>
      site('typeof link !== "undefined" && !link.hidden && message.textContent.endsWith("unlock first.")'));
    assert(await worker("typeof chrome.scripting?.executeScript === 'function'"),
      'Scripting permission missing after upgrade');
    assert(await worker("typeof siteFor === 'function'"), 'Previous worker still running');
    await begin('/');
    await until('native request after browser restart', async () => {
      assert(await worker('Boolean(pending)'), 'Request ended before unlock');
      return worker('Boolean(pending.host)');
    });
    driver.write('wait-requested\n');
    await until('locked after Chrome restart', async () => {
      assert(await worker('Boolean(pending?.host)'), 'Host disconnected before unlock');
      return screen() === 'requested';
    });
    driver.write('unlock\n');
    await prompt();
    driver.write('personal@example.com\n');
    await finished();
    assert(await site('inputs === 2 && form.elements[0].value === "personal@example.com"' +
      ' && form.elements[1].value === "demo-personal"'));
    console.log('Restarted Chrome alone and filled after unlock with the same registration');
    await restart(async copies => {
      try {
        await visit('/');
        assert.deepEqual(copies(), [], 'A page started AuthPass');
        await begin('/');
        await until('request to the started AuthPass', () => worker('Boolean(pending?.host)'));
        assert.equal(copies().length, 1, 'Expected one copy of AuthPass');
        // Somebody has to unlock it first, and nobody is there.
        await delay(1500);
        assert(await worker('Boolean(pending?.host && !pending.answered)'), 'The request ended by itself');
        await visit('/');
        await until('end of request', () => worker('!pending'));
        await untouched();
      } finally {
        await endCopies(copies, until);
      }
    });
    console.log('A click started AuthPass, which then got the request');
    return;
  }
  if (phase === 'blocked') {
    await until('blocked restore', () => site('typeof button !== "undefined" && !button.disabled && link.hidden'));
    driver.write('wait-reset\n');
    await until('reset required after failed removal', () => screen() === 'reset');
    driver.write('reset\nwait-for-reset\n');
    await until('successful reset', () => screen() === 'idle');
    console.log('Blocked stale pairing across restart until reset');
    return;
  }
  if (phase === 'revoked') {
    await until('revoked pairing', () => site('typeof button !== "undefined" && !button.disabled && link.hidden'));
    assert(await worker('profileStore().then(p => Boolean(p))'), 'Missing old browser keys');
    await begin('/');
    await empty();
    console.log('Old Chrome keys cannot restore access after disconnect');
    return;
  }
  if (phase === 'restore') {
    await until('signed reconnection', () => site('typeof link !== "undefined" && !link.hidden'));
    driver.write('wait-locked\nwait-every\n');
    await until('restored policy', () => screen() === 'every');
    driver.write('simulate hold\nunlock\n');
    await until('manual unlock pending', () => screen() === 'presence');
    await site('window.previousPage = true');
    await page('Page.reload');
    await until('connection check while unlocking', () =>
      site('!window.previousPage && typeof link !== "undefined" && !link.hidden'));
    driver.write('cancel-unlock\nwait-locked\n');
    await until('manual unlock cancelled', () => screen() === 'locked');
    async function lockedRequest() {
      await begin('/');
      driver.write('wait-requested\n');
      await until('locked request', () => screen() === 'requested');
      await untouched();
    }
    await lockedRequest();
    driver.write('simulate deny\nunlock\n');
    await until('denied unlock', () => screen() === 'presence');
    driver.write('wait-locked\ncancel-unlock\n');
    await empty();
    await lockedRequest();
    driver.write('simulate hold\nunlock\n');
    await until('unlock pending', () => screen() === 'presence');
    await page('Page.navigate', { url: origin + '/password' });
    await until('replacement after unlock', () =>
      site('location.pathname === "/password" && document.readyState === "complete"'));
    await empty();
    await lockedRequest();
    driver.write('unlock\n');
    await prompt();
    driver.write('check-personal\n');
    await until('restored scope', () => screen() === 'scoped');
    driver.write('simulate hold\npersonal@example.com\n');
    await until('fill needs fresh check', () => screen() === 'presence');
    driver.write('simulate session-lock\n');
    await empty();
    await lockedRequest();
    driver.write('unlock\n');
    await prompt();
    driver.write('close-sample\n');
    await empty();
    await lockedRequest();
    driver.write('reopen-sample\n');
    await until('reopened during the same request', () => screen() === 'reopened');
    await untouched();
    driver.write('unlock\n');
    await prompt();
    driver.write('personal@example.com\n');
    await finished();
    assert(await site('inputs === 2 && form.elements[0].value === "personal@example.com"' +
      ' && form.elements[1].value === "demo-personal"'));
    console.log('Restored locked, denied and cancelled unlock, locked during approval, closed a file, then reopened and filled');
    driver.write('lock\nwait-locked\n');
    await until('relocked', () => screen() === 'locked');
    await lockedRequest();
    driver.write('simulate fail-delete\ndisconnect\nwait-reset\n');
    await until('deletion error', () => screen() === 'reset');
    await until('disconnected pending request', () => worker('!pending'));
    await untouched();
    return;
  }
  await checkPairing(site, page, worker, driver, screen, until);
  assert(await site('state.dataset.state === "connected" && !code.textContent && !link.hidden'));
  await checkBridge(worker, driver, screen, until);

  async function visit(path, edit = '') {
    await page('Page.bringToFront');
    const url = origin + path;
    // A late loading event for this page would end the request that follows.
    await worker(`{
      globalThis.loaded = false;
      const done = (_, change, tab) => {
        if (change.status !== 'complete' || tab.url !== ${JSON.stringify(url)}) return;
        chrome.tabs.onUpdated.removeListener(done);
        globalThis.loaded = true;
      };
      chrome.tabs.onUpdated.addListener(done);
      true;
    }`);
    await page('Page.navigate', { url });
    await until('fixture', () => site('location.href === ' + JSON.stringify(url) +
      ' && document.readyState === "complete" && typeof submissions === "number"'));
    await until('active tab', () => worker(
      'chrome.tabs.query({active:true}).then(([tab]) => eligible(tab) && tab.url === ' +
        JSON.stringify(url) + ')'));
    await until('page load in the extension', () => worker('loaded'));
    if (edit) await site(edit + ';true');
  }

  async function begin(path, edit = '') {
    await visit(path, edit);
    // Call the exact toolbar handler inside the disposable extension worker.
    await worker('chrome.tabs.query({active:true}).then(([tab]) => start(tab))');
  }

  async function untouched() {
    assert(await site('inputs === 0 && changes === 0 && submissions === 0 && ' +
      '[...document.querySelectorAll("input:not([type=hidden])")].every(f => !f.value)'), 'Unexpected field change');
  }

  async function chooser() {
    await until('native host connection', () => worker('Boolean(pending?.host)'));
    await until('AuthPass chooser', async () => {
      assert(await worker('Boolean(pending?.host)'), 'Request ended before the chooser appeared');
      return screen() === 'prompt';
    });
  }

  async function prompt() {
    await chooser();
    await untouched();
  }

  async function selectRelated() {
    driver.write('shared@example.com\nwait-for-confirmation\n');
    await until('rendered Fill once button', () => screen() === 'confirm');
    assert(await worker('Boolean(pending?.host && !pending.answered)'), 'Premature release');
    await untouched();
  }

  async function finished() {
    await until('end of request', () => worker('!pending'));
    await until('chooser dismissal', () => screen() === 'idle');
    assert(await site('submissions === 0'), 'Unexpected submission');
  }

  async function empty() {
    await finished();
    await untouched();
  }

  async function disconnect() {
    await begin('/');
    await prompt();
    driver.write('disconnect\nwait-for-reset\n');
    await empty();
  }

  const icon = 'document.querySelector("button[aria-label]")';
  async function click(selector) {
    const { x, y } = await site(`(() => {
      const rect = (${selector}).getBoundingClientRect();
      return { x: rect.x + rect.width / 2, y: rect.y + rect.height / 2 };
    })()`);
    for (const type of ['mousePressed', 'mouseReleased']) {
      await page('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1 });
    }
  }

  async function press(key, windowsVirtualKeyCode) {
    for (const type of ['keyDown', 'keyUp']) {
      await page('Input.dispatchKeyEvent', {
        type, key, code: key, windowsVirtualKeyCode,
        text: type === 'keyDown' && key === 'Enter' ? '\r' : '',
      });
    }
  }

  // Same loopback fixture on another origin. There are no matching logins
  // on this port. Neither the inline button nor an unapproved fill may run.
  const alternate = 'https://login.example.com:8444/';
  await page('Page.navigate', { url: alternate });
  await until('second fixture port', () => site('location.href === ' + JSON.stringify(alternate) +
    ' && document.readyState === "complete" && typeof submissions === "number"'));
  await click('document.querySelector("input")');
  assert(await site('!' + icon));
  const toolbar = 'chrome.tabs.query({active:true}).then(([tab]) => start(tab))';
  // Pairing allows other sites by default.
  await worker(toolbar);
  await prompt();
  driver.write('cancel\n');
  await empty();
  driver.write('disable-fixture\n');
  await until('site opt-out', () => screen() === 'disable-fixture');
  // AuthPass declines the next request without showing the chooser.
  assert(await worker('chrome.tabs.query({active:true}).then(([tab]) => { start(tab); return Boolean(pending); })'),
    'The request never started');
  await until('declined request', () => worker('!pending'));
  await untouched();
  assert.equal(screen(), 'disable-fixture');
  console.log('Verified the default, toolbar injection, cancellation and opt-out on a second sample origin');

  const firstInput = 'document.querySelector("input")';
  await visit('/username', `
    form.innerHTML = '<input autocomplete="username">';
    const style = document.head.appendChild(document.createElement('style'));
    style.textContent = 'input:not(:last-child) {height:20px; padding:0}'`);
  await site('form.elements[0].focus(); true');
  assert(await site('!' + icon), 'Unstable layout repeatedly inserted the button');
  await visit('/username');
  await click(firstInput);
  assert(await site('Boolean(' + icon + ')'));
  await site(icon + '.remove(); true');
  assert(await site('!' + icon), 'Reinserted a button removed by the site');
  console.log('Respected host layout changes and external button removal');

  await visit('/username');
  await click(firstInput);
  await press('Tab', 9);
  assert(await site('document.activeElement === ' + icon), 'Field button not focused');
  await press('Escape', 27);
  assert(await site('document.activeElement === ' + firstInput + ' && !' + icon),
    'Escape should return focus without reopening the button');
  await click(firstInput);
  assert(await site('Boolean(' + icon + ')'), 'Click did not restore offer');
  await page('Input.insertText', { text: 'x' });
  assert(await site(firstInput + '.value === "x" && !' + icon), 'Unexpected offer while typing');
  await press('Backspace', 8);
  assert(await site(firstInput + '.value === "" && document.activeElement === ' + firstInput +
    ' && Boolean(' + icon + ')'), 'Missing offer after clearing the field');
  assert(await worker('!pending && !nextFieldPrompt'), 'Editing opened a chooser');
  console.log('Restored focus on Escape and offered again after clearing text');

  await visit('/');
  await click(firstInput);
  await until('username field button', () => site('Boolean(' + icon + ')'));
  assert(await site('form.elements.length === 3 && form.elements[1].type === "password"'),
    'Field button changed the host form control order');
  await until('AuthPass field logo', () => site(icon + '.querySelector("img").naturalWidth === 32'));
  await press('Escape', 27);
  assert(await site('!' + icon), 'Escape did not dismiss the button');
  await click('document.querySelector("input")');
  await site(icon + '.click()');
  assert(await site('Boolean(' + icon + ')'), 'Scripted click consumed the offer');
  assert(await worker('!pending && !nextFieldPrompt'), 'Unexpected field request');
  await untouched();
  await click(icon);
  await prompt();
  driver.write('personal@example.com\n');
  await finished();
  assert(await site('inputs === 2 && changes === 2 && !' + icon +
    ' && form.elements[0].value === "personal@example.com" && form.elements[1].value === "demo-personal"'));
  console.log('Filled from username button, ignored scripted click');

  await visit('/dynamic');
  await until('field cooldown', () => worker('Date.now() >= nextFieldPrompt'));
  await click(firstInput);
  await until('inferred username button', () => site('Boolean(' + icon + ')'));
  await click(icon);
  await prompt();
  await site(`window.beforeUpdate = document.querySelector('#status').textContent;
    form.classList.add('active');
    form.appendChild(document.createElement('span')).textContent = 'Help';
    const search = document.body.appendChild(document.createElement('input'));
    search.type = 'search';
    search.dispatchEvent(new Event('input', { bubbles: true }));
    true`);
  await until('unrelated live update', () =>
    site('document.querySelector("#status").textContent !== window.beforeUpdate'));
  await untouched();
  driver.write('personal@example.com\n');
  await finished();
  assert(await site('inputs === 2 && changes === 2 && !search.value && ' +
    'form.elements[0].value === "personal@example.com" && form.elements[1].value === "demo-personal"'));
  console.log('Kept the original form through unrelated live updates');

  // Use the exact script-free page deployed by the web release. Keep this
  // run on loopback with the synthetic database's approved sample origin.
  await page('Page.navigate', { url: origin + '/autofill-test.html' });
  await until('review page', () => site('location.pathname === "/autofill-test.html" && ' +
    'document.readyState === "complete" && document.forms.length === 1'));
  assert(await site('!document.scripts.length && !document.querySelector("input[name]") && ' +
    'document.querySelector("meta[http-equiv]").content.includes("form-action \'none\'")'));
  await worker(toolbar);
  await until('review chooser', () => screen() === 'prompt');
  driver.write('personal@example.com\n');
  await until('review fill', () => site('document.forms[0].elements[0].value === "personal@example.com" && ' +
    'document.forms[0].elements[1].value === "demo-personal"'));
  assert(await site('document.querySelector("button[type=reset]").click(); ' +
    '[...document.querySelectorAll("input")].every(input => !input.value)'));
  console.log('Verified the script-free reviewer page and Clear fields');

  await begin('/', `document.body.insertAdjacentHTML('beforeend',
    '<form><input type="email" autocomplete="email"></form>' +
    '<form><input autocomplete="username"><input type="password" autocomplete="new-password"></form>' +
    '<form><input autocomplete="one-time-code"></form>')`);
  await prompt();
  driver.write('personal@example.com\n');
  await finished();
  assert(await site('inputs === 2 && changes === 2 && form.elements[0].value === "personal@example.com"' +
    ' && form.elements[1].value === "demo-personal" && ' +
    '[...document.querySelectorAll("input")].every(f => f.form === form || !f.value)'));
  await begin('/username', 'form.elements[0].autocomplete = "email"');
  await empty();
  await begin('/', 'document.body.append(form.cloneNode(true))');
  await empty();
  await begin('/', 'form.insertAdjacentHTML("beforeend", \'<input autocomplete="one-time-code">\')');
  await empty();
  console.log('Isolated login from sign-up, newsletter and code forms and declined ambiguous targets');

  // One document, two explicitly requested steps. The new password field
  // must not inherit the previous choice or fill automatically.
  await visit('/username', 'form.elements[0].removeAttribute("autocomplete")');
  await click(firstInput);
  assert(await site('!' + icon));
  await site('form.elements[0].autocomplete = "username"; true');
  await until('late username marker', () => site('Boolean(' + icon + ')'));
  await until('field cooldown', () => worker('Date.now() >= nextFieldPrompt'));
  await click(icon);
  await prompt();
  driver.write('personal@example.com\n');
  await finished();
  assert(await site('inputs === 1 && form.elements[0].value === "personal@example.com"'));
  await site(`form.querySelector('label').innerHTML =
    'Password<input type="password" autocomplete="current-password">';
    inputs = changes = 0;
    form.elements[0].focus(); true`);
  await until('new step button', () => site('Boolean(' + icon + ')'));
  await untouched();
  assert(await worker('!pending'));
  await until('field cooldown', () => worker('Date.now() >= nextFieldPrompt'));
  await click(icon);
  await prompt();
  driver.write('personal@example.com\n');
  await finished();
  assert(await site('inputs === 1 && changes === 1 && form.elements[0].value === "demo-personal"'));
  console.log('Filled two dynamic sign-in steps with separate approvals and no submission');

  for (const edit of [
    'user.type = "email"',
    'user.id = "loginId"; user.autocomplete = "off"',
    'user.name = "user[email]"',
    // Nothing else is there, so it has to be the user name.
    'user.name = "customer"',
  ]) {
    await begin('/', 'const user = form.elements[0]; user.removeAttribute("autocomplete"); ' + edit);
    await prompt();
    driver.write('work@example.com\n');
    await finished();
    assert(await site('inputs === 2 && changes === 2 && form.elements[0].value === "work@example.com"' +
      ' && form.elements[1].value === "demo-work"'));
  }
  for (const edit of [
    'user.name = "company"',
    'user.name = "login_code"',
    'user.name = "user"; user.autocomplete = "given-name"',
    'user.type = "email"; document.body.append(user)',
  ]) {
    await begin('/', 'const user = form.elements[0]; user.removeAttribute("autocomplete"); ' + edit);
    await prompt();
    driver.write('personal@example.com\n');
    await finished();
    assert(await site('inputs === 1 && changes === 1 && !user.value && ' +
      'form.querySelector("[type=password]").value === "demo-personal"'));
  }
  await begin('/username', 'form.elements[0].removeAttribute("autocomplete"); form.elements[0].name = "login"');
  await empty();
  await begin('/dynamic', 'form.appendChild(document.createElement("input")).type = "email"');
  await empty();
  console.log('Limited inferred usernames to a single matching field beside a password');

  // The site already knows the user name. Fill only the password, and only
  // while that name stays the same.
  for (const path of ['/', '/dynamic']) {
    await begin(path, 'form.elements[0].value = "existing"');
    await chooser();
    driver.write('personal@example.com\n');
    await finished();
    assert(await site('form.elements[0].value === "existing" && form.elements[1].value === "demo-personal"' +
      ' && inputs === 1 && changes === 1'));
  }
  await begin('/', 'form.elements[0].value = "existing"');
  await chooser();
  await site('form.elements[0].value = "another"; form.elements[0].dispatchEvent(new Event("input")); true');
  await finished();
  assert(await site('form.elements[0].value === "another" && !form.elements[1].value && inputs === 0'));
  console.log('Filled only the password beside a user name, until that name changed');

  await begin('/');
  await prompt();
  driver.write('simulate expire\nsimulate deny\npersonal@example.com\n');
  await empty();
  await begin('/');
  await prompt();
  driver.write('simulate hold\npersonal@example.com\n');
  await until('cancellable authentication', () => screen() === 'presence');
  driver.write('cancel\n');
  await empty();
  await begin('/');
  await prompt();
  driver.write('simulate hold\npersonal@example.com\n');
  await until('pending authentication', () => screen() === 'presence');
  await untouched();
  await page('Page.navigate', { url: origin + '/password' });
  await until('replacement after authentication', () =>
    site('location.pathname === "/password" && document.readyState === "complete"'));
  await empty();
  console.log('Blocked release on denial, Cancel and navigation during authentication.');

  for (const [path, name] of [['/', 'work'], ['/username', 'personal'], ['/password', 'shared']]) {
    await begin(path);
    await prompt();
    if (name === 'shared') {
      await selectRelated();
      driver.write('once\n');
    } else {
      driver.write(name + '@example.com\n');
    }
    await finished();
    assert(await site(`[...document.querySelectorAll("input")].every(f =>
      f.value === (f.type === "password" ? "demo-${name}" : "${name}@example.com")) &&
      inputs === ${path === '/' ? 2 : 1} && changes === inputs`), 'Missing field or event');
    console.log('Filled ' + path + ' without submission');
  }

  // A login saved for another site is found only by searching for it, and
  // needs its own confirmation before anything reaches the page.
  for (const step of ['cancel', 'once']) {
    await begin('/');
    await prompt();
    driver.write('query elsewhere\nelsewhere@example.com\nwait-for-confirmation\n');
    await until('different site confirmation', () => screen() === 'confirm');
    await untouched();
    assert(await worker('Boolean(pending?.host && !pending.answered)'), 'Premature release');
    driver.write(step + '\n');
    await (step === 'cancel' ? empty() : finished());
  }
  assert(await site('inputs === 2 && form.elements[0].value === "elsewhere@example.com"' +
    ' && form.elements[1].value === "demo-elsewhere"'), 'Searched login did not fill');
  console.log('Searched for a login of another site and filled it only after confirmation');

  await begin('/');
  await prompt();
  driver.write('cancel\n');
  await empty();
  await begin('/');
  await prompt();
  await selectRelated();
  driver.write('cancel\n');
  await empty();
  console.log('Cancelled from both the chooser and the Fill once confirmation');

  async function openFromKeyboard() {
    await visit('/password');
    await until('field cooldown', () => worker('Date.now() >= nextFieldPrompt'));
    await click(firstInput);
    await until('password field button', () => site('Boolean(' + icon + ')'));
    await press('Tab', 9);
    assert(await site('document.activeElement === ' + icon), 'Button skipped in tab order');
    await press('Enter', 13);
    assert(await site('!' + icon), 'Button remained after Enter');
    await prompt();
    assert(await site('document.activeElement === ' + firstInput),
      'Keyboard activation lost the originating input');
  }

  await openFromKeyboard();
  driver.write('cancel\n');
  await until('keyboard chooser cancellation', () => screen() === 'idle');
  await empty();
  assert(await site('document.activeElement === ' + firstInput), 'Cancellation lost password focus');

  await openFromKeyboard();
  await site('form.querySelector("button").focus()');
  assert(await site('document.activeElement === form.querySelector("button")'), 'Focus did not move');
  driver.write('cancel\n');
  await empty();
  assert(await site('document.activeElement === form.querySelector("button")'),
    'Cancellation stole focus from another control');
  console.log('Preserved keyboard focus after cancelling in AuthPass');

  await openFromKeyboard();
  await site('form.replaceWith(form.cloneNode(true))');
  await empty();
  assert(await site('document.activeElement !== ' + firstInput),
    'A replacement field received focus');
  console.log('Opened from keyboard and cancelled on form replacement');

  await visit('/', 'form.method = "get"');
  await click('document.querySelector("input")');
  assert(await site('!' + icon), 'Unsafe form offered a field button');

  await begin('/', 'form.elements[1].value = "existing"');
  await finished();
  assert(await site('!form.elements[0].value && form.elements[1].value === "existing" && inputs === 0'));

  for (const edit of [
    'form.method = "get"',
    'form.querySelector("button").formAction = "https://other.example.com/"',
    'form.id = "login"; document.body.insertAdjacentHTML("beforeend", ' +
      '"<input form=login type=image formmethod=get>")',
    'form.inert = true',
    'form.querySelector("input").autocomplete = "new-password"',
    'form.appendChild(document.createElement("input")).type = "password"',
  ]) {
    await begin('/', edit);
    await empty();
  }
  for (const purpose of ['cc-csc', 'cc-number', 'section-checkout cc-csc', 'tel']) {
    await begin('/password', 'form.elements[0].setAttribute("autocomplete", ' +
      JSON.stringify(purpose) + ')');
    await empty();
  }
  await begin('/', 'form.elements[1].autocomplete = "cc-csc"');
  await empty();
  console.log('Rejected unsafe and ambiguous forms and masked checkout fields');

  const codeInput = 'document.querySelector("#user_otp_attempt")';
  // Whether the page got one of these codes, and nothing else changed.
  const filledCode = (...codes) => site(`${JSON.stringify(codes)}.includes(${codeInput}.value) &&
    inputs === 1 && changes === 1 && submissions === 0 && form.elements[0].value === 'sample'`);
  await visit('/code');
  await until('field cooldown', () => worker('Date.now() >= nextFieldPrompt'));
  await click(codeInput);
  assert(await site(icon + '?.title === "Choose a one-time code in AuthPass"'), 'Missing code button');
  await click(icon);
  await prompt();
  driver.write('personal@example.com\n');
  await finished();
  // Never the last seconds of a code, so at most one change since the fill.
  assert(await filledCode(sampleCode(30, 6), sampleCode(30, 6, -1)), 'Not the current code');
  await begin('/code');
  await prompt();
  driver.write('cancel\n');
  await empty();
  await begin('/code');
  await prompt();
  driver.write('simulate expire\nsimulate deny\npersonal@example.com\n');
  await empty();
  console.log('Filled a one-time code from the field and nothing after Cancel and a denied check');

  // The sample code of this login changes every 15 seconds. Choose it when it
  // is about to expire.
  async function chooseLate() {
    await begin('/code');
    await prompt();
    // Early in the last five seconds, so that the next code is not due before
    // the check below.
    await delay((15000 + 10600 - Date.now() % 15000) % 15000);
    const old = sampleCode(15, 8);
    driver.write('work@example.com\n');
    // The driver waits before it clicks.
    await delay(1000);
    assert(await worker('Boolean(pending?.host && !pending.answered)'), 'Filled an expiring code');
    await untouched();
    return old;
  }
  const old = await chooseLate();
  await finished();
  assert(!await filledCode(old) && await filledCode(sampleCode(15, 8)), 'Did not wait for the next code');
  await chooseLate();
  driver.write('cancel\n');
  await empty();
  await chooseLate();
  await site(codeInput + '.disabled = true; true');
  await empty();
  console.log('Waited for the next code, and stopped waiting on Cancel and a changed page');

  for (const [path, edit] of [
    ['/digits', ''],
    ['/code', 'form.appendChild(document.createElement("input")).type = "password"'],
    ['/code', codeInput + '.type = "password"'],
    ['/code', 'form.action = "https://other.example.com/"'],
  ]) {
    await begin(path, edit);
    await empty();
  }
  console.log('Declined separate digits, codes beside other fields and unsafe code forms');

  await passkeys?.({ page, site, worker, driver, screen, visit, until, origin });

  // A sign-in form in a frame, below another host of the same site.
  const outer = 'https://accounts.example.com';
  await page('Page.navigate', { url: outer + embedding({ src: origin + '/' }) });
  const inFrame = func => worker(`(async () => {
    const [{ id }] = await chrome.tabs.query({ active: true });
    // Not the page before, which can still be there and have the same address.
    const frame = (await framesIn({ id })).find(it =>
      it.parentFrameId === 0 && it.url === ${JSON.stringify(origin + '/')});
    if (!frame) return;
    const [{ result }] = await chrome.scripting.executeScript({
      target: { tabId: id, documentIds: [frame.documentId] }, func: ${func} });
    return result;
  })()`);
  await until('embedded form', () => inFrame(() => document.readyState === 'complete' && document.forms.length));
  await until('embedding page', () => worker('chrome.tabs.query({ active: true }).then(([tab]) => ready(tab))'));
  await until('field cooldown', () => worker('Date.now() >= nextFieldPrompt'));
  for (const place of [
    () => { const { x, y } = document.querySelector('input').getBoundingClientRect(); return { x: x + 20, y: y + 10 }; },
    () => {
      const rect = document.querySelector('button[aria-label]')?.getBoundingClientRect();
      return rect && { x: rect.x + rect.width / 2, y: rect.y + rect.height / 2 };
    },
  ]) {
    const { x, y } = await until('embedded target', () => inFrame(place));
    for (const type of ['mousePressed', 'mouseReleased']) {
      // The frame has a border of two pixels.
      await page('Input.dispatchMouseEvent', { type, x: x + 2, y: y + 2, button: 'left', clickCount: 1 });
    }
  }
  await chooser();
  driver.write('personal@example.com\n');
  await until('end of embedded request', () => worker('!pending'));
  await until('chooser dismissal', () => screen() === 'idle');
  assert(await inFrame(() => [...document.querySelectorAll('input')].map(f => f.value).join() ===
    'personal@example.com,demo-personal'), 'Embedded form not filled');
  // The extension would not even send these. AuthPass has the last word.
  for (const above of [['https://www.example.org'], [outer, 'https://www.example.org'], ['http://www.example.com'], []]) {
    assert(await worker(`profileStore().then(async profile => {
      const request = await signedRequest(profile, 'both', DEMO_ORIGIN, undefined, undefined, ${JSON.stringify(above)});
      return chrome.runtime.sendNativeMessage('app.authpass.demo', request).then(() => false, () => true);
    })`), 'Accepted a form inside ' + above);
    assert.equal(screen(), 'idle');
  }
  console.log('Filled an embedded form of the same site, and AuthPass refused other sites around it');

  // Chrome hides a page that AuthPass covers completely. Simulate it, as
  // window sizes and positions differ between machines.
  await begin('/');
  await prompt();
  assert(await worker(`chrome.scripting.executeScript({
    target: { tabId: pending.tab.id },
    func: () => {
      Object.defineProperty(document, 'hidden', { value: true });
      document.dispatchEvent(new Event('visibilitychange', { bubbles: true }));
      return document.hidden && typeof bindLogin === 'function';
    },
  }).then(([{ result }]) => result)`), 'Not covered');
  await untouched();
  driver.write('personal@example.com\n');
  await finished();
  assert(await site('form.elements[0].value === "personal@example.com" && Boolean(form.elements[1].value)'),
    'Not filled while covered');
  console.log('Filled a page that another window covers');

  // Property assignment need not queue a mutation or an input event.
  await begin('/', 'form.elements[0].removeAttribute("autocomplete"); form.elements[0].name = "login"');
  await prompt();
  await site('form.elements[0].value = "existing"; true');
  driver.write('personal@example.com\n');
  await finished();
  assert(await site('form.elements[0].value === "existing" && !form.elements[1].value && inputs === 0'));

  for (const edit of [
    'form.replaceWith(form.cloneNode(true))',
    'form.querySelector("input").replaceWith(document.createElement("input"))',
    'form.method = "get"; form.method = "post"',
    'form.elements[0].type = "hidden"; form.elements[0].type = "text"',
    'form.elements[1].disabled = true',
    'form.elements[1].dispatchEvent(new Event("input", { bubbles: false }))',
    'form.elements[1].style.display = "none"',
    'form.appendChild(document.createElement("input")).type = "password"',
    'form.elements[2].formAction = "/other"',
    'const base = document.createElement("base"); base.href = "/moved/"; document.head.append(base); base.remove()',
    'form.insertBefore(form.firstElementChild, form.lastElementChild)',
    'const wrapper = form.parentNode; form.remove(); wrapper.append(form)',
    'form.querySelector("button").replaceWith(document.createElement("button"))',
  ]) {
    await begin('/');
    await prompt();
    await site(edit + ';true');
    await empty();
  }
  await begin('/');
  await prompt();
  await page('Page.navigate', { url: origin + '/password' });
  await until('replacement document', () => site('location.pathname === "/password" && document.readyState === "complete"'));
  await empty();
  await begin('/');
  await prompt();
  const second = await send('Target.createTarget', { url: 'about:blank' });
  await send('Target.activateTarget', { targetId: second.targetId });
  await empty();
  await send('Target.closeTarget', { targetId: second.targetId });
  console.log('Invalidated changed forms, navigation and tab switch');
  await disconnect();
}
