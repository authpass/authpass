import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { setTimeout as delay } from 'node:timers/promises';

function frame(object) {
  const body = Buffer.from(JSON.stringify(object));
  const header = Buffer.alloc(4);
  header.writeUInt32LE(body.length);
  return Buffer.concat([header, body]);
}

// Keep stdin open like a Chrome port. Count reply bytes without recording
// values. These direct launches test the fixture, which has no parent check.
export async function checkBridge(host, id, origin, run, screen) {
  const extension = 'chrome-extension://' + id + '/';
  const request = { origin, run, step: 'both' };
  const valid = frame(request);
  async function probe(send, caller = extension) {
    const child = spawn(host, [caller], { timeout: 8000, stdio: ['pipe', 'pipe', 'ignore'] });
    const closed = once(child, 'close');
    let bytes = 0;
    child.stdout.on('data', chunk => bytes += chunk.length);
    try {
      await send(child.stdin);
      const [code, signal] = await closed;
      assert(!signal && code !== 0, 'Helper failed to reject the request cleanly');
      if (caller !== extension) assert.equal(code, 64);
      assert.equal(bytes, 0, 'Unexpected reply from bridge');
      assert.equal(screen(), 'idle', 'Unexpected chooser');
    } finally {
      if (child.exitCode === null && !child.signalCode) child.kill();
    }
  }
  await probe(() => {}, 'chrome-extension://wrong/');
  for (const invalid of [
    Buffer.alloc(4), Buffer.alloc(4, 255), Buffer.concat([valid, valid]),
    frame({ ...request, run: 'stale' }), frame({ ...request, origin: 'https://other.example.com' }),
    frame({ ...request, step: 'other' }), frame({ ...request, extra: true }),
  ]) {
    await probe(input => input.write(invalid));
  }
  await probe(async input => {
    input.write(valid.subarray(0, 2));
    await delay(100);
    input.write(valid.subarray(2));
    for (let i = 0; i < 100 && screen() !== 'prompt'; i++) await delay(50);
    assert.equal(screen(), 'prompt', 'Fragmented frame did not reach the chooser');
    input.end();
    for (let i = 0; i < 40 && screen() !== 'idle'; i++) await delay(50);
  });
  console.log('Rejected invalid frames, origins and stale runs. Withdrew on pipe close.');
}
