import { connect } from 'node:net';

// Chrome launches a private copy next to the socket. One bounded native
// message per process. Closing the browser port also withdraws the prompt.
process.chdir(import.meta.dirname);
const stop = () => process.exit(1);
process.stdin.on('end', stop).on('error', stop);
process.stdout.on('error', stop);
setTimeout(stop, 95000);

let input = Buffer.alloc(0);
process.stdin.on('data', chunk => {
  input = Buffer.concat([input, chunk]);
  if (input.length < 4) return;
  const length = input.readUInt32LE();
  if (!length || length > 1024 || input.length > 4 + length) stop();
  if (input.length !== 4 + length) return;
  const body = input.subarray(4);
  if (body.includes(10) || body.includes(13)) stop();
  const socket = connect('fill.sock');
  socket.on('error', stop);
  socket.write(body);
  socket.write('\n');
  let reply = Buffer.alloc(0);
  socket.on('data', bytes => {
    reply = Buffer.concat([reply, bytes]);
    if (reply.length > 1024) stop();
  });
  socket.on('end', () => {
    if (reply.at(-1) !== 10) stop();
    const prefix = Buffer.alloc(4);
    prefix.writeUInt32LE(reply.length - 1);
    process.stdout.write(Buffer.concat([prefix, reply.subarray(0, -1)]), () => process.exit(0));
  });
});
