# Architecture

PACT v16.0.1 uses Flutter on Android and Windows. SQLite stores local records and app-private files hold photo bytes. A local change journal supports explicit paired-device transfer and verification. Recovery copies in the 30-day Bin stay on the deleting device.

```mermaid
flowchart LR
  A[Android] <-->|Authenticated reachable Wi-Fi| W[Windows or another Android]
  A --> LA[(Local SQLite and files)]
  W --> LW[(Local SQLite and files)]
  A <-->|Approved browser session over internet| C[Cloudflare Worker and Durable Objects]
  C <-->|Session relay| B[PACT Web browser]
```

For device pairing, Find my device starts nearby search. The user selects a discovered device, enters its short code, compares the separate 12-digit safety code and confirms on both devices. A full pairing link or direct IP is available if discovery fails. Camera scanning of a device-pairing QR is not implemented. Local sync is explicit and depends on network reachability. Conflicting edits should be preserved for review; the device test of this behavior remains pending for v16.0.1.

First-run tour completion is stored in the device's appearance settings. Help and tour replay run locally and do not grant sync or browser access.

Folders, each folder's Topics, and Spaces start collapsed in the sidebar/drawer. This is presentation state; creating an item opens the relevant group so the result is visible. Android camera capture uses the system camera; document capture uses the Google Play services document scanner for page detection/crop/filters. On-device Latin OCR produces an editable draft with line breaks and block spacing. A user chooses whether to save photo, text, both or neither. Camera process-death recovery and physical OCR acceptance remain open.

PACT Web uses a short-lived QR/code request, a safety-code comparison and an owner-selected access mode/scope. Its Worker is deployed. Physical phone/browser approval, review decisions, reconnect and revoke still require acceptance. The browser path has cloud infrastructure; the local Wi-Fi path does not require it.

Sensitive Vault/clipboard/NFC paths are experimental. Do not store real credentials in this prerelease. The GitHub Windows ZIP is unsigned. A Store-identity MSIX built locally but has not been certified or signed by Microsoft. See [status](STATUS.md) and [testing](TESTING.md) for validated versus pending paths.
