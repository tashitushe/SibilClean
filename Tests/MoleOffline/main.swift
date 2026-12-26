import Foundation
import Darwin
let fm = FileManager.default
let resource = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
let fixture = fm.homeDirectoryForCurrentUser.appendingPathComponent(".sibilclean-mole-fixture-" + UUID().uuidString)
try fm.createDirectory(at: fixture, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: fixture) }
let pkg = fixture.appendingPathComponent("installer.pkg")
try Data([1,2,3]).write(to: pkg)
let installer = try MoleOffline.run("installer", path: pkg, resourceRoot: resource)
precondition(installer.last == 0)
let catalog = try MoleOffline.run("purge-catalog", resourceRoot: resource)
precondition(String(decoding: catalog, as: UTF8.self).contains("node_modules"))
let health = try JSONDecoder().decode(MoleHealth.self, from: MoleOffline.run("health", resourceRoot: resource))
precondition(health.memory_total_gb > 0 && health.optimizations.count > 10)
let listing = try MoleOffline.folder(fixture)
precondition(listing.entries.count == 1 && listing.entries[0].bytes > 0)
// Synthetic fat Mach-O header with one arm64 and one x86_64 slice; no executable code.
let fat = fixture.appendingPathComponent("fat")
var bytes = Data([0xca,0xfe,0xba,0xbe,0,0,0,2])
for value: UInt32 in [0x0100000c,0,64,16,0,0x01000007,0,80,16,0] { var be = value.bigEndian; withUnsafeBytes(of: &be) { bytes.append(contentsOf: $0) } }
bytes.append(Data(repeating: 0, count: 96-bytes.count)); try bytes.write(to: fat)
let slim = try MoleOffline.run("slim", path: fat, resourceRoot: resource)
precondition(String(decoding: slim, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "16")
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec"); p.arguments = ["-p", MoleOffline.policy, "/bin/bash", "-c", "if /usr/bin/nc -z 127.0.0.1 1; then exit 2; fi; if echo forbidden > \"$1\"; then exit 3; fi; exit 0", "probe", fixture.appendingPathComponent("forbidden").path]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try p.run(); p.waitUntilExit(); precondition(p.terminationStatus == 0 && !fm.fileExists(atPath: fixture.appendingPathComponent("forbidden").path))
print("PASS: four pinned Mole read-only entrypoints, local disk listing, blocked network tool and write")
// A listening loopback socket distinguishes an actual network denial from a
// closed port. The negative control allows nc execution but denies sockets.
let server = socket(AF_INET, SOCK_STREAM, 0)
precondition(server >= 0)
defer { close(server) }
var addr = sockaddr_in()
addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
addr.sin_family = sa_family_t(AF_INET)
addr.sin_port = 0
addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
let rc = withUnsafePointer(to: &addr) { p in p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
precondition(rc == 0 && listen(server, 4) == 0)
var len = socklen_t(MemoryLayout<sockaddr_in>.size)
precondition(withUnsafeMutablePointer(to: &addr) { p in p.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(server, $0, &len) } } == 0)
let port = String(UInt16(bigEndian: addr.sin_port))
func probe(_ sandbox: Bool) throws -> Int32 {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: sandbox ? "/usr/bin/sandbox-exec" : "/usr/bin/nc")
    let args = ["-z", "-w", "1", "127.0.0.1", port]
    proc.arguments = sandbox ? ["-p", MoleOffline.policy + "\n(allow process-exec (literal \"/usr/bin/nc\"))", "/usr/bin/nc"] + args : args
    proc.standardOutput = FileHandle.nullDevice; proc.standardError = FileHandle.nullDevice
    try proc.run(); proc.waitUntilExit(); return proc.terminationStatus
}
let control = try probe(false); precondition(control == 0)
let confined = try probe(true); precondition(confined != 0)
print("PASS: live loopback control reachable without sandbox; denied even when socket client executable allowlisted")
// Unsigned synthetic bundle must never yield a copy (original preserved).
let fakeApp = fixture.appendingPathComponent("Fixture.app")
let macOS = fakeApp.appendingPathComponent("Contents/MacOS")
try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
try PropertyListSerialization.data(fromPropertyList: ["CFBundleExecutable": "Fixture", "CFBundleIdentifier": "local.fixture.invalid", "CFBundlePackageType": "APPL"], format: .xml, options: 0).write(to: fakeApp.appendingPathComponent("Contents/Info.plist"))
try bytes.write(to: macOS.appendingPathComponent("Fixture"))
let framework = fakeApp.appendingPathComponent("Contents/Frameworks")
try fm.createDirectory(at: framework, withIntermediateDirectories: true)
try bytes.write(to: framework.appendingPathComponent("Library.dylib"))
try fm.createSymbolicLink(at: framework.appendingPathComponent("Internal.dylib"), withDestinationURL: framework.appendingPathComponent("Library.dylib"))
let preview = try MoleOffline.slimPreview(fakeApp, resourceRoot: resource)
precondition(preview.slices.count == 2 && preview.bytes == 32)
print("PASS: multi-binary Slim preview recognizes both Mach-O files and skips internal link")
let target = fixture.appendingPathComponent("Thin.app")
do { try MoleOffline.slimCopy(fakeApp, destination: target, reviewed: preview, resourceRoot: resource); fatalError("Unsigned app unexpectedly accepted") } catch { }
precondition(fm.fileExists(atPath: fakeApp.path) && !fm.fileExists(atPath: target.path))
print("PASS: unsigned synthetic Slim source rejected, original remains, no copy published")
