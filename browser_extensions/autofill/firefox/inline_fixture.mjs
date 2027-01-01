import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { connect } from 'node:net';
import { setTimeout as sleep } from 'node:timers/promises';
import { until } from './marionette.mjs';

// Inline buttons only run on standard HTTPS ports. Route just this synthetic
// hostname to the local unprivileged fixture, without changing system DNS.
export async function inlineFixture(port, prefs) {
  const origin = 'https://accounts.example.com';
  const proxy = createServer();
  proxy.on('connect', (request, client, head) => {
    if (request.url !== 'accounts.example.com:443') return client.destroy();
    const target = connect(port, '127.0.0.1', () => {
      client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
      if (head.length) target.write(head);
      target.pipe(client);
      client.pipe(target);
    });
    client.on('error', () => target.destroy());
    target.on('error', () => client.destroy());
    client.on('close', () => target.destroy());
    target.on('close', () => client.destroy());
  });
  proxy.listen(0, '127.0.0.1');
  await once(proxy, 'listening');
  Object.assign(prefs, {
    'network.proxy.type': 1, 'network.proxy.ssl': '127.0.0.1',
    'network.proxy.ssl_port': proxy.address().port,
    'network.proxy.no_proxies_on': 'login.example.com,localhost,127.0.0.1',
    // The disposable profile auto-accepts the site's optional permission.
    'extensions.webextOptionalPermissionPrompts': false,
  });
  async function exercise({ send, evaluate, screenshot, setup, handle, actions }) {
    async function press(value) {
      const button = await send('WebDriver:FindElement', { using: 'css selector', value });
      await send('WebDriver:ElementClick', { id: Object.values(button.value)[0] });
    }
    await send('WebDriver:SwitchToWindow', { handle: setup });
    await evaluate("document.querySelector('#site').value = 'accounts.example.com'");
    await press('#add-site button');
    const status = await until('site response', () => evaluate("return document.querySelector('#site-status').textContent"));
    assert.match(status, /^Site added/);
    await send('WebDriver:SwitchToWindow', { handle });
    await send('WebDriver:Navigate', { url: origin + '/' });
    await evaluate("document.querySelector('input').focus()");
    const selector = 'button[aria-label="Choose a login in AuthPass"]';
    await until('inline button', () => evaluate('return !!document.querySelector(arguments[0])', selector));
    await screenshot('inline');
    const count = actions.length;
    await evaluate('document.querySelector(arguments[0]).click()', selector);
    await sleep(500);
    assert.equal(actions.length, count);
    await press(selector);
    await until('inline fill', () => evaluate("return document.querySelector('input').value === 'sample'"));
    assert.equal(actions.length, count + 1);
    console.log('Verified opt-in field button, ignored page click and filled on user click');
  }
  return { origin, exercise, close: () => proxy.close() };
}
