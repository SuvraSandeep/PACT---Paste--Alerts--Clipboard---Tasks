# PACT Web pending-session preview

**Status:** Development implementation only. The loopback Node preview and a separate Cloudflare Worker candidate issue short-lived browser challenges and real QRs. Neither approves a phone, authenticates an owner, or transfers notes. The Worker is not deployed and has no configured production HTTPS origin. Do not deploy it as a public note service.

## Run locally

Requires Node.js 24+ and npm. From `web/`:

```powershell
npm ci --ignore-scripts
npm test
npm start
```

Open `http://127.0.0.1:8787/` on the same computer. The page generates an ephemeral P-256 browser key in a secure localhost context, registers the public key and nonce with the local server, checks the server's returned key digest, and displays a PNG QR for the server-issued challenge. The QR points to loopback and **cannot connect the phone app**. It is useful for checking QR rendering and pending-request behavior. `Get a new code` cancels the old request; `Cancel request` revokes it. If the browser disappears or the server restarts, the pending request expires or is lost. No note is stored or displayed.

The status API requires a 256-bit browser-only bearer capability held in memory; a short code is not implemented. The server applies an exact Origin/Host check, 2-minute expiry, per-address request limit and a 150-pending-request cap. The service returns no approval or notes. These controls are a foundation, **not** a complete pairing protocol or production security review.

## Next implementation gates

1. The Cloudflare Worker candidate has a SQLite-backed Durable Object for pending requests and native public-key lookup. Its local runtime smoke passed in private CI; internet deployment remains unverified. The loopback Node service remains a simple local preview.
2. Choose and pin the real HTTPS site origin in both deployment and native PACT. The development `http://127.0.0.1` exception must never be used for an internet origin. Measure Cloudflare free limits and a 50-pair load; no capacity or zero-cost claim is established.
3. Review authenticated key agreement and owner approval. The native app must fetch the pending browser public key and verify that its SHA-256 digest equals `bk` in the scanned challenge. A scan or short code alone never authorizes data.
4. Add atomic one-time consumption, safety-code comparison, scoped view-only authorization, server-enforced leases/revoke, XSS/storage controls, adversarial tests and a restricted-device browser test **before any real note transfer**.

See the [public web preview architecture and safety gates](../docs/WEB_PREVIEW.md).

## Cloudflare candidate (CHG-0078)

`wrangler.jsonc` declares one Worker, static assets and a SQLite-backed `PendingSessions` Durable Object. All API paths pass through the Worker; the exact configured `PACT_WEB_ORIGIN` must match the incoming HTTPS origin. It fails closed when unset. The Durable Object persists the pending browser key/nonce, viewer-token digest, two-minute expiry and bounded issue quotas. Expired records are removed by an alarm or next issue. `GET /api/pending/{sid}` with `PACT-Native-Lookup: 1` returns only the public key, nonce, digest and expiry so a future native client can verify its QR. It gives no approval or content access. The separate browser bearer capability still controls status/cancel. The Cloudflare path uses a pure JavaScript SVG QR renderer; the existing loopback Node path still returns PNG.

Run `npm test` for Node source tests and `node node_modules/wrangler/bin/wrangler.js deploy --dry-run --outdir .wrangler-dry` to check bundling without deployment. CI also runs `npm run smoke:worker`, which launches Wrangler on loopback and tests issuance, SVG QR, lookup and cancellation in the Cloudflare local runtime. An earlier PNG renderer failed inside the Worker; this candidate uses a pure JavaScript SVG renderer. No `wrangler deploy` or account login is part of these commands. A production HTTPS origin has not been pinned and the service has not been deployed.

## Dependency

The server uses pinned [`qrcode` 1.5.4](https://github.com/soldair/node-qrcode) to generate PNG QR images. Its [MIT license](https://github.com/soldair/node-qrcode/blob/master/license) permits this use. The package lock is committed; no script runs during CI installation. A local `npm audit --omit=dev` found zero reported vulnerabilities on 2026-12-06. An audit is not proof of absence of vulnerabilities.
