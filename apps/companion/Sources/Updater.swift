import SwiftUI
import Foundation

@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    private let key = "APB.upstream." + UpstreamSnapshot.base
    private let defaults = UserDefaults.standard
    @Published private(set) var snapshot: UpstreamSnapshot?
    @Published private(set) var checking = false
    @Published private(set) var problem: String?
    @Published var manual = false
    @Published var busy = false
    @Published private var dismissed = ""

    private init() {
        if let data = defaults.data(forKey: key) { snapshot = try? JSONDecoder().decode(UpstreamSnapshot.self, from: data) }
        dismissed = defaults.string(forKey: key + ".dismissed") ?? ""
    }
    func busyChanged(_ value: Bool) { busy = value }
    var notify: Bool {
        guard let snapshot else { return false }
        return !busy && snapshot.hasUpdate && snapshot.identity != dismissed
    }
    func dismiss() {
        dismissed = snapshot?.identity ?? ""
        defaults.set(dismissed, forKey: key + ".dismissed")
    }
    func checkForUpdates() { manual = true; check(force: true) }
    func check(force: Bool = false) {
        guard !checking else { return }
        if !force {
            guard defaults.object(forKey: "APBDaily") as? Bool ?? true else { return }
            guard UpstreamSnapshot.shouldCheck(lastAttempt: defaults.object(forKey: key + ".attempt") as? Date,
                                                success: snapshot?.checked, now: Date()) else { return }
        }
        checking = true
        problem = nil
        defaults.set(Date(), forKey: key + ".attempt")
        Task {
            defer { checking = false }
            do {
                let fresh = try await UpstreamSnapshot.latest()
                snapshot = fresh
                defaults.set(try JSONEncoder().encode(fresh), forKey: key)
            } catch {
                problem = (error as? URLError)?.code == .resourceUnavailable
                    ? "GitHub limited requests. Try again later." : "Could not check upstream. Showing the last successful result, if available."
            }
        }
    }
}

struct UpstreamPanel: View {
    @ObservedObject private var updater = Updater.shared
    @AppStorage("APBDaily") private var daily = true
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Upstream Updates").font(.headline)
            Text("Installed " + UpstreamSnapshot.display)
            if let snapshot = updater.snapshot {
                Text("Official release \(snapshot.tag) · \(snapshot.count) new commits")
                Text("Last checked \(snapshot.checked.formatted())").font(.caption)
            }
            if let problem = updater.problem { Text(problem).foregroundStyle(.orange) }
            Toggle("Check daily", isOn: $daily)
                .onChange(of: daily) { _, active in if active { updater.check() } }
            HStack {
                Button(updater.checking ? "Checking…" : "Check Now") { updater.check(force: true) }
                    .disabled(updater.checking)
                Link("View Changes", destination: UpstreamSnapshot.changes)
            }.buttonStyle(.bordered)
        }.padding(.vertical, 4)
    }
}

struct UpstreamNotice: ViewModifier {
    @ObservedObject private var updater = Updater.shared
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if updater.notify {
                HStack {
                    Button("Slashplayed upstream changes available") { updater.manual = true }
                    Button("Dismiss") { updater.dismiss() }
                }.buttonStyle(.bordered).padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .sheet(isPresented: $updater.manual) {
            VStack {
                UpstreamPanel()
                Button("Done") { updater.dismiss(); updater.manual = false }
            }.padding(24)
        }
        .onAppear { updater.check() }
        .task(id: phase) {
            while phase == .active && !Task.isCancelled {
                updater.check()
                do { try await Task.sleep(for: .seconds(900)) } catch { return }
            }
        }
    }
}
