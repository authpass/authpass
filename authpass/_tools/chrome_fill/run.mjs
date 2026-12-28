import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { once } from 'node:events';
import { cp, mkdir, mkdtemp, readdir, readFile, rm, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { withChrome } from '../s11/chrome.mjs';
import { check, until } from './check.mjs';
import { checkPasskeys } from './check_passkey_flow.mjs';
import { checkDirectLaunch } from './check_bridge.mjs';
import { visitSample, withSample } from './sample.mjs';
import { extensionId, storeId } from '../../../browser_extensions/autofill/chrome/extension_key.mjs';

const [chrome, build, mode] = process.argv.slice(2);
assert(chrome && build && [undefined, '--smoke', '--smoke-headed', '--smoke-restart', '--reject-parent'].includes(mode),
  'run.mjs CHROME BUILD [--smoke|--smoke-headed|--smoke-restart|--reject-parent]');
const smoke = Boolean(mode);
const windows = process.platform === 'win32';
const mac = process.platform === 'darwin';
const headed = !mac || !smoke || mode === '--smoke-headed';
const contents = mac ? resolve(build, 'AuthPass.app/Contents') : resolve(build);
if (mac) {
  const bundle = execFileSync('plutil', ['-extract', 'CFBundleIdentifier', 'raw',
    join(contents, 'Info.plist')], { encoding: 'utf8' }).trim();
  assert.equal(bundle, 'design.codeux.authpass.s1.chooser' + (smoke ? '.smoke' : ''),
    'Build a separate --smoke bundle for automated tests only');
}
const key = await readFile(join(contents, 'Resources/extension.der'));
const id = extensionId(key);
assert.equal(id === storeId, !smoke, 'Rebuild the companion with the correct Chrome extension identity');
// Exercise actual process restarts with a single disposable smoke profile.
const phase = mode === '--smoke-restart' ? process.env.DEMO_PHASE : undefined;
const upgrade = mode === '--smoke-restart' && process.env.AUTHPASS_TEST_UPGRADE === '1';
if (mode === '--smoke-restart' && !phase) {
  const root = await mkdtemp(resolve(build, 'restart-'));
  try {
    for (const stage of ['pair', 'restore', 'blocked', 'revoked']) {
      execFileSync(process.execPath, process.argv.slice(1), {
        stdio: 'inherit', env: { ...process.env, DEMO_PHASE: stage, DEMO_ROOT: root },
      });
    }
  } finally {
    await rm(root, { recursive: true, force: true, maxRetries: 3 });
  }
  process.exit(0);
}
const host = join(contents, windows ? 'authpass-bridge.exe' :
  mac ? 'Helpers/S1Bridge.app/Contents/MacOS/authpass-bridge' : 'authpass-bridge');
const dir = await mkdtemp(resolve(build, 'run-'));
const current = resolve(build, 'extension');
const extension = upgrade ? join(process.env.DEMO_ROOT, 'upgrade') : current;

// Use the last beta client, substituting only the public key for this
// isolated smoke identity. Never load an earlier build into a real profile.
async function installPrevious() {
  const previous = '0366ccb7911916de34a95de2104a08ae0752475f';
  const file = name => execFileSync('git', ['show', previous + ':browser_extensions/autofill/' + name],
    { cwd: import.meta.dirname });
  const manifest = JSON.parse(file('chrome/manifest.json'));
  assert.equal(manifest.version, '0.4.0');
  manifest.key = key.toString('base64');
  await mkdir(extension);
  for (const name of ['site.js', 'fields.js', 'profile.js', 'pair.html', 'pair.css',
    'pair.js', 'icon16.png', 'icon32.png', 'icon48.png', 'icon128.png']) {
    await writeFile(join(extension, name), file('src/' + name));
  }
  // AuthPass no longer pairs with this version. Teach its pairing page the
  // current offer, so that the rest of it can still hand over to an update.
  let pair = file('src/pair.js').toString();
  for (const [before, after] of [
    ['const run = await discoverRun();\n  const signing', `const run = await discoverRun();
  const { commitment } = await chrome.runtime.sendNativeMessage(
    'app.authpass.demo', { discover: true, pairing: 2 });
  const signing`],
    ['const hello = {\n    run,', 'const hello = {\n    run, commitment,'],
    ['AuthPass demo 1', 'AuthPass demo 2'],
  ]) {
    assert.equal(pair.split(before).length, 2, 'Unexpected pairing page');
    pair = pair.replace(before, after);
  }
  await writeFile(join(extension, 'pair.js'), pair);
  const logo = 'data:image/png;base64,' + file('src/icon32.png').toString('base64');
  await writeFile(join(extension, manifest.background.service_worker), file('src/worker.js'));
  await writeFile(join(extension, 'button.js'),
    'const fieldLogo = ' + JSON.stringify(logo) + ';\n' + file('src/button.js'));
  await writeFile(join(extension, 'manifest.json'), JSON.stringify(manifest));
}

const configuration = join(phase ? process.env.DEMO_ROOT : dir, 'configuration');
// Never touch the registration of a real Chrome. Also for the copy that Chrome
// starts.
if (smoke && process.platform === 'linux') process.env.CHROME_CONFIG_HOME = configuration;
let app;
let screen = 'idle';

const program = join(contents, windows ? 'authpass.exe' : mac ? 'MacOS/AuthPass' : 'authpass');

// The process IDs of this copy of AuthPass.
function copies() {
  try {
    const list = windows ? execFileSync('powershell.exe', ['-NoProfile', '-Command',
      `Get-Process authpass -ErrorAction Ignore | Where-Object Path -eq '${program}' | ForEach-Object Id`])
      // Not the helper next to it.
      : execFileSync('pgrep', ['-f', '^' + program + '( |$)']);
    return list.toString().split(/\s+/).filter(Boolean).map(Number);
  } catch (error) {
    // Nothing found.
    if (error.status === 1) return [];
    throw error;
  }
}

async function launchRunner(reset) {
  app = spawn(program, [], {
    cwd: dir, env: {
      ...process.env, DEMO_RESET: reset ? '1' : '0', DEMO_HEADED: headed ? '1' : '0',
    },
    stdio: ['pipe', 'pipe', 'ignore'],
  });
  app.once('exit', (code, signal) => {
    if (signal === null) console.log('AuthPass ended with ' + code);
  });
  const lines = createInterface({ input: app.stdout });
  const ready = Promise.withResolvers();
  lines.on('line', line => {
    if (/^Windows Hello availability: (-1|0|1)$/.test(line) ||
        /^Verified (Linux|Windows) registration, removal and repair$/.test(line) ||
        /^polkit: [01]$/.test(line) ||
        line === 'Opened both samples in AuthPass') console.log(line);
    if (line === 'ready') ready.resolve(true);
    if (['prompt', 'confirm', 'idle', 'waiting', 'matched', 'scoped', 'simulated',
      'presence', 'locked', 'requested', 'reopened', 'every', 'reset',
      'enable-fixture', 'disable-fixture'].includes(line)) screen = line;
  });
  assert(await Promise.race([ready.promise, once(app, 'exit').then(() => false),
    new Promise(resolve => setTimeout(() => resolve(false), mac ? 12000 : 45000).unref())]), 'Demo did not start');
  console.log('AuthPass ready');
}

async function restart(whileClosed) {
  assert(app.kill());
  await once(app, 'exit');
  await whileClosed(copies);
  await launchRunner(false);
}

// The test saves a new passkey. The next one needs the original vaults.
const vaults = [];
if (smoke && !mac) {
  for (const name of await readdir(join(contents, 'Resources'))) {
    if (!name.endsWith('.kdbx')) continue;
    const path = join(contents, 'Resources', name);
    vaults.push([path, await readFile(path)]);
  }
}
try {
  if (smoke) {
    await withSample(build, true, automate);
  } else {
    await visitSample(chrome, build);
  }
} finally {
  if (app && app.exitCode === null && app.pid && app.kill()) await once(app, 'exit');
  for (const [path, content] of vaults) await writeFile(path, content);
  await rm(dir, { recursive: true, force: true, maxRetries: 5 });
}

async function automate(origin, args) {
  const root = phase ? process.env.DEMO_ROOT : dir;
  const first = !phase || phase === 'pair';
  if (first) {
    if (mac) {
      execFileSync(resolve(build, 'check-host'), [
        resolve(contents, '..'), join(root, 'demo-profile'),
      ], { stdio: 'inherit' });
    }
    const registration = JSON.parse(await readFile(
      !mac ? join(contents, 'app.authpass.demo.json') :
        join(root, 'demo-profile/NativeMessagingHosts/app.authpass.demo.json'), 'utf8'));
    assert.deepEqual(registration.allowed_origins, ['chrome-extension://' + id + '/']);
    if (!mac) assert.equal(resolve(contents, registration.path), host);
  }
  await launchRunner(first);
  if (first && process.platform === 'linux') {
    // Chrome looks next to its profiles, which are not at the usual place here.
    const hosts = join(root, 'demo-profile/NativeMessagingHosts');
    await cp(join(configuration, 'google-chrome/NativeMessagingHosts'), hosts, { recursive: true });
    const written = JSON.parse(await readFile(join(hosts, 'app.authpass.demo.json'), 'utf8'));
    assert.equal(written.path, host);
  }
  await checkDirectLaunch(host, id, () => screen);
  if (upgrade && first) await installPrevious();
  await checkBrowser(root, origin, args, phase);
  if (phase === 'pair') {
    if (upgrade) await cp(current, extension, { recursive: true });
    await checkBrowser(root, origin, args, 'browser-only');
  }
}

async function checkBrowser(root, origin, args, stage) {
  await withChrome(chrome, root, async (_, product, api) => {
    // Find the blank tab first. A new extension opens its page in there.
    const target = await until('first tab', async () =>
      (await api.send('Target.getTargets')).targetInfos.find(t =>
        t.type === 'page' && t.url === 'about:blank'));
    // Keep the extension ID, profile and native registration across updates.
    const loaded = await api.send('Extensions.loadUnpacked', { path: extension });
    assert.equal(loaded.id, id, 'Unexpected demo extension');
    // Chrome reports an installation each time, which opens the setup page.
    // Opening later, it would cover the login page and end a request. Version
    // 0.4.0 has no such page, and Chrome reports nothing when it is replaced.
    const silent = upgrade && (stage === 'pair' || stage === 'browser-only');
    if (!silent) {
      await until('setup page after installation', async () =>
        (await api.send('Target.getTargets')).targetInfos.some(t =>
          t.targetId === target.targetId && t.url === 'chrome-extension://' + id + '/pair.html'));
    }
    const page = await api.attach(target.targetId);
    await page('Page.bringToFront');
    console.log(product + ' connected');
    if (mode !== '--reject-parent') {
      const navigation = await page('Page.navigate', { url: 'chrome-extension://' + id + '/pair.html' });
      assert(!navigation.errorText, 'Pairing page unavailable');
    }
    // On a Mac, the system asks AuthPass itself.
    const passkeys = mac || mode !== '--smoke-headed' ? undefined : (async tools => checkPasskeys({
      ...tools, sample: JSON.parse(await readFile(join(contents, 'Resources/passkey.json'), 'utf8')),
    }));
    await check(api, page, id, origin, app.stdin, () => screen, mode === '--reject-parent', stage, restart, passkeys);
  }, {
    headed, keepProfile: true,
    // A fully occluded Flutter window can stop producing frames while
    // macOS switches apps. Keep test Chrome narrower than the 800px Runner.
    windowSize: smoke && headed ? '640,850' : undefined,
    args: [
      ...(smoke && headed ? ['--window-position=0,0'] : []),
      ...args,
      '--enable-unsafe-extension-debugging',
    ],
  });
}
