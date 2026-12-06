# Experimental browser preview

This source is a **development candidate**, separate from the v12 Android/Windows release. The Node loopback preview and Cloudflare Worker can issue a two-minute pending browser challenge, display a real QR, and cancel or expire it. The browser creates an ephemeral P-256 public key. The Worker stores pending request metadata in a SQLite-backed Durable Object and allows a future native client to look up the public key for digest comparison. It cannot approve a phone, authenticate an owner, select a folder/topic or transfer notes/photos. It has no deployed internet origin.

The native challenge parser is present as isolated source and tests; it is not wired to a QR scanner or Devices screen. Do not treat a QR scan as consent or expose notes based on the current pending request alone.

Before any real data pilot: pin the production HTTPS origin; review authenticated key agreement and owner approval; enforce one-time request consumption and a safety-code comparison; implement explicit view-only scope, revocation and session lifetime; test XSS, token theft, concurrency, large transfers and restricted browsers; measure 50 simultaneous sessions and hosting limits. The current preview has no verified zero-cost or production-security claim.

Run the [web source tests](../web/README.md) locally. The public CI also tests the web candidate and Worker local runtime. A deployed Cloudflare site requires a separate, reviewed deployment decision and account configuration.
