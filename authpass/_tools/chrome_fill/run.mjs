import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { createHash, X509Certificate } from 'node:crypto';
import { once } from 'node:events';
import { cp, mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:https';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { withChrome } from '../s11/chrome.mjs';
import { check } from './check.mjs';
import { checkDirectLaunch } from './check_bridge.mjs';
import { extensionId, storeId } from '../../../browser_extensions/autofill/chrome/extension_key.mjs';

const [chrome, build, mode] = process.argv.slice(2);
assert(chrome && build && [undefined, '--smoke', '--smoke-headed', '--smoke-restart', '--reject-parent'].includes(mode),
  'run.mjs CHROME BUILD [--smoke|--smoke-headed|--smoke-restart|--reject-parent]');
const smoke = Boolean(mode);
const windows = process.platform === 'win32';
const headed = windows || !smoke || mode === '--smoke-headed';
const contents = windows ? resolve(build) : resolve(build, 'AuthPass.app/Contents');
if (!windows) {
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
const host = join(contents, windows ? 'authpass-bridge.exe' : 'Helpers/S1Bridge.app/Contents/MacOS/authpass-bridge');
const dir = await mkdtemp(resolve(build, 'run-'));
const current = resolve(build, 'extension');
const extension = upgrade ? join(process.env.DEMO_ROOT, 'upgrade') : current;
const source = name => join(import.meta.dirname, name);

// Use the last pre-beta client, substituting only the public key for this
// isolated smoke identity. Never load an earlier build into a real profile.
async function installPrevious() {
  const previous = 'd9a673591083055ef7e352694ba0b83414d8fcef';
  const file = name => execFileSync('git', ['show', previous + ':browser_extensions/autofill/' + name],
    { cwd: import.meta.dirname });
  const manifest = JSON.parse(file('chrome/manifest.json'));
  assert.equal(manifest.version, '0.3.0');
  manifest.key = key.toString('base64');
  await mkdir(extension);
  for (const name of ['site.js', 'fields.js', 'worker.js', 'profile.js', 'pair.html', 'pair.css',
    'pair.js', 'icon16.png', 'icon32.png', 'icon48.png', 'icon128.png']) {
    await writeFile(join(extension, name), file('src/' + name));
  }
  const logo = 'data:image/png;base64,' + file('src/icon32.png').toString('base64');
  await writeFile(join(extension, 'button.js'),
    'const fieldLogo = ' + JSON.stringify(logo) + ';\n' + file('src/button.js'));
  await writeFile(join(extension, 'manifest.json'), JSON.stringify(manifest));
}

let server;
let app;
let screen = 'idle';

async function launchRunner(reset) {
  app = spawn(join(contents, windows ? 'authpass.exe' : 'MacOS/AuthPass'), [], {
    cwd: dir, env: {
      ...process.env, DEMO_RESET: reset ? '1' : '0', DEMO_HEADED: headed ? '1' : '0',
    },
    stdio: ['pipe', 'pipe', 'ignore'],
  });
  const lines = createInterface({ input: app.stdout });
  const ready = Promise.withResolvers();
  lines.on('line', line => {
    if (/^Windows Hello availability: (-1|0|1)$/.test(line) ||
        line === 'Verified Windows registration, removal and repair' ||
        line === 'Opened both samples in AuthPass') console.log(line);
    if (line === 'ready') ready.resolve(true);
    if (['prompt', 'confirm', 'idle', 'waiting', 'matched', 'scoped', 'simulated',
      'presence', 'locked', 'requested', 'reopened', 'every', 'reset',
      'enable-fixture', 'disable-fixture'].includes(line)) screen = line;
  });
  assert(await Promise.race([ready.promise, once(app, 'exit').then(() => false),
    new Promise(resolve => setTimeout(() => resolve(false), windows ? 45000 : 12000).unref())]), 'Demo did not start');
  console.log('AuthPass ready');
}

async function restart(whileClosed) {
  assert(app.kill());
  await once(app, 'exit');
  await whileClosed();
  await launchRunner(false);
}

// No debugging pipe, extension injection, app launch or host registration
// in interactive use. The launcher owns only the synthetic site and browser.
async function visitSample(args) {
  const child = spawn(chrome, [
    '--user-data-dir=' + resolve(build, 'demo-profile'), '--no-first-run',
    '--no-default-browser-check', '--disable-sync', '--use-mock-keychain',
    ...args, 'chrome://extensions/',
  ], { stdio: 'ignore' });
  console.log('Load unpacked from ' + extension);
  console.log('Open the AuthPass beta and register the helper under Preferences → Chrome autofill.');
  const stop = () => child.kill();
  process.once('SIGINT', stop);
  try {
    await once(child, 'close');
  } finally {
    process.off('SIGINT', stop);
  }
}

try {
  execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1',
    '-subj', '/CN=login.example.com', '-keyout', 'key.pem', '-out', 'cert.pem'],
  { cwd: dir, stdio: 'ignore' });
  const cert = await readFile(join(dir, 'cert.pem'));
  const pin = createHash('sha256').update(new X509Certificate(cert).publicKey.export({
    type: 'spki', format: 'der',
  })).digest('base64');
  const html = await readFile(source('fixture.html'));
  server = createServer({ cert, key: await readFile(join(dir, 'key.pem')) }, (req, res) => {
    res.writeHead(200, {
      'Content-Type': 'text/html', 'Cache-Control': 'no-store',
      'Content-Security-Policy': "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; form-action 'none'",
    });
    res.end(html);
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const port = String(server.address().port);
  // Keep the saved KDBX origins stable across restarts. Only this browser
  // maps the sample host and port to the ephemeral loopback listener.
  const origin = 'https://login.example.com:8443';
  const args = [
    '--host-resolver-rules=MAP login.example.com:8443 127.0.0.1:' + port +
      (smoke ? ', MAP login.example.com:8444 127.0.0.1:' + port : ''),
    '--no-proxy-server', '--ignore-certificate-errors-spki-list=' + pin,
  ];
  if (smoke) {
    await automate(origin, args);
  } else {
    await visitSample(args);
  }
} finally {
  if (app && app.exitCode === null && app.pid && app.kill()) await once(app, 'exit');
  server?.close();
  server?.closeAllConnections();
  await rm(dir, { recursive: true, force: true, maxRetries: 5 });
}

async function automate(origin, args) {
  const root = phase ? process.env.DEMO_ROOT : dir;
  const first = !phase || phase === 'pair';
  if (first) {
    if (!windows) {
      execFileSync(resolve(build, 'check-host'), [
        resolve(contents, '..'), join(root, 'demo-profile'),
      ], { stdio: 'inherit' });
    }
    const registration = JSON.parse(await readFile(
      windows ? join(contents, 'app.authpass.demo.json') :
        join(root, 'demo-profile/NativeMessagingHosts/app.authpass.demo.json'), 'utf8'));
    assert.deepEqual(registration.allowed_origins, ['chrome-extension://' + id + '/']);
    if (windows) assert.equal(resolve(contents, registration.path), host);
  }
  await launchRunner(first);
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
    // Keep the extension ID, profile and native registration across updates.
    const loaded = await api.send('Extensions.loadUnpacked', { path: extension });
    assert.equal(loaded.id, id, 'Unexpected demo extension');
    const targets = (await api.send('Target.getTargets')).targetInfos;
    const target = targets.find(t => t.type === 'page' && t.url === 'about:blank');
    const page = await api.attach(target.targetId);
    await page('Page.bringToFront');
    console.log(product + ' connected');
    if (mode !== '--reject-parent') {
      const navigation = await page('Page.navigate', { url: 'chrome-extension://' + id + '/pair.html' });
      assert(!navigation.errorText, 'Pairing page unavailable');
    }
    await check(api, page, id, origin, app.stdin, () => screen, mode === '--reject-parent', stage, restart);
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
