// Signs in with the passkey of the sample vault, through the real extension,
// helper and app. Only the question of the system is simulated.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createHash, createPublicKey, verify } from 'node:crypto';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

const text = value => Buffer.from(value).toString('base64url');

// The window of AuthPass, with sample data only. Chrome often covers it, so the
// system has to draw it again.
function capture(name) {
  const out = process.env.AUTHPASS_STORE_SHOTS;
  if (!out) return;
  const file = join(out, name + '.png');
  if (process.platform === 'linux') {
    const ids = execFileSync('xdotool', ['search', '--onlyvisible', '--class', 'authpass'], { encoding: 'utf8' });
    execFileSync('import', ['-window', ids.trim().split('\n').at(-1), file], { stdio: 'ignore' });
    return;
  }
  execFileSync('powershell.exe', ['-NoProfile', '-Command', `
    Add-Type -AssemblyName System.Drawing
    Add-Type 'using System; using System.Runtime.InteropServices;
      public struct Area { public int Left, Top, Right, Bottom; }
      public static class Native {
        [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
        [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Area area);
        [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr window, IntPtr target, uint flags);
      }'
    [void][Native]::SetProcessDPIAware()
    $window = (Get-Process authpass | Where-Object MainWindowHandle -ne 0)[0].MainWindowHandle
    $area = New-Object Area
    [void][Native]::GetWindowRect($window, [ref]$area)
    $image = New-Object Drawing.Bitmap ($area.Right - $area.Left), ($area.Bottom - $area.Top)
    $graphics = [Drawing.Graphics]::FromImage($image)
    $target = $graphics.GetHdc()
    # PW_RENDERFULLCONTENT, or what Flutter draws would be missing.
    [void][Native]::PrintWindow($window, $target, 2)
    $graphics.ReleaseHdc($target)
    $image.Save('${file}')`], { stdio: 'ignore' });
}

export async function checkPasskeys({ page, site, worker, driver, screen, visit, until, origin, sample }) {
  const own = { id: text(Buffer.from(sample.id, 'base64')), publicKey: sample.publicKey };
  await until('passkeys in the extension', () => worker('passkeySettings().then(it => it.available)'));

  async function open(more = '', create = false) {
    await visit('/');
    await site(`{
      const bytes = text => Uint8Array.from(atob(text), c => c.charCodeAt(0));
      globalThis.sample = bytes('${sample.id}');
      const read = data => btoa(String.fromCharCode(...new Uint8Array(data)));
      globalThis.challenge = crypto.getRandomValues(new Uint8Array(32));
      document.querySelector('h1').onclick = () => {
        globalThis.got = undefined;
        if (${create}) {
          navigator.credentials.create({ publicKey: { challenge, rp: { name: 'Sample' },
            user: { id: new TextEncoder().encode('new'), name: 'new@example.com', displayName: 'New' },
            pubKeyCredParams: [{ type: 'public-key', alg: -7 }], ${more} } }).then(it => {
            globalThis.got = { id: read(it.rawId), real: it.response instanceof AuthenticatorAttestationResponse,
              challenge: read(challenge), client: read(it.response.clientDataJSON),
              data: read(it.response.getAuthenticatorData()), publicKey: read(it.response.getPublicKey()) };
          }, error => { globalThis.got = { error: error.name }; });
          return;
        }
        navigator.credentials.get({ publicKey: { challenge, rpId: location.hostname, ${more} } }).then(it => {
          globalThis.got = { id: it.id, real: it instanceof PublicKeyCredential, challenge: read(challenge),
            client: read(it.response.clientDataJSON), data: read(it.response.authenticatorData),
            signature: read(it.response.signature), user: read(it.response.userHandle) };
        }, error => { globalThis.got = { error: error.name }; });
      };
      true;
    }`);
  }
  async function click() {
    // The extension counts clicks in quick succession as one, and lets a
    // website wait after a refusal.
    await delay(600);
    await until('end of the pause', () => worker('Date.now() >= nextPasskey.at'));
    const { x, y } = await site(`(() => {
      const rect = document.querySelector('h1').getBoundingClientRect();
      return { x: rect.x + 10, y: rect.y + 10 };
    })()`);
    for (const type of ['mousePressed', 'mouseReleased']) {
      await page('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1 });
    }
  }
  async function ask(more, create) {
    await open(more, create);
    await click();
    await until('request for a passkey', () => worker('Boolean(pending?.host)'));
    await until('AuthPass window', () => screen() === 'prompt');
    assert(await site('globalThis.got === undefined'), 'Answered before the user');
  }
  async function result() {
    const got = await until('answer', () => site('globalThis.got'));
    await until('end of request', () => worker('!pending'));
    try {
      await until('closed window', () => screen() === 'idle');
    } catch (error) {
      console.log('AuthPass is still at: ' + screen());
      capture('passkey-failure');
      throw error;
    }
    return got;
  }
  const bytes = value => Buffer.from(value, 'base64');
  const hash = value => createHash('sha256').update(value).digest();
  // What a website checks.
  function signedIn(got, id = own.id, publicKey = own.publicKey, user = 'personal') {
    assert.equal(got.error, undefined, 'Refused');
    assert(got.real);
    assert.equal(got.id, id);
    assert.equal(bytes(got.user).toString(), user);
    const client = JSON.parse(bytes(got.client));
    assert.equal(client.type, 'webauthn.get');
    assert.equal(client.origin, origin);
    assert.equal(client.crossOrigin, false);
    assert.equal(client.challenge, text(bytes(got.challenge)));
    const data = bytes(got.data);
    assert.deepEqual(data.subarray(0, 32), hash('login.example.com'));
    assert.equal(data[32] & 5, 5, 'The user was not present or not verified');
    const key = createPublicKey({ key: bytes(publicKey), format: 'der', type: 'spki' });
    assert(verify('sha256', Buffer.concat([data, hash(bytes(got.client))]), key, bytes(got.signature)),
      'Wrong signature');
  }
  const refused = got => assert.deepEqual(got, { error: 'NotAllowedError' });

  await ask();
  await delay(700);
  capture('passkey-offer');
  driver.write('passkey-use\n');
  signedIn(await result());
  console.log('Signed in with a passkey and verified its signature');

  // Close to the longest request.
  await ask(`allowCredentials: [...Array(110).keys()].map(i => ({ type: 'public-key',
    id: new Uint8Array(32).fill(i) })).concat({ type: 'public-key', id: sample })`);
  driver.write('passkey-use\n');
  signedIn(await result());

  await ask(`allowCredentials: [{ type: 'public-key', id: new Uint8Array(32) }]`);
  driver.write('passkey-use\n');
  await delay(1500);
  capture('passkey-none');
  driver.write('cancel\n');
  refused(await result());
  console.log('Passed on a long request and offered nothing that the website does not know');

  await ask();
  driver.write('cancel\n');
  refused(await result());
  await ask();
  driver.write('simulate deny\npasskey-use\n');
  await until('denied check', () => screen() === 'presence');
  await delay(1000);
  capture('passkey-denied');
  driver.write('passkey-0\n');
  signedIn(await result());
  await ask();
  driver.write('simulate hold\npasskey-use\n');
  await until('open check', () => screen() === 'presence');
  await visit('/password');
  await until('abandoned request', () => worker('!pending'));
  await until('closed window', () => screen() === 'idle');
  console.log('Refused after Cancel, asked again after a denied check and stopped with the page');

  await ask('', true);
  await delay(700);
  capture('passkey-create');
  // Both vaults can take it.
  driver.write('passkey-use\n');
  await delay(1500);
  capture('passkey-vaults');
  // Looking at another tab meanwhile must not lose the new passkey.
  const other = await worker(`chrome.tabs.create({ url: 'about:blank' }).then(it => it.id)`);
  driver.write('passkey-0\n');
  const created = await result();
  await worker(`chrome.tabs.remove(${other})`);
  assert.equal(created.error, undefined, 'Not created');
  assert(created.real);
  const client = JSON.parse(bytes(created.client));
  assert.deepEqual([client.type, client.origin, client.challenge],
    ['webauthn.create', origin, text(bytes(created.challenge))]);
  // Present, verified and with a new key.
  assert.equal(bytes(created.data)[32] & 0x45, 0x45);
  const listed = `[{ type: 'public-key', id: bytes('${created.id}') }]`;
  await ask('allowCredentials: ' + listed);
  driver.write('passkey-use\n');
  signedIn(await result(), text(bytes(created.id)), created.publicKey, 'new');
  console.log('Created a passkey and signed in with it');

  await ask('excludeCredentials: ' + listed, true);
  driver.write('passkey-use\n');
  await delay(1500);
  driver.write('passkey-0\n');
  await delay(1500);
  capture('passkey-exists');
  driver.write('passkey-problem\n');
  assert.deepEqual(await result(), { error: 'InvalidStateError' });
  await ask('', true);
  driver.write('cancel\n');
  refused(await result());
  console.log('Created no second passkey for the same account, and none after Cancel');

  // A check that unlocks the vaults for this request is enough for it.
  driver.write('lock\nwait-locked\n');
  await until('locked', () => screen() === 'locked');
  await ask();
  driver.write('passkey-use\n');
  await until('check', () => screen() === 'presence');
  await delay(1500);
  // The new one is there as well.
  capture('passkey-choose');
  driver.write('passkey-0\n');
  const chosen = await result();
  if (chosen.id === own.id) signedIn(chosen);
  else signedIn(chosen, text(bytes(created.id)), created.publicKey, 'new');
  console.log('Unlocked for a passkey with a single check, and chose between two accounts');

  await page('WebAuthn.enable');
  const { authenticatorId } = await page('WebAuthn.addVirtualAuthenticator', { options: {
    protocol: 'ctap2', transport: 'internal', hasResidentKey: true, hasUserVerification: true, isUserVerified: true,
  } });
  const { privateKey } = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign']);
  await page('WebAuthn.addCredential', { authenticatorId, credential: {
    credentialId: Buffer.from('chrome').toString('base64'), isResidentCredential: true, rpId: 'login.example.com',
    privateKey: Buffer.from(await crypto.subtle.exportKey('pkcs8', privateKey)).toString('base64'),
    userHandle: Buffer.from('chrome').toString('base64'), signCount: 0,
  } });
  await ask();
  driver.write('passkey-other\n');
  assert.equal((await result()).id, text('chrome'));
  await ask();
  driver.write('passkey-always\n');
  assert.equal((await result()).id, text('chrome'));
  await open();
  await click();
  assert.equal((await until('answer of Chrome', () => site('globalThis.got'))).id, text('chrome'));
  assert.equal(screen(), 'idle');
  await worker(`useChrome('login.example.com', false)`);
  await page('WebAuthn.disable');
  console.log('Left the request to Chrome when asked to');
}
