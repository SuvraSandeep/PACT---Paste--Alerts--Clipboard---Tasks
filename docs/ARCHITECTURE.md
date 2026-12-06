# Architecture

PACT v12 stores notes, photos, tasks and recovery data on each device. Flutter serves Android and Windows. SQLite stores local records; photo bytes live in app-private storage. A journal records changes for explicit owned-device sync.

```mermaid
flowchart LR
  A[Android app] <-->|Authenticated local Wi-Fi transfer| P[Paired Android or Windows app]
  A --> D1[(Local records and photos)]
  P --> D2[(Local records and photos)]
```

**Pairing:** On a reachable local network, the user checks a matching code and approves. Direct IP is a fallback for discovery trouble. A visible pairing is not continuous background sync.

**Transfer:** A user starts Sync and verify. Supported changes are exchanged and active inventories compared. Interrupted work retries from local state. Conflicting text edits are preserved as separate copies for review. Photo bytes are verified. Tasks and Bin recovery copies remain local. Deletion state can transfer without copying the Bin item.

**Trust boundary:** A paired device can receive supported content. Pair only with a device you trust. Internet browser QR access remains experimental and cannot read v12 notes.
