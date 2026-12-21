import assert from 'node:assert/strict';
import { setTimeout as delay } from 'node:timers/promises';

async function until(label, probe) {
  for (let attempt = 0; attempt < 120; attempt++) {
    const value = await probe();
    if (value) return value;
    await delay(50);
  }
  throw Error('Timeout waiting for ' + label);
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

export async function check({ send, attach }, page, id, origin, driver, screen) {
  const target = await until('extension', async () =>
    (await send('Target.getTargets')).targetInfos.find(t =>
      t.type === 'service_worker' && t.url === 'chrome-extension://' + id + '/worker.js'));
  const worker = evaluate(await attach(target.targetId));
  const site = evaluate(page);
  await until('worker initialization', () => worker('typeof start === "function"'));

  async function begin(path, edit = '') {
    const url = origin + path;
    await page('Page.navigate', { url });
    await until('fixture', () => site('location.href === ' + JSON.stringify(url) +
      ' && document.readyState === "complete" && typeof submissions === "number"'));
    await until('active tab', () => worker(
      'chrome.tabs.query({active:true}).then(([tab]) => eligible(tab) && tab.url === ' +
        JSON.stringify(url) + ')'));
    if (edit) await site(edit + ';true');
    // Call the exact toolbar handler inside the disposable extension worker.
    await worker('chrome.tabs.query({active:true}).then(([tab]) => start(tab))');
  }

  async function untouched() {
    assert(await site('inputs === 0 && changes === 0 && submissions === 0 && ' +
      '[...document.querySelectorAll("input")].every(f => !f.value)'), 'Unexpected field change');
  }

  async function prompt() {
    await until('native host connection', () => worker('Boolean(pending?.host)'));
    await until('AuthPass chooser', () => screen() === 'prompt');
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

  await begin('/', 'form.querySelector("input").value = "existing"');
  await finished();
  assert(await site('form.querySelector("input").value === "existing" && inputs === 0'));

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
  console.log('Rejected unsafe and ambiguous forms');

  for (const edit of [
    'form.replaceWith(form.cloneNode(true))',
    'form.querySelector("input").replaceWith(document.createElement("input"))',
    'form.method = "get"; form.method = "post"',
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
}
