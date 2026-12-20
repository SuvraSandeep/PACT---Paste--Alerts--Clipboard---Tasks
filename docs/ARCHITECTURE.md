# Architecture

PACT v16.4 uses Flutter on Android and Windows. Each installed app stores notes and metadata in local SQLite, photo bytes in app-private files, and changes in a journal for paired-device transfer. A note or photo can be saved while the other device is offline. The local transfer path requires reachable Wi-Fi or a hotspot; it does not require a PACT account. PACT Web is a separate, optional internet path with a relay and an owner-approved session.

```mermaid
flowchart LR
  A[Android] <-->|Approved local sync over reachable Wi-Fi| W[Windows or another Android]
  A --> LA[(Local SQLite and photo files)]
  W --> LW[(Local SQLite and photo files)]
  A <-->|Approved encrypted browser session| C[Cloudflare Worker relay]
  C <-->|Session data| B[PACT Web browser]
```

Pairing uses a short code and a separate safety-code comparison on both devices. Nearby search can help find a device; code and address fallbacks remain available if discovery fails. Sync verification compares the received content with the sender's inventory. Physical end-to-end acceptance of the v16.3 path is still pending, especially under network interruption. Browser access has its own approval, scope, reconnect and revoke requirements; the Worker being reachable does not prove those device flows.

In v16.4, Android uses the system camera for an ordinary photo. The user then opens the saved photo to scan for text, enhance, organize or delete it. Text recognition uses Android ML Kit, with the selected script set in Settings. The earlier top-level Play-services document scanner was removed. The owner has reported an OCR-unavailable error, whose cause is not yet known. An encrypted backup can contain notes and photos; restore and in-place update with real retained data still need physical acceptance.

Private Vault, clipboard and NFC paths remain experimental. Future owned-device clipboard transfer and easier QR pairing are described in the [roadmap](ROADMAP.md); they are not validated v16.3 features. The GitHub Windows ZIP is unsigned, and a Store-certified MSIX is pending. See [current status](STATUS.md), [installation](RELEASES.md) and [testing](TESTING.md).