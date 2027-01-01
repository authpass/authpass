// Always launch a new Firefox with a disposable profile. Windows uses a
// temporary registration on the dedicated AuthPassTest desktop only.
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { createHash, randomUUID, randomBytes, createCipheriv, createDecipheriv, hkdfSync } from 'node:crypto';
import { once } from 'node:events';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { connect, createServer } from 'node:net';
import { join, resolve } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';
import { session, until } from './marionette.mjs';
import { withSample } from '../../../authpass/_tools/chrome_fill/sample.mjs';

const [firefox, scratch, evidence, kit] = process.argv.slice(2);
const windows = process.platform === 'win32';
const linux = process.platform === 'linux';
if (!firefox || !scratch || (!windows && !linux && process.platform !== 'darwin')) {
  throw Error('Usage: node check.mjs FIREFOX SCRATCH [EVIDENCE]');
}
if (kit && (process.env.AUTHPASS_FIREFOX_SMOKE !== '1' || !(linux || windows))) {
  throw Error('Real app tests require the isolated smoke environment');
}
if (windows && (process.env.USERNAME !== 'AuthPassTest' || (!kit && !process.env.AUTHPASS_FIREFOX_FIXTURE))) {
  throw Error('Use the disposable Windows scenario');
}
const dir = windows ? resolve(scratch, 'firefox-test') : mkdtempSync(resolve(scratch, 'firefox-'));
if (windows) mkdirSync(dir);
const profile = join(dir, 'profile');
const bundled = windows && !kit;
const extension = bundled ? resolve(scratch, 'extension') : join(dir, 'extension');
const id = 'autofill@authpass.app';
const token = randomUUID();
const run = randomUUID();
const challenge = randomUUID();
const { subtle } = crypto;
const bytes = value => Buffer.from(value, 'base64');
const encode = data => Buffer.from(data).toString('base64');
const box = await subtle.generateKey('X25519', false, ['deriveBits']);
const app = encode(await subtle.exportKey('raw', box.publicKey));
const commitment = createHash('sha256').update(['AuthPass pairing 2', run, app].join('\n')).digest('base64');
let signing, replies, comparison, paired = false, approved = false;
let origin;
const actions = [];
let previousNonce, saveKey, expectedSave;
let delay;

async function answer(request) {
  if (request.discover) return request.pairing === 2 ? { run, commitment } : { run };
  if (request.signing) {
    assert(request.run === run && request.commitment === commitment && !signing);
    signing = await subtle.importKey('raw', bytes(request.signing), 'Ed25519', false, ['verify']);
    const peer = await subtle.importKey('raw', bytes(request.box), 'X25519', false, []);
    const secret = await subtle.deriveBits({ name: 'X25519', public: peer }, box.privateKey, 256);
    const salt = Buffer.from(['AuthPass demo 2', run, app, request.signing, request.box].join('\n'));
    const derive = label => Buffer.from(hkdfSync('sha256', secret, salt, label, 32));
    replies = derive('replies');
    comparison = derive('compare').subarray(0, 4).toString('hex').toUpperCase();
    return { app };
  }
  const body = Buffer.from(request.body);
  assert(await subtle.verify('Ed25519', signing, bytes(request.signature), body));
  const data = JSON.parse(request.body);
  assert(data.app === app && data.run === run && !data.manual && !data.version);
  function seal(reply) {
    const iv = randomBytes(12);
    const cipher = createCipheriv('aes-256-gcm', replies, iv);
    cipher.setAAD(body);
    return { sealed: encode(Buffer.concat([iv, cipher.update(JSON.stringify(reply)), cipher.final(), cipher.getAuthTag()])) };
  }
  if (data.step === 'pair') {
    await until('matching pairing codes', () => approved);
    return seal({ challenge });
  }
  if (data.step === 'stored') {
    assert(approved && data.nonce === challenge);
    paired = true;
    return seal({ paired });
  }
  assert(paired);
  if (data.step === 'status') {
    saveKey = randomBytes(32);
    return seal({ paired, locked: false, codes: true, newLogin: true,
      splitLogin: true, saveKey: encode(saveKey) });
  }
  assert(data.origin === origin && !data.above);
  actions.push(data.step);
  console.log('Verified request', data.step);
  if (delay) await delay.promise;
  if (data.step === 'code') return seal({ code: '123456' });
  if (data.step === 'username') {
    previousNonce = data.nonce;
    return seal({ username: 'sample' });
  }
  if (data.step === 'password') {
    assert(previousNonce && data.options === previousNonce);
    return seal({ password: 'synthetic-only' });
  }
  if (data.step === 'save-login') {
    const box = bytes(data.options);
    const cipher = createDecipheriv('aes-256-gcm', saveKey, box.subarray(0, 12));
    saveKey = undefined;
    cipher.setAAD(Buffer.from(origin));
    cipher.setAuthTag(box.subarray(-16));
    const payload = Buffer.concat([cipher.update(box.subarray(12, -16)), cipher.final()]);
    assert.deepEqual(JSON.parse(payload), expectedSave);
    return seal({ saved: true });
  }
  if (data.step === 'new-login') assert(JSON.parse(data.options).username === '');
  else assert(data.step === 'both');
  return seal({ username: 'sample', password: 'synthetic-only' });
}

const host = createServer(socket => {
  let text = '';
  socket.on('error', () => {});
  socket.on('data', async chunk => {
    text += chunk;
    if (!text.endsWith('\n')) return;
    const message = JSON.parse(text);
    assert(message.token === token);
    const reply = Buffer.from(JSON.stringify(await answer(message.request)));
    const header = Buffer.alloc(4);
    header.writeUInt32LE(reply.length);
    socket.end(Buffer.concat([header, reply]));
  });
});

function buildHost() {
  if (windows) return process.env.AUTHPASS_FIREFOX_FIXTURE;
  if (linux) {
    const path = join(dir, 'native-fixture');
    writeFileSync(path, '#!' + process.execPath + '\nimport("./fixture.mjs");\n', { mode: 0o700 });
    return path;
  }
  const tools = join(import.meta.dirname, '../../../authpass/_tools/s1');
  const target = ['-target', 'arm64-apple-macosx15.0'];
  const compile = (file, object, ...flags) => execFileSync('clang',
    [...target, '-fobjc-arc', '-c', file, '-o', object, ...flags], { cwd: dir });
  compile(join(tools, 'Peer.m'), 'peer.o', '-DS1_RUNNER="test"', '-DS1_FIREFOX');
  compile(join(import.meta.dirname, 'check_parent.m'), 'main.o', '-DTEST_NODE=' + JSON.stringify(process.execPath));
  const path = join(dir, 'test-host');
  execFileSync('swiftc', [...target, '-parse-as-library', '-framework', 'Foundation', '-framework', 'Security',
    join(tools, 'PeerIdentity.swift'), 'peer.o', 'main.o', '-o', path], { cwd: dir });
  return path;
}

async function installFixture() {
  host.listen(0, '127.0.0.1');
  await once(host, 'listening');
  writeFileSync(join(dir, 'endpoint.json'), JSON.stringify({ token, port: host.address().port }));
  const path = buildHost();
  writeFileSync(join(dir, 'fixture.mjs'), readFileSync(join(import.meta.dirname, 'fixture.mjs')));
  const folder = join(dir, linux ? 'native-messaging-hosts' : 'NativeMessagingHosts');
  mkdirSync(folder);
  const manifest = { name: 'app.authpass.demo', description: 'Synthetic fixture', type: 'stdio', path, allowed_extensions: [id] };
  writeFileSync(join(folder, 'app.authpass.demo.json'), JSON.stringify(manifest));
}

let desktop, inline;
// Keep the normal finally blocks on Ctrl-C and timeout. Killing the driver
// outright would leave the smoke helper registered for the whole account.
let interrupted = false;
let browserProcess;
function interrupt() {
  interrupted = true;
  browserProcess?.kill();
}
async function check(_, resolver) {
  const port = resolver[0].match(/127\.0\.0\.1:(\d+)/)[1];
  origin = 'https://login.example.com:' + port;
  if (!bundled) {
    const { assemble } = await import('./package.mjs');
    assemble(extension);
  }
  mkdirSync(profile);
  const prefs = { 'marionette.port': 0, 'network.dns.localDomains': 'login.example.com',
    'network.proxy.type': 0, 'network.trr.mode': 5, 'browser.shell.checkDefaultBrowser': false,
    'browser.startup.page': 0, 'signon.rememberSignons': false, 'browser.startup.firstrunSkipsHomepage': true };
  if (linux && !kit) {
    const { inlineFixture } = await import('./inline_fixture.mjs');
    inline = await inlineFixture(Number(port), prefs);
  }
  writeFileSync(join(profile, 'user.js'), Object.entries(prefs).map(([name, value]) =>
    'user_pref(' + JSON.stringify(name) + ', ' + JSON.stringify(value) + ');').join('\n'));
  if (!kit) await installFixture();

  if (interrupted) throw Error('Interrupted');
  const child = spawn(firefox, ['-headless', '-no-remote', '-profile', profile,
    '--marionette', '--remote-allow-system-access', 'about:blank'], {
    env: { ...process.env, MOZ_CRASHREPORTER_DISABLE: '1', MOZ_HEADLESS: '1',
      MOZ_REMOTE_ALLOW_SYSTEM_ACCESS: '1' },
    stdio: ['ignore', 'inherit', 'inherit'],
  });
  const closed = once(child, 'close');
  browserProcess = child;
  let pipe;
  try {
    const active = join(profile, 'MarionetteActivePort');
    await until('Marionette', () => {
      if (child.exitCode !== null) throw Error('Firefox exited with ' + child.exitCode);
      return existsSync(active);
    });
    pipe = connect(Number(readFileSync(active)), '127.0.0.1');
    pipe.setTimeout(20000, () => pipe.destroy());
    const send = await session(pipe);
    const evaluate = async (script, ...args) => (await send('WebDriver:ExecuteScript', { script, args })).value;
    async function screenshot(name) {
      if (!evidence) return;
      const { value } = await send('WebDriver:TakeScreenshot', { full: true });
      writeFileSync(join(evidence, name + '.png'), Buffer.from(value, 'base64'), { flag: 'wx' });
    }
    const info = await send('WebDriver:NewSession', { acceptInsecureCerts: true });
    assert(info.capabilities.acceptInsecureCerts);
    console.log('Firefox', info.capabilities.browserVersion);
    if (!windows && !kit) {
      await send('Marionette:SetContext', { value: 'chrome' });
      await evaluate(`
      for (const key of ['XREUserNativeManifests', 'XRESysNativeManifests']) {
        const folder = Cc['@mozilla.org/file/local;1'].createInstance(Ci.nsIFile);
        folder.initWithPath(arguments[0]);
        if (Services.dirsvc.has(key)) Services.dirsvc.undefine(key);
        Services.dirsvc.set(key, folder);
        if (!Services.dirsvc.get(key, Ci.nsIFile).equals(folder)) throw Error('Native directory mismatch');
      }`, dir);
      await send('Marionette:SetContext', { value: 'content' });
    }
    assert.equal((await send('Addon:Install', { path: extension, temporary: true })).value, id);
    await until('compare button', () => evaluate('return document.querySelector("#pair")?.disabled === false'));
    if (desktop) await desktop.begin(evaluate);
    await evaluate('document.querySelector("#pair").click()');
    const readCode = () => evaluate('return document.querySelector("output").textContent.replace(" ", "")');
    if (desktop) {
      await desktop.compare(await until('comparison', readCode));
    } else {
      await until('comparison', async () => comparison && await readCode() === comparison);
      approved = true;
    }
    await until('pairing receipt', () => evaluate('return document.querySelector("#state").dataset.state === "connected"'));
    console.log('Verified pairing, code and signed storage receipt');
    await screenshot('connected');
    const [setup] = await send('WebDriver:GetWindowHandles');
    const { handle } = await send('WebDriver:NewWindow', { type: 'tab' });
    await send('WebDriver:SwitchToWindow', { handle });
    async function click(path, prepare) {
      await send('WebDriver:Navigate', { url: origin + path });
      await evaluate('return document.fonts.ready.then(() => true)');
      if (prepare) await evaluate(prepare);
      if (path === '/') console.log('Initial inputs', await evaluate(`return [...document.querySelectorAll('input')]
        .map(f => [f.type, f.autocomplete, !f.value, f.checkVisibility()])`));
      await send('Marionette:SetContext', { value: 'chrome' });
      await evaluate(`CustomizableUI.addWidgetToArea("autofill_authpass_app-browser-action", "nav-bar")`);
      const button = await send('WebDriver:FindElement', {
        using: 'css selector', value: '#autofill_authpass_app-BAP',
      });
      await send('WebDriver:ElementClick', { id: Object.values(button.value)[0] });
      await send('Marionette:SetContext', { value: 'content' });
    }
    // The code fixture also contains hidden, pre-populated anti-CSRF fields.
    const empty = () => evaluate(`return [...document.querySelectorAll('input:not([type=hidden])')]
      .every(field => !field.value)`);
    if (desktop) {
      await desktop.exercise({ click, empty, evaluate, screenshot, until, send });
      await send('Marionette:Quit', { flags: ['eForceQuit'] });
      return;
    }
    for (const [path, step, expected] of [['/', 'both', ['sample', 'synthetic-only']],
      ['/username', 'username', ['sample']], ['/password', 'password', ['synthetic-only']],
      ['/code', 'code', ['123456']], ['/digits', 'code', ['1', '2', '3', '4', '5', '6']],
      ['/autofill-test-sign-up.html', 'new-login', ['sample', 'synthetic-only', 'synthetic-only']]]) {
      await click(path);
      try {
        await until(step, () => evaluate(`return [...document.querySelectorAll('input:not([type=hidden])')]
          .map(it => it.value).join('|') === arguments[0].join('|')`, expected));
      } catch (error) {
        console.log('Document state', await evaluate('return [document.visibilityState, document.readyState]'));
        throw error;
      }
      assert.equal(actions.at(-1), step);
      if (step === 'username') await sleep(500); // Let the background receive the fill receipt.
      if (step === 'both') await screenshot('login');
      console.log('Verified', step);
    }
    const fills = actions.length;
    await click('/digits', "document.querySelector('input').value = '8'");
    await sleep(700);
    assert.equal(actions.length, fills);
    assert.equal(await evaluate("return [...document.querySelectorAll('input')].map(f => f.value).join('')"), '8');
    console.log('Verified partial code refused');
    await click('/embed?frame=' + encodeURIComponent('src=/'));
    await sleep(700);
    assert.equal(actions.length, fills);
    console.log('Verified embedded login refused');
    await click('/username', "document.querySelector('input').value = 'sample'");
    await sleep(700);
    assert.equal(actions.length, fills);
    expectedSave = { username: 'sample', password: 'synthetic-only', replace: false };
    await click('/password', "document.querySelector('input').value = 'synthetic-only'");
    await until('sealed split login', () => actions.at(-1) === 'save-login');
    await sleep(500);
    assert(await evaluate("return document.querySelector('input').value === 'synthetic-only'"));
    console.log('Verified split login save without replacement');
    async function save(prepare, expected, values) {
      expectedSave = expected;
      const count = actions.length;
      await click('/', prepare);
      await until('sealed typed login', () => actions.length === count + 1);
      assert.equal(actions.at(-1), 'save-login');
      await sleep(500);
      assert.deepEqual(await evaluate("return [...document.querySelectorAll('input')].map(f => f.value)"), values);
    }
    await save("const fields = document.querySelectorAll('input'); fields[0].value = 'sample'; fields[1].value = 'typed';",
      { username: 'sample', password: 'typed', replace: true }, ['sample', 'typed']);
    await save(`document.querySelector('form').innerHTML =
      '<input type="password" autocomplete="current-password" value="old">' +
      '<input type="password" autocomplete="new-password" value="updated">'.repeat(2)`,
      { username: '', current: 'old', password: 'updated', replace: false }, ['old', 'updated', 'updated']);
    console.log('Verified sealed login and password change with unchanged fields');
    async function cancelled(label, change) {
      const count = actions.length;
      delay = Promise.withResolvers();
      await click('/');
      await until('pending fill', () => actions.length === count + 1);
      await change();
      delay.resolve();
      delay = undefined;
      await sleep(500);
      assert(await empty());
      console.log('Verified cancellation after', label);
    }
    await cancelled('history change', () => evaluate('history.pushState(null, "", "/changed"); history.back()'));
    await cancelled('switching tabs and back', async () => {
      await send('WebDriver:SwitchToWindow', { handle: setup });
      await send('WebDriver:SwitchToWindow', { handle });
    });
    await cancelled('a reload at the same address', () => send('WebDriver:Refresh'));
    await cancelled('restored form action', () => evaluate(`
      const f = document.querySelector('form');
      f.action = 'https://other.example.com/';
      f.removeAttribute('action');`));
    await cancelled('back navigation', async () => {
      await send('WebDriver:Navigate', { url: origin + '/password' });
      await send('WebDriver:Back');
    });
    if (inline) {
      origin = inline.origin;
      await inline.exercise({ send, evaluate, screenshot, setup, handle, actions });
    }
    await send('Marionette:Quit', { flags: ['eForceQuit'] });
  } finally {
    pipe?.destroy();
    const timeout = setTimeout(() => child.kill(), 2000);
    await closed;
    browserProcess = undefined;
    clearTimeout(timeout);
  }
}

try {
  if (kit) {
    const { launch } = await import('./desktop.mjs');
    if (linux) {
      process.on('SIGINT', interrupt);
      process.on('SIGTERM', interrupt);
    }
    desktop = launch(resolve(kit), dir);
    await desktop.ready();
  }
  await withSample(dir, true, check, kit ? 8443 : 0);
} finally {
  try {
    await desktop?.close();
  } finally {
    process.off('SIGINT', interrupt);
    process.off('SIGTERM', interrupt);
    if (host.listening) host.close();
    inline?.close();
    rmSync(dir, { recursive: true, force: true, maxRetries: 5 });
  }
}
