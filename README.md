# PACT — Paste, Alerts, Clipboard & Tasks

**Capture on your device. Find it later. Move it to a device you trust.**

PACT is a local-first Android and Windows app in development. It brings notes, files, tasks, and device connections into a simple workspace. The core design saves items on the device first and lets owned devices exchange supported content directly when they share Wi-Fi or a phone hotspot.

> **Public release status — 6 December 2026:** This repository is a project overview, not an installable release. The app source and downloads are being prepared for a reviewed competition release. Please do not treat the features below as accepted on every device yet.

## Current development status

| Capability | Status |
| --- | --- |
| Notes, folders, topics, and text-file copies | Implemented in a private Android/Windows preview; physical acceptance is still in progress. |
| Owned-device note and photo transfer over local Wi-Fi | Automated checks pass; real-device photo and update tests are pending. |
| Tasks and 30-day Recycle Bin | Device-local. They are not included in device sync. |
| Browser access by QR | Experimental pending-request prototype only. No browser can be approved or read notes yet. |
| Windows distribution | Current test ZIP is unsigned and can be blocked by Smart App Control. A trusted public install path is still being prepared. |

## How PACT is designed to work

1. Save a note, text-file copy, or supported photo on your own device.
2. Connect two installed PACT apps on the same Wi-Fi or hotspot and explicitly approve pairing.
3. Start a sync and check its result. If a peer is offline or unreachable, the local copy remains available.

The planned browser mode is separate: an installed app will need to approve a short-lived, limited session before a browser receives anything. It is **not available** in the current public repository.

## What comes next

Before publishing source and installers here, we are checking Android updates without data loss, real-device transfer, Windows installation, documentation, security boundaries, and license/attribution. The public release will include reproducible setup instructions, a clear capability matrix, test evidence, known limits, and verified downloads.

No public APK, Windows installer, or hosted PACT Web service is available from this repository today. You do not need to disable device security settings to follow the project.
