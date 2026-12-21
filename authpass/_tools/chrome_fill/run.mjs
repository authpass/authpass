import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { createHash, generateKeyPairSync, randomUUID, X509Certificate } from 'node:crypto';
import { once } from 'node:events';
import { copyFile, mkdir, mkdtemp, readFile, rm, symlink, writeFile } from 'node:fs/promises';
import { createServer } from 'node:https';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { withChrome } from '../s11/chrome.mjs';
import { check } from './check.mjs';

const [chrome, build, mode] = process.argv.slice(2);
assert(chrome && build && [undefined, '--smoke', '--smoke-headed'].includes(mode),
  'run.mjs CHROME BUILD [--smoke|--smoke-headed]');
const smoke = Boolean(mode);
const headed = mode !== '--smoke';
const dir = await mkdtemp(resolve(build, 'run-'));
const extension = join(dir, 'extension');
const run = randomUUID();
const source = name => join(import.meta.dirname, name);
const { publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const key = publicKey.export({ type: 'spki', format: 'der' });
const id = createHash('sha256').update(key).digest('hex').slice(0, 32)
  .replace(/./g, digit => String.fromCharCode(97 + parseInt(digit, 16)));

async function prepare(profile) {
  const hosts = join(profile, 'NativeMessagingHosts');
  await mkdir(hosts, { recursive: true });
  // A shebang cannot quote an interpreter path containing spaces. Keep the
  // exact Node executable and resolve it relative to Chrome's absolute host path.
  await symlink(process.execPath, join(dir, 'node'));
  await copyFile(source('host.mjs'), join(dir, 'host.mjs'));
  const path = join(dir, 'host');
  await writeFile(path, '#!/bin/sh\nexec "${0%/*}/node" "${0%/*}/host.mjs" "$@"\n', { mode: 0o700 });
  await writeFile(join(hosts, 'app.authpass.demo.json'), JSON.stringify({
    name: 'app.authpass.demo', description: 'AuthPass demo', path, type: 'stdio',
    allowed_origins: ['chrome-extension://' + id + '/'],
  }));
}

async function setup(origin) {
  await mkdir(extension);
  for (const name of ['fields.js', 'button.js', 'worker.js']) {
    await copyFile(source(name), join(extension, name));
  }
  await writeFile(join(extension, 'site.js'), 'const DEMO_ORIGIN = ' + JSON.stringify(origin) + ';');
  await writeFile(join(extension, 'config.js'), 'const DEMO_RUN = ' + JSON.stringify(run) + ';');
  await writeFile(join(extension, 'manifest.json'), JSON.stringify({
    manifest_version: 3, name: 'AuthPass Demo', version: '0.1', key: key.toString('base64'),
    permissions: ['tabs', 'webNavigation', 'nativeMessaging'],
    content_scripts: [{
      matches: ['https://login.example.com/*'], js: ['site.js', 'fields.js', 'button.js'],
      run_at: 'document_end',
    }],
    background: { service_worker: 'worker.js' },
    action: { default_title: 'Fill with AuthPass Demo' },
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
  const origin = 'https://login.example.com:' + port;
  await setup(origin);
  app = spawn(resolve(build, 'AuthPass Chrome Demo.app/Contents/MacOS/AuthPass'), [], {
    cwd: dir, env: {
      ...process.env, DEMO_PORT: port, DEMO_RUN: run,
      DEMO_SMOKE: smoke ? '1' : '0', DEMO_HEADED: headed ? '1' : '0',
    },
    stdio: ['pipe', 'pipe', 'ignore'],
  });
  const exited = once(app, 'exit');
  const lines = createInterface({ input: app.stdout });
  const ready = Promise.withResolvers();
  let screen = 'idle';
  lines.on('line', line => {
    if (line === 'ready') ready.resolve(true);
    if (['prompt', 'confirm', 'idle'].includes(line)) screen = line;
  });
  assert(await Promise.race([ready.promise, exited.then(() => false),
    new Promise(resolve => setTimeout(() => resolve(false), 12000).unref())]), 'Demo did not start');
  console.log('AuthPass ready');
  await withChrome(chrome, dir, async (_, product, api) => {
    const targets = (await api.send('Target.getTargets')).targetInfos;
    const target = targets.find(t => t.type === 'page' && t.url === 'about:blank');
    const page = await api.attach(target.targetId);
    await page('Page.bringToFront');
    console.log(product + ' connected');
    if (smoke) {
      // The checks drive their own navigation, including the first sign-in page.
      await check(api, page, id, origin, app.stdin, () => screen);
    } else {
      const navigation = await page('Page.navigate', { url: origin + '/' });
      assert(!navigation.errorText, 'Local navigation failed');
      console.log('Use AuthPass Demo in Extensions. Quit either app to finish.');
      await Promise.race([exited, api.closed, once(process, 'SIGINT')]);
    }
  }, {
    prepare, headed,
    // A fully occluded Flutter window can stop producing frames while
    // macOS switches apps. Keep test Chrome narrower than the 800px Runner.
    windowSize: smoke && headed ? '640,850' : undefined,
    args: [
      ...(smoke && headed ? ['--window-position=0,0'] : []),
      '--host-resolver-rules=MAP login.example.com 127.0.0.1',
      '--no-proxy-server', '--ignore-certificate-errors-spki-list=' + pin,
      '--disable-extensions-except=' + extension, '--load-extension=' + extension,
    ],
  });
} finally {
  if (app && app.exitCode === null && app.pid && app.kill()) await once(app, 'exit');
  server?.close();
  server?.closeAllConnections();
  await rm(dir, { recursive: true, force: true });
}
