import SwiftUI

@main
struct LifemartBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = AppDelegate.store

    var body: some Scene {
        MenuBarExtra(isInserted: .constant(store.showMenuBar)) {
            OrderMenu(store: store)
        } label: {
            Image(systemName: store.symbol)
        }
        .menuBarExtraStyle(.menu)

        Settings { Preferences(store: store) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let store = OrderStore()
    private var window: NSWindow?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPreferences()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.scheme == "lifemartbar" && $0.host == "order" }) {
            showPreferences()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await Self.store.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func showPreferences() {
        if window == nil {
            let panel = NSWindow(contentViewController: NSHostingController(rootView: Preferences(store: Self.store)))
            panel.title = "Жизньмарт"
            panel.styleMask = [.titled, .closable]
            panel.isReleasedWhenClosed = false
            panel.center()
            window = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct Preferences: View {
    @ObservedObject var store: OrderStore

    var body: some View {
        Form {
            Section("Заказ") {
                OrderSummary(store: store)
                HStack {
                    Button("Обновить") { Task { await store.refresh() } }
                    Spacer()
                    Link("Открыть сайт", destination: URL(string: "https://lifemart.ru/")!)
                }
            }
            Section("Настройки") {
                OrderSettings(store: store)
                if store.useLive {
                    Text("Когда нет заказа, значок скрыт. Чтобы открыть настройки, запустите LifemartBar ещё раз.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button("Выйти из LifemartBar") { NSApp.terminate(nil) }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 510)
    }
}
