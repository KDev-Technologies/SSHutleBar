import SwiftUI
import AppKit

// Plain ObservableObjects instead of @State (which is a macro in newer SDKs and
// needs a compiler plugin that the Command Line Tools don't ship).
final class UIFlag: ObservableObject { @Published var tick = false }
final class Selection: ObservableObject { @Published var id: UUID? }

// MARK: - Menu bar menu

struct MenuContent: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tunnel: Tunnel
    @StateObject private var ui = UIFlag()

    var body: some View {
        Text(statusText)

        if !store.sshuttleFound {
            Text("⚠️ sshuttle не е намерен (brew install sshuttle)")
        }
        if let err = store.loadError {
            Text("⚠️ \(err)")
            Button("Покажи папката с настройки") {
                NSWorkspace.shared.open(Store.dir)
            }
        }

        Divider()

        if store.servers.isEmpty {
            Text("Няма запазени сървъри")
        }
        ForEach(store.servers) { s in
            Toggle(s.name, isOn: Binding(
                get: { tunnel.activeServer?.id == s.id },
                set: { on in
                    if on { tunnel.connect(s, sshuttlePath: store.sshuttlePath) }
                    else { tunnel.disconnect() }
                }))
        }

        if tunnel.state != .disconnected {
            Divider()
            Button(isFailed ? "Изчисти грешката" : "Прекъсни") { tunnel.disconnect() }
                .keyboardShortcut("d")
        }

        Divider()
        Button("Управление на сървъри…") { WindowManager.shared.showServers() }
            .keyboardShortcut(",")
        Button("Лог…") { WindowManager.shared.showLog() }
            .keyboardShortcut("l")
        Toggle("Стартирай при вход", isOn: Binding(
            get: { _ = ui.tick; return LoginItem.isEnabled },
            set: { LoginItem.set($0); ui.tick.toggle() }))
        Divider()
        Button("Изход") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var isFailed: Bool {
        if case .failed = tunnel.state { return true }
        return false
    }

    private var statusText: String {
        switch tunnel.state {
        case .disconnected: return "sshuttle: не е свързан"
        case .connecting:   return "Свързване към \(tunnel.activeServer?.name ?? "")…"
        case .connected:    return "Свързан: \(tunnel.activeServer?.name ?? "")"
        case .failed(let m):
            let short = m.count > 70 ? String(m.prefix(70)) + "…" : m
            return "Грешка: \(short)"
        }
    }
}

// MARK: - Servers window

struct ServersView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tunnel: Tunnel
    @StateObject private var sel = Selection()
    private var selection: UUID? {
        get { sel.id }
        nonmutating set { sel.id = newValue }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $sel.id) {
                ForEach(store.servers) { s in
                    HStack(spacing: 8) {
                        Image(systemName: tunnel.activeServer?.id == s.id ? "lock.shield.fill" : "server.rack")
                            .foregroundStyle(tunnel.activeServer?.id == s.id ? Color.green : Color.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.name)
                            Text(s.remote.isEmpty ? "—" : s.remote)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .tag(s.id)
                }
                .onMove { store.servers.move(fromOffsets: $0, toOffset: $1) }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 4) {
                    Button(action: add) { Image(systemName: "plus") }
                        .help("Добави сървър")
                    Button(action: duplicate) { Image(systemName: "plus.square.on.square") }
                        .help("Дублирай")
                        .disabled(selection == nil)
                    Button(action: remove) { Image(systemName: "minus") }
                        .help("Изтрий")
                        .disabled(selection == nil)
                    Spacer()
                    Button { selection = nil } label: { Image(systemName: "gearshape") }
                        .help("Общи настройки")
                }
                .buttonStyle(.borderless)
                .padding(8)
            }
        } detail: {
            if let id = selection, store.servers.contains(where: { $0.id == id }) {
                ServerEditor(server: binding(for: id))
                    .id(id)
            } else {
                GeneralSettings()
            }
        }
        .frame(minWidth: 680, minHeight: 440)
    }

    private func binding(for id: UUID) -> Binding<Server> {
        Binding(
            get: { store.servers.first { $0.id == id } ?? Server() },
            set: { new in
                if let i = store.servers.firstIndex(where: { $0.id == id }) { store.servers[i] = new }
            })
    }

    private func add() {
        let s = Server()
        store.servers.append(s)
        selection = s.id
    }

    private func duplicate() {
        guard let id = selection, var s = store.servers.first(where: { $0.id == id }) else { return }
        s.id = UUID()
        s.name += " (копие)"
        store.servers.append(s)
        selection = s.id
    }

    private func remove() {
        guard let id = selection else { return }
        if tunnel.activeServer?.id == id { tunnel.disconnect() }
        selection = nil
        DispatchQueue.main.async { store.servers.removeAll { $0.id == id } }
    }
}

struct ServerEditor: View {
    @Binding var server: Server
    @EnvironmentObject var store: Store
    @EnvironmentObject var tunnel: Tunnel

    private var isActive: Bool { tunnel.activeServer?.id == server.id }

    var body: some View {
        Form {
            Section("Сървър") {
                TextField("Име", text: $server.name)
                TextField("Хост", text: $server.host, prompt: Text("example.com или 1.2.3.4"))
                TextField("Потребител", text: $server.user, prompt: Text("празно = от ~/.ssh/config"))
                TextField("SSH порт", value: $server.port, format: .number.grouping(.never))
            }
            Section("Тунел") {
                TextField("Подмрежи", text: $server.subnets, prompt: Text("0/0  или  10.0.0.0/8 192.168.1.0/24"))
                Toggle("Пренасочвай DNS заявките (--dns)", isOn: $server.dns)
                TextField("Изключи подмрежи (-x)", text: $server.exclude, prompt: Text("напр. 192.168.0.0/16"))
            }
            Section("SSH") {
                HStack {
                    TextField("SSH ключ", text: $server.identityFile, prompt: Text("празно = ssh-agent / ~/.ssh/config"))
                    Button("Избери…", action: pickKey)
                }
                TextField("Допълнителни аргументи", text: $server.extraArgs, prompt: Text("напр. --no-latency-control"))
            }
            Section("Команда") {
                Text("sshuttle " + Tunnel.arguments(for: server).map(Tunnel.shellQuote).joined(separator: " "))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                HStack {
                    statusBadge
                    Spacer()
                    if isActive {
                        Button("Прекъсни") { tunnel.disconnect() }
                    } else {
                        Button("Свържи") { tunnel.connect(server, sshuttlePath: store.sshuttlePath) }
                            .buttonStyle(.borderedProminent)
                            .disabled(server.host.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var statusBadge: some View {
        if isActive {
            switch tunnel.state {
            case .connected: Label("Свързан", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .connecting: Label("Свързване…", systemImage: "arrow.triangle.2.circlepath").foregroundStyle(.orange)
            default: EmptyView()
            }
        } else if case .failed(let m) = tunnel.state, m.hasPrefix(server.name + ":") {
            Label(m, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).lineLimit(2)
        }
    }

    private func pickKey() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        if panel.runModal() == .OK, let url = panel.url {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            server.identityFile = url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
        }
    }
}

struct GeneralSettings: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Form {
            Section("sshuttle") {
                HStack {
                    TextField("Път до sshuttle", text: $store.sshuttlePath, prompt: Text("/opt/homebrew/bin/sshuttle"))
                    Button("Открий") { store.sshuttlePath = Store.detectSshuttle() ?? store.sshuttlePath }
                }
                if store.sshuttleFound {
                    Label("Намерен", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Label("Не е намерен. Инсталирай с: brew install sshuttle", systemImage: "xmark.octagon.fill")
                        .foregroundStyle(.red)
                }
            }
            Section("Как работи") {
                Text("Избери сървър отляво или натисни + за нов. Сървърите се запазват автоматично.")
                Text("При свързване macOS ще поиска паролата ти (sshuttle променя мрежовите правила със sudo). Ако ssh иска парола или потвърждение на ключа, ще се появи прозорец.")
                Text("Свързваш се и прекъсваш от иконата в менюто горе вдясно.")
            }
            .foregroundStyle(.secondary)
            Section("Файлове") {
                Button("Покажи папката с настройки") {
                    NSWorkspace.shared.activateFileViewerSelecting([Store.dir.appendingPathComponent("servers.json")])
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Log window

struct LogView: View {
    @EnvironmentObject var tunnel: Tunnel

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(tunnel.log.enumerated()), id: \.offset) { i, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(i)
                        }
                    }
                    .padding(8)
                }
                .onChange(of: tunnel.log.count) { n in
                    if n > 0 { proxy.scrollTo(n - 1, anchor: .bottom) }
                }
            }
            Divider()
            HStack {
                Button("Копирай всичко") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(tunnel.log.joined(separator: "\n"), forType: .string)
                }
                Button("Изчисти") { tunnel.clearLog() }
                Spacer()
            }
            .padding(8)
        }
        .frame(minWidth: 500, minHeight: 250)
    }
}
