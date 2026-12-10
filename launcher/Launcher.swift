// OpenIGI Mac launcher: pick your Project I.G.I. / I.G.I. 2 folders and start the game.
// The OpenIGI engine ships inside this app at Contents/Helpers/OpenIGI.app.

import AppKit
import SwiftUI

// MARK: - Games

struct Game: Identifiable {
    let id: String            // engine title: igi1 / igi2
    let name: String
    let subtitle: String
    let signature: String     // file that proves the folder is an install
    let storageKey: String

    static let all: [Game] = [
        Game(id: "igi1", name: "Project I.G.I.", subtitle: "I'm Going In · 2000",
             signature: "config.qvm", storageKey: "folder.igi1"),
        Game(id: "igi2", name: "I.G.I. 2", subtitle: "Covert Strike · 2003",
             signature: "igi2.exe", storageKey: "folder.igi2"),
    ]

    /// The folder the engine should be given, or nil when `folder` is not an install of this game.
    /// I.G.I. 2 keeps its data in a `pc` folder, so either the install folder or `pc` itself is accepted.
    func dataRoot(for folder: URL) -> URL? {
        let fm = FileManager.default
        for candidate in [folder, folder.appendingPathComponent("pc")] {
            if fm.fileExists(atPath: candidate.appendingPathComponent(signature).path) {
                return candidate
            }
        }
        return nil
    }
}

// MARK: - Engine

enum Engine {
    static var appURL: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/OpenIGI.app")
    }

    /// Clears two things that stop OpenIGI starting on a Mac:
    /// - `r_renderer opengl` in settings.cfg: macOS has OpenGL 4.1 at most and the engine asks for 4.3,
    ///   so window creation fails and the game crashes. `auto` picks Vulkan (MoltenVK) on macOS.
    /// - macOS's "reopen windows?" prompt after a crash, which blocks the game before its window appears.
    static func prepare() {
        let fm = FileManager.default
        let support = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/OpenIGI")
        let settings = support.appendingPathComponent("settings.cfg")
        if let text = try? String(contentsOf: settings, encoding: .utf8) {
            let lines = text.components(separatedBy: "\n")
            let fixed = lines.map { line -> String in
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                if parts.count >= 2, parts[0] == "r_renderer",
                   parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")).lowercased().hasPrefix("opengl") {
                    return "r_renderer auto"
                }
                return line
            }
            if fixed != lines {
                try? fixed.joined(separator: "\n").write(to: settings, atomically: true, encoding: .utf8)
            }
        }

        let domain = "org.openigi.desktop" as CFString
        CFPreferencesSetAppValue("ApplePersistenceIgnoreState" as CFString, kCFBooleanTrue, domain)
        CFPreferencesSetAppValue("NSQuitAlwaysKeepsWindows" as CFString, kCFBooleanFalse, domain)
        CFPreferencesAppSynchronize(domain)
        try? fm.removeItem(at: fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Saved Application State/org.openigi.desktop.savedState"))
    }

    static func launch(_ game: Game, root: URL, light: Bool, extra: [String] = [], completion: @escaping (Error?) -> Void) {
        prepare()
        var args = ["-title", game.id, "-game", root.path] + extra
        if light { args += ["+gfx_preset", "vanilla"] }

        let config = NSWorkspace.OpenConfiguration()
        config.arguments = args
        config.createsNewApplicationInstance = true
        config.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, error in
            DispatchQueue.main.async { completion(error) }
        }
    }
}

// MARK: - Views

struct GameCard: View {
    let game: Game
    @AppStorage private var path: String
    let light: Bool
    @Binding var error: String?

    init(game: Game, light: Bool, error: Binding<String?>) {
        self.game = game
        self.light = light
        self._error = error
        self._path = AppStorage(wrappedValue: "", game.storageKey)
    }

    private var folder: URL? { path.isEmpty ? nil : URL(fileURLWithPath: path) }
    private var root: URL? { folder.flatMap { game.dataRoot(for: $0) } }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(game.name).font(.title3.weight(.semibold))
                Text(game.subtitle).font(.caption).foregroundStyle(.secondary)
                status.padding(.top, 2)
            }
            Spacer(minLength: 8)
            Button("Choose Folder…", action: choose)
            Button(action: play) {
                Label("Play", systemImage: "play.fill").frame(minWidth: 64)
            }
            .buttonStyle(.borderedProminent)
            .disabled(root == nil)
            .keyboardShortcut(game.id == "igi1" ? "1" : "2", modifiers: .command)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor)))
    }

    @ViewBuilder private var status: some View {
        if let folder {
            if root != nil {
                Label(folder.path, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Label("\(game.signature) not found in this folder", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        } else {
            Label("No folder chosen", systemImage: "folder.badge.questionmark")
                .foregroundStyle(.secondary)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.title = "Choose your \(game.name) folder"
        panel.message = "Pick the folder that contains \(game.signature)."
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if let folder { panel.directoryURL = folder }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        path = url.path
        if game.dataRoot(for: url) == nil {
            error = "That folder doesn't look like \(game.name): \(game.signature) wasn't found in it or in its “pc” folder."
        }
    }

    private func play() {
        guard let root else { return }
        Engine.launch(game, root: root, light: light) { err in
            if let err { error = "Couldn't start OpenIGI: \(err.localizedDescription)" }
        }
    }
}

struct ContentView: View {
    @AppStorage("lightGraphics") private var light = true
    @State private var error: String?
    @ObservedObject private var wifi = AppDelegate.wifi

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text("OpenIGI").font(.largeTitle.weight(.bold))
                    Text("Uses your own copy of the original games.").foregroundStyle(.secondary)
                }
            }

            ForEach(Game.all) { GameCard(game: $0, light: light, error: $error) }

            Toggle(isOn: $light) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Light graphics (recommended for older Macs)")
                    Text("The original game's look. Turn off for the modern renderer.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            WiFiSection(wifi: wifi, light: light, error: $error)
        }
        .padding(22)
        .frame(width: 680)
        .alert("OpenIGI", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }
}

@main
struct OpenIGILauncherApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup("OpenIGI") { ContentView() }
            .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static let wifi = WiFiController()

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // A game hosted from here ends with the launcher, rather than running on unseen.
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { Self.wifi.stopHosting() }
    }
}
