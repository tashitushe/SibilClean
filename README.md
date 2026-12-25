# SibilClean

A native, local-first macOS maintenance utility with a light/dark SwiftUI dashboard and a confined cleanup engine adapted from [Mole V1.78.0](https://github.com/tw93/Mole/releases/tag/V1.78.0).

## Security and privacy

- Scans are local and read-only; the application does not run the upstream installer, updater, sudo helper, or shell cleaner.
- Review the exact files before cleanup. Selected, revalidated items are moved to the macOS Trash, not permanently erased. Trash space is not reclaimed until emptied separately.
- Project roots, credentials, Keychains, archives, provisioning profiles, backup disks and sensitive application data are excluded. No administrator access is requested by the cleanup engine.
- Check for Updates performs an explicit, in-app version check against the official [SibilClean GitHub releases](https://github.com/tashitushe/SibilClean/releases/latest). The app downloads only verified releases from this repository and confirms asset size and SHA-256. Ad-hoc ZIP builds are revealed in Finder; only a properly signed/notarized, validated installer package may be opened in macOS Installer. There is no background updater or silent replacement.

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
