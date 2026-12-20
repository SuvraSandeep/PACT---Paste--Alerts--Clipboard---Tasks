# PACT product roadmap

PACT means **Personal Archive & Collaboration Tool**. The goal is a calm place to capture something once, find it later, and move it to a trusted device without wondering whether it arrived. This is a direction of work, not a promise that every item below is in the current app.

**Current build:** [v16.3 experimental preview](../README.md#download-the-experimental-v163-preview). **Evidence and open failures:** [status](STATUS.md) and [testing](TESTING.md). The local Android/Windows sync path uses reachable Wi-Fi or a hotspot; PACT Web is an optional internet service with a separate approval flow.

## What judges can try now

| Path | Current scope | Acceptance still needed |
| --- | --- | --- |
| Capture and organize | Local notes, folders, named photos, camera capture and photo editing controls | Physical Android camera/OCR, recovery and usability tests |
| Own-device sync | Pairing code, safety-code confirmation, explicit sync and verification over a reachable local network | Repeatable Android↔Windows and phone↔phone tests, especially interrupted transfers |
| Browser access | PACT Web preview with a QR/code request and owner-selected access | Physical access-mode, reconnect and revoke tests |
| Distribution | Signed Android APK and an unsigned Windows ZIP | Android update with existing data retained; Store-certified Windows installation |

## Next: make the core dependable

1. **Make every error actionable.** Show a safe OCR error code, retry guidance and the original photo when text recognition fails. Fix the remaining About, folder-navigation and missing-photo UI tests. Record failures without exposing photo text, file paths or secrets.
2. **Prove sync on real devices.** Test normal Wi-Fi, hotspots, changing networks, sleep/reopen, two editors changing the same item, large photos and transfer interruption. The sender should say “verified” only after the receiver has stored the matching item.
3. **Protect upgrades and recovery.** Check Android installs over the previous signed build without losing notes or photos; test backup/restore and Recycle Bin recovery. Complete a trusted Windows Store package. Keep the current unsigned ZIP labelled as such.

**Gate to move on:** an ordinary user can save an item offline, pair two devices, transfer it, verify the same content on both, and recover from an interruption using only the app's instructions.

## Then: make transfer feel effortless

| Planned improvement | Intended experience | Safety and completion gate |
| --- | --- | --- |
| One clear connection flow | “Send from this device” → select a nearby PACT device or scan its QR → compare the safety code → choose what to send | Manual code/address fallback stays available; an unknown device never receives content automatically |
| Fast, scoped send | Send a note, photo, selected folder or chosen files from the item's Share action, drag-and-drop or a simple transfer screen | Show recipient, scope, size, progress, cancel, retry and final byte verification |
| Large-file handling | Transfer files in bounded chunks, resume after a dropped connection and avoid loading the whole file into memory | Tested with interrupted and nearly-full devices; no partial file appears as complete |
| Restricted-device browser | Open PACT Web, scan its QR with an owned device and approve only the folder or item needed | Session expiry, reconnect, revocation and multi-user isolation pass physical tests; no silent access to Vault or Recycle Bin |

Android's [network service discovery](https://developer.android.com/develop/connectivity/wifi/use-nsd) is one candidate for nearby-device discovery; QR and manual fallback remain important when networks isolate devices. The chosen implementation and permission prompts will be validated on supported Android and Windows versions before release.

## After that: opt-in clipboard and a better workspace

- **Clipboard transfer:** Start with a visible **Send clipboard now** action between approved owned devices. Add optional automatic clipboard sync only if the OS permits a reliable, understandable experience. It must be off by default, show the destination and recent actions, deduplicate repeats, let users pause or clear it, and exclude Vault secrets, one-time codes and sensitive-looking content. Android's [clipboard security guidance](https://developer.android.com/privacy-and-security/risks/secure-clipboard-handling) makes this a privacy review, not just a copy button.
- **Calm workspace:** Keep Notes and Photos distinct, simplify folder and title editing, make the search useful across saved text and photo names, and keep the sidebar, mobile layout and themes consistent. Keyboard, screen reader, readable contrast, large touch targets and reduced motion are release checks.
- **Clear sharing:** For another person, offer explicit **View**, **Review each proposed change**, or **Edit** access to all folders or selected folders. Show who has access, what they can do, and a one-tap revoke action. Do not let an invite silently change ownership or expose the Vault.
- **Vault hardening:** Treat passwords and payment details as a separate protected area with device authentication, encryption and explicit recovery. Cross-device Vault sync needs its own security review and physical tests before being recommended for real credentials.

## How we decide something is done

Each milestone needs a reproducible test, a recovery path, accessible UI, updated documentation and an installable build whose source matches the release. The [status page](STATUS.md) separates what has compiled from what has passed on real devices. This roadmap will change as device tests and user feedback reveal better priorities.
