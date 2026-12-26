// SPDX-License-Identifier: GPL-3.0-only
// Execute audited read-only Mole V1.78.0 functions under a doubly confined child.
import Foundation
import Darwin

struct MoleHealth: Decodable, Sendable {
    struct Task: Decodable, Identifiable, Sendable {
        let name: String, description: String, action: String
        var id: String { action }
    }
    let memory_used_gb: Double, memory_total_gb: Double
    let disk_used_gb: Double, disk_total_gb: Double, uptime_days: Double
    let optimizations: [Task]
}
struct DiskEntry: Identifiable, Sendable {
    let path: String, bytes: Int64
    var id: String { path }
}
struct DiskListing: Sendable { let entries: [DiskEntry]; let incomplete: Bool }

enum MoleOffline {
    enum Failure: Error, LocalizedError {
        case unavailable, rejected, commandFailed
        var errorDescription: String? { switch self {
        case .unavailable: "Offline analysis is unavailable on this system."
        case .rejected: "The selected path is not a verified local file or directory."
        case .commandFailed: "The offline Mole operation was blocked or could not complete."
        } }
    }
    // No browser, package manager, network client, sudo, arbitrary user binary,
    // AppleScript, service delegate or shell interpolation. Network/write denied
    // for the process and every descendant. No fallback if policy cannot load.
    static let policy = """
    (version 1)
    (allow default)
    (deny network*)
    (deny mach-lookup)
    (deny file-write*)
    (allow file-write* (literal "/dev/null"))
    (deny process-exec)
    (allow process-exec (literal "/bin/bash") (literal "/bin/cat") (literal "/bin/df") (literal "/usr/bin/dirname") (literal "/usr/bin/awk") (literal "/usr/bin/sed") (literal "/usr/bin/tr") (literal "/usr/bin/head") (literal "/usr/bin/tail") (literal "/usr/bin/uptime") (literal "/usr/bin/vm_stat") (literal "/usr/sbin/sysctl") (literal "/usr/bin/od") (literal "/usr/bin/stat"))
    """
    static func run(_ operation: String, path: URL? = nil, resourceRoot: URL? = nil) throws -> Data {
        guard ["health", "purge-catalog", "slim", "slim-plan", "installer"].contains(operation),
              let dir = resourceRoot ?? Bundle.main.resourceURL?.appendingPathComponent("MoleOffline"),
              FileManager.default.isReadableFile(atPath: dir.appendingPathComponent("preview.sh").path),
              FileManager.default.isExecutableFile(atPath: "/usr/bin/sandbox-exec") else { throw Failure.unavailable }
        if ["slim", "slim-plan", "installer"].contains(operation) {
            guard let path, local(path), let info = statInfo(path), info.st_mode & UInt16(S_IFMT) == UInt16(S_IFREG) else { throw Failure.rejected }
        } else if path != nil { throw Failure.rejected }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("sibilclean-offline-" + UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: scratch) }
        let escaped = scratch.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let runtimePolicy = policy + "\n(allow file-write* (subpath \"" + escaped + "\"))"
        let p = Process(), output = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        p.arguments = ["-p", runtimePolicy, "/bin/bash", dir.appendingPathComponent("preview.sh").path, operation] + (path.map { [$0.path] } ?? [])
        p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory(), "LC_ALL": "C", "LANG": "C", "TMPDIR": scratch.path]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = output; p.standardError = FileHandle.nullDevice
        try p.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationReason == .exit, p.terminationStatus == 0, data.count < 1_000_000 else { throw Failure.commandFailed }
        return data
    }
    static func health() throws -> MoleHealth { try JSONDecoder().decode(MoleHealth.self, from: run("health")) }
    static func purgeTargets(resourceRoot: URL? = nil) throws -> Set<String> { Set(String(decoding: try run("purge-catalog", resourceRoot: resourceRoot), as: UTF8.self).split(separator: "\n").map(String.init)) }
    // Upstream purge treats tracked build artifacts as source, not trash.
    // Refuse the candidate if a repository's index cannot be checked offline.
    static func projectArtifactUntracked(_ artifact: URL, within boundary: URL) -> Bool {
        var root = artifact.deletingLastPathComponent()
        let fm = FileManager.default
        while root.path.hasPrefix(boundary.path + "/") || root.path == boundary.path {
            if fm.fileExists(atPath: root.appendingPathComponent(".git").path) {
                let binaries = ["/Applications/Xcode.app/Contents/Developer/usr/bin/git", "/Library/Developer/CommandLineTools/usr/bin/git"]
                guard let git = binaries.first(where: { fm.isExecutableFile(atPath: $0) }) else { return false }
                let relative = String(artifact.path.dropFirst(root.path.count + 1))
                let p = Process(), pipe = Pipe()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
                p.arguments = ["-p", policy + "\n(allow process-exec (literal \"" + git + "\"))", git, "--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-C", root.path, "ls-files", "-z", "--", relative]
                p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": "/var/empty", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_LITERAL_PATHSPECS": "1", "LC_ALL": "C"]
                p.standardInput = FileHandle.nullDevice; p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
                do { try p.run(); let output = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return p.terminationStatus == 0 && output.isEmpty } catch { return false }
            }
            if root.path == boundary.path { break }
            root.deleteLastPathComponent()
        }
        return true
    }
    static func statInfo(_ url: URL) -> stat? {
        var st = stat(); guard lstat(url.path, &st) == 0 else { return nil }; return st
    }
    static func isCloud(_ path: String) -> Bool {
        ["/Library/CloudStorage", "/Library/Mobile Documents", "/Library/FileProvider"].contains(where: { path.hasSuffix($0) || path.contains($0 + "/") })
    }
    static func local(_ url: URL) -> Bool {
        guard url.isFileURL, url.path == url.standardizedFileURL.path,
              url.resolvingSymlinksInPath().path == url.path,
              !isCloud(url.path),
              let info = statInfo(url), info.st_flags & 0x40000000 == 0 else { return false } // SF_DATALESS
        var fs = statfs(); guard statfs(url.path, &fs) == 0 else { return false }
        return fs.f_flags & UInt32(MNT_LOCAL) != 0
    }
    // Refuses unsigned, ad-hoc, App Store, inaccessible, or invalid code.
    // Signature checking stays in the same no-network/no-write sandbox; it
    // never calls Gatekeeper assessment or re-signs another app.
    private static func signingTeam(_ app: URL) throws -> String {
        func code(_ args: [String]) throws -> String {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
            p.arguments = ["-p", policy + "\n(allow process-exec (literal \"/usr/bin/codesign\"))", "/usr/bin/codesign"] + args
            p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"]
            p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = pipe
            try p.run(); let output = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw Failure.commandFailed }
            return String(decoding: output, as: UTF8.self)
        }
        _ = try code(["--verify", "--deep", "--strict", app.path])
        let info = try code(["-dv", "--verbose=4", app.path])
        guard info.contains("Authority=Developer ID Application: "), let line = info.split(separator: "\n").first(where: { $0.hasPrefix("TeamIdentifier=") }), line.count == 25 else { throw Failure.rejected }
        return String(line.dropFirst(15))
    }
    struct SlimSlice: Sendable, Equatable { let relative: String, offset: UInt64, size: UInt64, intel: UInt64 }
    struct SlimPreview: Sendable, Equatable {
        let slices: [SlimSlice]
        var bytes: Int64 { slices.reduce(0) { $0 + Int64(clamping: $1.intel) } }
    }
    // Walk the full app bundle, not just its principal executable. Internal
    // framework links are never traversed, and escaping links are rejected.
    private static func slimInventory(_ app: URL, resourceRoot: URL? = nil) throws -> SlimPreview {
        guard app.pathExtension.lowercased() == "app", local(app), let root = statInfo(app), root.st_uid == geteuid() else { throw Failure.rejected }
        var incomplete = false, count = 0, slices: [SlimSlice] = []
        let fm = FileManager.default
        guard let iter = fm.enumerator(at: app, includingPropertiesForKeys: nil, errorHandler: { _, _ in incomplete = true; return false }) else { throw Failure.rejected }
        for case let file as URL in iter {
            count += 1
            guard count < 200_000, let st = statInfo(file), st.st_dev == root.st_dev, st.st_uid == geteuid(), st.st_flags & 0x40000000 == 0 else { throw Failure.rejected }
            let kind = st.st_mode & UInt16(S_IFMT)
            if kind == UInt16(S_IFLNK) {
                iter.skipDescendants()
                let target = file.resolvingSymlinksInPath()
                guard target.path.hasPrefix(app.path + "/"), local(target), statInfo(target)?.st_dev == root.st_dev else { throw Failure.rejected }
                continue
            }
            guard st.st_mode & 0o022 == 0, kind == UInt16(S_IFDIR) || (kind == UInt16(S_IFREG) && st.st_nlink == 1) else { throw Failure.rejected }
            guard kind == UInt16(S_IFREG), st.st_size >= 8 else { continue }
            let f = try FileHandle(forReadingFrom: file); let magic = try f.read(upToCount: 4); try f.close()
            guard magic == Data([0xca,0xfe,0xba,0xbe]) || magic == Data([0xca,0xfe,0xba,0xbf]) else { continue }
            let data: Data
            do { data = try run("slim-plan", path: file, resourceRoot: resourceRoot) } catch { continue } // unsupported architecture: preserve file
            let plan = String(decoding: data, as: UTF8.self).split(whereSeparator: { $0.isWhitespace }).compactMap { UInt64($0) }
            guard plan.count == 3, plan[1] > 8, plan[0] <= UInt64(st.st_size), plan[1] <= UInt64(st.st_size) - plan[0] else { throw Failure.rejected }
            slices.append(.init(relative: String(file.path.dropFirst(app.path.count + 1)), offset: plan[0], size: plan[1], intel: plan[2]))
        }
        guard !incomplete else { throw Failure.rejected }
        return SlimPreview(slices: slices.sorted { $0.relative < $1.relative })
    }
    static func slimPreview(_ app: URL, resourceRoot: URL? = nil) throws -> SlimPreview { try slimInventory(app, resourceRoot: resourceRoot) }
    static func slimCopy(_ app: URL, destination: URL, reviewed: SlimPreview? = nil, resourceRoot: URL? = nil) throws {
        let fm = FileManager.default
        guard destination.pathExtension.lowercased() == "app", local(destination.deletingLastPathComponent()),
              !fm.fileExists(atPath: destination.path), !destination.path.hasPrefix(app.path + "/") else { throw Failure.rejected }
        let preview = try slimInventory(app, resourceRoot: resourceRoot)
        guard !preview.slices.isEmpty, reviewed.map({ $0 == preview }) ?? true else { throw Failure.rejected }
        let team = try signingTeam(app)
        let stage = destination.deletingLastPathComponent().appendingPathComponent(".sibilclean-slim-" + UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stage) }
        let copy = stage.appendingPathComponent(destination.lastPathComponent)
        try fm.copyItem(at: app, to: copy)
        guard try signingTeam(copy) == team, try slimInventory(copy, resourceRoot: resourceRoot) == preview else { throw Failure.rejected }
        for slice in preview.slices {
            let exec = copy.appendingPathComponent(slice.relative)
            guard local(exec), let old = statInfo(exec), old.st_nlink == 1, old.st_uid == geteuid(), old.st_mode & UInt16(S_IFMT) == UInt16(S_IFREG), slice.offset <= UInt64(old.st_size), slice.size <= UInt64(old.st_size) - slice.offset else { throw Failure.rejected }
            let out = stage.appendingPathComponent("slice-" + UUID().uuidString)
            guard fm.createFile(atPath: out.path, contents: nil, attributes: [.posixPermissions: NSNumber(value: old.st_mode & 0o777)]) else { throw Failure.commandFailed }
            let input = try FileHandle(forReadingFrom: exec), output = try FileHandle(forWritingTo: out)
            defer { try? input.close(); try? output.close() }
            try input.seek(toOffset: slice.offset); var remaining = slice.size
            while remaining > 0 {
                let size = Int(min(1_048_576, remaining)); guard let data = try input.read(upToCount: size), !data.isEmpty else { throw Failure.commandFailed }
                try output.write(contentsOf: data); remaining -= UInt64(data.count)
            }
            try output.synchronize(); try output.close(); try input.close()
            let head = try FileHandle(forReadingFrom: out); defer { try? head.close() }
            guard try head.read(upToCount: 8) == Data([207,250,237,254,12,0,0,1]) else { throw Failure.commandFailed }
            _ = try fm.replaceItemAt(exec, withItemAt: out)
        }
        guard try signingTeam(copy) == team, !fm.fileExists(atPath: destination.path) else { throw Failure.rejected }
        try fm.moveItem(at: copy, to: destination)
    }
    static func folder(_ root: URL) throws -> DiskListing {
        guard local(root), let info = statInfo(root), info.st_mode & UInt16(S_IFMT) == UInt16(S_IFDIR) else { throw Failure.rejected }
        var totals: [String: Int64] = [:], seen = Set<String>(), incomplete = false, n = 0
        let fm = FileManager.default
        guard let iter = fm.enumerator(at: root, includingPropertiesForKeys: nil, options: [], errorHandler: { _, _ in incomplete = true; return false }) else { throw Failure.rejected }
        for case let entry as URL in iter {
            n += 1; if n > 200_000 { incomplete = true; break }
            guard let st = statInfo(entry), st.st_dev == info.st_dev, st.st_flags & 0x40000000 == 0,
                  !isCloud(entry.path) else { iter.skipDescendants(); incomplete = true; continue }
            let kind = st.st_mode & UInt16(S_IFMT)
            if kind == UInt16(S_IFLNK) { iter.skipDescendants(); continue }
            guard let first = entry.path.dropFirst(root.path.count).split(separator: "/").first else { continue }
            let key = root.appendingPathComponent(String(first)).path
            if kind == UInt16(S_IFDIR) { totals[key, default: 0] += 0; continue }
            guard kind == UInt16(S_IFREG), seen.insert("\(st.st_dev):\(st.st_ino)").inserted else { continue }
            totals[key, default: 0] += max(0, st.st_blocks * 512)
        }
        return DiskListing(entries: totals.map { DiskEntry(path: $0.key, bytes: $0.value) }.sorted { $0.bytes > $1.bytes }, incomplete: incomplete)
    }
}
