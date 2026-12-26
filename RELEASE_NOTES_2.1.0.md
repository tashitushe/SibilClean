# SibilClean 2.1.0

- Retains native Light/Dark design, icon, safe selected-item cleanup and explicit SibilClean GitHub updater.
- Adds bundled, audited offline Mole V1.78.0 health, installer, project artifact catalog and Mach-O slice functions.
- Project cleanup: explicitly select a local project, review rebuildable manifest-specific artifacts, then move selected items to Trash. Protects source and Git-tracked artifacts.
- Installer cleanup includes local DMG, PKG, MPKG, ISO and XIP downloads; ZIP scanning is not enabled.
- Folder Analyzer shows allocated size per item; skips linked, cloud and remote paths and indicates incomplete scans.
- Slim: estimate Intel slices of a selected local app's primary executable; optionally save a separate verified copy without replacing the original. Invalid signatures refuse output.
- Optimization health task diagnostics, with reviewed cache cleanup. Root/system-mutating tasks and unsafe package manager actions are not enabled.
- No upstream installer/updater, telemetry, browser/support network links, or shell network access. The only network feature is explicit SibilClean update checking/downloading.

Limitations: not full upstream Go/TUI parity; no full multi-binary app thinning or mutating system optimization. Signed third-party Slim compatibility is not verified on real apps. Distributed ZIP is ad-hoc signed, not notarized.
