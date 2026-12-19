# PACT app

This Flutter package contains the Android and Windows v16.0.1 prerelease source. It includes local notes, folders and Topics, To-Do, photos, Android camera/document capture with editable Latin OCR, device pairing/sync, the first-run tour and contextual Help, plus experimental Vault, clipboard, NFC and PACT Web integration.

The signed Android release and unsigned Windows package built locally; Android package/version/certificate and asset hashes were checked. Public PR #5 final CI run passed Flutter formatting, analysis, full tests, Android debug build, Windows/MSIX packaging and Web checks. Its first Android debug run failed on Maven Central HTTP 429, then passed on rerun. Hosted private Actions ran zero steps. Physical v16.0.1 acceptance is pending. The Windows release is unsigned and may be blocked by device policy. Do not use real credentials in the preview.

See the [repository README](../README.md) for installation, the [release status](../docs/STATUS.md) for verification limits and the [test guide](../docs/TESTING.md) for device checks. Flutter 3.50.0 and Java 17 were used for the release build.
