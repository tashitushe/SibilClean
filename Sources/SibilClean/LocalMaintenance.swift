// SPDX-License-Identifier: GPL-3.0-only
// Local adaptations of Mole V1.78.0 optimize/tasks.sh. No general shell task runner.
import Foundation
import CoreFoundation
import Darwin

struct PreferenceChange: Identifiable, Sendable, Equatable {
    enum Value: String, Sendable { case absent, enabled, disabled, other }
    let domain: String, key: String, current: Value, desired: Value
    var id: String { domain + ":" + key }
}
struct MaintenanceNotice: Identifiable, Sendable { let name: String, detail: String; var id: String { name + detail } }
enum LocalMaintenance {
    enum Action: String, Sendable { case diskVerify = "disk_verify", dnsCache = "network_optimization", loginAudit = "login_items_audit" }
    struct Command: Sendable { let executable: String, args: [String], mach: [String] }
    // Fixed arguments only, never a user-controlled command. Disk verification
    // uses macOS' own local disk management authorization if it is required;
    // no sudo/password/hypothetical success. DNS flush does not resolve a name.
    static func command(_ action: Action) -> Command {
        switch action {
        case .diskVerify: Command(executable: "/usr/sbin/diskutil", args: ["verifyVolume", "/"], mach: ["com.apple.DiskArbitration.diskarbitrationd", "com.apple.diskmanagementd", "com.apple.storagekitd", "com.apple.authd", "com.apple.SecurityServer"])
        case .loginAudit: Command(executable: "/usr/bin/sfltool", args: ["dumpbtm"], mach: ["com.apple.backgroundtaskmanagementd", "com.apple.backgroundtaskmanagementd.agent"] )
        case .dnsCache: Command(executable: "/usr/bin/dscacheutil", args: ["-flushcache"], mach: ["com.apple.system.DirectoryService.libinfo_v1", "com.apple.opendirectoryd.libinfo", "com.apple.opendirectoryd.api"])
        }
    }
    static func execute(_ action: Action, runner: (Command) throws -> String = runConfined) throws -> String { try runner(command(action)) }
    private static func runConfined(_ cmd: Command) throws -> String {
        let p = Process(), pipe = Pipe()
        let serviceClauses = cmd.mach.map { "(global-name \"\($0)\")" }.joined(separator: " ")
        let profile = MoleOffline.policy + "\n(allow process-exec (literal \"\(cmd.executable)\"))\n(allow mach-lookup \(serviceClauses))"
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        p.arguments = ["-p", profile, cmd.executable] + cmd.args
        p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = pipe; p.standardError = pipe
        try p.run(); let contents = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        let output = String(decoding: contents.prefix(50_000), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard p.terminationReason == .exit, p.terminationStatus == 0 else { throw MoleOffline.Failure.commandFailed }
        if cmd.executable.hasSuffix("diskutil") { return output.isEmpty ? "Disk verification exited successfully; no report was returned." : output }
        if cmd.executable.hasSuffix("sfltool") { return output.isEmpty ? "Login item audit returned no entries." : output }
        return "The local directory cache flush command returned success. The separate administrator-only mDNSResponder signal is not sent."
    }
    private static let finderKeys = ["DSDontWriteNetworkStores", "DSDontWriteUSBStores"]
    private static let legacy: [(String,String)] = [(".GlobalPreferences","NSAppSleepDisabled"), ("com.apple.frameworks.diskimages","skip-verify"), ("com.apple.frameworks.diskimages","skip-verify-locked"), ("com.apple.frameworks.diskimages","skip-verify-remote")]
    private static func prefDomain(_ domain: String) -> CFString { domain == ".GlobalPreferences" ? kCFPreferencesAnyApplication : domain as CFString }
    private static func read(_ domain: String, _ key: String) -> PreferenceChange.Value {
        let raw = CFPreferencesCopyValue(key as CFString, prefDomain(domain), kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let raw else { return .absent }
        if let n = raw as? NSNumber { return n.boolValue ? .enabled : .disabled }
        if let s = raw as? String { if ["1", "true", "yes"].contains(s.lowercased()) { return .enabled }; if ["0", "false", "no"].contains(s.lowercased()) { return .disabled } }
        return .other
    }
    static func preview(_ action: String, restore: Bool = false, lookup: (String,String) -> PreferenceChange.Value = read) -> [PreferenceChange] {
        if action == "prevent_network_dsstore" {
            return finderKeys.compactMap { key in
                let domain = "com.apple.desktopservices", value = lookup(domain, key), desired: PreferenceChange.Value = restore ? .absent : .enabled
                return value == .other || value == desired ? nil : PreferenceChange(domain: domain, key: key, current: value, desired: desired)
            }
        }
        if action == "legacy_overrides_audit" {
            return legacy.compactMap { domain, key in lookup(domain,key) == .enabled ? PreferenceChange(domain: domain, key: key, current: .enabled, desired: .absent) : nil }
        }
        return []
    }
    static func apply(_ plan: [PreferenceChange], lookup: (String,String) -> PreferenceChange.Value = read, writer: (PreferenceChange) -> Bool = write) -> [String] {
        var failures: [String] = []
        for item in plan {
            let isFinder = item.domain == "com.apple.desktopservices" && finderKeys.contains(item.key) && [PreferenceChange.Value.enabled,.absent].contains(item.desired) && item.current != .other
            let isLegacy = legacy.contains { $0.0 == item.domain && $0.1 == item.key } && item.current == .enabled && item.desired == .absent
            guard (isFinder || isLegacy), lookup(item.domain,item.key) == item.current, writer(item) else { failures.append(item.key); continue }
        }
        return failures
    }
    private static func write(_ item: PreferenceChange) -> Bool {
        let domain = prefDomain(item.domain), value: CFPropertyList? = item.desired == .enabled ? kCFBooleanTrue : nil
        CFPreferencesSetValue(item.key as CFString, value, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) && read(item.domain,item.key) == item.desired
    }
    // Read local startup registration metadata. Never unload/delete jobs or
    // evaluate embedded commands, inspect network mounts, or call login services.
    static func launchAgentAudit(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")) -> [MaintenanceNotice] {
        guard MoleOffline.local(root), let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [.init(name:"Unavailable",detail:"Local LaunchAgents folder could not be inspected.")] }
        var notices: [MaintenanceNotice] = []
        for file in files where file.pathExtension == "plist" {
            guard MoleOffline.local(file), let st = MoleOffline.statInfo(file), st.st_mode & UInt16(S_IFMT) == UInt16(S_IFREG), st.st_size < 1_000_000, let data = try? Data(contentsOf: file), let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String:Any] else { continue }
            guard let program = (obj["Program"] as? String) ?? (obj["ProgramArguments"] as? [String])?.first, program.hasPrefix("/"), !program.hasPrefix("/Volumes/"), !MoleOffline.isCloud(program) else { continue }
            let parent = URL(fileURLWithPath: program).deletingLastPathComponent()
            // Avoid probes through missing/untrusted or nonlocal directories.
            if MoleOffline.local(parent) && !FileManager.default.fileExists(atPath: program) { notices.append(.init(name: file.lastPathComponent, detail: "Missing local program: " + program)) }
        }
        return notices
    }
}
