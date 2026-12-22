import Foundation
import AppKit

enum TunnelState: Equatable {
    case disconnected
    case connecting
    case connected
    case failed(String)
}

final class Tunnel: ObservableObject {
    static let shared = Tunnel()

    @Published private(set) var state: TunnelState = .disconnected
    @Published private(set) var activeServer: Server?
    @Published private(set) var log: [String] = []

    private var process: Process?
    private var userStopped = false
    private var buffer = ""
    private var lastLine = ""
    private var pending: (Server, String)?

    private lazy var askpassPath: String = Tunnel.installAskpass()

    // MARK: - Public

    func connect(_ server: Server, sshuttlePath: String) {
        if process != nil {
            // Switch servers: stop the current tunnel, then connect when it exits.
            pending = (server, sshuttlePath)
            stopProcess()
            return
        }

        let path = (sshuttlePath as NSString).expandingTildeInPath
        guard FileManager.default.isExecutableFile(atPath: path) else {
            state = .failed("sshuttle не е намерен. Инсталирай го: brew install sshuttle")
            return
        }
        guard !server.host.trimmingCharacters(in: .whitespaces).isEmpty else {
            state = .failed("Сървърът „\(server.name)“ няма зададен хост")
            return
        }

        let args = Tunnel.arguments(for: server)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + (env["PATH"] ?? "")
        // No terminal in a GUI app: route sudo and ssh password prompts to a native dialog.
        env["SUDO_ASKPASS"] = askpassPath
        env["SSH_ASKPASS"] = askpassPath
        env["SSH_ASKPASS_REQUIRE"] = "force"
        if env["DISPLAY"] == nil { env["DISPLAY"] = ":0" } // sudo only uses askpass when DISPLAY is set
        env["PYTHONUNBUFFERED"] = "1"
        p.environment = env

        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice

        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            let s = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async { self?.ingest(s) }
        }

        p.terminationHandler = { [weak self] proc in
            let status = proc.terminationStatus
            DispatchQueue.main.async { self?.finished(status: status) }
        }

        append("▶︎ \(path) \(args.map(Tunnel.shellQuote).joined(separator: " "))")
        userStopped = false
        buffer = ""
        lastLine = ""
        do {
            try p.run()
            process = p
            Tunnel.writePidFile(p.processIdentifier)
            activeServer = server
            state = .connecting
        } catch {
            state = .failed("Неуспешно стартиране: \(error.localizedDescription)")
            append("✖︎ \(error.localizedDescription)")
        }
    }

    func disconnect() {
        // An explicit disconnect also cancels a server switch that is still in progress.
        pending = nil
        guard process != nil else {
            state = .disconnected
            activeServer = nil
            return
        }
        stopProcess()
    }

    /// Asks the running sshuttle to exit cleanly, escalating to SIGTERM and SIGKILL if it hangs.
    private func stopProcess() {
        guard let p = process else { return }
        userStopped = true
        append("■ Прекъсване…")
        p.interrupt() // SIGINT = Ctrl-C, lets sshuttle restore firewall/DNS cleanly
        let pid = p.processIdentifier
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, let cur = self.process, cur.processIdentifier == pid else { return }
            cur.terminate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak self] in
            guard let self, let cur = self.process, cur.processIdentifier == pid else { return }
            kill(pid, SIGKILL)
        }
    }

    /// Used on app quit.
    func stopSync() {
        guard let p = process, p.isRunning else { return }
        userStopped = true
        pending = nil
        p.interrupt()
        let deadline = Date().addingTimeInterval(4)
        while p.isRunning && Date() < deadline { usleep(100_000) }
        if p.isRunning { p.terminate() }
        if !p.isRunning { Tunnel.removePidFile() }
    }

    /// If the app crashed or was force-quit, the sshuttle it started keeps running (and keeps
    /// the firewall/DNS rules in place) while a fresh launch shows "disconnected".
    /// Called once at launch: stops such a leftover tunnel so the state is consistent again.
    func stopOrphan() {
        guard let text = try? String(contentsOf: Tunnel.pidFile, encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 0
        else { return }
        defer { Tunnel.removePidFile() }
        // The PID may have been reused by an unrelated process: only touch it if it is sshuttle.
        guard kill(pid, 0) == 0, Tunnel.commandLine(of: pid).contains("sshuttle") else { return }
        append("■ Спирам останал sshuttle (PID \(pid)) от предишно пускане…")
        kill(pid, SIGINT) // lets sshuttle restore firewall/DNS cleanly
        let deadline = Date().addingTimeInterval(4)
        while kill(pid, 0) == 0 && Date() < deadline { usleep(100_000) }
        if kill(pid, 0) == 0 { kill(pid, SIGTERM) }
        append("● Старият тунел е спрян")
    }

    func clearLog() { log.removeAll() }

    // MARK: - Arguments

    static func arguments(for s: Server) -> [String] {
        var args = ["-r", s.remote]
        let nets = split(s.subnets)
        args += nets.isEmpty ? ["0/0"] : nets
        if s.dns { args.append("--dns") }
        for x in split(s.exclude) { args += ["-x", x] }
        let key = s.identityFile.trimmingCharacters(in: .whitespaces)
        if !key.isEmpty {
            let expanded = (key as NSString).expandingTildeInPath
            args += ["-e", "ssh -i \(shellQuote(expanded))"]
        }
        args += s.extraArgs.split(whereSeparator: { $0 == " " }).map(String.init)
        return args
    }

    static func split(_ s: String) -> [String] {
        s.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\n" || $0 == "\t" })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    static func shellQuote(_ s: String) -> String {
        if s.range(of: "^[A-Za-z0-9@%+=:,./_-]+$", options: .regularExpression) != nil { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: - Private

    private func ingest(_ chunk: String) {
        buffer += chunk
        var lines = buffer.components(separatedBy: "\n")
        buffer = lines.removeLast()
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            append(line)
            lastLine = line
            if line.lowercased().contains("connected to server") {
                state = .connected
            }
        }
    }

    private func finished(status: Int32) {
        if !buffer.isEmpty { ingest("\n") }
        process = nil
        Tunnel.removePidFile()
        let name = activeServer?.name ?? ""
        activeServer = nil
        if userStopped || status == 0 {
            state = .disconnected
            append("● Прекъснато")
        } else {
            let msg = lastLine.isEmpty ? "sshuttle излезе с код \(status)" : lastLine
            state = .failed(name.isEmpty ? msg : "\(name): \(msg)")
            append("✖︎ Изход с код \(status)")
        }
        userStopped = false
        if let (s, path) = pending {
            pending = nil
            connect(s, sshuttlePath: path)
        }
    }

    private func append(_ line: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        log.append("\(f.string(from: Date()))  \(line)")
        if log.count > 1000 { log.removeFirst(log.count - 1000) }
    }

    // MARK: - PID file

    private static var pidFile: URL { Store.dir.appendingPathComponent("sshuttle.pid") }

    private static func writePidFile(_ pid: pid_t) {
        try? "\(pid)\n".write(to: pidFile, atomically: true, encoding: .utf8)
    }

    private static func removePidFile() {
        try? FileManager.default.removeItem(at: pidFile)
    }

    /// Full command line of a process, via ps (sshuttle runs under python, so the
    /// executable path alone does not say "sshuttle").
    private static func commandLine(of pid: pid_t) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-o", "command=", "-p", "\(pid)"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    private static func installAskpass() -> String {
        let url = Store.dir.appendingPathComponent("askpass.sh")
        let script = #"""
        #!/bin/bash
        # Password helper for sudo (SUDO_ASKPASS) and ssh (SSH_ASKPASS) — shows a native macOS dialog.
        PROMPT="${1:-Password:}"
        HIDDEN="with hidden answer"
        case "$PROMPT" in
          *"local sudo"*|*"sudo"*"assword"*) PROMPT="Паролата на твоя Mac (нужна на sshuttle за мрежовите правила):" ;;
        esac
        case "$PROMPT" in
          *yes/no*|*fingerprint*) HIDDEN="" ;;
        esac
        /usr/bin/osascript \
          -e "on run argv" \
          -e "set r to display dialog (item 1 of argv) default answer \"\" $HIDDEN buttons {\"Отказ\", \"OK\"} default button \"OK\" cancel button \"Отказ\" with title \"SshuttleBar\" with icon caution" \
          -e "return text returned of r" \
          -e "end run" \
          "$PROMPT"
        """#
        try? script.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }
}
