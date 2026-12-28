// Runs the extension's own field detection and filling in headless Chrome, on
// made-up forms on a loopback page. Needs no AuthPass, pairing or extension.
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { withChrome } from '../s11/chrome.mjs';
import { withSample } from './sample.mjs';

const [chrome, scratch] = process.argv.slice(2);
const root = await mkdtemp(join(resolve(scratch), 'fields-test-'));
const source = await readFile(join(import.meta.dirname, '../../../browser_extensions/autofill/src/fields.js'), 'utf8');

const boxes = '<input inputmode="numeric">'.repeat(6);
const code = '<input id="code" autocomplete="one-time-code">';
const login = '<form method="post"><input autocomplete="username"><input type="password"></form>';
const bank = (name = 'type="text" name="dn" id="lof5" maxlength="17"') =>
  `form.innerHTML = '<input type="hidden" name="d"><input ${name}><input type="password" id="pin" name="pin" maxlength="16">` +
  `<button type="button">Show</button><button>Login</button>'`;
// What the extension should ask AuthPass for, or false.
const pages = [
  ['a marked field', '/code', '', 'code'],
  ['a field beside a checkbox', '/code', `form.insertAdjacentHTML('beforeend', '<input type="checkbox">')`, 'code'],
  ['a section and mixed case', '/code', `field.setAttribute('autocomplete', 'section-a One-Time-Code')`, 'code'],
  ['a telephone keypad', '/code', `field.type = 'tel'; field.maxLength = 6`, 'code'],
  ['a number field', '/code', `field.type = 'number'`, 'code'],
  ['a field without a form', '/code', `form.outerHTML = '${code}'`, 'code'],
  ['a user name on display', '/code', `form.insertAdjacentHTML('afterbegin', '<input readonly value="sam">')`, 'code'],
  ['another form beside it', '/code', `document.body.insertAdjacentHTML('beforeend', '<form><input type="search"></form>')`, 'code'],
  ['a field beside a menu', '/code', `form.insertAdjacentHTML('beforeend', '<select><option>English</select>')`, 'code'],
  ['no marker', '/code', `field.removeAttribute('autocomplete')`, false],
  ['a marker only on a checkbox', '/code', `field.removeAttribute('autocomplete');
    form.insertAdjacentHTML('beforeend', '<input type="checkbox" autocomplete="one-time-code">')`, false],
  ['a field beside a text area', '/code', `form.insertAdjacentHTML('beforeend', '<textarea></textarea>')`, false],
  ['a filled field', '/code', `field.value = '1'`, false],
  ['a disabled field', '/code', `field.disabled = true`, false],
  ['a hidden field', '/code', `field.style.display = 'none'`, false],
  ['a masked field', '/code', `field.type = 'password'`, false],
  ['a field for a single digit', '/code', `field.maxLength = 1`, false],
  ['a box for each digit', '/digits', '', false],
  ['boxes that are all marked', '/code', `form.innerHTML = '${code}'.repeat(6)`, false],
  ['boxes with only the first marked', '/code',
    `form.innerHTML = '${boxes}'; form.elements[0].autocomplete = 'one-time-code'`, false],
  ['boxes that are enabled in turn', '/code', `form.innerHTML = '${boxes}';
    form.elements[0].autocomplete = 'one-time-code'; [...form.elements].slice(1).forEach(f => f.disabled = true)`, false],
  ['two code forms', '/code', `document.body.append(form.cloneNode(true))`, false],
  ['a form that sends the code elsewhere', '/code', `form.action = 'https://other.example.com/'`, false],
  ['a form that puts the code in the address', '/code', `form.method = 'get'`, false],
  ['a login form with a code', '/', `form.insertAdjacentHTML('beforeend', '${code}')`, false],
  ['a login form beside a code form', '/code', `document.body.insertAdjacentHTML('beforeend', '${login}')`, 'both'],
  ['a login form', '/', '', 'both'],
  ['a user name', '/username', '', 'username'],
  ['a password', '/password', '', 'password'],
  ['a password beside a filled user name', '/', `form.elements[0].value = 'sam'`, 'password'],
  ['a password beside a filled name without a marker', '/dynamic', `form.elements[0].value = 'sam'`, 'password'],
  // The page of a bank, whose names say nothing.
  ['a name that only its place tells', '/', bank(), 'both'],
  ['such a name that is filled', '/', bank() + `; form.elements[1].value = '123'`, 'password'],
  ['such a name behind the password', '/', bank() + '; form.append(form.elements[1])', 'password'],
  ['a field for something else', '/', bank('name="captcha"'), 'password'],
  ['a field with another purpose', '/', bank('name="dn" autocomplete="organization"'), 'password'],
  ['a field too short for a name', '/', bank('name="dn" maxlength="4"'), 'password'],
  ['a short field for digits', '/', bank('name="dn" inputmode="numeric" maxlength="6"'), 'password'],
  ['a number for digits', '/', bank('name="dn" inputmode="numeric" maxlength="8"'), 'both'],
  ...['q', 's', 'ctl00$txtKeyword', 'verification', 'smsTan', 'two_factor', 'cardnumber', 'website', 'workspace',
    'confirm', 'title', 'one-time-code', 'otp'].map(name =>
    ['a field called ' + name, '/', bank(`name="${name}"`), 'password']),
  ...['Kundennummer', 'account', 'verfueger', 'standort', 'j_id12:33'].map(name =>
    ['a field called ' + name, '/', bank(`name="${name}"`), 'both']),
  ['a field in a search', '/', bank('name="dn" role="searchbox"'), 'password'],
  ['a trap for programs', '/', bank('name="dn" style="position: absolute; left: -9999px"'), 'password'],
  ...['<textarea></textarea>', '<select><option>1</select>', '<input type="number">', '<input type="search">',
    '<input type="date">'].map(other =>
    ['a name beside ' + other, '/', bank() + `; form.insertAdjacentHTML('beforeend', '${other}')`, 'password']),
  ['a name beside a checkbox', '/', bank() + `; form.insertAdjacentHTML('beforeend', '<input type="checkbox">')`, 'both'],
  ['two fields without a telling name', '/', bank('name="dn"><input name="pn"'), 'password'],
  ['a filled user name alone', '/username', `form.elements[0].value = 'sam'`, false],
  ['a filled password', '/', `form.elements[1].value = 'x'`, false],
  // Stand in for fields that Chrome filled in, but still hides.
  ['a password that Chrome filled in beside a name', '/', `form.elements[0].value = 'sam';
    form.elements[1].matches = it => it === ':autofill'`, false],
  ['a login that Chrome filled in', '/', `for (const field of [...form.elements].slice(0, 2)) {
    const { matches } = field;
    field.matches = it => it === ':autofill' || matches.call(field, it);
  }`, 'both'],
  ['a filled user name and password', '/', `form.elements[0].value = 'sam'; form.elements[1].value = 'x'`, false],
];

try {
  await withSample(root, true, (origin, args) => withChrome(chrome, root, async (_, product, api) => {
    const { targetInfos } = await api.send('Target.getTargets');
    const page = await api.attach(targetInfos.find(t => t.type === 'page').targetId);
    async function evaluate(expression) {
      const { result, exceptionDetails } = await page('Runtime.evaluate', { expression, returnByValue: true });
      assert(!exceptionDetails, exceptionDetails?.exception?.description);
      return result.value;
    }
    let visits = 0;
    async function visit(path, edit) {
      const query = '?' + ++visits;
      await page('Page.navigate', { url: origin + path + query });
      for (let i = 0; ; i++) {
        if (await evaluate(`location.search === '${query}' && document.readyState === 'complete' &&
          typeof submissions === 'number'`)) break;
        assert(i < 200, 'Missing page');
        await delay(25);
      }
      await evaluate(source + `; var field = document.querySelector('#user_otp_attempt'); { ${edit} } true`);
    }

    for (const [name, path, edit, expected] of pages) {
      await visit(path, edit);
      assert.equal(await evaluate('inspectLogin() && inspectLogin().step'), expected, name);
    }

    // Stands in for the worker, which checked and decrypted the answer.
    async function fill(path, reply, edit = '', before = '') {
      await visit(path, before);
      return evaluate(`(() => {
        let receive;
        let confirmed = false;
        const port = {
          onDisconnect: { addListener() {} }, onMessage: { addListener(it) { receive = it; } },
          postMessage(it) { confirmed = it; }, disconnect() {},
        };
        globalThis.chrome = { runtime: { connect: ({ name }) => { port.name = name; return port; } } };
        const shown = [...document.querySelectorAll('input:not([type=hidden])')];
        bindLogin(inspectLogin(), true, () => {});
        ${edit};
        receive(${JSON.stringify(reply)});
        return [port.name, ...shown.map(f => f.value), confirmed, inputs, changes, submissions].join();
      })()`);
    }
    const answer = (...args) => fill('/code', ...args);
    assert.equal(await answer({ code: '012345' }), 'field:code,012345,true,1,1,0');
    assert.equal(await answer({ code: '012345' }, '', `field.type = 'number'`), 'field:code,012345,true,1,1,0');
    const nothing = 'field:code,,false,0,0,0';
    // Cut off at the end, it would never work.
    assert.equal(await answer({ code: '01234567' }, '', 'field.maxLength = 6'), nothing);
    assert.equal(await answer({ password: 'x' }), nothing);
    assert.equal(await answer({ code: '012345', password: 'x' }), nothing);
    for (const edit of [
      `form.action = 'https://other.example.com/'`,
      `field.autocomplete = 'username'; field.autocomplete = 'one-time-code'`,
      `form.append(document.createElement('input'))`,
      `field.replaceWith(field.cloneNode())`,
    ]) assert.equal(await answer({ code: '012345' }, edit), nothing, edit);
    assert.equal(await fill('/', { username: '123', password: 'x' }, '', bank()), 'field:both,123,x,true,2,2,0');
    assert.equal(await fill('/', { username: '123', password: 'x' },
      `form.insertAdjacentHTML('beforeend', '<textarea></textarea>')`, bank()), 'field:both,,,false,0,0,0');
    const remember = (reply, edit) => fill('/', reply, edit, `form.elements[0].value = 'sam'`);
    assert.equal(await remember({ password: 'x' }), 'field:password,sam,x,true,1,1,0');
    assert.equal(await remember({ username: 'eve', password: 'x' }), 'field:password,sam,,false,0,0,0');
    assert.equal(await remember({ password: 'x' }, `form.elements[1].value = 'typed'`),
      'field:password,sam,typed,false,0,0,0');
    // With and without telling anyone.
    for (const event of ['', `; form.elements[0].dispatchEvent(new Event('input'))`]) {
      assert.equal(await remember({ password: 'x' }, `form.elements[0].value = 'eve'` + event),
        'field:password,eve,,false,0,0,0');
      assert.equal(await remember({ password: 'x' }, `form.elements[0].value = ''` + event),
        'field:password,,,false,0,0,0');
    }
    console.log(product + ' found and filled the right fields on ' + pages.length + ' pages');
  }, { args }));
} finally {
  await rm(root, { recursive: true, force: true, maxRetries: 5 });
}
