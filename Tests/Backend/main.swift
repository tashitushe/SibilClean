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
let project = fm.homeDirectoryForCurrentUser.appendingPathComponent("SibilCleanFixture-" + UUID().uuidString)
try fm.createDirectory(at: project, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: project) }
try Data("{}".utf8).write(to: project.appendingPathComponent("package.json"))
let cacheArtifact = project.appendingPathComponent(".next")
try fm.createDirectory(at: cacheArtifact, withIntermediateDirectories: false)
try data.write(to: cacheArtifact.appendingPathComponent("generated"))
try fm.createDirectory(at: project.appendingPathComponent("src"), withIntermediateDirectories: false)
try data.write(to: project.appendingPathComponent("src/source.swift"))
let resource = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
let choices = try CleanerEngine.scanProject(project, resourceRoot: resource)
print("Choices", choices.map { $0.path.path }, "expected", cacheArtifact.path); precondition(choices.count == 1 && choices[0].path.path == cacheArtifact.path)
print("PASS: selected-project purge uses Mole catalog, excludes source, no cleanup executed")
// Real local synthetic Git index: tracked generated-looking paths are source.
func git(_ args: [String]) throws {
    let proc = Process(); proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    proc.arguments = ["-C", project.path] + args
    proc.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": "/var/empty", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null", "LC_ALL": "C"]
    proc.standardOutput = FileHandle.nullDevice; proc.standardError = FileHandle.nullDevice
    try proc.run(); proc.waitUntilExit(); precondition(proc.terminationStatus == 0)
}
try git(["init", "-q"])
try git(["add", "--", ".next/generated"])
precondition(!MoleOffline.projectArtifactUntracked(cacheArtifact, within: fm.homeDirectoryForCurrentUser))
let untracked = project.appendingPathComponent(".nuxt"); try fm.createDirectory(at: untracked, withIntermediateDirectories: false)
try data.write(to: untracked.appendingPathComponent("output"))
let afterGit = try CleanerEngine.scanProject(project, resourceRoot: resource)
precondition(afterGit.allSatisfy { $0.path.path != cacheArtifact.path })
print("PASS: tracked generated-looking artifacts refused; untracked catalog candidates: \(afterGit.count)")
// Artificial maintenance fixture: old closed third-party state and invalid
// third-party preference only. No actual user maintenance is executed.
let state = base.appendingPathComponent("Library/Saved Application State")
let preferences = base.appendingPathComponent("Library/Preferences")
try fm.createDirectory(at: state, withIntermediateDirectories: true)
try fm.createDirectory(at: preferences, withIntermediateDirectories: true)
let oldState = state.appendingPathComponent("org.fixture.example.savedState")
try fm.createDirectory(at: oldState, withIntermediateDirectories: false)
try data.write(to: oldState.appendingPathComponent("window"))
try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -40*86400)], ofItemAtPath: oldState.path)
try data.write(to: preferences.appendingPathComponent("org.fixture.invalid.plist"))
try PropertyListSerialization.data(fromPropertyList:["valid": true], format:.xml,options:0).write(to: preferences.appendingPathComponent("org.fixture.valid.plist"))
try data.write(to: preferences.appendingPathComponent("com.apple.fixture.plist"))
let states = CleanerEngine.scanOptimization("saved_state_cleanup", boundary: base)
precondition(states.count == 1 && states[0].path.path == oldState.path)
let invalid = CleanerEngine.scanOptimization("fix_broken_configs", boundary: base)
precondition(invalid.count == 1 && invalid[0].path.lastPathComponent == "org.fixture.invalid.plist")
print("PASS: old closed-app state and malformed third-party preferences selectively previewed; Apple and valid plist excluded")
