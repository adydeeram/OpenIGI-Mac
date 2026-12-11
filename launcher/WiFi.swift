// "Play on your Wi-Fi": host a game on this Mac, scan the network for games, and join one.
// Hosting runs the dedicated server bundled in the engine (Contents/MacOS/server/OpenIGI.Server) with a
// LAN-only config; scanning runs the same server binary with -scan, which broadcasts the way the in-game
// browser does and prints each game found as a line of JSON.

import AppKit
import Darwin
import SwiftUI

// MARK: - Model

struct LanGame: Identifiable, Decodable, Hashable {
    let address: String
    let port: Int
    let title: String
    let name: String
    let map: String
    let mode: String
    let players: Int
    let maxPlayers: Int
    let password: Bool
    let compatible: Bool
    let ping: Int
    var id: String { "\(address):\(port)" }
}

enum Modes {
    static let all: [(id: String, name: String)] = [
        ("tdm", "Team Deathmatch"), ("ffa", "Free for All"), ("coop", "Co-op"),
        ("sd", "Search & Destroy"), ("elim", "Elimination"), ("objective", "Objective"),
    ]
    static func name(_ id: String) -> String { all.first { $0.id == id }?.name ?? id.uppercased() }
}

extension Game {
    static func with(id: String) -> Game { all.first { $0.id == id } ?? all[0] }
    /// The engine's mission numbers and what to call them. I.G.I. 2 numbers its multiplayer maps 1-5 and its
    /// campaign by location: 11-17, 21-26 and 31-36 (checked against the engine's own mission table).
    var maps: [(number: Int, name: String)] {
        if id == "igi2" {
            let versus = [(1, "Redstone"), (2, "Forestraid"), (3, "Sandstorm"), (4, "Timberland"), (5, "Chinese Temple")]
                .map { (number: $0.0, name: "\($0.1) (multiplayer map)") }
            let campaign = (Array(11...17) + Array(21...26) + Array(31...36)).enumerated()
                .map { (number: $0.element, name: "Campaign \($0.offset + 1)\($0.offset == 0 ? " · Infiltration" : "")") }
            return versus + campaign
        }
        let names = ["Trainyard", "SAM Base", "Military Airbase", "GOD", "Radar Base", "Get Priboi", "Border Crossing",
                     "Re-Supply", "Missile Trainyard", "Defend Priboi", "Eagle's Nest I", "Eagle's Nest II",
                     "Nuclear Infiltration", "Finding the Bomb"]
        return names.enumerated().map { (number: $0.offset + 1, name: "\($0.offset + 1). \($0.element)") }
    }

    func mapName(_ number: Int) -> String {
        maps.first { $0.number == number }?.name ?? "Mission \(number)"
    }

    /// A sensible map for a mode: I.G.I. 2's versus modes on its multiplayer maps, co-op on its campaign.
    func defaultMap(for mode: String) -> Int {
        id == "igi2" ? (mode == "coop" || mode == "objective" ? 11 : 1) : 1
    }
    /// The chosen folder's data root, from what the game card stored.
    var storedRoot: URL? {
        guard let path = UserDefaults.standard.string(forKey: storageKey), !path.isEmpty else { return nil }
        return dataRoot(for: URL(fileURLWithPath: path))
    }
}

enum Network {
    /// This Mac's IPv4 addresses on Wi-Fi / Ethernet (not loopback, not VPN tunnels).
    static func localAddresses() -> [String] {
        var result: [String] = []
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return result }
        defer { freeifaddrs(list) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            let name = String(cString: ifa.ifa_name)
            guard let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
                  name.hasPrefix("en"), (ifa.ifa_flags & UInt32(IFF_UP)) != 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                result.append(String(cString: host))
            }
        }
        return result
    }
}

// MARK: - Hosting and scanning

@MainActor
final class WiFiController: ObservableObject {
    enum HostState: Equatable { case idle, starting, hosting, failed(String) }

    @Published var hostState: HostState = .idle
    @Published var games: [LanGame] = []
    @Published var scanning = false
    @Published var scannedOnce = false
    @Published var scanError: String?

    /// Why the bundled server can't be run, or nil when it can.
    static func serverProblem() -> String? {
        FileManager.default.isExecutableFile(atPath: serverURL.path) ? nil
            : "This copy of the app is missing its game server (\(serverURL.path)). Rebuild it with ./setup.sh, or re-copy the app."
    }

    private var server: Process?
    private var serverLog = ""
    var hostedTitle = "igi1"

    static var serverURL: URL { Engine.appURL.appendingPathComponent("Contents/MacOS/server/OpenIGI.Server") }
    static var hostFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/OpenIGI/WiFiHost", isDirectory: true)
    }

    // Host: write a LAN-only server.cfg, start the server, wait until players may join, then join it ourselves.
    func host(game: Game, mode: String, mission: Int, playerName: String, light: Bool, onError: @escaping (String) -> Void) {
        guard server == nil else { return }
        guard let root = game.storedRoot else {
            onError("Choose your \(game.name) folder first."); return
        }
        if let problem = Self.serverProblem() { hostState = .failed(problem); return }
        Engine.prepare()
        let folder = Self.hostFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let gameName = "\(playerName.isEmpty ? "Player" : playerName)'s game".replacingOccurrences(of: "\"", with: "'")
        let cfg = """
        # Written by the OpenIGI launcher: a game for this Wi-Fi only.
        name "\(gameName)"
        port 26001
        maxplayers 16
        maxperaddress 0
        password ""
        public 0
        room 0
        log server.log
        map \(mission) \(mode)
        """
        do { try cfg.write(to: folder.appendingPathComponent("server.cfg"), atomically: true, encoding: .utf8) }
        catch { onError("Couldn't write the server settings: \(error.localizedDescription)"); return }

        let process = Process()
        process.executableURL = Self.serverURL
        process.arguments = ["-config", folder.appendingPathComponent("server.cfg").path, "-title", game.id, "-game", root.path]
        process.currentDirectoryURL = folder
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        serverLog = ""
        hostedTitle = game.id
        hostState = .starting

        var joined = false
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in
                guard let self else { return }
                self.serverLog = String((self.serverLog + text).suffix(6000))
                if !joined, self.serverLog.contains("players may join") {
                    joined = true
                    self.hostState = .hosting
                    Engine.launch(game, root: root, light: light,
                                  extra: ["-connect", "127.0.0.1:26001", "-name", playerName]) { err in
                        if let err { onError("The server is up, but the game didn't start: \(err.localizedDescription)") }
                    }
                }
            }
        }
        process.terminationHandler = { [weak self] p in
            Task { @MainActor in
                guard let self else { return }
                pipe.fileHandleForReading.readabilityHandler = nil
                let wasStopping = self.server == nil
                self.server = nil
                if !wasStopping {
                    let tail = self.serverLog.split(separator: "\n").suffix(4).joined(separator: "\n")
                    self.hostState = .failed("The game server stopped (code \(p.terminationStatus)).\n\(tail)")
                } else {
                    self.hostState = .idle
                }
            }
        }

        do {
            try process.run()
            server = process
        } catch {
            hostState = .failed("Couldn't start the game server: \(error.localizedDescription)")
        }
    }

    func stopHosting() {
        guard let process = server else { hostState = .idle; return }
        server = nil
        process.terminate()
        hostState = .idle
    }

    // Scan: run the server binary in -scan mode and read each JSON line as a game.
    func scan() {
        guard !scanning else { return }
        scanError = Self.serverProblem()
        guard scanError == nil else { games = []; scannedOnce = true; return }
        scanning = true
        let process = Process()
        process.executableURL = Self.serverURL
        process.arguments = ["-scan", "3"]
        let pipe = Pipe()
        let errors = Pipe()
        process.standardOutput = pipe
        process.standardError = errors
        process.terminationHandler = { p in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let stderr = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let found = String(decoding: data, as: UTF8.self)
                .split(separator: "\n")
                .compactMap { try? JSONDecoder().decode(LanGame.self, from: Data($0.utf8)) }
            // -scan exits 0 with games, 1 with none; anything else is the scanner failing.
            let failed = p.terminationStatus > 1 || p.terminationReason == .uncaughtSignal
            Task { @MainActor in
                self.games = found.sorted { $0.ping < $1.ping }
                self.scanError = failed
                    ? "The scan didn't run (code \(p.terminationStatus)). \(stderr.split(separator: "\n").suffix(2).joined(separator: " "))"
                    : nil
                self.scanning = false
                self.scannedOnce = true
            }
        }
        do { try process.run() } catch {
            scanning = false; scannedOnce = true
            scanError = "Couldn't run the scan: \(error.localizedDescription)"
        }
    }

    func join(_ lan: LanGame, playerName: String, light: Bool, onError: @escaping (String) -> Void) {
        let game = Game.with(id: lan.title)
        guard let root = game.storedRoot else {
            onError("This is a \(game.name) game. Choose your \(game.name) folder first."); return
        }
        Engine.launch(game, root: root, light: light,
                      extra: ["-connect", "\(lan.address):\(lan.port)", "-name", playerName]) { err in
            if let err { onError("Couldn't start OpenIGI: \(err.localizedDescription)") }
        }
    }
}

// MARK: - View

struct WiFiSection: View {
    @ObservedObject var wifi: WiFiController
    let light: Bool
    @Binding var error: String?
    @AppStorage("playerName") private var playerName = "Player"
    @AppStorage("wifi.title") private var titleId = "igi1"
    @AppStorage("wifi.mode") private var mode = "tdm"
    @AppStorage("wifi.mission") private var mission = 1

    private var game: Game { Game.with(id: titleId) }

    /// The chosen map if this game has it, else the mode's usual one (a number left over from the other game).
    private var validMission: Int {
        game.maps.contains { $0.number == mission } ? mission : game.defaultMap(for: mode)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Play on your Wi-Fi", systemImage: "wifi").font(.title3.weight(.semibold))
                Spacer()
                Text("Your name").foregroundStyle(.secondary)
                TextField("Player", text: $playerName).frame(width: 140).textFieldStyle(.roundedBorder)
            }

            hostBox
                .onAppear { mission = validMission }
                .onChange(of: titleId) { _, _ in mission = game.defaultMap(for: mode) }
                .onChange(of: mode) { _, newMode in
                    // I.G.I. 2's campaign levels have no versus layout, and co-op wants the campaign.
                    if titleId == "igi2" { mission = game.defaultMap(for: newMode) }
                }
            findBox

            Text("Everyone needs this app and their own copy of the game, on the same Wi-Fi (not a guest network). Allow incoming connections and Local Network access when macOS asks.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor)))
    }

    @ViewBuilder private var hostBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Host a game").font(.headline)
            switch wifi.hostState {
            case .idle, .failed:
                HStack(spacing: 10) {
                    Picker("", selection: $titleId) {
                        ForEach(Game.all) { Text($0.name).tag($0.id) }
                    }.labelsHidden().frame(width: 110)
                    Picker("", selection: $mode) {
                        ForEach(Modes.all, id: \.id) { Text($0.name).tag($0.id) }
                    }.labelsHidden().frame(width: 150)
                    // The map takes whatever room is left; the button always keeps its full label.
                    Picker("", selection: $mission) {
                        ForEach(game.maps, id: \.number) { Text($0.name).tag($0.number) }
                    }.labelsHidden().frame(minWidth: 140, maxWidth: .infinity)
                    Button {
                        wifi.host(game: game, mode: mode, mission: validMission,
                                  playerName: playerName, light: light) { error = $0 }
                    } label: { Label("Host Game", systemImage: "antenna.radiowaves.left.and.right") }
                    .buttonStyle(.borderedProminent)
                    .fixedSize()
                    .layoutPriority(1)
                    .disabled(game.storedRoot == nil)
                }
                if case .failed(let message) = wifi.hostState {
                    Text(message).font(.caption).foregroundStyle(.orange).textSelection(.enabled)
                }
            case .starting:
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Starting the game server… (loading the mission)")
                    Spacer()
                    Button("Cancel") { wifi.stopHosting() }
                }
            case .hosting:
                HStack {
                    Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hosting \(Game.with(id: wifi.hostedTitle).name) on this Wi-Fi").fontWeight(.medium)
                        Text("Others press Scan Wi-Fi to find it · this Mac: \(Network.localAddresses().joined(separator: ", "))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Stop Hosting", role: .destructive) { wifi.stopHosting() }
                }
            }
        }
    }

    @ViewBuilder private var findBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Join a game").font(.headline)
                Spacer()
                if wifi.scanning { ProgressView().controlSize(.small) }
                Button { wifi.scan() } label: { Label("Scan Wi-Fi", systemImage: "magnifyingglass") }
                    .disabled(wifi.scanning)
            }
            if let scanError = wifi.scanError {
                Text(scanError).font(.caption).foregroundStyle(.orange).textSelection(.enabled)
            } else if wifi.games.isEmpty {
                Text(wifi.scanning ? "Looking for games on this Wi-Fi…"
                     : wifi.scannedOnce ? "No games found. Make sure the host pressed Host Game and you're on the same Wi-Fi."
                     : "Press Scan Wi-Fi to see games hosted on this network.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(wifi.games) { lan in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lan.name).fontWeight(.medium)
                            Text("\(Game.with(id: lan.title).name) · \(Modes.name(lan.mode)) · \(Game.with(id: lan.title).mapName(Int(lan.map) ?? 0)) ·\(lan.players)/\(lan.maxPlayers) players · \(lan.ping) ms · \(lan.address)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !lan.compatible {
                            Text("Different version").font(.caption).foregroundStyle(.orange)
                        }
                        Button("Join") {
                            wifi.join(lan, playerName: playerName, light: light) { error = $0 }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!lan.compatible || lan.players >= lan.maxPlayers)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }
}
