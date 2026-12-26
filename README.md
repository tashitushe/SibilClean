# SibilClean

A native, local-first macOS maintenance utility with a light/dark SwiftUI dashboard and a confined cleanup engine adapted from [Mole V1.78.0](https://github.com/tw93/Mole/releases/tag/V1.78.0).

## Security and privacy

- Scans are local and read-only; the application does not run the upstream installer, updater, sudo helper, or shell cleaner.
- Review the exact files before cleanup. Selected, revalidated items are moved to the macOS Trash, not permanently erased. Trash space is not reclaimed until emptied separately.
- Project roots, credentials, Keychains, archives, provisioning profiles, backup disks and sensitive application data are excluded. No administrator access is requested by the cleanup engine.
- Check for Updates performs an explicit, in-app version check against the official [SibilClean GitHub releases](https://github.com/tashitushe/SibilClean/releases/latest). The app downloads only verified releases from this repository and confirms asset size and SHA-256. Ad-hoc ZIP builds are revealed in Finder; only a properly signed/notarized, validated installer package may be opened in macOS Installer. There is no background updater or silent replacement.

## Local tools (2.1.1)

- Smart Clean and app removal: explicitly selected user-owned files, with identity and path revalidation and Finder Trash recovery.
- Mole Tools: live upstream health diagnostics, selected Quick Look/icon caches, old app state and malformed third-party preferences, reversible Finder preferences, legacy override repair, local disk verification, local directory-cache flush, and login/LaunchAgent audit. Project artifact selection, installers, and full eligible Mach-O bundle preview / optional signature-verified new copy. No generic sudo or in-place thinning.
- Disk Analyzer: select a local folder to inspect allocated bytes, skips links and cloud/remote paths, and reports incomplete scans.
- Network is denied for bundled Mole child processes, including local sockets; executable and write permissions are restricted. No automatic upstream updater, installer, package manager or external support link.

This is not full upstream command parity. Advanced root/system-mutating optimization tasks remain unavailable. Local startup disk verification, directory-cache flush (no name lookup or mDNSResponder signal), and read-only login audit use exact fixed macOS arguments after separate confirmation, no root helper or password collection. If macOS denies the action it reports failure. No package manager or destructive script commands execute. The only network feature is the explicit SibilClean GitHub update check/download.

## Requirements

- macOS 26 (Tahoe) or later
- Xcode 26+ / Swift 6.2+ for building

## Build

```sh
./Scripts/make_app.sh release
open build/SibilClean.app
```

The app bundle is assembled locally. Release archives without a Developer ID certificate are **not notarized**; do not disable macOS security protections to install an untrusted build. Verify release checksums and build from this published source when needed.

## Licensing

The new combined/derived work is GPL-3.0; see [LICENSE](LICENSE). Original SibilClean MIT notices are preserved in [LICENSE-MIT-ORIGINAL](LICENSE-MIT-ORIGINAL). The exact upstream Mole source is included under [Vendor/Mole](Vendor/Mole), with its license and trademark policy intact. See [integration notes](Vendor/MOLE_INTEGRATION.md). SibilClean is independent and not affiliated with or endorsed by Mole.
