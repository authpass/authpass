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
const maskedCodes = (await readFile(join(import.meta.dirname,
  '../../android/app/src/test/resources/autofill-password-fields.txt'), 'utf8')).trim().split(/\r?\n/);
assert(maskedCodes.length && maskedCodes.every(name => /^[a-z0-9_-]+$/i.test(name)));

const boxes = '<input inputmode="numeric">'.repeat(6);
const split = '<input autocomplete="one-time-code" maxlength="1">' + '<input maxlength="1">'.repeat(5);
const changing = '<input type="password" autocomplete="current-password" value="old">' +
  '<input type="password" autocomplete="new-password" value="updated">'.repeat(2);
const code = '<input id="code" autocomplete="one-time-code">';
const login = '<form method="post"><input autocomplete="username"><input type="password"></form>';
const bank = (name = 'type="text" name="dn" id="lof5" maxlength="17"') =>
  `form.innerHTML = '<input type="hidden" name="d"><input ${name}><input type="password" id="pin" name="pin" maxlength="16">` +
  `<button type="button">Show</button><button>Login</button>'`;
const fresh = '<input type="password" autocomplete="new-password">';
const email = '<input type="email" autocomplete="username">';
const hiddenName = (purpose, value) => `<input autocomplete="${purpose}" value="${value}" style="display:none">`;
// Forms with a new password, and what AuthPass should hear about them, or false.
const signUps = [
  ['a user name and a password', email + fresh, { username: '' }],
  ['a password to repeat', email + fresh + fresh, { username: '' }],
  ['a password alone', fresh, {}],
  ['a password to repeat alone', fresh + fresh, {}],
  ['a user name on display', `<input readonly autocomplete="username" value="sam">` + fresh, { username: 'sam' }],
  ['a user name from the step before', email.replace('>', ' value="sam@example.com">') + fresh,
    { username: 'sam@example.com' }],
  ['an email address without a marker', '<input type="email" name="email">' + fresh, { username: '' }],
  ['an email address beside a user name', '<input autocomplete="username"><input type="email" autocomplete="email">' + fresh,
    { username: '' }],
  ['a full name and a birthday', email + '<input name="fullname"><input type="date"><select><option>1</select>' + fresh,
    { username: '' }],
  ['checkboxes and a hidden field', email + fresh + '<input type="checkbox"><input type="hidden" name="token" value="1">',
    { username: '' }],
  ['the shorter of two limits', email + fresh.replace('>', ' maxlength="32">') + fresh.replace('>', ' maxlength="16">'),
    { username: '', maxLength: 16 }],
  ['the longer of two minimums', email + fresh.replace('>', ' minlength="8">') + fresh.replace('>', ' minlength="12" maxlength="12">'),
    { username: '', minLength: 12, maxLength: 12 }],
  ['a minimum over the limit', email + fresh.replace('>', ' minlength="12">') + fresh.replace('>', ' maxlength="8">'), false],
  ['a minimum that is too long', email + fresh.replace('>', ' minlength="129">'), false],
  // A step before can leave the name where nobody sees it.
  ['a hidden user name', hiddenName('username', 'sam') + fresh, { username: 'sam' }],
  ['a hidden email address', hiddenName('email', 'sam@example.com') + fresh, { username: 'sam@example.com' }],
  ['a user name of the hidden type', '<input type="hidden" autocomplete="username" value="sam">' + fresh, { username: 'sam' }],
  ['an email address of the hidden type', '<input type="hidden" name="user[email]" value="sam@example.com">' + fresh,
    { username: 'sam@example.com' }],
  ['a number of the hidden type', '<input type="hidden" name="user_id" value="123">' + fresh, {}],
  ['an empty hidden user name', hiddenName('username', '') + fresh, {}],
  ['a hidden user name before a hidden email address',
    hiddenName('email', 'sam@example.com') + hiddenName('username', 'sam') + fresh, { username: 'sam' }],
  ['the same hidden user name twice', hiddenName('username', 'sam').repeat(2) + fresh, { username: 'sam' }],
  ['two hidden user names', hiddenName('username', 'sam') + hiddenName('username', 'eve') + fresh, false],
  ['a hidden user name beside an empty one', hiddenName('username', 'sam') + email + fresh, false],
  ['a hidden user name beside another one', hiddenName('username', 'eve') + email.replace('>', ' value="sam">') + fresh, false],
  ['a hidden copy of the user name', hiddenName('username', 'sam') + email.replace('>', ' value="sam">') + fresh,
    { username: 'sam' }],
  ['a hidden email address beside a user name', hiddenName('email', 'sam@example.com') + '<input autocomplete="username">' + fresh,
    { username: '' }],
  ['a user name with spaces around it', '<input autocomplete="username" value=" sam ">' + fresh, { username: ' sam ' }],
  ['a section and mixed case', email + fresh.replace('new-password', 'section-a New-Password'), { username: '' }],
  ['a current password', email + fresh + '<input type="password" autocomplete="current-password">', false],
  ['a hidden current password', email + fresh +
    '<input type="password" autocomplete="current-password" style="display:none">', false],
  ['a disabled current password', fresh + '<input type="password" autocomplete="current-password" disabled>', false],
  ['a password without a marker', email + '<input type="password">' + fresh, false],
  ['a hidden unmarked password', email + '<input style="display:none" type="password">' + fresh, false],
  ['a hidden confirmation', fresh + fresh.replace('>', ' style="display:none">'), false],
  ['a one-time code', email + fresh + code, false],
  ['a code in a text area', fresh + '<textarea autocomplete="one-time-code"></textarea>', false],
  ['three passwords', email + fresh + fresh + fresh, false],
  ['no marker at all', email + '<input type="password"><input type="password">', false],
  ['a marker on another field', email + '<input name="company" autocomplete="new-password">' + fresh, false],
  ['a disabled confirmation', email + fresh + fresh.replace('>', ' disabled>'), false],
  ['a filled password', email + fresh.replace('>', ' value="x">') + fresh, false],
  ['a PIN', email + fresh.replace('>', ' maxlength="4">'), false],
  ['two user names', email + email + fresh, false],
  ['an empty user name on display', `<input readonly autocomplete="username">` + fresh, false],
  ['a user name with a hidden character', email.replace('>', ' value="sam\\u202e@example.com">') + fresh, false],
  ['a user name that is too long', email.replace('>', ` value="${'a'.repeat(101)}">`) + fresh, false],
];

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
  ['OTP name and label without marker', '/code', "field.removeAttribute('autocomplete')", 'code'],
  ['no OTP hint', '/code', "form.innerHTML = '<input inputmode=numeric maxlength=6>'", false],
  ['unmarked authenticator code', '/code', "form.innerHTML = '<input name=authenticatorCode>'", 'code'],
  ...['cardSecurityCode', 'CVVSecurityCode', 'cvv2_verification_code', 'ccv_security_code', 'cvn_verification_code',
    'cc_security_code', 'ccVerificationCode', 'CVCVerificationCode', 'CVNSecurityCode', 'CCVSecurityCode',
    'CSCSecurityCode', 'CCVerificationCode', 'billingCVCVerificationCode',
    'CVVsecurityCode', 'CVVverificationCode', 'CCsecurityCode', 'CCverificationCode',
    'CVCsecurityCode', 'CVCverificationCode', 'CSCsecurityCode', 'CVNverificationCode',
    'cvcsecuritycode', 'ccvsecuritycode', 'CCVsecurityCode', 'billingCCsecurityCode',
    'cardCCverificationCode', 'CC2SecurityCode', 'CC2securityCode', 'CVC2securityCode'].map(name =>
    ['unmarked security code on card: ' + name, '/code', `form.innerHTML = '<input name=${name}>'`, false]),
  ...['acc_verification_code', 'accVerificationCode', 'ACCVerificationCode', 'ACCsecurityCode',
    'ACCverificationCode', 'UCCverificationCode', 'successVerificationCode', 'verification_code_cc'].map(name =>
    ['a code for an account: ' + name, '/code', `form.innerHTML = '<input name=${name}>'`, 'code']),
  ['a label ending in Cc', '/code', "form.innerHTML = '<label>Cc<input name=verificationCode></label>'", 'code'],
  ['split OTP', '/code', "form.innerHTML = '" + split + "'", 'code'],
  ['partly filled split OTP', '/code', "form.innerHTML = '" + split + "'; form.elements[1].value='2'", false],
  ['disabled digit', '/code', "form.innerHTML = '" + split + "'; form.elements[4].disabled=true", false],
  ...['disabled', 'readonly'].map(lock => [
    'two filled ' + lock + ' digits in an eight-box code', '/code',
    "form.innerHTML = '" + split + `<input maxlength="1" value="2" ${lock}>`.repeat(2) + "'", false,
  ]),
  ['split OTP without autocomplete', '/code', "form.innerHTML = '" +
    split.replace('autocomplete="one-time-code"', 'name="otp0"') + "'", 'code'],
  ['change and confirm password', '/', "form.innerHTML = '" + changing + "'", 'save-login'],
  ['mismatched confirmation', '/', "form.innerHTML = '" + changing + "'; form.elements[2].value='other'", false],
  ...maskedCodes.flatMap(name => [
    ['masked ' + name, '/', "form.elements[1].name = '" + name + "'", false],
    ['no save for ' + name, '/', "form.elements[1].name = '" + name +
      "'; form.elements[0].value='sam'; form.elements[1].value='x'", false],
  ]),
  ['passcode as password', '/', "form.elements[1].name='passcode'", 'both'],
  ['passcode with SMS hint', '/', "form.elements[1].name='passcode'; form.elements[1].placeholder='Sent via SMS'", false],
  ['never save passcode', '/', "form.elements[1].name='passcode'; form.elements[0].value='sam'; form.elements[1].value='x'", false],
  ['a marker only on a checkbox', '/code', `field.removeAttribute('autocomplete');
    form.insertAdjacentHTML('beforeend', '<input type="checkbox" autocomplete="one-time-code">')`, false],
  ['a field beside a text area', '/code', `form.insertAdjacentHTML('beforeend', '<textarea></textarea>')`, false],
  ['a filled field', '/code', `field.value = '1'`, false],
  ['a disabled field', '/code', `field.disabled = true`, false],
  ['a hidden field', '/code', `field.style.display = 'none'`, false],
  ['a masked field', '/code', `field.type = 'password'`, false],
  ['a field for a single digit', '/code', `field.maxLength = 1`, false],
  ['a box for each digit', '/digits', '', 'code'],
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
  ['card without login marker', '/', bank('name="cardnumber"'), false],
  ['card with explicit login marker', '/', bank('name="cardnumber"') + "; form.querySelector('#pin').autocomplete='current-password'", 'password'],
  ...['q', 's', 'ctl00$txtKeyword', 'verification', 'smsTan', 'two_factor', 'website', 'workspace',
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
  ['a filled user name alone', '/username', `form.elements[0].value = 'sam'`, 'remember-username'],
  ['a typed password alone', '/password', `form.elements[0].value = 'synthetic'`, 'save-password'],
  ['a hidden account beside a password', '/password', `form.elements[0].value = 'synthetic';
    form.insertAdjacentHTML('beforeend', '<input type="hidden" autocomplete="username" value="eve">')`, false],
  ['a hidden account without an email address', '/password', `form.elements[0].value = 'synthetic';
    form.insertAdjacentHTML('beforeend', '<input type="hidden" name="user_name" value="eve">')`, false],
  ['a CSRF token beside a password', '/password', `form.elements[0].value = 'synthetic';
    form.insertAdjacentHTML('beforeend', '<input type="hidden" name="csrf" value="token">')`, 'save-password'],
  ['a code named username', '/username', `form.elements[0].name = 'sms_otp'`, false],
  ['an unsafe name', '/username', `form.elements[0].value = 'sam\\u202e'`, false],
  ['a filled password', '/', `form.elements[1].value = 'x'`, false],
  ['a confirmation that Chrome filled but still hides', '/',
    `form.innerHTML = '${fresh}${fresh}';
     const confirm = form.elements[1];
     const matches = confirm.matches;
     confirm.matches = it => it === ':autofill' || matches.call(confirm, it)`, false],
  // Stand in for fields that Chrome filled in, but still hides.
  ['a password that Chrome filled in beside a name', '/', `form.elements[0].value = 'sam';
    form.elements[1].matches = it => it === ':autofill'`, false],
  ['a login that Chrome filled in', '/', `for (const field of [...form.elements].slice(0, 2)) {
    const { matches } = field;
    field.matches = it => it === ':autofill' || matches.call(field, it);
  }`, 'both'],
  ['a filled user name and password', '/', "form.elements[0].value = 'sam'; form.elements[1].value = 'x'", 'save-login'],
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
    const signUp = fields => `form.innerHTML = \`${fields}<button>Sign up</button>\``;
    for (const [name, fields, expected] of signUps) {
      await visit('/', signUp(fields));
      const found = await evaluate(`(login => login && [login.step, newLoginOptions(login)])(inspectLogin())`);
      assert.deepEqual(found && [found[0], JSON.parse(found[1])], expected && ['new-login', expected], name);
    }
    // The public pages to try AuthPass on. They lead to each other.
    for (const [path, other, expected] of [
      ['/autofill-test.html', '/autofill-test-sign-up.html', 'both'],
      ['/autofill-test-sign-up.html', '/autofill-test.html', 'new-login'],
    ]) {
      await page('Page.navigate', { url: origin + path });
      for (let i = 0; !await evaluate(`location.pathname === '${path}' && document.readyState === 'complete'`); i++) {
        assert(i < 200, 'Missing page');
        await delay(25);
      }
      assert(await evaluate(`!document.scripts.length && !document.querySelector('input[name]') &&
        document.querySelector('meta[http-equiv]').content.includes("form-action 'none'") &&
        [...document.links].map(it => it.href).join() === '${origin + other}'`), path);
      assert.equal(await evaluate(source + '; inspectLogin().step'), expected, path);
    }
    // Which one gets the login is up to the person, but a page with a login
    // form asks for one as before.
    for (const [name, fields, expected] of [
      ['a login form beside it', email + fresh, 'both'],
      ['a second form with a new password', fresh, false],
    ]) {
      await visit('/', signUp(fields) + (expected
        ? `; document.body.insertAdjacentHTML('beforeend', '${login}')` : '; document.body.append(form.cloneNode(true))'));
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
    const digits = "form.innerHTML = '" + split + "'";
    assert.equal(await answer({ code: '012345' }, '', digits), 'field:code,0,1,2,3,4,5,true,6,6,0');
    for (const [value, edit] of [['01234567', ''], ['012345', 'form.elements[2].replaceWith(form.elements[2].cloneNode())'],
      ['012345', 'form.elements[1].maxLength = 2; form.elements[1].maxLength = 1']]) {
      assert.equal(await answer({ code: value }, edit, digits), 'field:code,,,,,,,false,0,0,0');
    }
    const typed = "form.elements[0].value='sam'; form.elements[1].value='typed'";
    assert.equal(await fill('/username', { remembered: true }, '', "form.elements[0].value='sam'"),
      'field:remember-username,sam,true,0,0,0');
    assert.equal(await fill('/password', { saved: true }, '', "form.elements[0].value='typed'"),
      'field:save-password,typed,true,0,0,0');
    assert.equal(await fill('/password', { password: 'stored' }), 'field:next-password,stored,true,1,1,0');
    assert.equal(await fill('/password', { password: 'stored' },
      "form.insertAdjacentHTML('beforeend', '<input type=hidden autocomplete=username value=eve>')"),
      'field:next-password,,false,0,0,0');
    assert.equal(await fill('/', { saved: true }, '', typed), 'field:save-login,sam,typed,true,0,0,0');
    assert.equal(await fill('/', { username: 'other', password: 'stored' }, '', typed),
      'field:save-login,other,stored,true,2,2,0');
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
    // The page keeps what it told AuthPass as the first message.
    const create = (fields, reply, edit) => fill('/', reply, edit, signUp(fields));
    const both = { username: 'sam', password: 'secret' };
    assert.equal(await create(email + fresh + fresh, both), 'field:new-login,sam,secret,secret,true,3,3,0');
    assert.equal(await create(email + fresh, both), 'field:new-login,sam,secret,true,2,2,0');
    assert.equal(await create(fresh, { password: 'secret' }), 'field:new-login,secret,true,1,1,0');
    const known = email.replace('>', ' value="sam">');
    assert.equal(await create(known + fresh + fresh, { password: 'secret' }),
      'field:new-login,sam,secret,secret,true,2,2,0');
    const untouched = (...values) => ['field:new-login', ...values, options(values[0]), '0,0,0'].join();
    const options = username => JSON.stringify({ username });
    for (const [fields, reply, edit, ...values] of [
      [known + fresh, both, '', 'sam', ''],
      [email + fresh + fresh, { password: 'secret' }, '', '', '', ''],
      [email + fresh + fresh, both, `form.elements[2].remove()`, '', '', ''],
      [email + fresh + fresh, both, `form.elements[2].value = 'typed'`, '', '', 'typed'],
      [email + fresh, both, `form.insertAdjacentHTML('beforeend', '${fresh}')`, '', ''],
      [email + fresh, both, `form.elements[1].autocomplete = 'current-password'`, '', ''],
    ]) assert.equal(await create(fields, reply, edit), untouched(...values), fields + edit);
    // The account must stay the one that AuthPass showed and saved.
    assert.equal(await create(known + fresh, { password: 'secret' }, `form.elements[0].value = 'eve'`),
      ['field:new-login', 'eve', '', options('sam'), '0,0,0'].join());
    // Also if nobody sees it change.
    const secret = hiddenName('username', 'sam');
    assert.equal(await create(secret + fresh, { password: 'secret' }), 'field:new-login,sam,secret,true,1,1,0');
    assert.equal(await create(secret + fresh, { password: 'secret' }, `form.elements[0].value = 'eve'`),
      ['field:new-login', 'eve', '', options('sam'), '0,0,0'].join());
    assert.equal(await create(email + fresh, both, `form.insertAdjacentHTML('beforeend', '${secret}')`), untouched('', ''));
    // Cut off at the end, the saved password would never work.
    const short = fresh.replace('>', ' maxlength="8">');
    const limit = JSON.stringify({ username: '', maxLength: 8 });
    assert.equal(await create(email + short, { username: 'sam', password: 'a'.repeat(9) }),
      ['field:new-login', '', '', limit, '0,0,0'].join());
    assert.equal(await create(email + short, both, `form.elements[1].maxLength = 7`),
      ['field:new-login', '', '', limit, '0,0,0'].join());
    console.log(product + ' found and filled the right fields on ' + (pages.length + signUps.length) + ' pages');
  }, { args }));
} finally {
  await rm(root, { recursive: true, force: true, maxRetries: 5 });
}
