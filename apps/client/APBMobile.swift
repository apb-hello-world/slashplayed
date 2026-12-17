import Foundation
import CryptoKit
import SwiftUI

struct APBControls: View {
    @AppStorage("APBCompactPad") private var compact = false
    @AppStorage("APBPadOff") private var off = false
    @AppStorage("APBMobile") private var mobile = false
    @AppStorage("APBMobileError") private var problem = ""

    @AppStorage("APBStickyLT") private var stickyLT = true
    @AppStorage("APBStickyRT") private var stickyRT = true
    @AppStorage("APBStickyLB") private var stickyLB = false
    @AppStorage("APBStickyRB") private var stickyRB = false
    @AppStorage("APBStickyLock") private var stickyLock = true
    @AppStorage("APBStickyRelease") private var stickyRelease = true
    @AppStorage("APBStickyHaptics") private var stickyHaptics = true

    var body: some View {
        Section("Touch Controls · Forever") {
            Toggle("Automatic virtual gamepad", isOn: Binding(get: { !off }, set: { off = !$0 }))
            if !off {
                Picker("Button layout", selection: $compact) {
                    Text("Full gamepad").tag(false)
                    Text("Sticks and jump only").tag(true)
                }
                if !compact {
                    DisclosureGroup("Sticky triggers and bumpers") {
                        Toggle("Sticky LT", isOn: $stickyLT)
                        Toggle("Sticky RT", isOn: $stickyRT)
                        Toggle("Sticky LB", isOn: $stickyLB)
                        Toggle("Sticky RB", isOn: $stickyRB)
                        Toggle("Double-tap to lock", isOn: $stickyLock)
                        Toggle("Release after action", isOn: $stickyRelease)
                        Toggle("Modifier haptics", isOn: $stickyHaptics)
                        Text("Tap to arm, hold for normal input, or tap again to clear. Blue applies to the next face button or D-pad action. Amber stays locked. Changes apply at next game launch.")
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
        try APBMobile.sync(source: Bundle.main.bundleURL.appendingPathComponent("addons/WolkaraRoue"),
                           root: URL.documentsDirectory.appendingPathComponent("_forever_/Interface/AddOns"),
                           defaults: defaults)
        defaults.removeObject(forKey: "APBMobileError")
    } catch {
        defaults.set("WolkaraRoue could not be synchronized. Check for a manually installed or edited copy. " + error.localizedDescription,
                     forKey: "APBMobileError")
    }
}
