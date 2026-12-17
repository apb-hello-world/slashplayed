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
    @ViewBuilder private var stickKeys: some View {
        Text("Off").tag(0)
        ForEach(1...14, id: \.self) { key in Text("F\(key)").tag(key) }
    }
    @AppStorage("APBManualGamepad") private var manual = false
    @AppStorage("APBNoPair") private var noPair = false
    @AppStorage("APBL3") private var l3 = 13
    @AppStorage("APBR3") private var r3 = 14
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
                DisclosureGroup("Thumbstick double-tap") {
                    Picker("Left fallback", selection: $l3) { stickKeys }
                    Picker("Right fallback", selection: $r3) { stickKeys }
                    Text("Double-tap the center. Hold the second tap to hold the button. If native L3 or R3 is unavailable, bind the selected key to an action in WoW.")
                        .font(.footnote)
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
    @AppStorage("APBThermalBadge") private var badge = false
    @AppStorage("APBConfigError") private var problem = ""
    @AppStorage("APBControlsError") private var addonError = ""

    var body: some View {
        Section("Performance & thermals · Forever") {
            Picker("Profile", selection: $profile) {
                Text("Use my settings").tag("off")
                Text("Performance").tag("performance")
                Text("Balanced").tag("balanced")
                Text("Battery saver").tag("battery")
            }
            .pickerStyle(.menu)
            if let plan = APBLaunch.profiles[profile] {
                APBLimits(profile, plan).id(profile)
            }
            Toggle("Show FPS, cap, scale and heat", isOn: $badge)
            if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
            if !addonError.isEmpty { Text(addonError).foregroundStyle(.orange) }
        }
    }
}

private struct APBLimits: View {
    let scale: Int
    @AppStorage private var high: Int
    @AppStorage private var low: Int
    @AppStorage private var ceiling: Int
    @AppStorage private var floor: Int
    @AppStorage("APBAdaptive") private var adaptive = true
    @AppStorage("APBBridge") private var bridge = false

    init(_ name: String, _ plan: APBLaunch.Plan) {
        scale = plan.scale
        let key = "APB" + name
        _high = AppStorage(wrappedValue: plan.fps, key + "MaxFPS")
        _low = AppStorage(wrappedValue: min(40,plan.fps), key + "MinFPS")
        _ceiling = AppStorage(wrappedValue: Int(plan.render*100), key + "MaxScale")
        _floor = AppStorage(wrappedValue: 40, key + "MinScale")
    }

    var body: some View {
        Stepper("Maximum FPS · \(high)", value: $high, in: low...120, step: 5)
        Stepper("Preferred floor · \(low) FPS", value: $low, in: 20...high, step: 5)
        Stepper("Maximum render scale · \(ceiling)%", value: $ceiling, in: floor...100, step: 5)
        Stepper("Minimum render scale · \(floor)%", value: $floor, in: 35...ceiling, step: 5)
        Toggle("Intelligent mode", isOn: $adaptive)
        Toggle("Live quality control · experimental", isOn: $bridge)
        Text("Uses \(scale)× display scale. Intelligent mode asks WoW for dynamic resolution. Live quality control installs Slashplayed Controls and sends unbound F15/F20 to step render scale down or up outside combat. Leave both keys free. Critical heat can override the FPS floor.")
            .font(.footnote)
        Text("Changes apply at launch. Use my settings restores your previous graphics values.")
            .font(.footnote)
    }
}

enum APBLaunch {
    typealias Plan = (fps: Int, scale: Int, render: Double)
    static let profiles: [String: Plan] = [
        "performance": (60, 2, 0.65), "balanced": (40, 2, 0.5), "battery": (30, 1, 0.8)
    ]

    // Preserve unrelated lines, including comments, and remember only the
    // original lines for the graphics settings managed by the profile.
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
        let savedKey = "APBGraphicsBackup"
        var saved = defaults.dictionary(forKey: savedKey) as? [String: [String]] ?? [:]
        let name = defaults.string(forKey: "APBProfile") ?? "off"
        let profile = profiles[name]
        let keys = ["useMaxFPS", "maxFPS", "renderScale", "useTargetFPS", "targetFPS",
                    "DynamicRenderScaleMin", "DynamicRenderScale"]
        if let profile {
            func value(_ suffix: String, _ fallback: Int, _ range: ClosedRange<Int>) -> Int {
                let v = defaults.object(forKey: "APB" + name + suffix) as? Int ?? fallback
                return min(range.upperBound,max(range.lowerBound,v))
            }
            let fps = value("MaxFPS",profile.fps,20...120)
            let quality = value("MaxScale",Int(profile.render*100),35...100)
            let floor = value("MinScale",40,35...quality)
            let adaptive = defaults.object(forKey: "APBAdaptive") as? Bool ?? true
            // Extend an APB.5 backup without replacing its original values.
            for key in keys where saved[key] == nil {
                saved[key] = lines.filter { matches($0, key) }
            }
            defaults.set(saved, forKey: savedKey)
            let values = ["1",String(fps),String(Double(quality)/100),adaptive ? "1" : "0",
                          String(fps),String(Double(floor)/100),adaptive ? "1" : "0"]
            for (key, value) in zip(keys,values) {
                replace(key, with: ["SET \(key) \"\(value)\""])
            }
        } else {
            for key in keys where saved[key] != nil { replace(key, with: saved[key]!) }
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

    static func sync(source: URL, root: URL, defaults: UserDefaults, controls: Bool = false) throws {
        let fm = FileManager.default
        let name = controls ? "SlashplayedControls" : "WolkaraRoue"
        let dest = root.appendingPathComponent(name)
        let enabled = controls ? (defaults.bool(forKey: "APBBridge") &&
            APBLaunch.profiles[defaults.string(forKey: "APBProfile") ?? "off"] != nil) : defaults.bool(forKey: "APBMobile")
        let key = controls ? "APBControlsManifest" : "APBMobileManifest"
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
        guard files[name + ".toc"] != nil, files["Core.lua"] != nil else { throw CocoaError(.fileReadCorruptFile) }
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
        try APBMobile.sync(source: Bundle.main.bundleURL.appendingPathComponent("addons/SlashplayedControls"),
                           root: URL.documentsDirectory.appendingPathComponent("_forever_/Interface/AddOns"),
                           defaults: defaults, controls: true)
        defaults.removeObject(forKey: "APBControlsError")
    } catch {
        defaults.set("Slashplayed Controls could not be synchronized. " + error.localizedDescription,
                     forKey: "APBControlsError")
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
