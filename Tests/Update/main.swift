import Foundation
let v = UpdateManager.Version("2.0.0")!
precondition(UpdateManager.Version("v2.10.0")! > UpdateManager.Version("2.9.9")!)
for invalid in ["2.0", "v2.0.1-rc.1", "2.0.01", "v2.1.0+build", "2.-1.0", "2.0."] {
    precondition(UpdateManager.Version(invalid) == nil)
}
func fixture(tag: String = "v2.0.1", prerelease: Bool = false, draft: Bool = false, url: String? = nil, digest: String = "sha256:" + String(repeating: "a", count: 64), size: Int64 = 256, pkg: Bool = false) -> Data {
    let name = "SibilClean-2.0.1-macOS-universal." + (pkg ? "pkg" : "zip")
    let item: [String: Any] = ["name": name, "size": size, "digest": digest, "state": "uploaded",
        "browser_download_url": url ?? "https://github.com/tashitushe/SibilClean/releases/download/\(tag)/\(name)"]
    return try! JSONSerialization.data(withJSONObject: [
        "tag_name": tag, "prerelease": prerelease, "draft": draft, "assets": [item], "body": "Test"])
}
switch try UpdateManager.parseRelease(fixture(), current: v) {
case .available(let release): precondition(release.version.description == "2.0.1" && release.asset.kind == .zip)
case .current: fatalError("missed newer version")
}
switch try UpdateManager.parseRelease(fixture(pkg: true), current: v) {
case .available(let release): precondition(release.asset.kind == .pkg)
case .current: fatalError("missed pkg version")
}
switch try UpdateManager.parseRelease(fixture(), current: UpdateManager.Version("2.0.1")!) {
case .current: break
case .available: fatalError("same version classified as update")
}
for invalid in [fixture(prerelease: true), fixture(draft: true), fixture(url: "https://evil.example/asset.zip"), fixture(digest: "sha256:bogus"), fixture(size: 1000000000), fixture(size: -1)] {
    do { _ = try UpdateManager.parseRelease(invalid, current: v); fatalError("invalid input accepted") }
    catch { }
}
print("PASS: semver, stable release, exact asset hosts, digest, size, pkg and zip selection")
