# PACT — Low-Level Design and Implementation Plan

**Status:** Proposed implementation specification · **Version:** 0.1 · **Updated:** 24 November 2026
**Product:** PACT — Personal Archive & Collaboration Tool (current expansion; earlier working expansion retained in historical sections)
**Target:** Installable Android and Windows applications, local-only data transfer
**Source of truth:** [Current HLD](PACT_PUBLIC_HLD.md) and [ADR-002](ADR-002-local-only-sync.md)

> This is a build plan, not a claim of implemented behavior. The original concept is the target for the first feature-complete user release. The milestones below are internal increments. Platform-restricted behaviors have user-driven equivalents and explicit validation gates. No cloud account, PACT server, cross-network sync, or Google Drive integration is included.

**v16 candidate implementation addendum (CHG-0115):** `_PactShellState` owns `foldersExpanded`, `spacesExpanded`, and per-folder expanded IDs (all closed initially). Creating a folder/topic opens its parent navigation group; locked folders never render child topics before unlock. `InboxPanel._captureImage` exposes Android-only Take photo/Scan document; `DocumentCaptureService` obtains an image, optionally uses the Play-services-backed document scanner, and runs Latin OCR. `_CapturePreviewSheet` owns the editable text controller until sheet disposal, and returns photo/text/both/discard intent. Only after that choice does `LocalItemRepository.importPhoto` and/or `createTextInFolder` persist to the current folder/topic. Existing photo validation (format/25 MB/digest duplicate) and owned-device sync then apply. `photoSaved` differentiates partial success from no write. Scanner unavailable, camera cancellation, empty OCR, locked folder, process-death recovery, and physical sync are explicit gates in [the capture record](ANDROID_CAPTURE_AND_STORE_SIGNING.md). The Windows MSIX identity must be read from Partner Center; the compiled raw EXE is unsigned until Store certification of a matching MSIX. See [ADR-018](ADR-018-android-document-capture.md).

**v16.3 candidate addendum (CHG-0119):** Photos are notes for navigation: `InboxPanel` lists standalone photos in All notes and Photos, counts them, and searches them by file name or topic name. A photo's single topic is its name; `LocalItemRepository.organizePhotoNamed` moves it to a folder and find-or-creates or renames the topic, and `topicHasPhoto`/`organizePhoto`/`importPhoto` reject a topic already naming another active photo (binned photos release the name; remote sync receive is not blocked). `PhotoViewerPage` offers Organize, Scan for text (`DocumentCaptureService.readText`, Android only), Enhance (`enhancePhotoBytes`, then `replacePhotoContent`, which imports the new file, binns the original and restores the old folder/topic/note, rolling back on failure) and Delete. `emptyBin` and `restoreAllFromBin` include photos. `PactSection.tasks`, `TasksPanel` and the Make task action are removed; the `tasks` table and repository methods remain for existing databases and backups. The sidebar PACT mark calls `_goHome`.

**CHG-0120 addendum:** Schema 15 adds `photos.updated_at` (synced), `photos.ocr_text` and `photos.phash` (local only). `_ensureUniqueCollectionName` checks topic names globally; `repairTopicNames`/`repairPhotoNames` run in `openAt` and after `applyAuthenticatedChanges`. `NoiseLanNode._missingPhotos` calls `applyRemotePhotoMetadata` for photos already present. `LocalItemRepository.binRetention` is set from `AppearanceSettings.binDays`. New modules: `photo_backup.dart` (per-photo AES-GCM records, Argon2id key), `photo_pdf.dart`, `photo_similarity.dart`, `similar_photos_page.dart`, `photo_backup_panel.dart`, `about_extras.dart`, `pact_achievements.dart`. See ADR-019.

**CHG-0121 addendum:** Schema 16 adds local-only `note_opens` and `local_counters`. `FullBackupCodec` (`photo_backup.dart`) writes magic `PACTBK3`, salt, then sealed records: notes JSON (`NotesBackupCodec.plainNotes`, notes carry `ref`), photo manifest, photo bytes; `restoreBackupSnapshotMapped` returns new note IDs so `PhotoBackupService.restoreItems` reattaches photos. `NotesBackupCodec.maxArchiveBytes` is 200 MB. `photoInventory` digests the manifest without `updated_at`; `NoiseLanNode.lastPeerNeedsUpdate` explains old-peer mismatches. `detectPageCorners`/`rectifyPageBytes` replace `straightenPageBytes`; `PageCornerDialog` edits corners. `sharePhotoBytes` uses `share_plus`. About fun widgets live in `about_fun.dart`; achievements file also stores today's About visit count.

## 1. Product contract

### 1.1 What a user can do in the first feature-complete release

1. Install PACT on Android and Windows; use either as a local inbox without pairing.
2. Capture text, links, code, images, and files; use Android's share sheet and Windows share/open-with integration where verified.
3. Browse, search, pin, edit, delete, and recover recently deleted items.
4. Keep Markdown notes and tasks with due dates, completion, and local reminders.
5. Pair the two devices with a QR code and explicit confirmation; transfer over the same Wi-Fi or phone hotspot; see accurate per-device delivery states.
6. Manually send clipboard text. Offer optional Windows clipboard watching with clear pause controls. On Android, capture through a foreground user action or share action; do not promise silent continuous background reads.
7. Mirror selected Android notifications to Windows only after explicit permission and app allowlist selection. Hide sensitive content by default. OTP extraction and automatic OTP forwarding are excluded until platform and privacy review can support them; user-selected notification text can be transferred manually.
8. Send a link to the other device and ask it to open, or trigger a find-phone alert, only through paired-device controls and an explicit opt-in. Received links never run automatically by default. A find-phone alert follows Android sound and permission rules; it cannot promise to override silent or Do Not Disturb settings.
9. See peer battery level and charging state when supported and consented to; stale status is labelled.
10. Export and import an encrypted backup manually. Understand that unsynced items can be lost if their only device is lost.

**Release rule:** Every listed capability must either pass its platform acceptance test or be called out as unavailable in the release notes and UI. An unavailable concept feature means the build is a preview, not the feature-complete release.

### 1.2 Operating assumptions and boundaries

| Area | Decision for implementation |
| --- | --- |
| Devices | One Android phone and one Windows computer initially; data model supports more peers, but multi-peer behavior is not a release claim until tested. |
| Network | Direct LAN connection on Wi-Fi or hotspot. Internet access is unnecessary. Guest isolation, firewall, or OS sleep can prevent connection. |
| App lifecycle | Foreground sync is required. Windows may keep a tray process running if the user enables it. Android background work is best effort and measured; the UI never promises immediate background delivery. |
| Data authority | Each device's SQLite database is authoritative for its own committed operations. No server arbitrates conflicts. |
| Privacy | No content telemetry or remote link preview fetch by default. User-selected export files leave the app's storage boundary. |
| Supported OS versions | Set after a device feasibility spike and document tested versions in README. |

## 2. Implementation stack and repository layout

**Proposed baseline:** Flutter/Dart for two installable clients and shared UI/domain logic; Kotlin Android adapters; Windows C++ platform-channel adapters; SQLite local database; native TCP sockets via `dart:io` for direct LAN transport. Use maintained packages only after checking current platform support, licenses, and recent maintenance. Pin versions with the app lockfile. A feasibility spike must validate Windows packaging, Android NSD, firewall behavior, crypto bindings, and secure key storage before this baseline becomes final. If Flutter cannot meet a required native capability cleanly, record an ADR before changing it.

```text
PACT/
  README.md
  AGENTS.md
  doc/
    PACT_PUBLIC_HLD.md
    PACT_LLD.md
    ADR-*.md
    protocol/                 # Versioned wire schemas and compatibility notes
    testing/                  # Device matrix and manual test evidence
  app/                        # Flutter package, created at project bootstrap
    lib/
      app/                    # Router, theme, localization, dependency wiring
      features/               # inbox, capture, search, notes, tasks, devices,
                              # clipboard, notifications, backup, settings
      domain/                 # Entities, use cases, conflict rules
      data/                   # SQLite repositories, migrations, backup
      sync/                   # Discovery, pairing, secure channel, replication
      platform/               # Typed platform interfaces
    android/                  # Kotlin adapters, manifest, OS services
    windows/                  # C++ runner/adapters, tray and installer hooks
    test/                     # Unit and widget tests
    integration_test/         # Device and cross-process journeys
  tools/                      # Reproducible development and release scripts
```

Dependency direction: `features -> domain interfaces <- data/sync/platform implementations`. UI must not issue SQL, manage sockets, or read OS permissions directly. Native adapters return typed capability and error results. A single app process owns database writes; background/tray services communicate through a controlled service boundary rather than opening a second writer without coordination.

### 2.1 Core interfaces

| Interface | Key methods | Responsibility |
| --- | --- | --- |
| `ItemRepository` | `save`, `get`, `watchInbox`, `search`, `delete`, `restore` | Atomic local item and operation commits. |
| `SyncCoordinator` | `start`, `stop`, `syncPeer`, `observePeer`, `retry` | Connect, reconcile, send, receive, and expose state. |
| `IdentityStore` | `createIdentity`, `sign`, `loadPeer`, `revokePeer` | Platform-protected private keys and trusted peer records. |
| `DiscoveryAdapter` | `advertise`, `browse`, `resolve`, `stop` | Local service discovery and address changes. |
| `ClipboardAdapter` | `readOnAction`, `writeOnAction`, `watchIfAllowed` | OS-specific clipboard capability and consent. |
| `NotificationAdapter` | `requestAccess`, `observeSelected`, `showLocal` | Notification listener and local display. |
| `ReminderScheduler` | `schedule`, `cancel`, `reconcile` | Native local alarms/toasts. |
| `BackupService` | `export`, `validate`, `previewImport`, `import` | Encrypted archive and safe restore. |

All methods that mutate user data return a durable result or a specific failure. A view must not display `Saved` before the SQLite transaction commits.

## 3. Data model and migrations

SQLite is the durable store on both platforms. Enable foreign keys and WAL where supported; serialize migrations and protect them with a pre-migration backup/rollback strategy. Do not store key material or attachments as unbounded SQL blobs. Store UTC timestamps as integer milliseconds; also keep the task's IANA timezone and original local wall time for reminders. IDs are random UUIDs (or a consistently implemented sortable equivalent); never derive IDs from user content.

**Implementation checkpoint (CHG-0023):** The first preview schema stores only local text items and their pin/deletion state using `sqflite_common_ffi`. It does not yet have the full table set below, an operation/outbox log, FTS, WAL tuning, or backup. Add these through tested numbered migrations before enabling sync. See [local storage implementation](LOCAL_STORAGE.md) for the exact v1 schema and current limits.

**Sync foundation checkpoint (CHG-0031):** Schema v2 adds a persistent local
device ID and a monotonic operation journal. Existing v1 text items, including
tombstones, are backfilled into replayable snapshots. Every new local
create/pin/delete commits its item row and journal entry atomically. This is
not a peer outbox or a delivery claim: trusted peer state, authenticated
transport, receiver-side idempotency, durable acknowledgments, and conflict
handling remain required. See [sync foundation](SYNC_FOUNDATION.md).

**Private sync preview checkpoint (CHG-0032):** Schema v3 adds trusted
cryptographic peer ID to journal actor ID binding, receive operations,
contiguous receive cursors, and local acknowledgment cursors. A Noise/libp2p
TCP channel now exchanges bounded plain-text Inbox operations after the user
compares a separate 12-digit pairing code and approves on both devices.
Local loopback transfer passes, but cloud builds and real Android/Windows
transfer remain open. Its manual code flow, wall-clock tie break, and
single-type coverage are preview limitations; the final QR invitation,
Lamport conflict handling, per-item delivery state, and background retry
specified below have not passed their gates. See [ADR-003](ADR-003-noise-lan-transport.md)
and [sync preview](SYNC_PREVIEW.md).

**29 November status and next implementation slice (CHG-0035):** The owner
subsequently reported a real Wi-Fi Inbox transfer, without enough detail to
close the full two-device acceptance case. Private v2.0.1 fixes tab lifecycle
and passed CI; owner device retest remains open. The next competition candidate
orders the existing task, capture, sync, and status work into one tested
capture-to-action journey. See [the milestone plan](ATTENTION_TO_ACTION_PLAN.md)
for migration, UI, task operation, conflict, delivery, and device gates. This
does not change the feature-complete product contract above.

**Text-note editing and verification checkpoint (CHG-0036):** The existing v3
text `items` row is edited in place and journaled atomically; no schema
migration is needed. A new authenticated verification protocol compares a
canonical SHA-256 digest and counts over all text rows, including tombstones,
after the bounded sync loop catches up. The result is point-in-time evidence
for plain-text notes only. The paired UI hides discovery controls and offers
Disconnect; it revokes local trust and stops the local session, while the peer
may show stale pairing until it next tries sync. See [behavior and acceptance](NOTES_UI_AND_VERIFICATION.md).

**Local Recycle Bin checkpoint (CHG-0038):** Schema v4 adds `recycle_bin` as a
device-local recovery table. A local delete saves the note body there, blanks
the synced tombstone body, and journals the deletion in one transaction. Remote
deletions never create a Bin entry. Restore creates a new ID and journaled
upsert; the original tombstone remains. Expired Bin entries are purged after
30 days on database open/read and while the Bin view is open. The table is
excluded from peer transfer and inventory verification. See [the exact
contract](RECYCLE_BIN.md). The v3-to-v4 migration preserves active items;
pre-v4 deletions are not backfilled into Bin because their origin is uncertain.

**Appearance and text-file checkpoint (CHG-0039):** Theme and default alignment are local UI preferences stored separately from the sync database. They do not enter the operation journal or verified text inventory. The Notes layout toggle chooses one or two phone columns; compact card actions avoid overflow. A native file picker opens a bounded UTF-8 `.txt` file as an editable copy; saving to PACT is an explicit journaled text-note create, while Save as .txt writes an independent file through a native save dialog. Invalid encoding/size is rejected before note creation. See [behavior and acceptance](EDITOR_AND_THEMES.md).

| Table | Important columns | Constraints/indexes |
| --- | --- | --- |
| `items` | `id`, `kind`, `body`, `title`, `source_device_id`, `created_at`, `updated_at`, `deleted_at`, `expires_at`, `version` | Primary key `id`; indexes `(deleted_at, created_at)`, `(kind, created_at)`. Original URL/body retained exactly. |
| `item_fields` | `item_id`, `field`, `value`, `clock`, `actor_id` | Primary key `(item_id, field)`; deterministic scalar merge metadata. Sensitive values are not used as debug labels. |
| `notes` | `item_id`, `markdown_body`, `body_revision` | One-to-one with `items`; plaintext Markdown is escaped on rendering; remote images disabled by default. |
| `tasks` | `item_id`, `is_done`, `due_at_utc`, `timezone`, `wall_time`, `reminder_policy`, `reminder_id` | One-to-one; nullable due date; reminder reconciliation index. |
| `attachments` | `id`, `item_id`, `filename`, `mime`, `size`, `sha256`, `local_path`, `state` | Path confined to app storage; content hash checked before complete. |
| `operations` | `op_id`, `actor_id`, `actor_seq`, `lamport`, `entity_id`, `kind`, `payload`, `created_at`, `applied_at` | Unique `(actor_id, actor_seq)` and `op_id`; immutable after commit. |
| `peer_progress` | `peer_id`, `actor_id`, `contiguous_seq` | Only advances across a contiguous committed prefix. |
| `peer_delivery` | `peer_id`, `op_id`, `state`, `attempts`, `last_attempt_at`, `last_error` | Unique `(peer_id, op_id)`; indexed pending queue. |
| `devices` | `device_id`, `display_name`, `identity_public_key`, `trust_state`, `paired_at`, `last_seen_at`, `protocol_min`, `protocol_max` | Never trust display name as identity; revocation persists. |
| `conflicts` | `id`, `item_id`, `field`, `local_value`, `remote_value`, `created_at`, `resolved_at` | Preserves competing note/body edits for user choice. |
| `settings` | `key`, `value`, `updated_at` | Per-device settings; permission flags reflect OS state, not only user intent. |

Search uses SQLite FTS5 if available in both target builds, otherwise a tested equivalent. Search indexes title/body and safe metadata, not attachment contents or notification secrets. FTS is rebuildable from `items` and is excluded from backup source of truth. Display capped snippets; paginate results; escape user text in highlight rendering. Schema migrations are numbered, transactional where feasible, tested from every shipped schema, and never silently delete user content.

### 3.1 Operation creation and local commit

In one transaction: validate input and limits; update the entity; append an immutable operation with the next local `actor_seq`; create pending delivery rows for trusted peers; update search index; commit. After commit, notify the UI and wake sync. On transaction failure, show `Could not save` and retain the draft in memory for retry. Never clear the composer before success.

Operations include `CreateItem`, `SetField`, `SetBody`, `SetTask`, `AddAttachment`, `DeleteItem`, `RestoreItem`, and `ExpireItem`. Sensitive notification events and remote commands use a separate short-lived channel and are not part of the permanent inbox unless the user explicitly saves them. This prevents automatic retention of notification content.

### 3.2 Conflict and deletion policy

- Scalar fields such as pin and completion: merge by `(lamport, actor_id)` ordering, not wall clock. `lamport` increments from the maximum observed counter. This is deterministic but cannot preserve both competing scalar intents; the activity view can explain the winning change.
- Note/body edits: if two edits descend from the same revision while offline, keep both values in `conflicts`, show `Review two edits`, and require the user to select or combine. Do not silently overwrite a body.
- Delete: create a tombstone operation. Older edits cannot resurrect the item. A later explicit `RestoreItem` is a new operation and may restore it. Keep tombstones and operation history until every known peer has acknowledged them **and** the documented recovery window has passed. If a peer is revoked or missing indefinitely, require an explicit compaction policy and backfill test before pruning.
- Expiry: originating device emits an `ExpireItem` operation when its local clock reaches the configured time. Peers apply that operation; clock skew can make expiry late, so no security guarantee is based solely on a timer.
- Notification events and clipboard transients: deduplicate by event ID and bounded retention. They are never silently promoted into durable notes.

## 4. Local network sync protocol

### Implemented two-device note view candidate (CHG-0047)

SQLite schema v5 adds a per-peer active-note snapshot and verification timestamp. The Noise text-inventory verification request now uses version 2: the initiating peer compares counts/digest, confirms the digest, and both sides recheck and save their own local note rows as the last verified peer view. The receiver acknowledges only after its snapshot commit; the initiator then commits its snapshot. A mismatch, revoked peer, or local edit during commit aborts the new snapshot. Notes UI exposes editable **This device** and read-only **Connected device** tabs. The peer tab always says **Last verified**, and Disconnect clears its cache. This does not alter journal replication or include Recycle Bin contents. Full behavior, limits and acceptance are in [the design](design/TWO_DEVICE_NOTE_VIEWS.md).

### 4.1 Discovery and transport

Advertise a versioned DNS-SD service (proposed `_pact._tcp`) with port, protocol range, and an opaque rotating advertisement ID. Do not advertise user data or permanent device identity in clear text. Use Android NSD and a verified Windows mDNS implementation. Discovery is a convenience, not an authentication source. The QR fallback provides a current LAN address and port for direct connection when mDNS is blocked. IPv4 and IPv6 are supported if device tests pass; otherwise show the supported route clearly. Bind only to local interfaces, reject public network exposure, and document Windows firewall prompts.

**Feasibility UI checkpoint:** The current test build uses an Android-hosted temporary listener and a user-started Windows search of one private IPv4 `/24`, plus manual IP fallback. A pairing tap re-probes the address and requires the advertised peer ID to match the selected result; manual probing cancels any in-flight search so an old scan cannot replace the result. These are preview safety checks, with real-device validation pending under TC-047. This avoids the Codex-managed PC inbound block and removes IP lookup from the common test journey. The scan and six-digit response are not identity verification, pairing, or the final DNS-SD design. The planned QR invitation and fallback experience are in [the pairing experience](PAIRING_EXPERIENCE.md); the secure handshake remains gated by the threat model below.

Open one authenticated connection per peer. The receiver validates frame size, protocol version, peer identity, sequence number, and rate limits before parsing payload. Use length-prefixed binary frames with a maximum frame size and a versioned schema (such as protobuf or CBOR, selected in the feasibility spike). Do not transmit Dart object serialization or arbitrary executable payloads. No STUN, TURN, WebRTC signaling service, or cloud endpoint is required.

### 4.2 Pairing and trust

1. Device A generates a time-limited, single-use invitation with a high-entropy random secret and ephemeral key agreement material. QR carries invitation ID, protocol version, local endpoint, ephemeral public key, and secret. It expires after five minutes or one successful use.
2. Device B scans it and connects. Both exchange long-term public identity keys and prove possession of the invitation secret and ephemeral private keys through a reviewed authenticated key exchange. A six-digit code is **only** a human comparison aid.
3. Derive and display the same short verification code on both screens from the full handshake transcript. Require a tap on both devices before storing trust. Mismatch, timeout, or cancellation destroys provisional state and temporary keys.
4. Persist peer identity and trust state only after both confirmations. Send a small encrypted test message and show `Paired` only after acknowledgment.
5. On future connections, authenticate against the pinned identity key. A reinstall produces a new identity and requires new pairing. Revocation blocks new sessions and pending sends; it cannot erase copies already received.

**Security gate:** Implement this with a reviewed, maintained protocol/library and a written threat model. Cryptographic choices (for example X25519, HKDF, AEAD, and Ed25519) are candidates, not permission to invent a custom handshake. Review nonce uniqueness, replay prevention, key rotation, downgrade resistance, identity substitution, simultaneous connects, QR exposure, local attacker behavior, and recovery from reinstall before release. Store Android private keys under Keystore protection and Windows secrets under an OS-protected mechanism (such as DPAPI); test exact API behavior on target versions. Never log secrets, raw frames, passphrases, or content.

### 4.3 Replication and acknowledgments

On an authenticated session, exchange protocol capabilities and a map of highest **contiguous** committed sequence per actor. Send missing operations in bounded batches. Receiver verifies sender authorization and schema, applies each operation idempotently in SQLite, then acknowledges the largest newly contiguous committed prefix. Sender marks `Delivered to <device>` only after that durable ack. A network write or transport receipt is `Sending`, not `Delivered`. Gap requests recover missing sequence ranges; retained operations remain available for backfill. A peer with an unsupported schema gets a clear `Update PACT` state and no destructive downgrade.

Retry uses bounded exponential backoff with jitter; reconnect triggers an immediate retry. Queue persists across restart. Network changes close stale sockets and restart discovery. Simultaneous connection attempts elect one session deterministically by device ID; avoid duplicate send loops. A missing peer never blocks local edits. Per-item state is derived from the operations affecting that item and peer acks, with `Saved locally`, `Waiting for <device>`, `Sending`, `Delivered`, `Needs attention`, and `Conflict` shown in the UI. `Needs attention` includes a reason and retry route.

### 4.4 Attachment transfer

Metadata operation first, content in bounded chunks (initial proposal: 256 KiB, measured on devices). Receiver writes to a temporary file, tracks verified chunk offsets, and requests missing chunks after interruption. Limit individual and total storage sizes with user-configurable caps; show remaining space and reject oversized files before accepting. Hash the complete content and atomically rename into app storage only after verification. Never execute or auto-open a received file. Sanitize display filenames and prevent path traversal; preserve original name as metadata. Deleting an item schedules local garbage collection only after sync/tombstone rules are met. A file transfer failure leaves an item placeholder with `Retry file`.

## 5. Feature implementation details

### 5.1 Capture, feed, and smart cards

The primary composer accepts pasted text, typed text, Android share intents, and file-picker results. Save action is available without pairing or internet. Generate a preview **locally** after commit; preview failure never blocks the save. Preserve original URLs byte-for-byte. Offer an optional, reversible `Remove tracking parameters` action with a before/after preview; do not mutate signed links automatically. Do not fetch page metadata automatically, since remote fetch reveals browsing activity and requires internet. A local parser recognizes URLs, phone numbers, and fenced code with bounded input and no automatic action. `Call`, `Open`, `Copy`, and `Share` require user taps. Syntax highlighting must safely render untrusted text. Smart-card parser failure falls back to plain text.

Feed groups by day, pins above recent items, and uses virtualization for large histories. Stable item keys avoid jumps on sync. A new item animates only when reduced-motion is off. Search is local and works offline; use debounce, pagination, and empty/permission/error states. Deletion offers Undo while a tombstone is pending; after remote propagation, Restore is explicit. The activity detail shows origin, last edit, peer delivery, and conflict state without exposing internal operation IDs to ordinary users.

### 5.2 Notes, tasks, and reminders

Notes are plain Markdown with a safe renderer, autosaved draft after an idle delay and explicit save feedback. `/note`, `/todo`, and `/pin` are optional composer shortcuts with a visible preview before conversion; ordinary buttons provide the same functions. A task stores title, completion, optional due date, timezone, reminder policy, and source item. Task edits sync as normal operations. Each device schedules its own native reminder from the synced task once it receives it; duplicate reminders on two devices are expected and explained. Android uses a capability-checked scheduler with permission requests at feature use; Windows uses a verified local notification path. On reboot, timezone change, app update, permission revocation, or sync, reconcile scheduled reminders. Exact timing is best effort unless the OS grants the necessary capability. Show the requested local time and a warning when precise scheduling is unavailable. Snooze creates a task/reminder operation rather than only changing UI state.

### 5.3 Clipboard

`Send clipboard` is a visible user action on both devices. Android reads only while the app is foregrounded or through a user-invoked share/paste path. An optional Android quick action may be explored, but background clipboard monitoring is not a release promise. Windows optional clipboard watch uses an OS listener in the app/tray process, defaults off, pauses on demand, excludes non-text formats initially, and never captures when the user selects pause. Display a preview and default to manual send for sensitive-looking content; no automatic history sync until the privacy gate is passed. Received clipboard content appears in an in-app card; writing to the other device's system clipboard is a separate opt-in action. Add loop suppression using content hash plus short time window and source tag, without treating a hash as an identity or storing indefinite clipboard history.

### 5.4 Notification mirroring and OTPs

Android `NotificationListenerService` is optional and requested in context. User chooses an app allowlist; denylisted apps and redacted/secret notifications are excluded. Default Windows view shows app name and `New notification`; content preview requires a separate opt-in. Transfer title/body only if the OS exposes them and user permits it. Android 15 sensitive content may be redacted; show `Content hidden by Android` instead of promising an OTP. Do not request SMS permission for automatic OTP extraction. Never persist mirrored notifications by default; apply a short bounded retention and purge on disconnect or user request. Dismiss-on-phone requires a separate capability check and explicit action; unsupported notifications show no dismiss control. Lock-screen previews stay hidden by default. Notification settings include pause, per-app selection, test notification, and `Stop mirroring` with immediate effect.

### 5.5 Remote actions and battery

Remote `Open link` sends a typed command referencing an allowlisted URL scheme (`https`/`http` by default). Receiver validates and asks for confirmation unless user explicitly enabled trusted automatic opening. Never execute command lines, custom URI schemes, or file paths from a peer. `Find phone` requires pairing and per-device opt-in, rate limits repeated requests, displays a visible stop control on Android, and respects the OS sound policy. No 100%-volume or Do Not Disturb bypass claim. Battery telemetry consists of percentage, charging state, measurement time, and optional availability; send only when permission/capability allows and when peer is connected. Mark stale after a documented timeout. Windows battery may be unavailable on desktops.

### 5.6 Backup and restore

**Implementation checkpoint (CHG-0052, local candidate):** Settings has a manual encrypted **notes-only** backup and merge restore path. Schema v6 tracks imported archive IDs. The archive includes active text notes and local Bin copies, but deliberately excludes identity keys, peer trust/cursors, operation history, tasks, attachments and preferences. Restored active notes receive fresh IDs and journal operations; same-archive reimport is idempotent on that installation. See [scope and pending device gates](NOTES_BACKUP.md). This is narrower than the complete backup contract below and must be labelled accordingly.

Export uses a versioned archive with manifest, schema/protocol version, item and operation data, attachment hashes, and a random salt. Derive an encryption key from a user passphrase with a memory-hard KDF (Argon2id candidate; verify support on both targets), encrypt/authenticate the archive with a vetted AEAD, and use distinct nonces. Write to a temporary destination, flush, re-open and validate, then atomically publish where supported. Do not call an export complete before validation. The export screen explains that the user must store the file and passphrase safely; PACT cannot recover a lost passphrase. Import first validates integrity and version, previews counts/size, checks disk space, and lets the user choose merge or restore into a fresh local profile. Merge is idempotent by IDs and operations; identity keys are never imported as trusted active identity without explicit re-pairing. On wrong passphrase, corruption, or schema mismatch, leave the current database unchanged. Test fresh-install restore on both platforms.

## 6. User experience and screen states

| Screen | Main actions | Required states and recovery |
| --- | --- | --- |
| Onboarding | Explain local-only operation; create local profile; optional pair | `Ready locally` without permissions; skip pairing. |
| Inbox | Capture, search, filters, pins, item actions | Empty, loading, saved, queued, sending, delivered, conflict, storage error. No fake delivered badge. |
| Item detail | Edit, copy, share, task conversion, delete/restore | Conflict review, attachment progress, origin and delivery detail. |
| Notes/tasks | Markdown, due date, complete, reminder | Draft unsaved, exact alarm unavailable, timezone change, reminder denied. |
| Devices | QR pair, peer status, retry, remove | QR expired, code mismatch, firewall, guest isolation, version mismatch, revoked. |
| Clipboard | Send, receive, copy, pause watcher | Permission/foreground explanation; loop and sensitive preview. |
| Notifications | Allowlist, preview choice, test, pause | Permission denied/revoked; content redacted; Windows locked. |
| Backup | Export, validate, import, recovery guide | Wrong passphrase, low space, corrupted file, unsupported version. |
| Settings | Privacy, storage, diagnostics, accessibility | Clear local data requires explicit confirmation and backup reminder. |

Navigation: bottom tabs on Android (`Inbox`, `Tasks`, `Devices`, `Settings`); adaptive rail/sidebar on Windows; keyboard shortcuts for capture/search; never hide a primary action behind slash commands. Use accessible labels, focus order, 44 px or equivalent touch targets, large text layouts, screen-reader status announcements, contrast checks, and reduced-motion support. Keep the save and sync states visually distinct and paired with text, not color alone. Error copy states what happened and the next useful action. No permission prompt at first launch without context.

## 7. Error model and edge cases

Use typed errors: `StorageFull`, `MigrationFailed`, `PermissionDenied`, `PeerOffline`, `DiscoveryBlocked`, `ConnectionRejected`, `IdentityMismatch`, `ProtocolIncompatible`, `TransferInterrupted`, `IntegrityFailed`, `ConflictNeedsReview`, `BackupInvalid`, `BackupPassphraseWrong`, `UnsupportedCapability`. Map them to stable user messages and an optional diagnostic code. Logs contain timing, non-sensitive IDs, and error codes, never item body, URL, notification text, keys, or passphrases. Diagnostics are local and exported only by an explicit user action.

| Edge case | Required behavior |
| --- | --- |
| Save fails or app is killed during save | Do not show `Saved`; preserve composer draft when possible; offer retry. |
| Peer offline, asleep, different network, or hotspot without internet | Continue local work, queue changes, show waiting and how to reconnect. |
| mDNS blocked, Windows firewall blocks port, guest isolation | Try QR direct address; report connection reason; keep queue; do not claim same Wi-Fi guarantees delivery. |
| Duplicate/late/out-of-order frames | Idempotent operation application, gap request, contiguous ack only. |
| Pairing QR photographed or code mismatch | Invitation expires/single use; require bilateral code confirmation; no partial trust. |
| Device removed/reinstalled | Block old identity; require new pairing; explain previously delivered copies remain. |
| Simultaneous offline body edits | Preserve both and show conflict review; no silent loss. |
| Delete and edit race | Tombstone rule applies; restore is explicit and auditable. |
| Disk fills during file receive or backup | Delete incomplete temp file safely, keep existing data, allow retry. |
| Malicious filename, URL, Markdown, notification text | Treat as data; sanitize rendering/path; no automatic execution or remote fetch. |
| Android notification access revoked or OTP redacted | Stop mirroring, show capability state, no workaround claim. |
| Timezone/DST/reboot changes | Reconcile reminders; show intended local time and possible OS delay. |
| Windows lock or Android background restrictions | Suppress sensitive previews; explain sync may wait until app resumes. |
| Export lost/passphrase forgotten | Explain restore is impossible without a valid file and passphrase. |

## 8. Delivery phases and gates

The user's target is **all concept features in the first feature-complete release**. These phases are internal, runnable increments; they are not a reduced public scope. Do not mark a phase complete without evidence in `doc/testing/`.

| Phase | Build | Exit gate |
| --- | --- | --- |
| 0 — Feasibility and threat model | Flutter Android/Windows skeleton; native adapter spikes; same-network discovery/connection tests; OS key protection; supported version decision | Home Wi-Fi and hotspot work without internet on reference devices, or architecture is revised by ADR. Security design reviewed. |
| 1 — Local core | SQLite/migrations, capture, feed, search, pin/delete, notes, tasks, accessibility foundation | Offline save/restart/recovery, meaningful large-data search, migration and storage failure tests. |
| 2 — Trust and sync | Pairing, secure session, operation log, reconcile, status, QR fallback | Offline edits converge, duplicate/reorder/restart tests pass; identity mismatch blocked; ack follows durable commit. |
| 3 — Rich content and backup | Images/files with resume, encrypted export/import | Interrupted file integrity and fresh-install restore pass; wrong passphrase leaves DB intact. |
| 4 — Native concepts | Share targets, clipboard paths, reminders, selected notification mirroring, remote actions, battery | Permission denial/revocation, lock state, Android version constraints, opt-in/out and security tests pass. |
| 5 — UX and release | Polish, installer/APK, accessibility/performance/battery tests, demo and public docs | Fresh clone builds, first-run journey succeeds, tested limitations and permissions are documented, public release review passes. |

**Suggested implementation order within each phase:** domain contract -> storage or platform adapter -> basic UI -> failure handling -> focused tests -> device test -> documentation update. Avoid wiring all native services before the local save path is reliable.

### 8.1 Verification matrix

- **Unit:** parser preservation of signed URLs; operation ordering and idempotency; conflict/tombstone rules; reminder timezone conversion; backup validation; permission state mapping.
- **Database/integration:** transaction rollback, migration from every shipped version, restart with pending outbox, backfill after missed operations, low disk, large inbox, FTS rebuild.
- **Two-device:** home Wi-Fi, hotspot with no internet, network switch, peer sleep, app kill/relaunch, firewall block, guest isolation, simultaneous edits, delete race, file interruption, reinstall/re-pair.
- **Security:** pairing MITM/mismatch/replay, expired QR, revoked peer, malformed frames, oversized payloads, invalid filenames/URLs, backup tamper, key-store failure, redacted notification handling.
- **UX/accessibility:** first use without permissions, denied/revoked permissions, screen reader, keyboard-only Windows, large text, reduced motion, low-contrast check, misleading sync state audit.
- **Performance targets (measure, do not assume):** local save visible promptly with a target under 200 ms on reference hardware; warm inbox near 1 second; first search result near 300 ms for a representative archive; battery/memory impact measured over sustained use. Record device, OS, dataset, and method with each result.

CI should run formatting, static analysis, unit/widget tests, dependency/license checks, and build smoke tests for both platforms once code exists. Device tests are a separate gate; a passing emulator test does not prove local-network or background behavior on real devices.

## 9. Build, release, and documentation rules

Bootstrap the Flutter package only after Phase 0 dependency and OS support checks. Pin toolchain versions and commit lockfiles. Keep signing keys, certificates, keystores, exported backups, test notifications, and real user data outside Git. Provide sample fake data and scripts for a fresh clone. Use a private development repository; prepare the public repository from a reviewed release tree, not a mirror of private history. Before publishing, verify license and third-party attribution, security claims, screenshots, reproducible build steps, supported OS versions, known limitations, and competition submission format.

`README.md` is the entry point and must reflect **current implementation**, not merely this plan. Update it in the same change whenever setup commands, supported platforms, feature status, limitations, architecture, or document links change. Update the HLD/this LLD/ADRs when a design decision changes; add a new ADR for a material reversal. Keep a dated test matrix and release notes for claims made publicly.

## 10. Open decisions to close before implementation

1. Minimum Android API level and Windows version, based on actual test devices.
2. Exact maintained libraries for mDNS, secure channel, key storage, SQLite/FTS, notifications, file picker, QR, and packaging; check licenses and platform support.
3. Reviewed pairing protocol and wire schema, including crypto algorithm negotiation and protocol version policy.
4. Backup KDF/format and practical passphrase recovery guidance.
5. Attachment size limits, retention window, tombstone compaction, and behavior if a peer is permanently absent.
6. Whether Android background sync can be responsibly enabled under current OS rules; foreground sync remains sufficient for truthful operation.
7. Notification content defaults, Windows locked-screen behavior, and any sensitive-content exclusions validated on devices.
8. Public license, release artifact signing, and demo distribution.

## 11. Implemented local Tasks slice (CHG-0054 candidate)

SQLite schema v7 creates `tasks` with a UUID ID, title (1–200 chars), details (up to 20,000 chars), optional UTC due time, optional source note ID, completion flag, creation/update time and nullable removal time. The v6→v7 migration creates the table without modifying notes. `createTask` validates the source note and returns its existing active task on repeat conversion. A partial unique index permits at most one active task per source note; restoring an older task while a replacement is active fails without losing the removed copy. Local edits, completion, removal and restore use single-row updates; removal is reversible and retained locally without automatic expiry. The Tasks screen can create/edit, toggle completion, remove and restore; the Notes menu can convert a note and open Tasks. Clearing the due date writes NULL. No task journal, task sync, reminders, task backup, or cross-device task view is implemented. Verification is TC-059 locally, then TC-035/036/038 as the task protocol is built. Do not describe v8 as “everything synced.”

## 12. Peer relationship boundary (CHG-0066, private v10 preview)

Schema v8 adds `trusted_peers.relationship TEXT NOT NULL DEFAULT 'own_device'` constrained to `own_device` or `person`. The v7→v8 migration preserves existing paired-device identities and journals as `own_device`; a fresh database uses the same schema. A relationship cannot be changed in place, including by calling the trust API again. Own-device pairing calls `trustOwnDevice` and explains that this grants access to every synced personal text note. The separate People pairing path calls `trustPerson` only after mutual approval; that relationship grants no full personal-note sync access.

The existing `/pact/sync/1.0.0`, `/pact/verify/1.0.0` and peer ping paths resolve only `personalSyncActorId`. The repository rejects a `person` actor in `applyAuthenticatedChanges` and `recordAuthenticatedAcknowledgment`, refuses a verified personal-note snapshot for that relationship, and excludes it from the device list and peer snapshots. The generic local journal reader remains an internal sync building block; person sharing uses separate scoped operations and grants and does not backfill personal notes. This is an authorization foundation, not a credential vault. See [ADR-006](ADR-006-peer-relationship-boundary.md) and TC-062.

## 13. Selected-note view grant foundation (CHG-0067, private v10 preview)

Schema v9 creates `view_share_grants` with `grant_id`, `item_id`, `peer_id`, view-only `role`, `created_at`, `expires_at`, and nullable `revoked_at`. A partial unique index allows at most one unrevoked grant per item/person pair; grant creation transaction first closes an expired prior grant. `grantViewAccess` requires an active text note, a peer explicitly recorded as `person`, and expiry within 30 days. The v8→v9 migration creates an empty table and triggers without sharing old notes. Grant metadata stores no note body.

`viewableNoteForGrant` is the scoped authorization query used immediately before person delivery. It returns content only for the exact grant and peer identity while grant, person relationship and note are active. SQLite body-change and deletion triggers revoke grants, including edits arriving through own-device sync. `revokeViewGrant` is idempotent; `revokePeer` revokes that peer's grants before removing trust so re-pairing cannot resurrect them. `activeViewGrantsForNote` and `activeViewGrantsForPerson` support owner review. Grant records are local, outside the personal journal and notes backup. The separate authenticated Noise person channel never uses the full personal journal. There is still no scoped edit journal or vault. See [ADR-007](ADR-007-selected-note-view-grants.md) and TC-063.

## 14. Person pairing and accepted view delivery (CHG-0068, private v10 preview)

The pairing hint uses `pact://pair/v1` for own devices and v2 with `r=person` for a person. Request, response and mutual approval carry and check the relationship. The invitation validator rejects a mismatched type; the confirmation screen describes exactly whether approval grants full owned-device sync or selected-person access. `trustPerson` saves the latter only after both sides approve. A person remains in `listPeople`, outside `listOwnDevices` and the existing `/pact/sync` and `/pact/verify` personal protocols.

The owner picks an active text note and verified person in Devices. The body is previewed before confirmation and checked again before grant creation. A 24-hour `view_share_grants` record authorizes only that item/person. The sender opens `/pact/person-view/1.0.0` on the authenticated Noise connection, sends only grant ID, source item ID and expiry as an offer, waits up to 45 seconds for recipient acceptance, then checks the grant and active note again before sending the body. The receiver derives sender ID from the Noise connection, requires a `person` relationship, shows a local accept/decline dialog, validates the accepted content and commits it to `received_view_notes` before replying `saved: true`. Repeated identical delivery is idempotent; a conflicting replay is rejected. No personal journal, inventory or Bin is sent.

Schema v10 adds the separate received-copy table. A v9→v10 upgrade creates it empty, preserving existing notes and trust. Received copies are shown read-only in Devices → People, purged after expiry on refresh, and hidden by the open view's expiry timer. Disconnect deletes copies from this recipient device. Sender revocation blocks future sends but cannot erase already delivered copies. Both apps must remain open on reachable LAN; the Devices listener stays mounted across PACT tabs. No closed-app delivery, background relay, shared edits, remote wipe, per-item at-rest encryption or credential vault exists. The accepted text remains plaintext in local SQLite, so fake notes only until physical and security gates pass. See [ADR-008](ADR-008-one-note-person-delivery.md), TC-064 and TC-065.

## 15. Person grant controls and copy check (CHG-0069, private v10 preview)

`activeViewGrantsForPerson` lists only unexpired view grants whose person relationship and selected text note remain active. The People card labels a grant as permission to offer, not a delivery receipt. Each grant provides a point-in-time verification action and an explicit future-access revoke action. The owner confirmation warns that an accepted copy elsewhere cannot be erased. The UI refreshes at the earliest displayed expiry; it does not persist a misleading delivery flag. Editing or deleting a note still invalidates the grant through the existing triggers.

The owner `verifyViewNote` opens `/pact/person-view-verify/1.0.0` to the authenticated, trusted person peer. It requires the exact active grant and current source body, sends grant ID plus a 24-byte random challenge, and compares SHA-256 of `challenge|source_item_id|body` from the recipient. The recipient resolves `receivedViewNoteForSender` using the authenticated sender ID, grant ID, active person relationship and unexpired copy. It never returns the body. After receiving the digest, the owner rechecks grant and body. A match is a dated observation of an honest peer app, not proof against a modified recipient or an external copy. Offline and mismatch states do not say verified. No schema change, key rotation, remote purge or vault is included. See [ADR-009](ADR-009-person-grant-controls-and-verification.md) and TC-066.

## 16. Note folders and topics (CHG-0072 candidate)

Schema v11 adds flat `collections` of kind `folder` or `topic`, stable built-in Inbox, non-null `items.folder_id`, and `item_topics`. Old notes migrate to Inbox without changing IDs or trust. One folder is required per note; up to 20 topics may cross folders. Create/rename/delete and note organization are transactional, with explicit validation and local operation snapshots. Folder deletion moves active notes to Inbox; topic deletion removes the label, never the note. Notes UI filters by folder/topic, creates collections inline, and offers Folder & topics through the note menu and full-screen editor. The new encrypted backup format carries organization, while format 1 remains importable. See [ADR-010](ADR-010-note-collections.md) and TC-067–070.

### v12 private photo and open-file candidate

Schema v12 adds `photos` and `photo_topics`. JPEG, PNG and WebP are copied by streaming into app-private files after magic-byte, 25 MiB, SHA-256, and 250 MiB library checks. `Open files` chooses `.txt` or photo; Android `ACTION_VIEW` handles `content://` `text/plain` as a copied note in the full-screen editor. The owned-device text/collection sync advances to `/pact/sync/3.0.0`; a separate authenticated `/pact/photos/1.0.0` exchanges bounded manifests and 64 KiB chunks. The receiver verifies and commits before acknowledgment. `/pact/verify/3.0.0` compares text and photo digests, including byte checks for active photos. A remote tombstone removes the active photo; the deleting device's local Bin copy is excluded from sync and purged after 30 days. Restore creates a new photo ID. Retry restarts an interrupted photo from byte zero. Existing photo folder/topic reorganization, photo backup, videos, browser transport, and person photo sharing are deferred. See [ADR-011](ADR-011-owned-device-photo-sync.md) and TC-072–075. Private CI and signed release passed; physical device acceptance remains pending.

The owned-device journal now carries collection operations and note snapshots with `folder_id` and sorted `topic_ids`. The complete inventory digest includes collection state. `/pact/sync/2.0.0` drains repeated bounded 100-operation rounds; `/pact/verify/2.0.0` compares the resulting inventory. This supersedes the older sync/verify protocol references in sections 4, 12 and 14 for owned devices. A v10 peer cannot safely verify v11 organization and must update. Person one-note delivery remains separate. When offline changes compete, a losing organization choice is kept with its note in a conflict copy if its collection is available. Automatic field-level merging is deferred. Final private CI and signed prerelease passed; SQLite-backed local tests were blocked on this PC by Windows Application Control. Physical acceptance is pending. The [PACT Web LLD](design/WEB_QR_SYNC_AND_COLLECTIONS_LLD.md) remains a proposal; no internet relay or browser app is implemented.

## 17. Primary technical references

### Android private vault implementation candidate (CHG-0083)

The `Vault` navigation section is Android-only. `AndroidPrivateVaultStore` uses a dedicated `pact/private_vault` platform channel; no `ItemStore` or `NoiseLanNode` method reads vault records. Native `MainActivity` asks Android BiometricPrompt for `BIOMETRIC_STRONG | DEVICE_CREDENTIAL`. On Android 11+ with a secure lock, a Keystore AES-256-GCM key requires device authentication for a 120-second window. Only after successful prompt does the native side return decrypted JSON. Save requires a live native unlock window and writes versioned nonce+ciphertext+tag to app-private preferences. The UI masks passwords, times out after two minutes, locks on background or tab exit, and enables `FLAG_SECURE` while mounted. UI/save failures do not erase old ciphertext. The vault has no sync, backup, Bin or Windows storage; uninstall/device loss is unrecoverable until a reviewed recovery design exists. See [ADR-012](ADR-012-android-local-private-vault.md), TC-083. Private CI and signing passed; native runtime and physical device gates remain open.


- [Flutter Windows desktop builds](https://docs.flutter.dev/platform-integration/windows/building)
- [Flutter platform channels](https://docs.flutter.dev/platform-integration/platform-channels)
- [Dart native I/O and sockets](https://dart.dev/libraries/dart-io)
- [Android network service discovery](https://developer.android.com/develop/connectivity/wifi/use-nsd)
- [Android background work restrictions](https://developer.android.com/develop/background-work/background-tasks/bg-work-restrictions)
- [Android 10 clipboard access changes](https://developer.android.com/about/versions/10/privacy/changes)
- [Android 15 sensitive notification changes](https://developer.android.com/about/versions/15/behavior-changes-all)
- [Android 14 exact alarm changes](https://developer.android.com/about/versions/14/changes/schedule-exact-alarms)
- [SQLite FTS5 documentation](https://www.sqlite.org/fts5.html)

The references establish platform capabilities and constraints. All module, schema, UX, and protocol choices here are PACT proposals pending implementation and device validation.

## CHG-0089 browser entry and sample-workspace implementation note (13 December 2026)

The v15 private source adds an Android `ACTION_VIEW` App Link for the exact `https://pact-web-preview.suvra-stg.workers.dev/connect/v1` path. The Worker serves `/.well-known/assetlinks.json` with the same public signing-certificate SHA-256 pinned by the protected Android release workflow. `MainActivity` accepts only the fixed HTTPS host/path and forwards the link over `pact/web_link`; Dart queues it into the app-lifetime web controller. Native `WebRelayClient` still parses the full canonical challenge, checks expiry and server state, then requires a matching safety code and owner scope approval. Opening a QR is never approval. If Android cannot verify the link, `connect.html` gives a short-code fallback. Preview-origin changes require coordinated manifest, Worker and challenge-parser updates plus a new association check.

`InboxPanel` offers **View in browser** on note actions and folder/topic actions. The shortcut collects the browser code, opens Devices and preselects the requested scope in the existing safety-code dialog. It does not widen a live session automatically. If the selected note/folder/topic was removed, approval stops and temporary keys are wiped. On the browser, a successful canonical digest check reports the approved scope, exact note count and verification time; a mismatch must never use verified wording. Settings and the empty-state starter card call `SampleWorkspace.load`: three clearly marked fake notes, one in Inbox and two in PACT Samples, with a Sample topic. Exact sample bodies are checked before creation so repeat loads and partial retries do not duplicate unchanged examples. Existing personal notes and collections remain untouched; users can delete samples normally. These paths require hosted CI and physical Android/browser acceptance before public release claims.
