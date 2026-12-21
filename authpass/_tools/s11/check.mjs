import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { withChrome } from './chrome.mjs';
import { classify } from './forms.mjs';

const [executable, scratch] = process.argv.slice(2);
const server = createServer((request, response) => {
  response.setHeader('Content-Type', 'text/html');
  if (request.url === '/child') {
    response.end('<input type=password>');
    return;
  }
  response.end(`<!doctype html>
    <base href="https://elsewhere.test/">
    <form method=POST id=login>
      <input autocomplete="section-a username webauthn">
      <input type=password name=action value="never-export">
      <input name=method type=hidden>
      <input name=getAttribute type=hidden>
      <input type=password disabled>
      <input type=password readonly>
      <div hidden><input type=password></div>
      <div inert><input type=password></div>
      <div style="opacity:0"><input type=password></div>
      <button>Continue</button>
      <button disabled formmethod=get>Disabled</button>
    </form>
    <button form=login formaction="relative?never-export" formmethod=GET>Other</button>
    <form method=post action="/login"><input type=email><input type=password>
      <input type=image formaction="">
    </form>
    <form><input autocomplete=username></form>
    <form method=get><input type=password></form>
    <form method=post><input name=login><input type=password></form>
    <form method=post><input type=password autocomplete=new-password></form>
    <form method=post><input type=password autocomplete=one-time-code></form>
    <form method=post><input type=email></form>
    <form method=post action="javascript:void(0)"><input type=password></form>
    <input autocomplete=current-password>
    <form method=post action="/login"><input type=password></form>
    <form method=post><input type=password><button formmethod=invalid>Go</button></form>
    <div><template shadowrootmode=open>
      <form method=post><input autocomplete=email></form>
    </template></div>
    <div inert><template shadowrootmode=open>
      <form><input type=password></form>
    </template></div>
    <div>
      <template shadowrootmode=open><div inert><slot></slot></div></template>
      <form><input autocomplete=username></form>
    </div>
    <iframe src="http://localhost:${server.address().port}/child"></iframe>`);
});

server.listen(0, '127.0.0.1');
await once(server, 'listening');
try {
  await withChrome(executable, scratch, async (snapshot, product) => {
    const result = await snapshot('http://127.0.0.1:' + server.address().port, 1000);
    assert.equal(JSON.stringify(result).includes('never-export'), false);
    assert.equal(result.missed, 0);
    assert.equal(result.frames.length, 2);
    const [page, child] = result.frames;
    assert.equal(page.top, true);
    assert.equal(page.https, false);
    assert.equal(child.top, false);
    assert.deepEqual(child.forms[0].fields, ['password']);
    assert.equal(page.forms.length, 13, 'inert shadow and slotted forms must be skipped');
    assert.deepEqual(page.forms[0].fields, ['password', 'user']);
    assert.deepEqual(page.forms[0].routes, [
      { method: 'post', destination: 'same' },
      { method: 'get', destination: 'cross' },
    ]);
    assert.deepEqual(page.forms[1].routes, [{ method: 'post', destination: 'same' }]);
    assert.equal(classify(page, page.forms[0]).human, 'exclude');
    assert.equal(classify({ ...child, https: true }, child.forms[0]).human, 'exclude');

    // Apply the HTTPS policy separately to the observed loopback form shapes.
    const rows = page.forms.map(form => classify({ ...page, https: true }, form));
    assert.deepEqual(rows.map(row => [row.stage, row.human, row.agent]), [
      ['both', 'confirm', 'exclude'],
      ['password', 'allow', 'allow'],
      ['identifier', 'allow', 'exclude'],
      ['password', 'confirm', 'exclude'],
      ['password', 'allow', 'allow'],
      ['new/change', 'exclude', 'exclude'],
      ['otp', 'exclude', 'exclude'],
      ['hint-only', 'exclude', 'exclude'],
      ['password', 'exclude', 'exclude'],
      ['password', 'allow', 'exclude'],
      ['password', 'confirm', 'exclude'],
      ['password', 'confirm', 'exclude'],
      ['identifier', 'allow', 'allow'],
    ]);
    assert.deepEqual(rows[0].reasons, ['cross', 'get']);
    assert.deepEqual(rows[2].reasons, ['missing']);
    assert.deepEqual(rows[9].reasons, ['no-form']);
    assert.deepEqual(rows[10].reasons, ['cross']);
    assert.deepEqual(rows[11].reasons, ['invalid']);
    assert.deepEqual(rows.filter(row => row.fallback).map(row => row.stage),
      ['password', 'password', 'hint-only']);
    console.log(product, 'passed loopback field, submission and frame checks');
  });
} finally {
  server.close();
}
