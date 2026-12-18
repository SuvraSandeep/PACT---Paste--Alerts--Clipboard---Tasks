# PACT Web

The live preview is [PACT Web](https://pact-web-preview.suvra-stg.workers.dev). The Cloudflare Worker and Durable Objects serve QR/code session requests and relay the selected browser session. The v15.5 source includes owner-selected access modes, refresh, review decisions and clipboard paths. HTTPS reachability and 15 source tests passed. Physical Android/browser pairing, each access tier, reconnect and revoke have **not** passed acceptance.

Use fake notes. Compare the full safety code before approving any browser. The owner should choose the smallest folder scope and access level needed. A QR scan alone is not authorization. Closing the browser tab or disconnecting should end the session; actual browser lifecycle behavior still needs device testing.

## Source checks

With Node.js and npm installed, run `npm ci` followed by `npm test` in this directory. The Worker configuration is in `wrangler.jsonc` and its implementation in `cloudflare/worker.mjs`. The loopback server in `server.mjs` is a development aid; it is not the deployed service. Deployments require the owner's Cloudflare account and must use the exact HTTPS origin configured in the Worker and native app.

See [status](../docs/STATUS.md), [architecture](../docs/ARCHITECTURE.md) and [testing](../docs/TESTING.md). No 50-session load, production security review or zero-cost guarantee has been established.
