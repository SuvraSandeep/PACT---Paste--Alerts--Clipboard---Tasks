# PACT app

This Flutter package contains the Android and Windows v15.6 prerelease source. It includes local notes, folders, To-Do, photos, device pairing/sync, the first-run tour and contextual Help, plus experimental Vault, clipboard, NFC and PACT Web integration.

The candidate passed all three public PR CI jobs plus local Flutter analysis, 23 focused UI tests and signed Android/Windows release builds. Two existing loopback cases failed intermittently in one local 122-case Ubuntu full suite and passed together on rerun. Physical v15.6 acceptance is pending. The Windows release is unsigned and may be blocked by device policy. Do not use real credentials in the preview.

See the [repository README](../README.md) for installation, the [release status](../docs/STATUS.md) for verification limits and the [test guide](../docs/TESTING.md) for device checks. Flutter 3.50.0 and Java 17 were used for the release build.
