import SwiftUI
import AppKit
import ServiceManagement

@main
struct SshuttleBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var store = Store.shared
    @StateObject private var tunnel = Tunnel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
                .environmentObject(store)
                .environmentObject(tunnel)
        } label: {
            Image(systemName: Self.icon(for: tunnel.state))
        }
        .menuBarExtraStyle(.menu)
    }

    static func icon(for state: TunnelState) -> String {
        switch state {
        case .disconnected: return "network"
        case .connecting:   return "arrow.triangle.2.circlepath"
        case .connected:    return "lock.shield.fill"
        case .failed:       return "exclamationmark.triangle"
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        ensureEditMenu()
        Tunnel.shared.stopOrphan()
        if Store.shared.servers.isEmpty {
            DispatchQueue.main.async { WindowManager.shared.showServers() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Tunnel.shared.stopSync()
    }

    /// Menu-bar-only apps may lack an Edit menu, which breaks ⌘C/⌘V/⌘A in text fields.
    private func ensureEditMenu() {
        let hasPaste = NSApp.mainMenu?.items.contains { item in
            item.submenu?.items.contains { $0.action == #selector(NSText.paste(_:)) } ?? false
        } ?? false
        guard !hasPaste else { return }
        let main = NSApp.mainMenu ?? NSMenu()
        if main.items.isEmpty { main.addItem(NSMenuItem()) } // app menu placeholder
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }
}

final class WindowManager {
    static let shared = WindowManager()
    private var windows: [String: NSWindow] = [:]

    func showServers() {
        show(id: "servers", title: "SshuttleBar — Сървъри", size: NSSize(width: 780, height: 520)) {
            ServersView()
                .environmentObject(Store.shared)
                .environmentObject(Tunnel.shared)
        }
    }

    func showLog() {
        show(id: "log", title: "SshuttleBar — Лог", size: NSSize(width: 720, height: 420)) {
            LogView().environmentObject(Tunnel.shared)
        }
    }

    private func show<V: View>(id: String, title: String, size: NSSize, content: () -> V) {
        NSApp.activate(ignoringOtherApps: true)
        if let w = windows[id] {
            w.makeKeyAndOrderFront(nil)
            return
        }
        let w = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        w.title = title
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: content())
        w.setContentSize(size)
        w.center()
        windows[id] = w
        w.makeKeyAndOrderFront(nil)
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("SshuttleBar login item error: \(error)")
        }
    }
}
