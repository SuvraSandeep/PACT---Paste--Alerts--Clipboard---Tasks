import { createWebServer } from './server.mjs';

const port = Number(process.env.PORT ?? 8787);
if (!Number.isInteger(port) || port < 1 || port > 65535) {
  throw new Error('PORT must be an integer from 1 to 65535.');
}
const origin = process.env.PACT_WEB_ORIGIN ?? `http://127.0.0.1:${port}`;
const server = createWebServer({ publicOrigin: origin });
server.listen(port, '127.0.0.1', () => {
  process.stdout.write(`PACT Web pending-session preview: ${origin}\n`);
  if (origin.startsWith('http:')) {
    process.stdout.write('Local development only. This QR cannot pair a phone.\n');
  }
});
