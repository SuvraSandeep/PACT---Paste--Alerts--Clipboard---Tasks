# PACT Web

**v16.6 candidate (21 December 2026, CHG-0130, not deployed):** The page has a favicon (`public/favicon.svg`, the app's mark) and the full product name. After approval the page uses the app's layout and default dark colours: sidebar, top bar, note cards and a full-page note editor with a "Note name" field. The tools shown depend on the approved access (Read-only, Review & Save, Admin, clipboard-only). Write frames carry an optional `title`; the device answers each `clipboard_push` with an encrypted `clipboard_ack` frame (`ok`, `chars`, optional `message`), so the Clipboard view shows whether the text reached the device. Older app versions do not send the receipt; the page then says the device has not confirmed. No relay or CSP change. Tests: `node --test about.test.mjs app.test.mjs`.

**Earlier status (18 December 2026):** The live HTTPS preview is `https://pact-web-preview.suvra-stg.workers.dev`. It offers a QR/six-character code and approved read-only text-note access for one selected scope. The owner reports that Connect browser on Android returns without the approval screen; this is unresolved. CHG-0107 deployed the approved-tab refresh repair (Cloudflare version `11ea1b8d-f88b-42a3-a387-b6346e624ace`); the Android inline-error candidate is not yet installed on the owner's phone. Its `sessionStorage` retains approved notes and a traffic key until Disconnect, expiry detection or tab closure, subject to browser restore behavior. Live HTTP checks passed for `/` and `/app.js`; `/app.test.mjs` is absent. A physical browser refresh test is pending. See [ADR-017](../doc/ADR-017-browser-tab-resume.md). Review/Edit and photo transfer through Web are not implemented.

**Historical section below:** The remainder describes the original CHG-0078 pending-session spike as it existed before the live relay. Use the current source, [Web LLD](../doc/design/WEB_QR_SYNC_AND_COLLECTIONS_LLD.md) and [security register](../doc/security/PACT_WEB_SECURITY_REGISTER.md) for current architecture and release gates.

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

1. The [Cloudflare Worker candidate](../doc/ADR-014-pact-web-host-and-pending-relay.md) has a SQLite-backed Durable Object for pending requests and native public-key lookup. Its actual runtime smoke test and deployment remain unverified. The loopback Node service remains a simple local preview.
2. Choose and pin the real HTTPS site origin in both deployment and native PACT. The development `http://127.0.0.1` exception must never be used for an internet origin. Measure Cloudflare free limits and a 50-pair load; no capacity or zero-cost claim is established.
3. Review authenticated key agreement and owner approval. The native app must fetch the pending browser public key and verify that its SHA-256 digest equals `bk` in the scanned challenge. A scan or short code alone never authorizes data.
4. Add atomic one-time consumption, safety-code comparison, scoped view-only authorization, server-enforced leases/revoke, XSS/storage controls, adversarial tests and a restricted-device browser test **before any real note transfer**.

See [ADR-012](../doc/ADR-012-web-pairing-challenge-boundary.md), [ADR-013](../doc/ADR-013-web-pending-session-spike.md), [ADR-014](../doc/ADR-014-pact-web-host-and-pending-relay.md), and the [web security register](../doc/security/PACT_WEB_SECURITY_REGISTER.md).

## Cloudflare candidate (CHG-0078)

`wrangler.jsonc` declares one Worker, static assets and a SQLite-backed `PendingSessions` Durable Object. All API paths pass through the Worker; the exact configured `PACT_WEB_ORIGIN` must match the incoming HTTPS origin. It fails closed when unset. The Durable Object persists the pending browser key/nonce, viewer-token digest, two-minute expiry and bounded issue quotas. Expired records are removed by an alarm or next issue. `GET /api/pending/{sid}` with `PACT-Native-Lookup: 1` returns only the public key, nonce, digest and expiry so a future native client can verify its QR. It gives no approval or content access. The separate browser bearer capability still controls status/cancel. The Cloudflare path uses a pure JavaScript SVG QR renderer; the existing loopback Node path still returns PNG.

The About page texts in `public/about-data.js` are generated from the Flutter app's About source. After changing the app's About texts, run `node tools/about-data.mjs`; `npm test` fails while the file is out of date.

Run `npm test` for Node source tests and `node node_modules/wrangler/bin/wrangler.js deploy --dry-run --outdir .wrangler-dry` to check bundling without deployment. Private CI also runs `npm run smoke:worker`, which launches Wrangler on loopback and tests issuance, SVG QR, lookup and cancellation in the Cloudflare local runtime. The first hosted smoke found that the Node PNG QR renderer failed inside Cloudflare; the Worker now uses a pure JavaScript SVG renderer. [CI run 47629951506](https://github.com/SuvraSandeep/PACT-private/actions/runs/47629951506) passed the rerun. On this managed Windows machine, Wrangler local runtime failed to start with `spawn UNKNOWN`; this is recorded as **not run locally**, not a passing local runtime test. No `wrangler deploy` or account login is part of these commands. The owner must supply the exact Cloudflare subdomain before origin pinning and real deployment can be reviewed.

## Dependency

The server uses pinned [`qrcode` 1.5.4](https://github.com/soldair/node-qrcode) to generate PNG QR images. Its [MIT license](https://github.com/soldair/node-qrcode/blob/master/license) permits this use. The package lock is committed; no script runs during CI installation. A local `npm audit --omit=dev` found zero reported vulnerabilities on 2026-12-06. An audit is not proof of absence of vulnerabilities.
