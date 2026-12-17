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
        let config = root.appendingPathComponent("WTF/Config.wtf")
        func apply() throws -> String {
            try APBLaunch.apply(to: config, defaults: defaults)
            return try String(contentsOf: config, encoding: .utf8)
        }
        let freshConfig = try apply()
        precondition(freshConfig == "SET GamePadEnable \"1\"\n")
        let original = "SET foo \"bar\"\r\nset GAMEPADENABLE \"0\"\r\nSET maxFPS \"75\"\r\nSET renderScale \"0.9\"\nSET Sound_EnableMusic \"0\"\n"
        try original.write(to: config, atomically: true, encoding: .utf8)
        defaults.set(true, forKey: "APBPadOff")
        let untouched = try apply()
        precondition(untouched == original)
        defaults.removeObject(forKey: "APBPadOff")
        defaults.set(true, forKey: "APBManualGamepad")
        let manual = try apply()
        precondition(manual == original)
        defaults.removeObject(forKey: "APBManualGamepad")
        defaults.set("balanced", forKey: "APBProfile")
        let balanced = try apply()
        precondition(balanced.contains("SET GamePadEnable \"1\"") && !balanced.contains("GAMEPADENABLE"))
        precondition(balanced.contains("SET maxFPS \"40\"") && balanced.contains("SET useMaxFPS \"1\""))
        precondition(balanced.contains("SET renderScale \"0.5\"") && balanced.hasPrefix("SET foo \"bar\"\r\n"))
        let unchanged = try apply()
        precondition(balanced == unchanged)
        defaults.set("battery", forKey: "APBProfile")
        let battery = try apply()
        precondition(battery.contains("SET maxFPS \"30\"") && battery.contains("SET renderScale \"0.8\""))
        defaults.set("off", forKey: "APBProfile")
        let restoredConfig = try apply()
        precondition(restoredConfig.contains("SET maxFPS \"75\"") && restoredConfig.contains("SET renderScale \"0.9\""))
        precondition(restoredConfig.contains("SET Sound_EnableMusic \"0\"\n"))
        precondition(!restoredConfig.contains("useMaxFPS") && defaults.object(forKey: "APBGraphicsBackup") == nil)
        print("APB gamepad opt-out, profile switching and restore passed.")
        let controls = URL(fileURLWithPath: "addon/SlashplayedControls")
        let controlFolder = root.appendingPathComponent("SlashplayedControls")
        defaults.set("performance", forKey: "APBProfile")
        defaults.set(55, forKey: "APBperformanceMaxFPS")
        defaults.set(45, forKey: "APBperformanceMinScale")
        defaults.set(75, forKey: "APBperformanceMaxScale")
        defaults.set(["maxFPS": ["SET maxFPS \"82\"\n"]], forKey: "APBGraphicsBackup")
        let custom = try apply()
        precondition(custom.contains("SET DynamicRenderScaleMin \"0.45\""))
        precondition(custom.contains("SET renderScale \"0.75\""))
        precondition(custom.contains("SET useTargetFPS \"1\"") && custom.contains("SET targetFPS \"55\""))
        func syncControls() throws { try APBMobile.sync(source: controls, root: root, defaults: defaults, controls: true) }
        try syncControls()
        precondition(!fm.fileExists(atPath: controlFolder.path))
        defaults.set(true, forKey: "APBBridge")
        try syncControls()
        try syncControls()
        precondition(fm.fileExists(atPath: controlFolder.appendingPathComponent("Core.lua").path))
        defaults.set("off", forKey: "APBProfile")
        let oldBackup = try apply()
        precondition(oldBackup.contains("SET maxFPS \"82\"") && !oldBackup.contains("DynamicRenderScaleMin"))
        try syncControls()
        precondition(!fm.fileExists(atPath: controlFolder.path))
        print("APB custom profiles, upgrade backup and companion add-on ownership passed.")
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
