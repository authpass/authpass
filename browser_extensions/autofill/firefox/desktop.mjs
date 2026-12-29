// Real AuthPass + real native host. Only for a disposable smoke kit with
// simulated OS approval and generated sample vaults. No production profiles.
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import { setTimeout as sleep } from 'node:timers/promises';
import { sampleCode } from '../../../authpass/_tools/chrome_fill/check.mjs';
import { watchRegistration } from './linux_registration.mjs';

export function launch(kit, cwd) {
  const windows = process.platform === 'win32';
  const user = process.env;
  const manifest = windows ? join(kit, 'app.authpass.demo.firefox.json')
    : join(user.HOME, '.mozilla/native-messaging-hosts/app.authpass.demo.json');
  if (!windows) {
    assert(process.platform === 'linux' && process.getuid() !== 0 && user.USER === 'fxtest');
  }
  const exe = join(kit, windows ? 'authpass-firefox.exe' : 'authpass-firefox');
  const registration = windows ? null : watchRegistration(manifest, exe);
  const app = spawn(join(kit, windows ? 'authpass.exe' : 'authpass'), [], {
    cwd, env: { ...user, DEMO_RESET: '1' }, stdio: ['pipe', 'pipe', 'ignore'],
  });
  const events = [];
  createInterface({ input: app.stdout }).on('line', line => {
    if (['ready', 'waiting', 'matched', 'prompt', 'idle', 'scoped', 'locked', 'requested',
      'select-chrome', 'select-firefox', 'rejected-other-helper', 'Opened both samples in AuthPass'].includes(line) ||
        /^Verified (Windows|Linux) registration, removal and repair$/.test(line)) {
      console.log('AuthPass:', line);
      events.push(line);
    }
  });
  const write = command => app.stdin.write(command + '\n');
  async function wait(event) {
    for (let i = 0; i < 450; i++) {
      if (app.exitCode !== null) throw Error('App exited ' + app.exitCode);
      const index = events.indexOf(event);
      if (index >= 0) {
        events.splice(0, index + 1);
        return;
      }
      await sleep(100);
    }
    throw Error('No AuthPass event ' + event);
  }
  return {
    async ready() {
      await wait('Opened both samples in AuthPass');
      await wait('ready');
      if (windows) {
        const data = JSON.parse(readFileSync(manifest));
        assert.deepEqual(data.allowed_extensions, ['autofill@authpass.app']);
        assert(!data.allowed_origins && data.type === 'stdio');
        assert.equal(data.path, 'authpass-firefox.exe');
      } else {
        registration.verify();
      }
      for (const [file, id, status] of [[manifest, 'wrong@invalid', 64],
        [manifest + '.other', 'autofill@authpass.app', 64], [manifest, 'autofill@authpass.app', 77]]) {
        const child = spawnSync(exe, [file, id], { timeout: 5000 });
        assert.equal(child.status, status);
        assert.equal(child.stdout.length, 0);
      }
      console.log('Rejected wrong add-on, manifest and caller');
    },
    async begin(evaluate) {
      if (!windows) {
        const { checkFamilies } = await import('./linux_families.mjs');
        await checkFamilies(kit, cwd, evaluate, write, wait);
      }
      write('start\nwait-for-chrome');
      await wait('waiting');
    },
    async compare(code) {
      assert(/^[0-9A-F]{8}$/.test(code));
      write('compare ' + code);
      await wait('matched');
      write('personal\napprove');
    },
    async exercise({ click, empty, evaluate, screenshot, until, send }) {
      async function prompt(path, prepare) {
        events.length = 0;
        await click(path, prepare ?? `
          for (const type of ['input', 'change', 'submit']) {
            const counts = document.documentElement.dataset;
            counts[type] = '0';
            document.addEventListener(type, () => counts[type] = String(Number(counts[type]) + 1));
          }`);
        await wait('prompt');
        if (!prepare) assert(await empty(), 'Premature fill');
      }
      for (const [path, fields] of [['/', 2], ['/username', 1], ['/password', 1], ['/code', 1]]) {
        await prompt(path);
        if (path === '/') {
          write('check-personal');
          await wait('scoped');
        }
        write('personal@example.com');
        await wait('idle');
        if (path === '/code') {
          await until('current OTP', () => evaluate(
            'return arguments[0].includes(document.querySelector("input[autocomplete=one-time-code]").value)',
            [sampleCode(30, 6), sampleCode(30, 6, -1)]));
        } else {
          await until('approved login', () => evaluate(
            'return [...document.querySelectorAll("input")].every(f => f.value === ' +
            '(f.type === "password" ? "demo-personal" : "personal@example.com"))'));
        }
        assert(await evaluate('const counts = document.documentElement.dataset;' +
          'return counts.input === arguments[0] && counts.change === counts.input && counts.submit === "0"', String(fields)));
        if (path === '/') await screenshot('login');
        console.log('Verified approved fill', path);
      }
      await prompt('/');
      write('cancel');
      await wait('idle');
      assert(await empty());
      await prompt('/');
      await send('WebDriver:Refresh');
      await wait('idle');
      assert(await empty());
      console.log('Verified Cancel and same-address navigation withdraw the chooser');
      await prompt('/autofill-test-sign-up.html',
        'document.querySelector("input").value = "created@example.com"');
      await sleep(800);
      write('save-login');
      await wait('idle');
      const digest = await until('new login', () => evaluate(`
        const [user, first, second] = document.querySelectorAll("input");
        if (user.value !== "created@example.com" || !first.value || first.value !== second.value) return false;
        const bytes = new TextEncoder().encode(first.value);
        return crypto.subtle.digest('SHA-256', bytes).then(hash =>
          btoa(String.fromCharCode(...new Uint8Array(hash))));`));
      const verifier = '_tools/chrome_fill/check_saved_login.dart';
      const result = spawnSync(windows ? 'cmd.exe' : 'dart',
        windows ? ['/d', '/c', 'dart.bat', verifier] : [verifier], {
          cwd: join(import.meta.dirname, '../../../authpass'),
          input: JSON.stringify([kit, digest]), timeout: 90000,
        });
      assert.equal(result.status, 0, 'Saved login did not match the filled password and vault');
      console.log('Verified matching new password, confirmation and saved login in Personal only');
      write('disconnect\nwait-for-reset');
      await wait('idle');
      console.log('Verified disconnect');
    },
    async close() {
      try {
        if (app.exitCode === null && app.pid && app.kill()) await once(app, 'exit');
      } finally {
        registration?.remove();
      }
    },
  };
}
