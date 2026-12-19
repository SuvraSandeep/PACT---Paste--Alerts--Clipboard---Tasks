# Android signing and update identity

The public v16.0.1 signed APK uses package `io.github.suvrasandeep.pact`, versionCode 39, and the established direct-install certificate.

Certificate SHA-256: `f6bea1d0fd0a62d94e378329b2afffc78233150f676f1e8c91719c71f428b998`

This fingerprint is public identity metadata, **not** a signing key. The protected signing key and password are not in this repository. Android updates require the same package ID, same signing certificate and a higher versionCode. A debug APK cannot replace the signed release. If installation reports a package conflict, stop and preserve existing app data; do not uninstall or clear storage. Physical v16.0.1 in-place update acceptance is pending.
