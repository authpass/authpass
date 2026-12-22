import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { createHash, X509Certificate } from 'node:crypto';
import { once } from 'node:events';
import { copyFile, mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:https';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { withChrome } from '../s11/chrome.mjs';
import { check } from './check.mjs';
import { checkDirectLaunch } from './check_bridge.mjs';
import { extensionId } from './extension_key.mjs';

const [chrome, build, mode] = process.argv.slice(2);
assert(chrome && build && [undefined, '--smoke', '--smoke-headed', '--smoke-restart', '--reject-parent'].includes(mode),
  'run.mjs CHROME BUILD [--smoke|--smoke-headed|--smoke-restart|--reject-parent]');
const smoke = Boolean(mode);
const headed = !smoke || mode === '--smoke-headed';
const contents = resolve(build, 'AuthPass Chrome Demo.app/Contents');
const bundle = execFileSync('plutil', ['-extract', 'CFBundleIdentifier', 'raw',
  join(contents, 'Info.plist')], { encoding: 'utf8' }).trim();
assert.equal(bundle, 'design.codeux.authpass.s1.chooser' + (smoke ? '.smoke' : ''),
  'Build a separate --smoke bundle for automated tests only');
const key = await readFile(join(contents, 'Resources/extension.der'));
const id = extensionId(key);
// Exercise actual process restarts with a single disposable smoke profile.
const phase = mode === '--smoke-restart' ? process.env.DEMO_PHASE : undefined;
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
const host = join(contents, 'Helpers/S1Bridge.app/Contents/MacOS/authpass-bridge');
const dir = await mkdtemp(resolve(build, 'run-'));
const extension = join(dir, 'extension');
const source = name => join(import.meta.dirname, name);

async function prepare(profile) {
  const hosts = join(profile, 'NativeMessagingHosts');
  await mkdir(hosts, { recursive: true });
  await writeFile(join(hosts, 'app.authpass.demo.json'), JSON.stringify({
    name: 'app.authpass.demo', description: 'AuthPass demo', path: host, type: 'stdio',
    allowed_origins: ['chrome-extension://' + id + '/'],
  }));
}

async function setup(origin, run) {
  await mkdir(extension);
  for (const name of ['fields.js', 'button.js', 'worker.js', 'profile.js', 'pair.html', 'pair.js']) {
    await copyFile(source(name), join(extension, name));
  }
  await writeFile(join(extension, 'site.js'), 'const DEMO_ORIGIN = ' + JSON.stringify(origin) + ';');
  await writeFile(join(extension, 'config.js'), 'const DEMO_RUN = ' + JSON.stringify(run) + ';');
  // Chrome can reuse a previous registration and its imported scripts when
  // the profile survives. Give this launch a distinct worker entry point.
  const worker = 'start-' + run + '.js';
  await writeFile(join(extension, worker), "importScripts('worker.js');");
  await writeFile(join(extension, 'manifest.json'), JSON.stringify({
    manifest_version: 3, name: 'AuthPass Demo', version: '0.1', key: key.toString('base64'),
    permissions: ['tabs', 'webNavigation', 'nativeMessaging'],
    content_scripts: [{
      matches: ['https://login.example.com/*'], js: ['site.js', 'fields.js', 'button.js'],
      run_at: 'document_end',
    }],
    background: { service_worker: worker },
    action: { default_title: 'Fill with AuthPass Demo' },
    // Let Chrome invoke the same action as the toolbar. No page key listener.
    commands: { _execute_action: { suggested_key: { mac: 'Command+Shift+Y' } } },
  }));
}

let server;
let app;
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
  app = spawn(join(contents, 'MacOS/AuthPass'), [], {
    cwd: dir, env: {
      ...process.env,
      DEMO_RESET: smoke && (!phase || phase === 'pair') ? '1' : '0',
      DEMO_HEADED: headed ? '1' : '0',
    },
    stdio: ['pipe', 'pipe', 'ignore'],
  });
  const exited = once(app, 'exit');
  const lines = createInterface({ input: app.stdout });
  const ready = Promise.withResolvers();
  let screen = 'idle';
  lines.on('line', line => {
    if (/^ready [0-9a-f-]{36}$/.test(line)) ready.resolve(line.slice(6));
    if (['prompt', 'confirm', 'idle', 'waiting', 'matched', 'scoped', 'simulated',
      'presence', 'locked', 'requested', 'every', 'reset'].includes(line)) screen = line;
  });
  const run = await Promise.race([ready.promise, exited.then(() => false),
    new Promise(resolve => setTimeout(() => resolve(false), 12000).unref())]);
  assert(run, 'Demo did not start');
  await setup(origin, run);
  console.log('AuthPass ready');
  if (smoke) await checkDirectLaunch(host, id, () => screen);
  const root = phase ? process.env.DEMO_ROOT : smoke ? dir : resolve(build);
  await withChrome(chrome, root, async (_, product, api) => {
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
    if (smoke) {
      await check(api, page, id, origin, app.stdin, () => screen, mode === '--reject-parent', phase, run);
    } else {
      console.log('Pair or unlock in AuthPass. Quit either app to finish.');
      await Promise.race([exited, api.closed, once(process, 'SIGINT')]);
    }
  }, {
    prepare, headed, keepProfile: !smoke || Boolean(phase),
    // A fully occluded Flutter window can stop producing frames while
    // macOS switches apps. Keep test Chrome narrower than the 800px Runner.
    windowSize: smoke && headed ? '640,850' : undefined,
    args: [
      ...(smoke && headed ? ['--window-position=0,0'] : []),
      '--host-resolver-rules=MAP login.example.com:8443 127.0.0.1:' + port,
      '--no-proxy-server', '--ignore-certificate-errors-spki-list=' + pin,
      '--enable-unsafe-extension-debugging',
    ],
  });
} finally {
  if (app && app.exitCode === null && app.pid && app.kill()) await once(app, 'exit');
  server?.close();
  server?.closeAllConnections();
  await rm(dir, { recursive: true, force: true });
}
