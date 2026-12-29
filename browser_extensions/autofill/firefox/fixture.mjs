// Synthetic desktop endpoint. Only the disposable browser test installs it.
// Each Firefox native message starts a new process. Pass the single request
// back to the test process, where the synthetic keys live only in memory.
import { connect } from 'node:net';
import { join } from 'node:path';
import { readFileSync } from 'node:fs';

const [manifest, id] = process.argv.slice(2);
const folder = process.platform === 'linux' ? 'native-messaging-hosts' : 'NativeMessagingHosts';
if (manifest !== join(import.meta.dirname, folder, 'app.authpass.demo.json') ||
    id !== 'autofill@authpass.app') process.exit(64);
const { port, token } = JSON.parse(readFileSync(join(import.meta.dirname, 'endpoint.json')));
let buffer = Buffer.alloc(0);
for await (const chunk of process.stdin) {
  buffer = Buffer.concat([buffer, chunk]);
  if (buffer.length < 4 || buffer.length < 4 + buffer.readUInt32LE()) continue;
  const peer = connect(port, '127.0.0.1', () => {
    peer.write(JSON.stringify({ token, request: JSON.parse(buffer.subarray(4)) }) + '\n');
  });
  peer.pipe(process.stdout);
  break;
}
