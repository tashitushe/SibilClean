// SPDX-License-Identifier: GPL-3.0-only
// SibilClean's confined Swift adaptation of Mole V1.78.0 (tw93 and contributors).
// Derived rules: lib/clean/user.sh (clean_user_essentials, clean_browsers,
// developer and log cleanup), lib/core/file_ops.sh (path and identity checks),
// and cmd/analyze/delete.go (Trash-only operation). See Vendor/Mole/LICENSE.
// No upstream shell code, installer, sudo helper or updater is executed.

import AppKit
import Darwin
import CryptoKit
import Foundation

enum CleanerCategory: String, CaseIterable, Identifiable, Sendable {
    case appCaches, browserCaches, logs, developer, installers
    var id: String { rawValue }
    var label: String {
        switch self {
        case .appCaches: "App Caches"
        case .browserCaches: "Browser Caches"
        case .logs: "Logs"
        case .developer: "Developer Junk"
        case .installers: "Installers"
        }
    }
    var icon: String {
        switch self {
        case .appCaches: "externaldrive"
        case .browserCaches: "globe"
        case .logs: "doc.text"
        case .developer: "hammer"
        case .installers: "shippingbox"
        }
    }
    var subtitle: String {
        switch self {
        case .appCaches: "Selected regenerable user app caches"
        case .browserCaches: "Closed-browser cache files"
        case .logs: "Old diagnostic reports and log files"
        case .developer: "Xcode DerivedData, excluding projects and archives"
        case .installers: "Downloaded installer files; review individually"
        }
    }
}

struct CleanerCandidate: Identifiable, Sendable {
    let id: String
    let path: URL
    let bytes: Int64
    let category: CleanerCategory
    fileprivate let identity: FileIdentity
}

struct CleanerOutcome: Sendable {
    let movedBytes: Int64
    let movedCount: Int
    let failures: [String]
}

struct DeviceSnapshot: Sendable {
    let totalStorage: Int64
    let freeStorage: Int64
    let totalMemory: Int64
    let usedMemory: Int64
    let cpuPercent: Double?
}

fileprivate struct FileIdentity: Equatable, Sendable {
    let device: Int32
    let inode: UInt64
    let mode: UInt16
    let uid: UInt32
    let changed: Int
    let changedNS: Int
    let modified: Int
    let modifiedNS: Int
    let size: Int64
    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
        mode = info.st_mode
        uid = info.st_uid
        changed = info.st_ctimespec.tv_sec
        changedNS = info.st_ctimespec.tv_nsec
        modified = info.st_mtimespec.tv_sec
        modifiedNS = info.st_mtimespec.tv_nsec
        size = info.st_size
    }
    var identifier: String { "\(device):\(inode):\(mode):\(uid):\(changed):\(changedNS):\(modified):\(modifiedNS):\(size)" }
}

enum CleanerEngine {
    private static var fm: FileManager { FileManager.default }
    private static var home: URL { fm.homeDirectoryForCurrentUser.standardizedFileURL.resolvingSymlinksInPath() }
    private static let maxEntries = 250_000
    private static let minimumLogAge: TimeInterval = 7 * 86400

    // Subset of actual upstream clean_browsers and clean_user_essentials paths.
    // Avoid sweeping unknown cache roots, AI sessions, application support,
    // service workers, extension data, Homebrew runtime files and backups.
    private struct Rule: Sendable {
        let path: String
        let category: CleanerCategory
        let owner: String?
        let process: String?
        let kind: Kind
        enum Kind: Sendable { case children, oldLogs, installers, oldState, brokenPreference }
    }

    private static let rules: [Rule] = [
        .init(path: "Library/Caches/Quick Look", category: .appCaches, owner: nil, process: "quicklookd", kind: .children),
        .init(path: "Library/Caches/com.apple.helpd", category: .appCaches, owner: nil, process: "helpd", kind: .children),
        .init(path: "Library/Caches/com.apple.QuickLook.thumbnailcache", category: .appCaches, owner: nil, process: "quicklookd", kind: .children),
        .init(path: "Library/Caches/com.apple.Safari", category: .browserCaches, owner: "com.apple.Safari", process: "Safari", kind: .children),
        .init(path: "Library/Caches/Google/Chrome", category: .browserCaches, owner: "com.google.Chrome", process: "Google Chrome", kind: .children),
        .init(path: "Library/Caches/Chromium", category: .browserCaches, owner: "org.chromium.Chromium", process: "Chromium", kind: .children),
        .init(path: "Library/Caches/com.microsoft.edgemac", category: .browserCaches, owner: "com.microsoft.edgemac", process: "Microsoft Edge", kind: .children),
        .init(path: "Library/Caches/BraveSoftware/Brave-Browser", category: .browserCaches, owner: "com.brave.Browser", process: "Brave Browser", kind: .children),
        .init(path: "Library/Caches/Firefox", category: .browserCaches, owner: "org.mozilla.firefox", process: "firefox", kind: .children),
        .init(path: "Library/Caches/com.operasoftware.Opera", category: .browserCaches, owner: "com.operasoftware.Opera", process: "Opera", kind: .children),
        .init(path: "Library/Caches/com.vivaldi.Vivaldi", category: .browserCaches, owner: "com.vivaldi.Vivaldi", process: "Vivaldi", kind: .children),
        .init(path: "Library/Caches/company.thebrowser.Browser", category: .browserCaches, owner: "company.thebrowser.Browser", process: "Arc", kind: .children),
        .init(path: "Library/Logs", category: .logs, owner: nil, process: nil, kind: .oldLogs),
        .init(path: "Library/Logs/DiagnosticReports", category: .logs, owner: nil, process: nil, kind: .oldLogs),
        .init(path: "Library/DiagnosticReports", category: .logs, owner: nil, process: nil, kind: .oldLogs),
        .init(path: "Library/Developer/Xcode/DerivedData", category: .developer, owner: "com.apple.dt.Xcode", process: "Xcode", kind: .children),
        .init(path: "Downloads", category: .installers, owner: nil, process: nil, kind: .installers)
    ]

    // Explicit, per-task maintenance preview; excluded from automatic scans.
    private static let optimizationRules: [Rule] = [
        .init(path: "Library/Caches/com.apple.iconservices.store", category: .appCaches, owner: nil, process: "iconservicesagent", kind: .children),
        .init(path: "Library/Caches/com.apple.iconservices", category: .appCaches, owner: nil, process: "iconservicesagent", kind: .children),
        .init(path: "Library/Saved Application State", category: .appCaches, owner: nil, process: nil, kind: .oldState),
        .init(path: "Library/Preferences", category: .appCaches, owner: nil, process: nil, kind: .brokenPreference)
    ]
    private static func closedThirdParty(_ bundle: String) -> Bool {
        guard bundle.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9.-]{2,150}$"#, options: .regularExpression) != nil,
              !bundle.lowercased().hasPrefix("com.apple."), !protectedName(bundle),
              bundle != Bundle.main.bundleIdentifier else { return false }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
    }
    static func scanOptimization(_ action: String, boundary: URL? = nil) -> [CleanerCandidate] {
        let base = boundary ?? home
        let chosen: [Rule]
        switch action {
        case "cache_refresh": chosen = rules.filter { $0.path.contains("Quick Look") || $0.path.contains("QuickLook") } + optimizationRules.filter { $0.path.contains("iconservices") }
        case "saved_state_cleanup": chosen = optimizationRules.filter { $0.kind == .oldState }
        case "fix_broken_configs": chosen = optimizationRules.filter { $0.kind == .brokenPreference }
        default: return []
        }
        return chosen.filter { processAbsent($0) }.flatMap { rule -> [CleanerCandidate] in
            let root = base.appendingPathComponent(rule.path)
            guard let state = safePath(root, in: base), fileType(state) == UInt16(S_IFDIR) else { return [] }
            return children(root).compactMap { candidate($0, rule: rule, home: base) }
        }.sorted { $0.bytes > $1.bytes }
    }

    private static func metadata(_ url: URL) -> stat? {
        var info = stat()
        guard url.withUnsafeFileSystemRepresentation({ p in p.map { Darwin.lstat($0, &info) } ?? -1 }) == 0 else { return nil }
        return info
    }

    private static func fileType(_ info: stat) -> UInt16 { info.st_mode & UInt16(S_IFMT) }

    private static func within(_ child: URL, _ parent: URL) -> Bool {
        child.path.hasPrefix(parent.path + "/")
    }

    // Reject symlinks, root itself, other users, hardlinks, crossing volumes,
    // group/world-writable ancestors and control characters. Follow no link.
    private static func safePath(_ url: URL, in boundary: URL) -> stat? {
        guard geteuid() != 0, within(url, boundary), url.standardizedFileURL.path == url.path,
              !url.path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              let baseInfo = metadata(boundary), baseInfo.st_uid == geteuid(),
              fileType(baseInfo) == UInt16(S_IFDIR) else { return nil }
        var p = url
        var item: stat?
        while p.path != boundary.path {
            guard let info = metadata(p), info.st_uid == geteuid(), info.st_dev == baseInfo.st_dev,
                  info.st_mode & 0o022 == 0, info.st_flags & 0x40000000 == 0,
                  fileType(info) == UInt16(S_IFDIR) || fileType(info) == UInt16(S_IFREG),
                  fileType(info) != UInt16(S_IFREG) || info.st_nlink == 1 else { return nil }
            if item == nil { item = info }
            else if fileType(info) != UInt16(S_IFDIR) { return nil }
            p.deleteLastPathComponent()
        }
        return item
    }

    private static func protectedName(_ name: String) -> Bool {
        let n = name.lowercased()
        return ["codex", "claude", "keychain", "provisioning", "archive", "backup", "sparkle",
                "account", "credential", "session", "service worker", "scriptcache", "extension",
                "cookies", "login", "local storage", "indexeddb", "webdata", "history", ".ssh",
                "password", "token", "wallet"].contains(where: { n.contains($0) })
    }

    private static func processAbsent(_ rule: Rule) -> Bool {
        guard let name = rule.process else { return true }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        proc.arguments = ["-if", name]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationReason == .exit && proc.terminationStatus == 1
        } catch { return false }
    }

    private static func children(_ root: URL) -> [URL] {
        (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
    }

    // Full descendant inspection and allocation sizing. A partial walk refuses
    // the entire candidate; it never silently counts only safe descendants.
    private static func inspectTree(_ url: URL, info: stat, boundary: URL) -> (bytes: Int64, fingerprint: String)? {
        if protectedName(url.lastPathComponent) { return nil }
        if fileType(info) == UInt16(S_IFREG) { return (max(0, info.st_blocks * 512), FileIdentity(info).identifier) }
        guard fileType(info) == UInt16(S_IFDIR) else { return nil }
        var walkFailed = false
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: [],
             errorHandler: { _, _ in walkFailed = true; return false }) else { return nil }
        var total: Int64 = 0
        var count = 0
        var stamps: [String] = []
        for case let entry as URL in enumerator {
            count += 1
            if count > maxEntries || protectedName(entry.lastPathComponent) { return nil }
            guard let state = metadata(entry), state.st_dev == info.st_dev,
                  state.st_uid == geteuid(), state.st_mode & 0o022 == 0, state.st_flags & 0x40000000 == 0,
                  within(entry, url),
                  fileType(state) == UInt16(S_IFDIR) || fileType(state) == UInt16(S_IFREG),
                  fileType(state) != UInt16(S_IFREG) || state.st_nlink == 1 else { return nil }
            stamps.append(entry.path + "\u{0}" + FileIdentity(state).identifier)
            if fileType(state) == UInt16(S_IFREG) {
                let (next, overflow) = total.addingReportingOverflow(max(0, state.st_blocks * 512))
                guard !overflow else { return nil }
                total = next
            }
        }
        guard !walkFailed, let latest = safePath(url, in: boundary), FileIdentity(latest) == FileIdentity(info) else { return nil }
        var digest = SHA256()
        for stamp in stamps.sorted() { digest.update(data: Data((stamp + "\u{0}").utf8)) }
        return (total, digest.finalize().map { String(format: "%02x", $0) }.joined())
    }

    private static func isAllowedByKind(_ url: URL, _ info: stat, _ rule: Rule) -> Bool {
        switch rule.kind {
        case .children: return true
        case .oldLogs:
            return fileType(info) == UInt16(S_IFREG)
                && ["log", "ips", "crash", "diag", "spin", "hang", "panic"].contains(url.pathExtension.lowercased())
                && Date().timeIntervalSince1970 - Double(info.st_mtimespec.tv_sec) >= minimumLogAge
        case .oldState:
            return fileType(info) == UInt16(S_IFDIR) && url.pathExtension == "savedState" &&
                Date().timeIntervalSince1970 - Double(info.st_mtimespec.tv_sec) > 30 * 86400 && closedThirdParty(url.deletingPathExtension().lastPathComponent)
        case .brokenPreference:
            guard fileType(info) == UInt16(S_IFREG), url.pathExtension == "plist", info.st_size > 0, info.st_size <= 2_000_000,
                  closedThirdParty(url.deletingPathExtension().lastPathComponent), let data = try? Data(contentsOf: url) else { return false }
            return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) == nil
        case .installers:
            return fileType(info) == UInt16(S_IFREG)
                && ["dmg", "pkg", "mpkg", "iso", "xip"].contains(url.pathExtension.lowercased())
                && ((try? MoleOffline.run("installer", path: url))?.isEmpty == false)
        }
    }

    private static func candidate(_ url: URL, rule: Rule, home boundary: URL) -> CleanerCandidate? {
        guard let info = safePath(url, in: boundary), isAllowedByKind(url, info, rule),
              let tree = inspectTree(url, info: info, boundary: boundary), tree.bytes > 0 else { return nil }
        let identity = FileIdentity(info)
        return CleanerCandidate(id: "\(url.path):\(identity.identifier):\(tree.fingerprint)", path: url, bytes: tree.bytes, category: rule.category, identity: identity)
    }

    static func scan() -> [CleanerCandidate] {
        var result: [CleanerCandidate] = []
        let boundary = home
        for rule in rules where processAbsent(rule) {
            let root = boundary.appendingPathComponent(rule.path)
            guard let state = safePath(root, in: boundary), fileType(state) == UInt16(S_IFDIR) else { continue }
            for child in children(root) {
                if let item = candidate(child, rule: rule, home: boundary) { result.append(item) }
            }
        }
        return result.sorted { $0.bytes > $1.bytes }
    }

    // Explicit user-selected project root only. The canonical Mole catalog is
    // intersected with rebuildable, conservative marker-specific targets.
    private static let projectRules: [String: Set<String>] = [
        "package.json": ["node_modules", ".next", ".nuxt", ".turbo", ".parcel-cache", ".svelte-kit", ".astro"],
        "Cargo.toml": ["target"],
        "pyproject.toml": [".pytest_cache", ".mypy_cache", ".ruff_cache", "__pycache__"],
        "requirements.txt": [".pytest_cache", ".mypy_cache", ".ruff_cache", "__pycache__"],
        "build.gradle": [".gradle"],
        "Package.swift": []
    ]
    private static func projectRule(_ artifact: URL, home boundary: URL, catalog: Set<String>) -> Rule? {
        let project = artifact.deletingLastPathComponent()
        guard MoleOffline.local(project), safePath(project, in: boundary) != nil,
              project.path != boundary.path,
              !project.path.dropFirst(boundary.path.count).split(separator: "/").contains(where: { $0.hasPrefix(".") || protectedName(String($0)) }),
              catalog.contains(artifact.lastPathComponent), MoleOffline.projectArtifactUntracked(artifact, within: boundary),
              projectRules.contains(where: { marker, targets in targets.contains(artifact.lastPathComponent) && safePath(project.appendingPathComponent(marker), in: boundary).map { fileType($0) == UInt16(S_IFREG) } == true }) else { return nil }
        return Rule(path: String(project.path.dropFirst(boundary.path.count + 1)), category: .developer, owner: nil, process: nil, kind: .children)
    }
    static func scanProject(_ project: URL, resourceRoot: URL? = nil) throws -> [CleanerCandidate] {
        let catalog = try MoleOffline.purgeTargets(resourceRoot: resourceRoot), boundary = home
        guard MoleOffline.local(project), safePath(project, in: boundary) != nil else { throw MoleOffline.Failure.rejected }
        return ((try? fm.contentsOfDirectory(at: project, includingPropertiesForKeys: nil)) ?? []).compactMap { artifact in
            guard let rule = projectRule(artifact, home: boundary, catalog: catalog),
                  let st = safePath(artifact, in: boundary), fileType(st) == UInt16(S_IFDIR) else { return nil }
            return candidate(artifact, rule: rule, home: boundary)
        }.sorted { $0.bytes > $1.bytes }
    }

    static func trash(_ candidates: [CleanerCandidate]) -> CleanerOutcome {
        var count = 0, bytes: Int64 = 0
        var failures: [String] = []
        var seen = Set<String>()
        let boundary = home
        for old in candidates where seen.insert(old.path.path).inserted {
            // Recompute rule, identity and bytes, and reject changed selections.
            guard let rule = (rules + optimizationRules).first(where: {
                old.path.deletingLastPathComponent().path == boundary.appendingPathComponent($0.path).path && old.category == $0.category
            }) ?? (old.category == .developer ? projectRule(old.path, home: boundary, catalog: (try? MoleOffline.purgeTargets()) ?? []) : nil), processAbsent(rule),
            let now = candidate(old.path, rule: rule, home: boundary),
            now.id == old.id, now.identity == old.identity, now.bytes == old.bytes,
            let recheck = safePath(old.path, in: boundary), FileIdentity(recheck) == old.identity else {
                failures.append("\(old.path.path): change detected or no longer permitted; scan again.")
                continue
            }
            do {
                var destination: NSURL?
                try fm.trashItem(at: old.path, resultingItemURL: &destination)
                count += 1
                bytes += old.bytes
            } catch {
                failures.append("\(old.path.path): \(error.localizedDescription)")
            }
        }
        return CleanerOutcome(movedBytes: bytes, movedCount: count, failures: failures)
    }

    static func scanApps() -> [ScannedApp] { AppScanner.scanInstalledApps() }
    static func appLeftovers(bundleID: String?, name: String) -> [LeftoverItem] {
        AppScanner.findLeftovers(bundleID: bundleID, name: name)
    }

    // App removal keeps the original uninstaller capability, but it never
    // removes an app unless its original scan snapshot still matches.
    static func appIdentity(_ url: URL) -> String? {
        guard url.standardizedFileURL.path == url.path, url.resolvingSymlinksInPath().path == url.path,
              let state = metadata(url), fileType(state) == UInt16(S_IFDIR) else { return nil }
        return FileIdentity(state).identifier
    }

    private static func validBundle(_ bundleID: String?) -> String? {
        guard let id = bundleID, id.contains("."), id.allSatisfy({
            $0.isASCII && ($0.isLetter || $0.isNumber || ".-".contains($0))
        }), !id.hasPrefix("."), !id.hasSuffix("."), !id.contains("..") else { return nil }
        let lower = id.lowercased()
        let protected = ["com.apple.", "codex", "openai", "chatgpt", "claude", "anthropic",
                         "xcode", "developer", "security", "antivirus", "malware", "keychain",
                         "backup", "1password", "bitwarden", "keepass", "little.snitch", "littlesnitch",
                         "sibilclean", "endpoint", "sentinel", "crowdstrike", "sophos", "jamf",
                         "defender", "checkpoint", "cisco", "vpn", "docker", "parallels"]
        guard !protected.contains(where: { lower.contains($0) }) else { return nil }
        return id
    }

    private static func appRule(_ url: URL, bundleID: String?) -> Rule? {
        guard validBundle(bundleID) != nil, url.pathExtension.lowercased() == "app",
              !protectedName(url.lastPathComponent) else { return nil }
        let parent = url.deletingLastPathComponent()
        let roots = [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")]
        guard roots.contains(where: { $0.path == parent.path }),
              let base = metadata(parent), fileType(base) == UInt16(S_IFDIR),
              parent.resolvingSymlinksInPath().path == parent.path,
              let info = metadata(url), info.st_uid == geteuid(), info.st_dev == base.st_dev,
              info.st_mode & 0o022 == 0, fileType(info) == UInt16(S_IFDIR),
              appIdentity(url) != nil else { return nil }
        let plist = url.appendingPathComponent("Contents/Info.plist")
        guard plist.resolvingSymlinksInPath().path == plist.path,
              let plistInfo = metadata(plist), fileType(plistInfo) == UInt16(S_IFREG),
              let data = try? Data(contentsOf: plist),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              dict["CFBundleIdentifier"] as? String == bundleID else { return nil }
        let executable = dict["CFBundleExecutable"] as? String ?? url.deletingPathExtension().lastPathComponent
        return Rule(path: parent.path, category: .appCaches, owner: bundleID,
                    process: NSRegularExpression.escapedPattern(for: executable), kind: .children)
    }

    static func validatedLeftovers(bundleID: String?) -> [LeftoverItem] {
        guard let id = validBundle(bundleID) else { return [] }
        let boundary = home
        return ["Library/Caches", "Library/Logs"].compactMap { root in
            let url = boundary.appendingPathComponent(root).appendingPathComponent(id)
            guard let state = safePath(url, in: boundary),
                  let tree = inspectTree(url, info: state, boundary: boundary) else { return nil }
            return LeftoverItem(url: url, size: tree.bytes, identity: FileIdentity(state).identifier + "|" + tree.fingerprint)
        }
    }

    static func trashApps(_ apps: [ScannedApp], leftovers: [LeftoverItem]) -> CleanerOutcome {
        var count = 0, bytes: Int64 = 0
        var failures: [String] = []
        var seen = Set<String>(), removedIDs = Set<String>()
        guard geteuid() != 0 else {
            return CleanerOutcome(movedBytes: 0, movedCount: 0, failures: ["Administrator mode is not permitted."])
        }
        for app in apps where seen.insert(app.path.path).inserted {
            guard let id = validBundle(app.bundleID), let identity = app.identity,
                  let rule = appRule(app.path, bundleID: id), processAbsent(rule),
                  appIdentity(app.path) == identity else {
                failures.append("\(app.name): protected, running, not user-owned, or changed since scan.")
                continue
            }
            // A whole app bundle moves intact to Trash (no link traversal or
            // recursive deletion). Refuse unsafe nested symlinks or foreign
            // ownership/mounts. Framework links that stay inside the app are
            // allowed; the move does not resolve them.
            guard let rootState = metadata(app.path),
                  let appBytes = appBundleBytes(app.path, info: rootState),
                  appIdentity(app.path) == identity, processAbsent(rule) else {
                failures.append("\(app.name): bundle could not be safely verified.")
                continue
            }
            do {
                var destination: NSURL?
                try fm.trashItem(at: app.path, resultingItemURL: &destination)
                count += 1
                bytes += appBytes
                removedIDs.insert(id)
            } catch {
                failures.append("\(app.name): \(error.localizedDescription)")
            }
        }
        for old in leftovers where seen.insert(old.url.path).inserted {
            let id = old.url.lastPathComponent
            guard removedIDs.contains(id), let expected = old.identity,
                  let current = validatedLeftovers(bundleID: id).first(where: { $0.url.path == old.url.path }),
                  current.identity == expected, current.size == old.size,
                  let state = safePath(old.url, in: home), expected.hasPrefix(FileIdentity(state).identifier + "|") else {
                failures.append("\(old.url.path): not associated with a removed app or changed since scan.")
                continue
            }
            do {
                var destination: NSURL?
                try fm.trashItem(at: old.url, resultingItemURL: &destination)
                count += 1
                bytes += old.size
            } catch {
                failures.append("\(old.url.path): \(error.localizedDescription)")
            }
        }
        return CleanerOutcome(movedBytes: bytes, movedCount: count, failures: failures)
    }

    private static func appBundleBytes(_ root: URL, info: stat) -> Int64? {
        var failed = false
        guard let entries = fm.enumerator(at: root, includingPropertiesForKeys: nil, options: [],
            errorHandler: { _, _ in failed = true; return false }) else { return nil }
        var total: Int64 = 0, count = 0
        for case let file as URL in entries {
            count += 1
            guard count <= maxEntries, within(file, root),
                  let state = metadata(file), state.st_dev == info.st_dev, state.st_uid == geteuid() else { return nil }
            switch fileType(state) {
            case UInt16(S_IFLNK):
                entries.skipDescendants()
                guard within(file.resolvingSymlinksInPath(), root) else { return nil }
            case UInt16(S_IFREG):
                guard state.st_nlink == 1, state.st_mode & 0o022 == 0 else { return nil }
                let (next, overflow) = total.addingReportingOverflow(max(0, state.st_blocks * 512))
                guard !overflow else { return nil }
                total = next
            case UInt16(S_IFDIR):
                guard state.st_mode & 0o022 == 0 else { return nil }
            default: return nil
            }
        }
        return failed ? nil : total
    }

    // Read-only checks against a caller-created temporary fixture. This
    // helper deliberately does not call trash() or access the real home.
    static func verifyFixture(_ boundary: URL) -> [String] {
        let rule = Rule(path: "cache", category: .appCaches, owner: nil, process: nil, kind: .children)
        var failures: [String] = []
        let plain = boundary.appendingPathComponent("cache/plain")
        if candidate(plain, rule: rule, home: boundary) == nil { failures.append("regular user file rejected") }
        let link = boundary.appendingPathComponent("cache/link")
        if candidate(link, rule: rule, home: boundary) != nil { failures.append("symlink accepted") }
        let protected = boundary.appendingPathComponent("cache/backup")
        if candidate(protected, rule: rule, home: boundary) != nil { failures.append("protected name accepted") }
        let linkedDirectory = boundary.appendingPathComponent("cache/tree")
        if candidate(linkedDirectory, rule: rule, home: boundary) != nil { failures.append("nested symlink accepted") }
        let untrusted = boundary.appendingPathComponent("cache/writable")
        if candidate(untrusted, rule: rule, home: boundary) != nil { failures.append("world writable path accepted") }
        let hardlink = boundary.appendingPathComponent("cache/hardlink")
        if candidate(hardlink, rule: rule, home: boundary) != nil { failures.append("hard link accepted") }
        if safePath(boundary, in: boundary) != nil { failures.append("boundary accepted") }
        let edit = boundary.appendingPathComponent("cache/changed")
        if let original = candidate(edit, rule: rule, home: boundary) {
            do {
                let file = edit.appendingPathComponent("nested")
                let handle = try FileHandle(forWritingTo: file)
                try handle.write(contentsOf: Data(repeating: 4, count: 8192))
                try handle.close()
                if candidate(edit, rule: rule, home: boundary)?.id == original.id {
                    failures.append("same-size descendant mutation accepted")
                }
            } catch { failures.append("fixture write failed") }
        } else { failures.append("nested regular file rejected") }
        return failures
    }

    static func diskSnapshot() -> DeviceSnapshot {
        let attrs = try? fm.attributesOfFileSystem(forPath: home.path)
        let total = (attrs?[.systemSize] as? NSNumber)?.int64Value ?? 0
        let free = (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        let memory = Int64(clamping: ProcessInfo.processInfo.physicalMemory)
        var vm = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size)
            }
        }
        let used = result == KERN_SUCCESS
            ? min(memory, Int64(vm.active_count) * Int64(getpagesize())
                + Int64(vm.wire_count) * Int64(getpagesize())
                + Int64(vm.compressor_page_count) * Int64(getpagesize())) : 0
        return DeviceSnapshot(totalStorage: total, freeStorage: free, totalMemory: memory, usedMemory: used, cpuPercent: cpuUsage())
    }

    private static func cpuUsage() -> Double? {
        func sample() -> [UInt32]? {
            var load = host_cpu_load_info()
            var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
            let result = withUnsafeMutablePointer(to: &load) { ptr in
                ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
                }
            }
            guard result == KERN_SUCCESS else { return nil }
            return [load.cpu_ticks.0, load.cpu_ticks.1, load.cpu_ticks.2, load.cpu_ticks.3]
        }
        guard let before = sample() else { return nil }
        Thread.sleep(forTimeInterval: 0.15)
        guard let after = sample() else { return nil }
        let diff = zip(after, before).map { UInt64($0.0 &- $0.1) }
        let total = diff.reduce(0, +)
        guard total > 0 else { return nil }
        // Darwin CPU_STATE_IDLE is index 2.
        return 100 * Double(total - diff[Int(CPU_STATE_IDLE)]) / Double(total)
    }
}
