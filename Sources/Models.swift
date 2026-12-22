import Foundation

struct Server: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = "Нов сървър"
    var host = ""
    var user = ""
    var port = 22
    var subnets = "0/0"
    var dns = true
    var exclude = ""
    var identityFile = ""
    var extraArgs = ""

    init() {}

    // Tolerant decoding, so older/newer JSON files still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Сървър"
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
        user = try c.decodeIfPresent(String.self, forKey: .user) ?? ""
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 22
        subnets = try c.decodeIfPresent(String.self, forKey: .subnets) ?? "0/0"
        dns = try c.decodeIfPresent(Bool.self, forKey: .dns) ?? true
        exclude = try c.decodeIfPresent(String.self, forKey: .exclude) ?? ""
        identityFile = try c.decodeIfPresent(String.self, forKey: .identityFile) ?? ""
        extraArgs = try c.decodeIfPresent(String.self, forKey: .extraArgs) ?? ""
    }

    var remote: String {
        let h = host.trimmingCharacters(in: .whitespaces)
        let u = user.trimmingCharacters(in: .whitespaces)
        var r = u.isEmpty ? h : "\(u)@\(h)"
        if port != 22 && port > 0 { r += ":\(port)" }
        return r
    }
}

final class Store: ObservableObject {
    static let shared = Store()

    static let dir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("SshuttleBar", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private var file: URL { Self.dir.appendingPathComponent("servers.json") }

    @Published var servers: [Server] = [] {
        didSet { save() }
    }

    @Published var sshuttlePath: String = "" {
        didSet { UserDefaults.standard.set(sshuttlePath, forKey: "sshuttlePath") }
    }

    /// Set when servers.json existed but could not be read; shown in the menu.
    @Published private(set) var loadError: String?
    /// True if an unreadable servers.json could not be moved aside: then nothing is saved over it.
    private var saveBlocked = false

    var sshuttleFound: Bool {
        FileManager.default.isExecutableFile(atPath: (sshuttlePath as NSString).expandingTildeInPath)
    }

    private init() {
        if FileManager.default.fileExists(atPath: file.path) {
            do {
                let data = try Data(contentsOf: file)
                servers = try JSONDecoder().decode([Server].self, from: data)
            } catch {
                // Never let the next save overwrite a file we could not read: move it aside first.
                let f = DateFormatter()
                f.dateFormat = "yyyyMMdd-HHmmss"
                let backup = Self.dir.appendingPathComponent("servers.json.broken-\(f.string(from: Date()))")
                do {
                    try FileManager.default.moveItem(at: file, to: backup)
                    loadError = "servers.json не можа да се прочете. Запазен е като \(backup.lastPathComponent)"
                } catch {
                    saveBlocked = true
                    loadError = "servers.json не можа да се прочете и няма да бъде презаписан: \(error.localizedDescription)"
                }
                NSLog("SshuttleBar: failed to load servers.json: \(error)")
            }
        }
        let saved = UserDefaults.standard.string(forKey: "sshuttlePath") ?? ""
        sshuttlePath = saved.isEmpty ? (Store.detectSshuttle() ?? "") : saved
    }

    static func detectSshuttle() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "/opt/homebrew/bin/sshuttle",
            "/usr/local/bin/sshuttle",
            "/opt/local/bin/sshuttle",
            "\(home)/.local/bin/sshuttle",
            "/usr/bin/sshuttle",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func save() {
        guard !saveBlocked else { return }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(servers) {
            try? data.write(to: file, options: .atomic)
        }
    }
}
