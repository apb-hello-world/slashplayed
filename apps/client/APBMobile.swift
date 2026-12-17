import Foundation
import CryptoKit
import SwiftUI

private struct ShoulderMode: View {
    let button: String
    @AppStorage private var mode: String

    init(_ button: String) {
        self.button = button
        let legacy = UserDefaults.standard.object(forKey: "APBSticky" + button) as? Bool
        let initial = button == "RB" ? "joystick" : button.hasSuffix("T") ? "sticky" : "normal"
        _mode = AppStorage(wrappedValue: legacy.map { $0 ? "sticky" : "normal" } ?? initial,
                           "APBMode" + button)
    }

    var body: some View {
        Picker(button, selection: $mode) {
            Text("Normal").tag("normal")
            Text("Sticky").tag("sticky")
            Text("Joystick targeting").tag("joystick")
        }
        .pickerStyle(.menu)
    }
}

struct APBControls: View {
    @AppStorage("APBManualGamepad") private var manual = false
    @AppStorage("APBNoPair") private var noPair = false
    @AppStorage("APBPadSpeed") private var speed = 1.0
    @AppStorage("APBCompactPad") private var compact = false
    @AppStorage("APBPadOff") private var off = false
    @AppStorage("APBMobile") private var mobile = false
    @AppStorage("APBMobileError") private var problem = ""

    @AppStorage("APBAimSensitivity") private var sensitivity = 1.0
    @AppStorage("APBStickyLock") private var stickyLock = true
    @AppStorage("APBStickyRelease") private var stickyRelease = true
    @AppStorage("APBStickyHaptics") private var stickyHaptics = true

    var body: some View {
        Section("Touch Controls · Forever") {
            Toggle("Automatic virtual gamepad", isOn: Binding(get: { !off }, set: { off = !$0 }))
            if !off {
                Toggle("Enable WoW gamepad input at launch", isOn: Binding(get: { !manual }, set: { manual = !$0 }))
                DisclosureGroup("Trackpad speed · \(Int((speed * 100).rounded()))%") {
                    Slider(value: $speed, in: 0.5...3, step: 0.1)
                    Text("Open Trackpad from the controller icon. Hold Left or Right while sliding on the pad to drag.").font(.footnote)
                }
                Picker("Button layout", selection: $compact) {
                    Text("Full gamepad").tag(false)
                    Text("Sticks and jump only").tag(true)
                }
                if !compact {
                    DisclosureGroup("Triggers and bumpers") {
                        ShoulderMode("LT")
                        ShoulderMode("RT")
                        ShoulderMode("LB")
                        ShoulderMode("RB")
                        Text("Joystick sensitivity · \(Int((sensitivity * 100).rounded()))%")
                        Slider(value: $sensitivity, in: 0.5...2, step: 0.1)
                            .accessibilityLabel("Joystick targeting sensitivity")
                        Text("Tap to press normally. Drag a targeting button to steer the right stick while holding it. Higher sensitivity needs less travel.")
                            .font(.footnote)
                        Toggle("Double-tap both bumpers to lock", isOn: Binding(get: { !noPair }, set: { noPair = !$0 }))
                        Toggle("Double-tap to lock", isOn: $stickyLock)
                        Toggle("Release after action", isOn: $stickyRelease)
                        Toggle("Modifier haptics", isOn: $stickyHaptics)
                        Text("For sticky buttons, tap to arm, hold for normal input, or tap again to clear. Blue applies to the next face button or D-pad action. Amber stays locked. Changes apply at next game launch.")
                            .font(.footnote)
                    }
                }
                Text(compact ? "Hides the face buttons, D-pad and shoulders. Jump sends Space." :
                    "A, B, X, Y and both sticks use WoW’s gamepad bindings. Connect a controller to hide touch controls.")
                    .font(.footnote)
            }
            Toggle("WolkaraRoue mobile UI", isOn: $mobile)
            Text("Spell wheels, chat, quests and health bars. Changes apply at next launch. Use /mobile outside combat to customize.")
                .font(.footnote)
            if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
        }
        APBPerformance()
    }
}

private struct APBPerformance: View {
    @AppStorage("APBProfile") private var profile = "off"
    @AppStorage("APBAdaptive") private var adaptive = true
    @AppStorage("APBThermalBadge") private var badge = false
    @AppStorage("APBConfigError") private var problem = ""

    var body: some View {
        Section("Thermal management · Forever") {
            Picker("Profile", selection: $profile) {
                Text("Use my settings").tag("off")
                Text("Performance · 60 FPS").tag("performance")
                Text("Balanced · 40 FPS").tag("balanced")
                Text("Battery saver · 30 FPS").tag("battery")
            }
            .pickerStyle(.menu)
            if let plan = APBLaunch.profiles[profile] {
                Text("Overrides Display with \(plan.scale)× and sets WoW render scale to \(Int(plan.render * 100))%. Choose Use my settings to restore previous values at launch.")
                    .font(.footnote)
                Toggle("Adapt frame rate to heat", isOn: $adaptive)
                Text("Limits presentation to 40 FPS when warm, 30 when hot and 20 when critical, never above the profile target.")
                    .font(.footnote)
            }
            Toggle("Show thermal status in game", isOn: $badge)
            if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
        }
    }
}

enum APBLaunch {
    static let profiles: [String: (fps: Int, scale: Int, render: Double)] = [
        "performance": (60, 2, 0.65), "balanced": (40, 2, 0.5), "battery": (30, 1, 0.8)
    ]

    // Preserve unrelated lines, including comments, and remember only the
    // original lines for the three graphics settings managed by the profile.
    static func apply(to url: URL, defaults: UserDefaults) throws {
        let exists = FileManager.default.fileExists(atPath: url.path)
        let original = exists ? try String(contentsOf: url, encoding: .utf8) : ""
        let newline = original.contains("\r\n") ? "\r\n" : "\n"
        // Blizzard and the launcher may use different line endings in the same file.
        var lines: [String] = []
        original.enumerateSubstrings(in: original.startIndex..<original.endIndex, options: .byLines) {
            _, _, range, _ in lines.append(String(original[range]))
        }
        func matches(_ line: String, _ key: String) -> Bool {
            let parts = line.split(maxSplits: 2, whereSeparator: \.isWhitespace)
            return parts.count >= 2 && parts[0].lowercased() == "set" && parts[1].lowercased() == key.lowercased()
        }
        func replace(_ key: String, with values: [String]) {
            lines.removeAll { matches($0, key) }
            for value in values {
                if let last = lines.last?.last, !last.isNewline { lines[lines.count-1] += newline }
                lines.append(value.last?.isNewline == true ? value : value + newline)
            }
        }
        if !defaults.bool(forKey: "APBPadOff") && !defaults.bool(forKey: "APBManualGamepad") {
            replace("GamePadEnable", with: ["SET GamePadEnable \"1\""])
        }
        let keys = ["useMaxFPS", "maxFPS", "renderScale"]
        let savedKey = "APBGraphicsBackup"
        let saved = defaults.dictionary(forKey: savedKey) as? [String: [String]]
        let profile = profiles[defaults.string(forKey: "APBProfile") ?? "off"]
        if let profile {
            if saved == nil {
                let backup = Dictionary(uniqueKeysWithValues: keys.map { key in
                    (key, lines.filter { matches($0, key) })
                })
                defaults.set(backup, forKey: savedKey)
            }
            for (key, value) in zip(keys, ["1", String(profile.fps), String(profile.render)]) {
                replace(key, with: ["SET \(key) \"\(value)\""])
            }
        } else if let saved {
            for key in keys { replace(key, with: saved[key] ?? []) }
        }
        let updated = lines.joined()
        if updated != original {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try updated.write(to: url, atomically: true, encoding: .utf8)
        }
        if profile == nil { defaults.removeObject(forKey: savedKey) }
    }
}

// Manage only the exact files previously installed by APB. Leave WTF and
// other add-ons alone, even if the user has installed a separate copy.
enum APBMobile {
    static func manifest(_ folder: URL) throws -> [String: String] {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        var result = [String: String]()
        for file in files {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else { throw CocoaError(.fileReadUnknown) }
            result[file.lastPathComponent] = Data(SHA256.hash(data: try Data(contentsOf: file))).base64EncodedString()
        }
        return result
    }

    static func sync(source: URL, root: URL, defaults: UserDefaults) throws {
        let fm = FileManager.default
        let dest = root.appendingPathComponent("WolkaraRoue")
        let enabled = defaults.bool(forKey: "APBMobile")
        let key = "APBMobileManifest"
        let exists = fm.fileExists(atPath: dest.path)
        if !exists { defaults.removeObject(forKey: key) }
        if !enabled && defaults.object(forKey: key) == nil { return }
        if exists {
            guard try dest.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
                  let previous = defaults.dictionary(forKey: key) as? [String: String],
                  try manifest(dest) == previous else { throw CocoaError(.fileWriteFileExists) }
            if !enabled {
                try fm.removeItem(at: dest)
                defaults.removeObject(forKey: key)
                return
            }
            if try manifest(source) == previous { return }
        }
        guard enabled else { return }
        let files = try manifest(source)
        guard files["WolkaraRoue.toc"] != nil, files["Core.lua"] != nil else { throw CocoaError(.fileReadCorruptFile) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let temp = root.appendingPathComponent(".apb-" + UUID().uuidString)
        defer { try? fm.removeItem(at: temp) }
        try fm.copyItem(at: source, to: temp)
        guard try manifest(temp) == files else { throw CocoaError(.fileWriteUnknown) }
        if exists { _ = try fm.replaceItemAt(dest, withItemAt: temp) }
        else { try fm.moveItem(at: temp, to: dest) }
        defaults.set(files, forKey: key)
    }
}

@_cdecl("apb_sync_mobile")
public func syncMobile() {
    let defaults = UserDefaults.standard
    do {
        try APBLaunch.apply(to: URL.documentsDirectory.appendingPathComponent("_forever_/WTF/Config.wtf"), defaults: defaults)
        defaults.removeObject(forKey: "APBConfigError")
    } catch {
        defaults.set("Could not apply Forever settings. " + error.localizedDescription, forKey: "APBConfigError")
    }
    do {
        try APBMobile.sync(source: Bundle.main.bundleURL.appendingPathComponent("addons/WolkaraRoue"),
                           root: URL.documentsDirectory.appendingPathComponent("_forever_/Interface/AddOns"),
                           defaults: defaults)
        defaults.removeObject(forKey: "APBMobileError")
    } catch {
        defaults.set("WolkaraRoue could not be synchronized. Check for a manually installed or edited copy. " + error.localizedDescription,
                     forKey: "APBMobileError")
    }
}
