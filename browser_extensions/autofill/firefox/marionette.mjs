import assert from 'node:assert/strict';
import { setTimeout as sleep } from 'node:timers/promises';

export async function until(label, fn) {
  for (let i = 0; i < 120; i++) {
    const result = await fn();
    if (result) return result;
    await sleep(100);
  }
  throw Error('Timeout waiting for ' + label);
}

// Length-prefixed Marionette packets, one outstanding command at a time.
export async function session(pipe) {
  const stream = pipe[Symbol.asyncIterator]();
  let buffer = Buffer.alloc(0), serial = 0;
  async function packet() {
    for (;;) {
      const start = buffer.indexOf(':') + 1;
      const end = start + Number(buffer.subarray(0, start - 1));
      if (start && buffer.length >= end) {
        const value = JSON.parse(buffer.subarray(start, end));
        buffer = buffer.subarray(end);
        return value;
      }
      const { value, done } = await stream.next();
      if (done) throw Error('Firefox closed');
      buffer = Buffer.concat([buffer, value]);
    }
  }
  assert.equal((await packet()).applicationType, 'gecko');
  return async (command, args = {}) => {
    const payload = JSON.stringify([0, ++serial, command, args]);
    pipe.write(Buffer.byteLength(payload) + ':' + payload);
    const [, number, error, result] = await packet();
    assert.equal(number, serial);
    if (error) throw Error(command + ' ' + error.error + ' ' + error.message);
    return result;
  };
}
