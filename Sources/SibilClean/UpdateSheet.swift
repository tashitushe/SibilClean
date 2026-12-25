// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AppKit

struct UpdateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var state: State = .checking
    private enum State {
        case checking
        case current(UpdateManager.Version)
        case available(UpdateManager.Release)
        case downloading(UpdateManager.Release)
        case downloaded(UpdateManager.Downloaded)
        case installing(UpdateManager.Downloaded)
        case failed(String)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Software Update").font(.title2.bold())
                    Text("SibilClean " + (UpdateManager.currentVersion?.description ?? ""))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            content
            Spacer(minLength: 8)
            HStack {
                Link("GitHub Releases", destination: UpdateManager.releasePage).font(.footnote)
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 440).frame(minHeight: 245)
        .task { await check() }
    }
    @ViewBuilder private var content: some View {
        switch state {
        case .checking:
            ProgressView("Checking official GitHub releases…")
        case .current(let version):
            Label("You're up to date", systemImage: "checkmark.circle.fill")
                .font(.headline).foregroundStyle(.green)
            Text("Version \(version.description) is the latest available stable release.").foregroundStyle(.secondary)
            Button("Check Again") { Task { await check() } }
        case .available(let release):
            Label("Version \(release.version.description) is available", systemImage: "arrow.down.circle.fill").font(.headline)
            Text("Download size: \(ByteCountFormatter.string(fromByteCount: release.asset.bytes, countStyle: .file)). The file will be verified against GitHub's published SHA-256.")
                .foregroundStyle(.secondary)
            if !release.notes.isEmpty {
                ScrollView {
                    Text(verbatim: release.notes).font(.footnote).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 100)
            }
            if release.asset.kind == .zip {
                Text("This release is a ZIP. Automatic installation is not available for unsigned or ad-hoc builds; installation must be performed manually.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Button("Download Update") { Task { await download(release) } }.buttonStyle(.borderedProminent)
        case .downloading:
            ProgressView("Downloading and verifying…")
            Text("The update will not be opened or installed automatically.").font(.footnote).foregroundStyle(.secondary)
        case .downloaded(let update):
            Label("Update downloaded and verified", systemImage: "checkmark.circle.fill")
                .font(.headline).foregroundStyle(.green)
            if update.canInstall {
                Text("The package passed the developer signature and notarization checks. Open macOS Installer to review and install it yourself.")
                    .foregroundStyle(.secondary)
                Button("Open Installer") { Task { await install(update) } }.buttonStyle(.borderedProminent)
            } else {
                Text("Saved to Downloads. SHA-256 matches GitHub. This is not a trusted signed installer, so SibilClean will not unpack, launch, or replace itself. Use Finder to review the downloaded ZIP.")
                    .foregroundStyle(.secondary)
            }
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([update.url]) }.buttonStyle(.bordered)
        case .installing:
            ProgressView("Rechecking the signed installer…")
        case .failed(let reason):
            Label("Update unavailable", systemImage: "exclamationmark.triangle")
                .font(.headline).foregroundStyle(.orange)
            Text(reason).foregroundStyle(.secondary)
            Button("Try Again") { Task { await check() } }
        }
    }
    private func check() async {
        state = .checking
        do {
            switch try await UpdateManager.check() {
            case .current(let version): state = .current(version)
            case .available(let release): state = .available(release)
            }
        } catch { state = .failed(error.localizedDescription) }
    }
    private func download(_ release: UpdateManager.Release) async {
        state = .downloading(release)
        do {
            let update = try await UpdateManager.download(release)
            state = .downloaded(update)
        } catch { state = .failed(error.localizedDescription) }
    }
    private func install(_ update: UpdateManager.Downloaded) async {
        state = .installing(update)
        do {
            try await Task.detached(priority: .userInitiated) { try UpdateManager.prepareInstaller(update) }.value
            let installer = URL(fileURLWithPath: "/System/Library/CoreServices/Installer.app")
            _ = try await NSWorkspace.shared.open([update.url], withApplicationAt: installer, configuration: .init())
            state = .downloaded(update)
        } catch { state = .failed(error.localizedDescription) }
    }
}
