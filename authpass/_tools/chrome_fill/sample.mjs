// Standalone beta fixture. No automation driver, native registration or
// access to a user's usual Chrome profile.
import { execFileSync, spawn } from 'node:child_process';
import { createHash, X509Certificate } from 'node:crypto';
import { once } from 'node:events';
import { mkdir, mkdtemp, readFile, rm } from 'node:fs/promises';
import { createServer } from 'node:https';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

export async function withSample(build, test, run) {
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
    const reviewer = test && await readFile(join(import.meta.dirname, '../../web/autofill-test.html'));
    server = createServer({ cert, key: await readFile(join(dir, 'key.pem')) }, (req, res) => {
      res.writeHead(200, {
        'Content-Type': 'text/html', 'Cache-Control': 'no-store',
        'Content-Security-Policy': "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; form-action 'none'",
      });
      res.end(reviewer && req.url === '/autofill-test.html' ? reviewer : html);
    });
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const port = String(server.address().port);
    await run('https://login.example.com:8443', [
      '--host-resolver-rules=MAP login.example.com:8443 127.0.0.1:' + port +
        (test ? ', MAP login.example.com:8444 127.0.0.1:' + port +
          ', MAP accounts.example.com 127.0.0.1:' + port +
          ', MAP sub.accounts.example.com 127.0.0.1:' + port : ''),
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
    console.log('Register the helper in AuthPass under Preferences → Chrome autofill.');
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
    : '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
  await visitSample(chrome, import.meta.dirname);
}
