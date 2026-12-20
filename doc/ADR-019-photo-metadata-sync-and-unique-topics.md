# ADR-019: Photo metadata sync and unique topic names

**Status:** Accepted for the v16.3 candidate (CHG-0120). Not yet built or tested on devices.

## Decision

1. Topic names are unique across all folders (case-insensitive). A topic that names a standalone photo may not be used by a note or another photo. Photos attached to a note do not claim their topic.
2. Each photo row has `updated_at`. The LAN photo manifest carries it. When a device already has a photo file, it applies the paired device's folder, topics and note link if that copy is newer (last writer wins; equal times are broken by comparing the values, so both sides pick the same one). Deleted entries report their deletion time so both sides agree.
3. Duplicates are repaired deterministically on every device: older topic keeps the name, later ones are renamed "Name (2)", "Name (3)"; for photos sharing a topic the oldest keeps it. Repair runs at start-up and after each applied sync batch.
4. Moving or renaming a standalone photo through Organize still saves it under a new photo ID (the old ID becomes a deletion record). This predates the metadata sync and stays because it also works with paired devices running the earlier v16.3 candidate.

## Alternatives considered

- Topics unique per folder (the previous rule). Rejected by the owner: a topic should read like one file name.
- Rejecting duplicate names that arrive by sync. Rejected: a rejected batch would stop sync entirely.
- A separate metadata protocol. Rejected: the existing manifest already travels both ways, so one extra field is enough.

## Consequences

- The photo digest leaves out `updated_at` (CHG-0121), so a device on the earlier v16 build verifies when nothing differs. If folder or name edits differ, the older device cannot apply them; PACT detects a peer without photo versions and asks the person to update both devices.
- A rename made for repair produces a normal collection change that syncs like any other.
- Clock skew between devices can make an older edit win. The tie-break keeps both devices consistent, but not necessarily on the edit the person made last.