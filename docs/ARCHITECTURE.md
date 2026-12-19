# Architecture

PACT v15.6 uses Flutter on Android and Windows. SQLite stores local records and app-private files hold photo bytes. A local change journal supports explicit paired-device transfer and verification. Recovery copies in the 30-day Bin stay on the deleting device.

```mermaid
flowchart LR
  A[Android] <-->|Authenticated reachable Wi-Fi| W[Windows or another Android]
  A --> LA[(Local SQLite and files)]
  W --> LW[(Local SQLite and files)]
  A <-->|Approved browser session over internet| C[Cloudflare Worker and Durable Objects]
  C <-->|Session relay| B[PACT Web browser]
```

For device pairing, Find my device starts nearby search. The user selects a discovered device, enters its short code, compares the separate 12-digit safety code and confirms on both devices. A full pairing link or direct IP is available if discovery fails. Camera scanning of a device-pairing QR is not implemented. Local sync is explicit and depends on network reachability. Conflicting edits should be preserved for review; the device test of this behavior remains pending for v15.6.

First-run tour completion is stored in the device's appearance settings. Help and tour replay run locally and do not grant sync or browser access.

PACT Web uses a short-lived QR/code request, a safety-code comparison and an owner-selected access mode/scope. Its Worker is deployed. Physical phone/browser approval, review decisions, reconnect and revoke still require acceptance. The browser path has cloud infrastructure; the local Wi-Fi path does not require it.

Sensitive Vault/clipboard/NFC paths are experimental. Do not store real credentials in this prerelease. The Windows package is unsigned. See [status](STATUS.md) and [testing](TESTING.md) for validated versus pending paths.
