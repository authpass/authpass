// Standalone beta fixture. No automation driver, native registration or
// access to a user's usual Chrome profile.
import { execFileSync, spawn } from 'node:child_process';
import { createHash, X509Certificate } from 'node:crypto';
import { once } from 'node:events';
import { mkdir, mkdtemp, readFile, rm } from 'node:fs/promises';
import { createServer } from 'node:https';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

// A page with nothing but the frames in its query, each as a set of attributes.
export const embedding = (...frames) =>
  '/embed?' + new URLSearchParams(frames.map(frame => ['frame', new URLSearchParams(frame)]));
export function embed(req, res) {
  const quote = text => text.replaceAll('&', '&amp;').replaceAll('"', '&quot;');
  const frames = new URL(req.url, 'https://localhost').searchParams.getAll('frame').map(frame =>
    '<iframe ' + Object.entries({ width: '600', height: '700', ...Object.fromEntries(new URLSearchParams(frame)) })
      .map(([name, value]) => name + '="' + quote(value) + '"').join(' ') + '></iframe>');
  res.writeHead(200, {
    'Content-Type': 'text/html', 'Cache-Control': 'no-store',
    'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; frame-src https: http:",
  });
  res.end('<!doctype html><title>Sample</title><body style="margin:0">' + frames.join(''));
}

export async function withSample(build, test, run, listenPort = 0) {
  const dir = await mkdtemp(resolve(build, 'site-'));
  let server;
  try {
    execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1',
      '-subj', '/CN=login.example.com', '-keyout', 'key.pem', '-out', 'cert.pem'],
    { cwd: dir, stdio: 'ignore' });
    const cert = await readFile(join(dir, 'cert.pem'));
    const pin = createHash('sha256').update(new X509Certificate(cert).publicKey.export({
      type: 'spki', format: 'der',
    })).digest('base64');
    const html = await readFile(join(import.meta.dirname, 'fixture.html'));
    const reviewer = new Map();
    for (const path of test ? ['/autofill-test.html', '/autofill-test-sign-up.html'] : []) {
      reviewer.set(path, await readFile(join(import.meta.dirname, '../../web' + path)));
    }
    server = createServer({ cert, key: await readFile(join(dir, 'key.pem')) }, (req, res) => {
      if (test && req.url.startsWith('/embed?')) return embed(req, res);
      res.writeHead(200, {
        'Content-Type': 'text/html', 'Cache-Control': 'no-store',
        'Content-Security-Policy': "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; form-action 'none'",
      });
      res.end(reviewer.get(req.url) ?? html);
    });
    server.listen(listenPort, '127.0.0.1');
    await once(server, 'listening');
    const port = String(server.address().port);
    await run('https://login.example.com:8443', [
      '--host-resolver-rules=MAP login.example.com:8443 127.0.0.1:' + port +
        (test ? ', MAP login.example.com:8444 127.0.0.1:' + port +
          ', MAP accounts.example.com 127.0.0.1:' + port +
          ', MAP sub.accounts.example.com 127.0.0.1:' + port +
          ['www.example.com:443', 'sso.example.com', 'www.example.org', 'one.github.io', 'two.github.io']
            .map(host => ', MAP ' + host + ' 127.0.0.1:' + port).join('') : ''),
      '--no-proxy-server', '--ignore-certificate-errors-spki-list=' + pin,
    ]);
  } finally {
    server?.close();
    server?.closeAllConnections();
    await rm(dir, { recursive: true, force: true, maxRetries: 5 });
  }
}

export async function visitSample(chrome, build) {
  const profile = resolve(build, 'demo-profile');
  await mkdir(join(profile, 'NativeMessagingHosts'), { recursive: true });
  await withSample(build, false, async (_, args) => {
    const child = spawn(chrome, [
      '--user-data-dir=' + profile, '--no-first-run', '--no-default-browser-check',
      '--disable-sync', '--use-mock-keychain', ...args, 'chrome://extensions/',
    ], { stdio: 'ignore' });
    console.log('Load unpacked from ' + resolve(build, 'extension'));
    console.log('Register the helper in AuthPass under Settings → AutoFill.');
    const stop = () => child.kill();
    process.once('SIGINT', stop);
    try {
      const [code] = await once(child, 'close');
      if (code) throw Error('Chrome exited before the sample session finished');
    } finally {
      process.off('SIGINT', stop);
    }
  });
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const chrome = process.platform === 'win32'
    ? 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe'
    : process.platform === 'linux' ? '/opt/google/chrome/chrome'
    : '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
  await visitSample(chrome, import.meta.dirname);
}
