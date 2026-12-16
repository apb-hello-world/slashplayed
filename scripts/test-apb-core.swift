// Standalone checks for the same sources compiled into the launcher and Mac.
import Foundation

@main
struct APBTests {
    static func main() async {
        do { try await run() }
        catch {
            print("APB check failed: \(error.localizedDescription)")
            exit(1)
        }
    }

    static func run() async throws {
        let repo = UpstreamSnapshot.self
        let now = Date()
        precondition(!repo.shouldCheck(lastAttempt: now, success: now, now: now.addingTimeInterval(86399)))
        precondition(repo.shouldCheck(lastAttempt: now, success: now, now: now.addingTimeInterval(86400)))
        precondition(!repo.shouldCheck(lastAttempt: now, success: nil, now: now.addingTimeInterval(3599)))
        precondition(repo.shouldCheck(lastAttempt: now, success: nil, now: now.addingTimeInterval(3600)))
        let release = Data(#"{"tag_name":"v1.12.3"}"#.utf8)
        let current = Data(#"{"ahead_by":0,"behind_by":0,"commits":[]}"#.utf8)
        let behind = Data(#"{"ahead_by":2,"behind_by":0,"commits":[{"sha":"abcdef"}]}"#.utf8)
        let diverged = Data(#"{"ahead_by":1,"behind_by":1,"commits":[]}"#.utf8)
        let fresh = try repo.decode(current, release, now: Date())
        precondition(!fresh.hasUpdate)
        let newer = try repo.decode(behind, release, now: Date())
        precondition(newer.hasUpdate && newer.count == 2)
        let cached = try JSONDecoder().decode(UpstreamSnapshot.self, from: JSONEncoder().encode(newer))
        precondition(cached == newer)
        for invalid in [Data(), diverged] { precondition((try? repo.decode(invalid, release, now: Date())) == nil) }

        let fm = FileManager.default
        let id = UUID().uuidString
        let root = fm.temporaryDirectory.appendingPathComponent(id)
        let defaults = UserDefaults(suiteName: id)!
        defer { try? fm.removeItem(at: root); defaults.removePersistentDomain(forName: id) }
        let package = URL(fileURLWithPath: "addon/WolkaraRoue")
        let dest = root.appendingPathComponent("WolkaraRoue")
        func sync() throws { try APBMobile.sync(source: package, root: root, defaults: defaults) }
        try sync()
        precondition(!fm.fileExists(atPath: dest.path))
        defaults.set(true, forKey: "APBMobile")
        try sync()
        try sync()
        let files = try APBMobile.manifest(dest)
        precondition(files["Bindings.xml"] != nil)
        let replacement = root.appendingPathComponent("replacement")
        try fm.copyItem(at: package, to: replacement)
        try Data("changed".utf8).write(to: replacement.appendingPathComponent("Core.lua"))
        try APBMobile.sync(source: replacement, root: root, defaults: defaults)
        try sync()
        let restored = try APBMobile.manifest(dest)
        precondition(restored == files)
        defaults.set(false, forKey: "APBMobile")
        try sync()
        precondition(!fm.fileExists(atPath: dest.path))
        try fm.copyItem(at: package, to: dest)
        try sync() // Disabled with an unmanaged installation is a no-op.
        defaults.set(true, forKey: "APBMobile")
        precondition((try? sync()) == nil && fm.fileExists(atPath: dest.path))
        print("APB comparison, cache, add-on upgrade, uninstall and ownership checks passed.")
    }
}
