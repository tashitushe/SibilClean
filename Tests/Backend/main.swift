import Foundation
import Darwin

let fm = FileManager.default
// Use a unique synthetic fixture under the current user's home, rather than
// macOS /var and /private/var aliases. Never use any preexisting directory.
let base = fm.homeDirectoryForCurrentUser.appendingPathComponent(".sibilclean-fixture-" + UUID().uuidString)
defer { try? fm.removeItem(at: base) }
let cache = base.appendingPathComponent("cache")
try fm.createDirectory(at: cache, withIntermediateDirectories: true)
let data = Data(repeating: 1, count: 8192)
let regular = cache.appendingPathComponent("plain")
try data.write(to: regular)
try fm.createSymbolicLink(at: cache.appendingPathComponent("link"), withDestinationURL: regular)
try data.write(to: cache.appendingPathComponent("backup"))
let tree = cache.appendingPathComponent("tree")
try fm.createDirectory(at: tree, withIntermediateDirectories: false)
try fm.createSymbolicLink(at: tree.appendingPathComponent("out"), withDestinationURL: regular)
let writable = cache.appendingPathComponent("writable")
try data.write(to: writable)
try fm.setAttributes([.posixPermissions: 0o666], ofItemAtPath: writable.path)
let source = base.appendingPathComponent("source")
try data.write(to: source)
try fm.linkItem(at: source, to: cache.appendingPathComponent("hardlink"))
let edit = cache.appendingPathComponent("changed")
try fm.createDirectory(at: edit, withIntermediateDirectories: false)
try data.write(to: edit.appendingPathComponent("nested"))
let failures = CleanerEngine.verifyFixture(base)
if !failures.isEmpty { print(failures); exit(1) }
print("PASS: confined user path, protected name, nested symlink, writable path, hardlink, boundary, changed descendant")
