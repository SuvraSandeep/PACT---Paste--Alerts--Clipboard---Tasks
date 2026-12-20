# PACT — High-Level Design

**Status:** Design proposal · **Version:** 0.4 · **Last updated:** 4 December 2026
**Product name:** PACT — Personal Archive & Collaboration Tool (owner-selected current expansion; earlier working expansion: Paste, Alerts, Clipboard & Tasks)
**Platforms in scope:** Android and Windows
**Audience:** Competition reviewers, contributors, and technical evaluators

> This document describes the intended product and architecture. It does not claim that the application, security controls, platform integrations, or performance targets have been implemented or verified.

**v16 candidate addendum (CHG-0115):** Folders, their Topics and Spaces start closed in the navigation. Android Notes offers ordinary camera capture or one-page document detection/crop/filters, followed by editable Latin OCR text and an explicit save/discard choice. Document scanning uses Google Play services and may be unavailable on some devices; Windows retains file import. Local compile passed, physical acceptance is pending. See [ADR-018](ADR-018-android-document-capture.md) and [capture checks](ANDROID_CAPTURE_AND_STORE_SIGNING.md). The Store product reservation and trusted Windows signing remain separate distribution gates.

**v16.3 candidate addendum (CHG-0119):** Android capture is Take photo plus Open files. Opening a photo offers Organize (folder and a unique name), Scan for text, Enhance and Delete. Photos appear with notes in All notes and Photos and are searchable by name. Empty Bin and Restore all include photos. The Tasks section is removed. Tapping the PACT mark opens the home screen. Not yet built or physically tested.

**CHG-0120 addendum:** Topic names are unique across folders and photo folder/name edits sync between paired devices. Added photo tools (non-Latin scanning, automatic scanning switch, Find page, PDF, export without location details, similar photos, encrypted photo backup), a Bin keep-time setting and an About page with Serious mode. Not yet built or physically tested.

**CHG-0121 addendum:** One encrypted backup holds notes and photos up to 200 MB; photos can be shared through the system share sheet; Find page always allows corner adjustment; About counts note opens on the device and gains games and seasonal extras that Serious mode turns off. Not yet built or physically tested.

## 1. Executive summary

PACT is a personal inbox for the small things people move between a phone and a computer: a link, a thought, a snippet, or a file. A user can save an item immediately, find it later, and send it to a paired device. The interface shows whether an item is saved locally, waiting to sync, transferring, delivered, or needs attention.

The design is **local-only** for now: capture works without internet, each device owns a durable local copy of its items, and paired Android and Windows devices transfer changes directly when they share a Wi-Fi network or phone hotspot. No Google sign-in or PACT-operated server is required. The feature-complete target includes reminders and selected notification forwarding through optional native integrations. Features that depend on operating-system privileges are isolated so the core inbox remains useful without them.

**v12 private preview:** `Open files` offers `.txt` note copies and app-private JPEG/PNG/WebP photos; owned-device Wi-Fi photo transfer and photo byte inventory verification passed private CI and signed packaging. Video, person photo sharing, browser sync, and photo backup are outside this preview. Physical acceptance is pending. See [ADR-011](ADR-011-owned-device-photo-sync.md).

The central design choice is to make failure visible and recoverable. Saving an item must not depend on the other device being online. A temporary network failure must not silently lose it, and a polished UI must not imply delivery before the receiving device has stored it.

## 2. Problem and product goals

People often use messaging apps or ad hoc notes to send content to themselves. Those tools are convenient for capture but make it harder to distinguish a saved thought from a task, understand whether a file reached another device, or keep personal cross-device data under deliberate control.

PACT aims to provide:

1. **Fast capture:** Save text and links with minimal steps, even offline.
2. **Trustworthy transfer:** Pair devices, sync items, and display honest delivery state.
3. **Useful retrieval:** Search and filter an inbox that does not require organization at capture time.
4. **Controlled privacy:** Give users clear choices before enabling access to clipboard, notifications, or remote actions.
5. **Graceful recovery:** Make disconnections, denied permissions, conflicting edits, and storage limits understandable.

### Initial scope

The target is a feature-complete first user release for installable Android and Windows apps, covering the original concept: local text/link/code/image/file capture; notes, tasks, and reminders; pairing and encrypted same-network sync; an offline outbox; search and item actions; encrypted export/import; and optional native clipboard, notification, remote-action, and battery features. Development is incremental: the local inbox and sync foundation must pass their gates before the native options are added. Platform-restricted behavior uses explicit user actions and documented limits. The [LLD](PACT_LLD.md) defines the implementation plan and acceptance gates.

### Out of scope for the first release

- Google sign-in, cloud backup, or transfer between different networks.
- Guaranteed delivery while the destination device is offline or outside the local network.
- Continuous background clipboard capture on Android.
- Automatic forwarding of OTPs or sensitive notifications.
- Automatic execution of links, commands, or other remote actions.
- A browser/PWA release or a promise that every feature works on every device model.

## 3. User journeys

### Understand both devices after sync

The Notes screen offers **This device** for editable notes stored here and **Connected device** for a read-only, dated view of what was last verified on the paired device. A successful sync still brings supported notes onto both devices and compares their complete text inventory. The connected view never claims live reachability, does not include the peer's local Recycle Bin, and disappears on local Disconnect. [ADR-005](ADR-005-two-device-note-views.md) records the decision.

### Capture now, receive later

1. The user pastes text or shares a link into PACT on Android.
2. The item is committed to local storage and appears in the inbox immediately.
3. If the Windows device is unavailable, the item shows **Waiting for computer**.
4. When both devices join the same Wi-Fi or hotspot and PACT can run on them, they transfer the item directly.
5. The item shows **Delivered to computer** only after Windows has stored and acknowledged it. Until then, it remains **Waiting for computer**.

### Pair a new device

1. The user starts pairing on one device and scans a time-limited QR code on the other.
2. Both devices show their names and a short comparison code derived from the pairing exchange.
3. The user confirms the match on both devices.
4. Each device stores the other's authenticated identity. A test exchange confirms that sync works.
5. The Devices screen shows the peer, connection state, and a remove action.

The exact pairing protocol will be selected after threat-model review. The short comparison code is a confirmation aid, not the only secret.

### Find and act on an item

The user searches locally by text or title, filters by type, and opens an item. They can copy, edit, pin, share, or delete it. Converting an item to a task is a deliberate action; a slash command can be offered as a shortcut, but is never required to use the feature.

### Organize notes

Notes can stay in Inbox or be moved to one flat folder. Optional topics label notes across folders. A user can create, rename and delete these from Notes; deleting a folder moves notes to Inbox and deleting a topic only removes the label. Since v11, organization is journaled for owned-device sync and included in encrypted notes backup. Private CI and signed packaging passed; physical acceptance is pending. Photos imported while a folder/topic is selected use that location, but moving an existing photo afterward is deferred. See [ADR-010](ADR-010-note-collections.md) and [ADR-011](ADR-011-owned-device-photo-sync.md).

### Browser access and current preview

A private preview of [PACT Web](https://pact-web-preview.suvra-stg.workers.dev) is deployed. Its browser creates a QR and six-character code; Android or Windows PACT compares a safety code and explicitly approves a read-only selection of notes, folder or topic. The browser can disconnect and the owner can revoke access; the browser does not store the only durable copy. CHG-0089 adds a normal-camera Android App Link route and note/folder/topic shortcuts in private source, pending CI, website deployment and device verification. The six-character code is the fallback when Android does not verify the link. A 50-*live-pair* pilot, security gates and later editing/photo work remain in the [browser LLD](design/WEB_QR_SYNC_AND_COLLECTIONS_LLD.md); simulated 50-pair tests are not a real traffic pilot.

### Choose an appearance and edit a text file

PACT provides device-local appearance preferences: system, light, dark and three color themes. Alignment affects how text is displayed on that device. A user may open a UTF-8 `.txt` copy in the editor and explicitly save it as a PACT note or export a separate `.txt` file. The source file is not silently overwritten. Only a note saved in PACT participates in text-note sync. This is implemented in the private v5 candidate; Android/Windows device acceptance remains open.

### Recover a deleted note

Deleting an item removes it from active feeds on paired devices after sync. A 30-day recovery copy stays only in the Recycle Bin on the device where deletion was requested. The Bin does not sync. Restoring creates a new active note that can sync; emptying the Bin or deleting a copy forever acts only on the local recovery copy. This behavior is implemented for plain-text notes in the private v4 preview; extending it to other item types is future work.

## 4. System context

PACT has three architectural layers:

- **Product UI:** A consistent inbox and settings experience on Android and Windows.
- **Local core:** Item/task model, persistence, indexing, outbox, sync reconciliation, and cryptography.
- **Platform adapters:** Share targets, local notifications, file access, and optional native permissions.

The selected product direction is installable Android and Windows apps. The [LLD](PACT_LLD.md) proposes Flutter with native adapters as an implementation baseline, subject to a feasibility spike. A separate browser/PWA and tray bridge is no longer the selected first-release architecture.

```mermaid
flowchart LR
    subgraph A[Android device]
      AUI[Inbox UI]
      AC[Local core]
      AA[Android adapters]
      AUI --> AC
      AA --> AC
    end
    subgraph W[Windows device]
      WUI[Inbox UI]
      WC[Local core]
      WA[Windows adapters]
      WUI --> WC
      WA --> WC
    end
    L[Same Wi-Fi or phone hotspot]
    AC <-->|Encrypted direct transfer via local network| L
    L <-->|Encrypted direct transfer| WC
```

On a local network, devices discover each other using service discovery where available and fall back to a QR-assisted connection if discovery fails. They authenticate the paired device before transferring encrypted operations. This path needs no app-operated internet server and can work over a phone hotspot without internet access. Local discovery and direct connections can be blocked by guest-network isolation or a Windows firewall, so the UI must explain failures without claiming that “same Wi-Fi” always guarantees a connection. Android provides network service discovery APIs for this type of local connection. [1]

Because there is no online mailbox, an item remains on its sending device until a paired device becomes reachable locally. An encrypted manual export provides a separate backup path, but it is not automatic sync. The user must save the export somewhere safe and retain the recovery key or passphrase.

**Private candidate checkpoint (CHG-0052):** A manual passphrase-encrypted archive for active text notes and local Bin copies is implemented locally. It does not include tasks, files, app settings, or device trust, and Android/Windows native save and fresh-install restore have not yet passed acceptance. The broader export/import capability below remains the product target.

### Connection and delivery semantics

Devices attempt local discovery and direct transfer when they share a Wi-Fi network or hotspot. If that path is unavailable, each device remains fully usable as a local inbox. Both devices must be reachable for transfer; background execution may be limited by the operating system. Outgoing operations remain in a durable queue until delivered or explicitly canceled. The UI distinguishes `Saved locally`, `Waiting for device`, `Sending`, `Delivered`, and `Needs attention`. A connection indicator represents current reachability, not a guarantee that every pending item has been delivered. [2]

## 5. Component responsibilities

| Component | Responsibility | Important boundary |
| --- | --- | --- |
| Inbox UI | Capture, browse, search, edit, show state and errors | Never blocks local save on network availability |
| Local store | Persist items, metadata, operations, and attachment references | Reports failed commits honestly; supports migration and export |
| Search index | Return local results quickly | Excludes expired or deleted items; rebuildable from durable data |
| Sync engine | Discover local peers, exchange changes, retry, deduplicate, acknowledge | At-least-once transport with idempotent application |
| Identity and key manager | Pair/revoke devices; protect keys; authenticate peers | No trust based solely on a six-digit PIN or a locally advertised device name |
| Attachment service | Chunk, hash, transfer, resume, and clean up files | Enforces size and storage limits; never opens a received file automatically |
| Platform adapters | Share target, notifications, file picker, native reminder scheduler | Each capability is optional and reports availability/permission state |
| Local discovery/transport | Find paired devices on the same network and open an authenticated channel | Must handle firewall and network-isolation failures |
| Export/import service | Produce and restore an encrypted backup with integrity checks | Requires user-managed storage and a documented recovery-key experience |

## 6. Data and sync model

An item has an ID, type, original content, optional derived preview, creator device, timestamps, version, and deletion state. A task extends or references an item with completion, due time, timezone, and reminder preferences. Attachments have a stable ID, size, MIME type, content hash, and transfer state. Each change is represented by an operation with its own ID so retries can be safely deduplicated.

The proposed sync behavior is:

1. Commit each user action locally before reporting success.
2. Add the operation to a durable per-peer outbox.
3. On a local connection, exchange version summaries and missing operations.
4. Apply received operations idempotently and acknowledge durable storage.
5. Update per-peer delivery status and retry unacknowledged operations later.
6. Transfer large attachments in bounded chunks with integrity checks and resumable progress.

This is **eventual convergence**, not an instant shared database. Simultaneous offline edits require an explicit conflict rule. The initial proposal is last-writer-wins for small scalar fields and a preserved conflict copy for competing body edits; the exact algorithm must be validated before implementation. Deletion uses tombstones so an offline device cannot reintroduce an older item on reconnect. Expiry, tombstone compaction, and multi-device backfill need a documented retention policy.

## 7. Privacy and security design

The privacy goal is to keep item content on trusted user devices and encrypt content in transit between paired devices. PACT does not upload items to a cloud account in the current design. This is a design objective, not a verified “zero knowledge” claim. Local devices, user-created exports, logs, and link previews still introduce exposure risks.

Security controls to design and verify include:

- Authenticated device pairing with user confirmation, invitation expiry, attempt limits, and revocation.
- A reviewed key agreement and application encryption envelope, including nonce handling, rekeying, and protocol versioning.
- Platform-protected local keys where available, and a clear response to lost or reinstalled devices.
- Safe handling of URLs, filenames, MIME types, and received files.
- Opt-in permissions for notification access and any available native automation.
- No sensitive content in diagnostics, example data, or default desktop previews.
- An encrypted export/restore path with documented recovery limitations.
- Encrypted exports with integrity checks, explicit storage instructions, and a recoverable import flow.

Removing a device prevents future sync to it; it cannot guarantee erasure of data already stored on that device. An item that has not reached another device may be lost if its sole local copy is destroyed. The product must communicate this plainly and support manual encrypted export/import.

**Trust relationship checkpoint (CHG-0066, private v10 preview):** Full text-note replication is authorized only for pairings explicitly recorded as the owner's own device. Existing paired devices retain that relationship during schema migration. A separately paired person receives no personal note journal through the existing sync protocol. Selected-note delivery uses a separate channel; a credential vault remains planned. See [ADR-006](ADR-006-peer-relationship-boundary.md).

**Selected-note checkpoint (CHG-0067, private v10 preview):** A separate device-local grant authorizes one chosen text note for one verified person identity until expiry or revoke. Grant creation alone sends nothing; changed or deleted notes invalidate it. CHG-0068 adds a separate delivery path, while shared editing and a credential vault remain planned. See [ADR-007](ADR-007-selected-note-view-grants.md).

**Person delivery checkpoint (CHG-0068, private v10 preview):** A person relationship can be mutually paired on the local network, then offered one selected note as a view-only copy. The recipient must accept before note text is sent over the authenticated Noise stream. Received copies remain separate from personal Notes and expire after 24 hours. Physical acceptance remains pending; this is not a vault or encrypted-at-rest storage. See [ADR-008](ADR-008-one-note-person-delivery.md).

**Person access controls (CHG-0069, private v10 preview):** The owner can see active per-person note grants, stop future access and check one accepted copy against the current note while both apps are online. The check is dated and only reflects the responding app at that moment; it cannot remove or rule out other copies. This does not complete the credential vault or full selective-sharing release gate. See [ADR-009](ADR-009-person-grant-controls-and-verification.md).

## 8. Platform capability plan

The table describes design intent, not current implementation.

| Capability | Browser/PWA | Android app | Windows app |
| --- | --- | --- | --- |
| Local inbox and search | Planned | Planned | Planned |
| Manual text/link capture | Planned | Planned | Planned |
| Same-network sync | Browser lifecycle and local-network API support dependent | Planned over Wi-Fi/hotspot | Planned over Wi-Fi/hotspot |
| Encrypted manual backup/export | Browser file API dependent | Planned | Planned |
| System share target | Installed-app and browser support dependent [8] | Planned native share intent | Platform integration to select |
| Background sync | Browser lifecycle dependent | Native strategy to validate | Native strategy to validate |
| Manual clipboard send | User action required | User action required | User action required |
| Continuous clipboard monitoring | Not part of base design | Not promised; Android 10+ restricts background reads [3] | Optional, opt-in, to validate |
| Local reminders | Limited while the web app is closed; push requires an online sender [4] | Native scheduler, permission dependent [5] | Native scheduler to validate |
| Notification forwarding | Cannot read other apps' notifications | Optional, app allowlist and user permission | Receives selected, privacy-filtered items |
| OTP forwarding | Out of scope | Out of scope; Android 15 may redact OTP content [6] | Out of scope |
| Remote open/ring | Out of MVP | Optional, capability dependent | Optional, explicit user action |

No permission is requested during first-run onboarding solely to demonstrate an optional feature. Each adapter provides a capability check and a fallback path. The supported OS versions and browsers will be published after device testing.

## 9. Reliability, performance, and accessibility targets

These are **targets for validation**, not reported measurements.

| Quality area | Target |
| --- | --- |
| Local capture | Show a saved state promptly, without waiting for a peer or network; measure a target of under 200 ms on reference devices |
| Warm inbox | Show useful cached content within approximately 1 second on reference devices |
| Search | Show initial local results within approximately 300 ms for a representative personal archive |
| Transfer | Report progress and recover from interrupted connectivity without duplicate items or corrupted attachments |
| Storage | Warn before quotas are exhausted; make export and restore testable |
| Backup failure | Explain export/import errors and verify an export before calling it complete |
| Accessibility | Support keyboard navigation, screen readers, large text, contrast, and reduced motion across core journeys |
| Background impact | Measure battery, CPU, and memory over a full day before setting hard limits |

Browser storage may be evicted under storage pressure unless persistence is granted, and users can still clear it. The final storage design must account for this and avoid making the browser the only durable copy of irreplaceable data. [7]

## 10. Failure handling and edge cases

| Situation | Required user-visible outcome |
| --- | --- |
| Save while offline | Item is saved locally and queued; destination status is honest |
| App closes during transfer | Progress resumes or the user can retry; no partial file is presented as complete |
| Duplicate transport delivery | One logical item/change appears |
| Both devices edit offline | Conflict policy is applied and recoverable user content is preserved |
| Delete while peer is offline | Deletion propagates later; old data does not reappear |
| Permission denied or revoked | Feature explains what is unavailable and offers a usable alternative |
| Storage full or browser data cleared | Failed saves are not reported as successful; backup/restore guidance is available |
| Pairing interrupted or QR expired | No partial trust remains; retry is safe |
| Device lost or reinstalled | Old identity can be revoked; replacement requires new pairing |
| Wi-Fi or hotspot isolates peers | Explain that discovery/connection failed and offer a QR-assisted retry; preserve the outbox |
| Sending device is lost before local delivery | Explain that unsynced items are unrecoverable without a prior export |
| Export file is missing, corrupted, or the passphrase is forgotten | Fail safely, preserve current data, and explain the recovery limit |
| Timezone, daylight-saving, or clock change | Reminder behavior follows a documented rule and displays the intended local time |
| Link with signed query parameters | Original URL is preserved; cleanup cannot break access |
| Windows computer locked | Private previews and remote opening remain suppressed by default |

## 11. Delivery plan and acceptance gates

| Stage | Deliverable | Gate |
| --- | --- | --- |
| 0 — Feasibility | Device/network test matrix, chosen packaging approach, threat model | Wi-Fi/hotspot discovery assumptions are measured or removed |
| 1 — Local inbox | Text/link capture, search, pin, delete, export/import | Works offline, handles storage errors, passes core accessibility checks |
| 2 — Trusted local sync | Pairing, encrypted Wi-Fi/hotspot transfer, durable outbox, reconciliation, status | Two devices converge after disconnect/reconnect with no duplicate or lost operations |
| 2a — Backup and restore | Encrypted export/import and recovery instructions | A user can restore from a valid export on a fresh install without affecting unrelated local data |
| 3 — Rich items | Attachments, progress/retry, notes and task conversion | Transfers verify integrity; interrupted operations recover |
| 4 — Native concepts | Reminders, user-driven clipboard paths, selective notification forwarding, evaluated remote actions, battery status | Permissions, platform constraints, and privacy defaults are tested on supported devices |
| 5 — Public release | Fresh-clone setup, demo, screenshots, license, attribution, known limits | Reviewers can reproduce the supported core journey without private infrastructure |

The original four-week schedule is suitable as a prototype ambition. A production claim should be based on these gates, especially same-network reliability, recovery, and permission behavior.

## 12. Decisions to finalize

1. Windows installer format and signing approach for the selected desktop app.
2. Android minimum version and supported Windows/browser versions.
3. Exact capability and OS-version limits for the full original concept, determined by device tests before calling the release feature-complete.
4. Exact local transport and discovery fallback after Android/Windows device testing.
5. Export format, retention policy, and the recovery-key experience.
6. Item/attachment retention periods and multi-device backfill policy.
7. Public license choice and the demo format. No competition-specific rules have been supplied.

## References

**Android private vault preview (CHG-0083):** A separate Android-only section stores encrypted login and private-text records locally after device fingerprint or screen-lock authentication. It is excluded from ordinary notes, backup, sharing, browser access and device sync. Android 11+ and a secure lock screen are required. Private CI and signing passed; physical security acceptance remains open, so this is a fake-data test preview rather than a validated password manager. See [ADR-012](ADR-012-android-local-private-vault.md).

These sources support platform constraints and transport characteristics. Product scope, targets, and component choices above are proposed design decisions.

1. [Android Developers: local network service discovery](https://developer.android.com/develop/connectivity/wifi/use-nsd)
2. [Android Developers: background work restrictions](https://developer.android.com/develop/background-work/background-tasks/bg-work-restrictions)
3. [Android Developers: Android 10 clipboard access restriction](https://developer.android.com/about/versions/10/privacy/changes)
4. [MDN: Push API](https://developer.mozilla.org/en-US/docs/Web/API/Push_API)
5. [Android Developers: Android 14 exact alarm changes](https://developer.android.com/about/versions/14/changes/schedule-exact-alarms)
6. [Android Developers: Android 15 OTP redaction](https://developer.android.com/about/versions/15/behavior-changes-all)
7. [MDN: browser storage persistence and eviction](https://developer.mozilla.org/en-US/docs/Web/API/Storage_API/Storage_quotas_and_eviction_criteria)
8. [Chrome Developers: Web Share Target for installed web apps](https://developer.chrome.com/docs/capabilities/web-apis/web-share-target)
