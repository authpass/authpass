import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { access, constants, mkdtemp, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { observe } from './forms.mjs';

// As in S9, only the child browser has the other end of this pipe. Discard
// Chrome's console and diagnostics. They can include redirect URLs.
export async function withChrome(executable, scratch, run, options = {}) {
  await access(executable, constants.X_OK);
  const profile = options.keepProfile ? join(scratch, 'demo-profile') :
    await mkdtemp(join(scratch, 's11-profile-'));
  try {
    await options.prepare?.(profile);
    await launch(executable, profile, run, options);
  } finally {
    // Chrome child processes can finish writing after the main process exits.
    if (!options.keepProfile) {
      await rm(profile, { recursive: true, force: true, maxRetries: 3 });
    }
  }
}

async function launch(executable, profile, run, { headed, args = [], windowSize = '1280,900' }) {
  const chrome = spawn(executable, [
    ...(headed ? [] : ['--headless']),
    '--no-first-run', '--no-default-browser-check', '--use-mock-keychain',
    '--disable-background-networking', '--disable-sync', '--disable-component-update',
    '--window-size=' + windowSize, '--remote-debugging-pipe', '--user-data-dir=' + profile,
    ...args, 'about:blank',
  ], { stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] });
  const closed = once(chrome, 'close');
  const replies = new Map();
  let sequence = 0;
  let buffer = '';
  chrome.stdio[4].setEncoding('utf8').on('data', chunk => {
    const messages = (buffer + chunk).split('\0');
    buffer = messages.pop();
    for (const message of messages) {
      const reply = JSON.parse(message);
      replies.get(reply.id)?.(reply);
    }
  });

  async function send(method, params = {}, sessionId) {
    const id = ++sequence;
    const { promise, resolve, reject } = Promise.withResolvers();
    const timeout = setTimeout(() => reject(new Error('Timeout ' + method)), 15000);
    replies.set(id, resolve);
    try {
      chrome.stdio[3].write(JSON.stringify({ id, method, params, sessionId }) + '\0');
      const { error, result } = await promise;
      if (error) throw new Error('Failed ' + method);
      return result;
    } finally {
      clearTimeout(timeout);
      replies.delete(id);
    }
  }

  async function attach(targetId) {
    const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
    return (method, params) => send(method, params, sessionId);
  }

  async function snapshot(url, settle = 3500) {
    const { browserContextId } = await send('Target.createBrowserContext');
    try {
      const { targetId } = await send('Target.createTarget', { url: 'about:blank', browserContextId });
      const page = await attach(targetId);
      const navigation = await page('Page.navigate', { url });
      if (navigation.errorText) return { error: 'navigation' };
      await delay(settle);
      const frames = [];
      const seen = new Set();
      let missed = 0;

      async function inspect(session, tree) {
        const frameId = tree.frame.id;
        if (seen.has(frameId)) return;
        seen.add(frameId);
        const { executionContextId } = await session('Page.createIsolatedWorld', { frameId });
        const { result, exceptionDetails } = await session('Runtime.evaluate', {
          contextId: executionContextId, expression: '(' + observe + ')()', returnByValue: true,
        });
        if (exceptionDetails || !result.value) throw new Error('Observation failed');
        frames.push(result.value);
        for (const child of tree.childFrames ?? []) {
          try {
            await inspect(session, child);
          } catch {
            missed++;
          }
        }
      }

      const { frameTree } = await page('Page.getFrameTree');
      if (frameTree.frame.unreachableUrl) return { error: 'unreachable' };
      await inspect(page, frameTree);
      // Out-of-process frames have their own targets. Do not disable site
      // isolation or assume that a top-level document covers their fields.
      const { targetInfos } = await send('Target.getTargets');
      for (const target of targetInfos) {
        if (target.browserContextId !== browserContextId || target.type !== 'iframe') continue;
        try {
          const child = await attach(target.targetId);
          await inspect(child, (await child('Page.getFrameTree')).frameTree);
        } catch {
          missed++;
        }
      }
      return { frames, missed };
    } finally {
      await send('Target.disposeBrowserContext', { browserContextId });
    }
  }

  try {
    const { product } = await send('Browser.getVersion');
    await run(snapshot, product, { send, attach, closed });
  } finally {
    chrome.kill();
    await closed;
  }
}
