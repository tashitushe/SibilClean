import Foundation
let expected: [LocalMaintenance.Action: [String]] = [.diskVerify: ["verifyVolume", "/"], .dnsCache: ["-flushcache"], .loginAudit: ["dumpbtm"]]
for (action,args) in expected {
    let output = try LocalMaintenance.execute(action) { command in
        precondition(command.args == args && command.executable.hasPrefix("/usr/"))
        precondition(!command.args.contains("sudo") && !command.args.contains("example.com"))
        return "MOCK ONLY"
    }
    precondition(output == "MOCK ONLY")
}
var prefs: [String:PreferenceChange.Value] = ["com.apple.desktopservices:DSDontWriteUSBStores":.enabled, ".GlobalPreferences:NSAppSleepDisabled":.enabled]
let lookup: (String,String) -> PreferenceChange.Value = { domain,key in prefs[domain + ":" + key] ?? .absent }
let writer: (PreferenceChange) -> Bool = { item in prefs[item.id] = item.desired; return true }
let enable = LocalMaintenance.preview("prevent_network_dsstore", lookup: lookup)
precondition(enable.count == 1 && enable[0].key == "DSDontWriteNetworkStores")
precondition(LocalMaintenance.apply(enable, lookup: lookup, writer: writer).isEmpty)
let restore = LocalMaintenance.preview("prevent_network_dsstore", restore: true, lookup: lookup)
precondition(restore.count == 2)
precondition(LocalMaintenance.apply(restore, lookup: lookup, writer: writer).isEmpty)
let legacy = LocalMaintenance.preview("legacy_overrides_audit", lookup: lookup)
precondition(legacy.count == 1 && legacy[0].desired == .absent)
prefs[legacy[0].id] = .disabled
precondition(LocalMaintenance.apply(legacy, lookup: lookup, writer: writer).count == 1)
let fake = PreferenceChange(domain: "com.apple.anything", key: "danger", current: .absent, desired: .enabled)
precondition(LocalMaintenance.apply([fake], lookup: lookup, writer: writer).count == 1)
print("PASS: fixed command previews mock-only, reversible exact preferences, stale and forged plan refusal")
